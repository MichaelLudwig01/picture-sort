import SwiftUI
import Observation

/// Zustand eines Imports: Eingaben, Fortschritt, Protokoll, Ergebnis.
@MainActor
@Observable
final class RunSession: Identifiable {
    enum Phase { case setup, running, finished }

    let id = UUID()
    let workflow: Workflow
    let groups: [PhotoGroup]
    let flagged: Set<String>
    let source: SourceVolume

    var albums: [UUID: AlbumInput] = [:]
    var metadata: [UUID: Annotations] = [:]
    var metadataKeywordText: [UUID: String] = [:]
    var phase: Phase = .setup
    var isDryRun = false
    var progress: Double = 0
    var statusText = ""
    var log: [LogEntry] = []
    var report: RunReport?
    var problems: [String] = []
    /// Im Hintergrund fertig geworden und noch nicht angesehen.
    var needsAttention = false
    let createdAt = Date()

    /// Wird aufgerufen, sobald der Import (oder Probelauf) fertig ist.
    @ObservationIgnored var onFinish: ((RunSession) -> Void)?
    @ObservationIgnored private var holdsSource = false

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var engineTask: Task<RunReport, Never>?
    @ObservationIgnored private let onStart: ([UUID: AlbumInput]) -> Void

    init(workflow: Workflow, groups: [PhotoGroup], flagged: Set<String>, source: SourceVolume,
         onStart: @escaping ([UUID: AlbumInput]) -> Void) {
        self.workflow = workflow
        self.groups = groups
        self.flagged = flagged
        self.source = source
        self.onStart = onStart

        let earliest = groups.map(\.date).filter { $0 > .distantPast }.min() ?? Date()
        for node in workflow.nodes where node.kind == .album {
            albums[node.id] = AlbumInput(
                name: TemplateRenderer.render(node.config.albumName, date: earliest),
                location: node.config.albumLocation
            )
        }
        for node in workflow.nodes where node.kind == .metadata {
            var a = Annotations()
            a.place = node.config.metaPlace
            a.country = node.config.metaCountry
            a.caption = node.config.metaDescription
            a.creator = node.config.metaCreator
            metadata[node.id] = a
            metadataKeywordText[node.id] = node.config.metaKeywords
        }
    }

    var albumNodes: [WorkflowNode] { workflow.nodes.filter { $0.kind == .album } }
    var askedAlbumNodes: [WorkflowNode] { albumNodes.filter { $0.config.askAlbumName || $0.config.albumLocation.isEmpty } }
    var metadataNodes: [WorkflowNode] { workflow.nodes.filter { $0.kind == .metadata && $0.config.askMetaOnRun } }

    /// Name für Listen: erster Albumname, sonst der Workflow.
    var displayName: String {
        let names = albumNodes.compactMap { albums[$0.id]?.name.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return names.first ?? workflow.name
    }

    var isRunning: Bool { phase == .running }

    var fileCount: Int { groups.reduce(0) { $0 + $1.files.count } }
    var totalBytes: Int64 { groups.reduce(0) { $0 + $1.totalSize } }

    func validate() -> [String] {
        var issues: [String] = []
        if !workflow.nodes.contains(where: { $0.kind == .source }) {
            issues.append("Der Workflow braucht einen „SD-Karte“-Baustein als Startpunkt.")
        }
        if workflow.topologicalOrder() == nil {
            issues.append("Der Workflow enthält eine Schleife.")
        }
        for node in albumNodes {
            let input = albums[node.id]
            let name = input?.name.trimmingCharacters(in: .whitespaces) ?? ""
            let location = input?.location ?? ""
            if name.isEmpty { issues.append("Bitte gib dem Album einen Namen.") }
            if location.isEmpty {
                issues.append("Bitte wähle, wo das Album „\(name)“ gespeichert werden soll.")
            } else if !FileManager.default.fileExists(atPath: location) {
                issues.append("Speicherort „\(location)“ nicht gefunden – ist die Festplatte angeschlossen?")
            }
        }
        for node in workflow.nodes where node.kind == .copy && node.config.copyLocation.isEmpty {
            let hasAlbum = workflow.ancestors(of: node.id).contains { id in workflow.node(id)?.kind == .album }
            if !hasAlbum {
                issues.append("„Kopieren → \(node.config.subfolder.isEmpty ? "…" : node.config.subfolder)“ hat kein Ziel: Album davor schalten oder Zielordner wählen.")
            }
        }
        for node in workflow.nodes where node.kind == .copy && !node.config.copyLocation.isEmpty {
            if !FileManager.default.fileExists(atPath: node.config.copyLocation) {
                issues.append("Zielordner „\(node.config.copyLocation)“ nicht gefunden.")
            }
        }
        return issues
    }

    private var preparedMetadata: [UUID: Annotations] {
        var result = metadata
        for (id, text) in metadataKeywordText {
            result[id, default: Annotations()].keywords = Annotations.keywords(from: text)
        }
        return result
    }

    func start(dryRun: Bool) {
        problems = validate()
        guard problems.isEmpty else { return }
        onStart(albums)
        isDryRun = dryRun
        phase = .running
        log = []
        progress = 0
        statusText = dryRun ? "Plane …" : "Prüfe Platz auf dem Ziel …"
        if !holdsSource {
            SourceUsage.shared.acquire(source.url)
            holdsSource = true
        }

        let wf = workflow
        let gs = groups
        let plannedOptions = RunOptions(
            dryRun: true,
            albums: albums,
            metadata: preparedMetadata,
            flagged: flagged,
            sourceRoot: source.url
        )
        let sink: WorkflowRunner.EventSink = { [weak self] event in
            await self?.handle(event)
        }
        let silent: WorkflowRunner.EventSink = { _ in }

        task = Task { [weak self] in
            let planTask = Task.detached(priority: .userInitiated) {
                await WorkflowRunner.execute(workflow: wf, groups: gs, options: plannedOptions, events: dryRun ? sink : silent)
            }
            self?.engineTask = planTask
            let plan = await planTask.value
            guard let self else { return }
            if dryRun || plan.cancelled || Task.isCancelled {
                self.complete(plan)
                return
            }
            if let issue = SpaceCheck.problem(for: plan) {
                self.problems = [issue]
                self.phase = .setup
                self.releaseSource()
                return
            }
            var realOptions = plannedOptions
            realOptions.dryRun = false
            realOptions.expectedUnits = plan.units
            self.statusText = "Starte …"
            let realTask = Task.detached(priority: .userInitiated) {
                await WorkflowRunner.execute(workflow: wf, groups: gs, options: realOptions, events: sink)
            }
            self.engineTask = realTask
            let real = await realTask.value
            self.complete(real)
        }
    }

    func cancel() {
        task?.cancel()
        engineTask?.cancel()
        statusText = "Breche ab …"
    }

    private func handle(_ event: EngineEvent) {
        switch event {
        case .log(let entry):
            log.append(entry)
            if log.count > 500 { log.removeFirst(log.count - 500) }
        case .progress(let value, let text):
            progress = value
            statusText = text
        }
    }

    private func complete(_ report: RunReport) {
        self.report = report
        progress = 1
        phase = .finished
        releaseSource()
        onFinish?(self)
    }

    private func releaseSource() {
        guard holdsSource else { return }
        SourceUsage.shared.release(source.url)
        holdsSource = false
    }

    func backToSetup() {
        report = nil
        phase = .setup
    }
}
