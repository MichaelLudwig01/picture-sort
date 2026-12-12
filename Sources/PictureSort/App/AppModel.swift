import SwiftUI
import Observation

enum AppMode: String, CaseIterable, Identifiable {
    case browse, workflow
    var id: String { rawValue }
    var title: String { self == .browse ? "Fotos" : "Workflow" }
    var symbol: String { self == .browse ? "photo.on.rectangle.angled" : "point.3.connected.trianglepath.dotted" }
}

enum SidebarItem: Hashable {
    case source(URL)
    case workflow(UUID)
}

enum BrowserFilter: String, CaseIterable, Identifiable {
    case all, pairs, raw, jpeg, video, flagged
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "Alle"
        case .pairs: return "RAW+JPEG"
        case .raw: return "Nur RAW"
        case .jpeg: return "Nur JPEG"
        case .video: return "Videos"
        case .flagged: return "★ Favoriten"
        }
    }

    func matches(_ g: PhotoGroup, flagged: Set<String>) -> Bool {
        let kinds = g.kinds
        switch self {
        case .all: return true
        case .pairs: return g.isPair
        case .raw: return kinds.contains(.raw) && !kinds.contains(.jpeg) && !kinds.contains(.heif)
        case .jpeg: return (kinds.contains(.jpeg) || kinds.contains(.heif)) && !kinds.contains(.raw)
        case .video: return kinds.contains(.video)
        case .flagged: return flagged.contains(g.id)
        }
    }
}

struct DaySection: Identifiable {
    let day: Date
    let groups: [PhotoGroup]
    var id: Date { day }
}

struct LibraryStats {
    var motifs = 0
    var files = 0
    var pairs = 0
    var raws = 0
    var jpegs = 0
    var videos = 0
    var bytes: Int64 = 0
    var cameras: [String] = []
    var firstDate: Date?
    var lastDate: Date?
}

@MainActor
@Observable
final class AppModel {
    let volumes = VolumeMonitor()
    var customSources: [SourceVolume] = []
    var sidebarSelection: SidebarItem?
    var mode: AppMode = .browse

    // Fotos
    var currentSource: SourceVolume?
    var groups: [PhotoGroup] = []
    var isScanning = false
    var metadataProgress: Double = 1
    var flagged: Set<String> = []
    var browserFilter: BrowserFilter = .all
    var searchText = ""
    var thumbnailSize: Double = 180
    var selectedGroupID: String?
    /// Sterne aus „Bewerten“ in der Foto-Ansicht, pro Motiv.
    var ratings: [String: PhotoRating] = [:]
    /// Fortschritt von „Bewerten“ (nil = läuft nicht).
    var ratingProgress: Double?
    /// Filter: nur Motive mit mindestens so vielen Sternen (0 = alle).
    var minStars = 0
    @ObservationIgnored private var ratingTask: Task<Void, Never>?
    var lastEjectedName: String?

    // Workflows
    var workflows: [Workflow] = []
    var selectedWorkflowID: UUID?
    /// Alle Importe dieser Sitzung, neueste zuerst (laufende, fertige, ggf. einer in Einrichtung).
    var runSessions: [RunSession] = []
    /// Der Import, dessen Fenster gerade offen ist.
    var presentedRun: RunSession? {
        didSet {
            guard oldValue !== presentedRun else { return }
            if let old = oldValue, old.phase == .setup {
                // Fenster vor dem Start geschlossen → Import verwerfen
                runSessions.removeAll { $0 === old }
            }
            if let run = presentedRun, run.needsAttention {
                run.needsAttention = false
                updateDockBadge()
            }
        }
    }
    /// Kurzer Hinweis oben im Fenster, wenn ein Hintergrund-Import fertig ist.
    var toastRun: RunSession?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let store = WorkflowStore()

    init() {
        let loaded = store.load() ?? []
        workflows = loaded.isEmpty ? Presets.all : loaded
        selectedWorkflowID = workflows.first?.id
        volumes.onChange = { [weak self] in self?.volumesChanged() }
        if let source = volumes.volumes.first(where: \.hasDCIM) ?? lastUsedSource {
            sidebarSelection = .source(source.url)
            open(source: source)
        }
    }

    /// Zuletzt geöffnete Quelle (Karte oder Ordner), falls sie gerade verfügbar ist.
    private var lastUsedSource: SourceVolume? {
        guard let path = UserDefaults.standard.string(forKey: Self.lastSourceKey) else { return nil }
        let url = URL(fileURLWithPath: path)
        if let known = allSources.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
            return known
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return nil }
        let folder = SourceVolume.folder(url)
        customSources.append(folder)
        return folder
    }

    private static let lastSourceKey = "lastSourcePath"
    /// Import startet automatisch, sobald die gerade gewählte Quelle eingelesen ist.
    @ObservationIgnored private var pendingRun = false

    // MARK: Quellen

    var allSources: [SourceVolume] { volumes.volumes + customSources }

    func handleSidebarSelection(_ item: SidebarItem?) {
        switch item {
        case .source(let url):
            if let source = allSources.first(where: { $0.url == url }) {
                if currentSource?.url != url { open(source: source) }
                mode = .browse
            }
        case .workflow(let id):
            selectedWorkflowID = id
            mode = .workflow
        case nil:
            break
        }
    }

    func open(source: SourceVolume) {
        scanTask?.cancel()
        ratingTask?.cancel()
        ratingProgress = nil
        ratings = [:]
        minStars = 0
        currentSource = source
        groups = []
        selectedGroupID = nil
        flagged = []
        isScanning = true
        metadataProgress = 0
        lastEjectedName = nil
        UserDefaults.standard.set(source.url.path, forKey: Self.lastSourceKey)
        let root = source.url
        scanTask = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { CardScanner.scan(root: root) }.value
            guard let self, !Task.isCancelled else { return }
            self.groups = found
            self.isScanning = false
            if self.pendingRun {
                self.pendingRun = false
                if self.canRun { self.startRun() }
            }
            await self.loadMetadata()
        }
    }

    func rescan() {
        if let source = currentSource { open(source: source) }
    }

    private func loadMetadata() async {
        let targets = groups.compactMap { g in g.metadataFile.map { (g.id, $0.url) } }
        guard !targets.isEmpty else { metadataProgress = 1; return }
        var done = 0
        for chunk in targets.chunked(24) {
            if Task.isCancelled { return }
            let results = await MetadataReader.readBatch(chunk)
            if Task.isCancelled { return }
            var index: [String: Int] = [:]
            for (i, g) in groups.enumerated() { index[g.id] = i }
            for (id, meta) in results {
                if let meta, let i = index[id] { groups[i].metadata = meta }
            }
            done += chunk.count
            metadataProgress = Double(done) / Double(targets.count)
        }
        groups.sort { $0.date < $1.date }
        metadataProgress = 1
    }

    private func volumesChanged() {
        if let current = currentSource, current.isVolume,
           !volumes.volumes.contains(where: { $0.url == current.url }) {
            scanTask?.cancel()
            lastEjectedName = current.name
            currentSource = nil
            groups = []
            selectedGroupID = nil
            if case .some(.source(_)) = sidebarSelection { sidebarSelection = nil }
        } else if currentSource == nil, presentedRun == nil,
                  let card = volumes.volumes.first(where: \.hasDCIM) {
            // Neue Karte eingesteckt → direkt anzeigen
            sidebarSelection = .source(card.url)
            open(source: card)
            mode = .browse
        }
    }

    func openFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Als Quelle öffnen"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let source = SourceVolume.folder(url)
        if !customSources.contains(where: { $0.url == url }) { customSources.append(source) }
        sidebarSelection = .source(url)
        open(source: source)
        mode = .browse
    }

    func removeCustomSource(_ source: SourceVolume) {
        customSources.removeAll { $0.url == source.url }
        if currentSource?.url == source.url {
            currentSource = nil
            groups = []
        }
    }

    func eject(_ source: SourceVolume) {
        let url = source.url
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: url)
        } catch {
            NSSound.beep()
        }
    }

    // MARK: Fotos-Ansicht

    /// Bewertet alle Motive der Karte im Hintergrund (4 parallel).
    /// Die Messwerte landen im RatingCache – der Import rechnet sie nicht noch einmal.
    func rateAll() {
        if ratingTask != nil {
            ratingTask?.cancel()
            ratingTask = nil
            ratingProgress = nil
            return
        }
        let todo = groups.compactMap { g -> (String, URL)? in
            guard ratings[g.id] == nil, let file = g.metadataFile else { return nil }
            return (g.id, file.url)
        }
        guard !todo.isEmpty else { return }
        ratingProgress = 0
        ratingTask = Task { [weak self] in
            var done = 0
            await withTaskGroup(of: (String, PhotoRating?).self) { group in
                var iterator = todo.makeIterator()
                func addNext() -> Bool {
                    guard let (id, url) = iterator.next() else { return false }
                    group.addTask(priority: .utility) { (id, ImageRater.rate(url: url, weights: .balanced)) }
                    return true
                }
                for _ in 0..<4 { _ = addNext() }
                while let (id, rating) = await group.next() {
                    if Task.isCancelled { group.cancelAll(); break }
                    done += 1
                    self?.ratings[id] = rating
                    self?.ratingProgress = Double(done) / Double(todo.count)
                    _ = addNext()
                }
            }
            self?.ratingProgress = nil
            self?.ratingTask = nil
        }
    }

    var ratedCount: Int { ratings.count }

    func toggleFlag(_ id: String) {
        if flagged.contains(id) { flagged.remove(id) } else { flagged.insert(id) }
    }

    var visibleGroups: [PhotoGroup] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return groups.filter { g in
            guard browserFilter.matches(g, flagged: flagged) else { return false }
            if minStars > 0 {
                guard let stars = ratings[g.id]?.stars, stars >= minStars else { return false }
            }
            guard !query.isEmpty else { return true }
            return g.baseName.localizedCaseInsensitiveContains(query)
                || (g.metadata?.camera ?? "").localizedCaseInsensitiveContains(query)
                || (g.metadata?.lens ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    var daySections: [DaySection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: visibleGroups) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            DaySection(day: day, groups: (grouped[day] ?? []).sorted { $0.date < $1.date })
        }
    }

    var selectedGroup: PhotoGroup? {
        guard let id = selectedGroupID else { return nil }
        return groups.first { $0.id == id }
    }

    var stats: LibraryStats {
        var s = LibraryStats()
        var cameraCount: [String: Int] = [:]
        for g in groups {
            s.motifs += 1
            s.files += g.files.count
            s.bytes += g.totalSize
            let kinds = g.kinds
            if g.isPair { s.pairs += 1 }
            if kinds.contains(.raw) { s.raws += 1 }
            if kinds.contains(.jpeg) || kinds.contains(.heif) { s.jpegs += 1 }
            if kinds.contains(.video) { s.videos += 1 }
            if let camera = g.metadata?.camera { cameraCount[camera, default: 0] += 1 }
            let d = g.date
            if d > .distantPast {
                if s.firstDate == nil || d < s.firstDate! { s.firstDate = d }
                if s.lastDate == nil || d > s.lastDate! { s.lastDate = d }
            }
        }
        s.cameras = cameraCount.sorted { $0.value > $1.value }.map(\.key)
        return s
    }

    // MARK: Workflows

    var selectedWorkflow: Workflow? {
        guard let id = selectedWorkflowID else { return nil }
        return workflows.first { $0.id == id }
    }

    var selectedWorkflowBinding: Binding<Workflow>? {
        guard let id = selectedWorkflowID, let current = workflows.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { [weak self] in self?.workflows.first(where: { $0.id == id }) ?? current },
            set: { [weak self] newValue in
                guard let self, let i = self.workflows.firstIndex(where: { $0.id == id }) else { return }
                self.workflows[i] = newValue
                self.scheduleSave()
            }
        )
    }

    func addWorkflow() {
        let wf = Presets.empty(named: "Neuer Workflow")
        workflows.append(wf)
        selectedWorkflowID = wf.id
        sidebarSelection = .workflow(wf.id)
        mode = .workflow
        scheduleSave()
    }

    func duplicate(_ wf: Workflow) {
        var copy = wf
        copy.id = UUID()
        copy.name = wf.name + " Kopie"
        // neue IDs, Verbindungen umschreiben
        var map: [UUID: UUID] = [:]
        copy.nodes = wf.nodes.map { node in
            var n = node
            n.id = UUID()
            map[node.id] = n.id
            return n
        }
        copy.connections = wf.connections.compactMap { c in
            guard let from = map[c.from], let to = map[c.to] else { return nil }
            return Connection(from: from, fromPort: c.fromPort, to: to, toPort: c.toPort)
        }
        workflows.append(copy)
        selectedWorkflowID = copy.id
        sidebarSelection = .workflow(copy.id)
        scheduleSave()
    }

    func delete(_ wf: Workflow) {
        workflows.removeAll { $0.id == wf.id }
        if selectedWorkflowID == wf.id { selectedWorkflowID = workflows.first?.id }
        if sidebarSelection == .workflow(wf.id) { sidebarSelection = nil }
        scheduleSave()
    }

    func restorePresets() {
        workflows.append(contentsOf: Presets.all)
        scheduleSave()
    }

    func scheduleSave() {
        saveTask?.cancel()
        let snapshot = workflows
        let store = store
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { return }
            store.save(snapshot)
        }
    }

    // MARK: Import

    var canRun: Bool {
        currentSource != nil && !groups.isEmpty && selectedWorkflow != nil && presentedRun == nil
    }

    /// Warum gerade nicht importiert werden kann (nil = alles bereit).
    var runBlocker: String? {
        if currentSource == nil { return "Wähle links zuerst eine Karte oder einen Ordner." }
        if isScanning { return "Die Karte wird noch eingelesen …" }
        if groups.isEmpty { return "Auf „\(currentSource?.name ?? "der Quelle")“ wurden keine Fotos gefunden." }
        if selectedWorkflow == nil { return "Wähle einen Workflow." }
        return nil
    }

    /// Klick auf „Importieren“: startet, wählt bei Bedarf selbst eine Quelle –
    /// oder liefert den Grund zurück, warum es nicht geht.
    func requestRun() -> String? {
        guard presentedRun == nil else { return nil }
        if canRun { startRun(); return nil }
        if currentSource == nil, selectedWorkflow != nil, let source = autoSource {
            sidebarSelection = .source(source.url)
            open(source: source)
            pendingRun = true
            return nil
        }
        if isScanning, currentSource != nil {
            pendingRun = true
            return nil
        }
        return runBlocker
    }

    /// Quelle, die sich ohne Rückfrage wählen lässt: genau eine Karte mit DCIM, sonst die zuletzt benutzte.
    private var autoSource: SourceVolume? {
        let cards = volumes.volumes.filter(\.hasDCIM)
        if cards.count == 1 { return cards[0] }
        return lastUsedSource
    }

    var activeRuns: [RunSession] { runSessions.filter(\.isRunning) }
    var hasActiveRuns: Bool { runSessions.contains(where: \.isRunning) }

    /// Gesamtfortschritt aller laufenden Importe (0…1).
    var activeProgress: Double {
        let active = activeRuns
        guard !active.isEmpty else { return 1 }
        return active.reduce(0) { $0 + $1.progress } / Double(active.count)
    }

    func isRunning(workflowID: UUID) -> Bool {
        runSessions.contains { $0.isRunning && $0.workflow.id == workflowID }
    }

    /// Fortschrittsfenster schließen, Import läuft weiter.
    func sendToBackground() {
        presentedRun = nil
    }

    func show(_ run: RunSession) {
        toastRun = nil
        presentedRun = run
    }

    /// Fertigen oder verworfenen Import aus der Liste nehmen.
    func remove(_ run: RunSession) {
        guard !run.isRunning else { return }
        if presentedRun === run { presentedRun = nil }
        if toastRun === run { toastRun = nil }
        runSessions.removeAll { $0 === run }
        updateDockBadge()
    }

    func removeFinishedRuns() {
        for run in runSessions where run.phase == .finished && presentedRun !== run {
            remove(run)
        }
    }

    private func runFinished(_ run: RunSession) {
        guard presentedRun !== run else { return }
        run.needsAttention = true
        updateDockBadge()
        NSApp.requestUserAttention(.informationalRequest)
        toastRun = run
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            if self?.toastRun === run { self?.toastRun = nil }
        }
    }

    private func updateDockBadge() {
        let count = runSessions.filter(\.needsAttention).count
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
    }

    func startRun() {
        guard canRun, let wf = selectedWorkflow, let source = currentSource else { return }
        let run = RunSession(workflow: wf, groups: groups, flagged: flagged, source: source) { [weak self] albums in
            self?.rememberAlbumLocations(workflowID: wf.id, albums: albums)
        }
        run.onFinish = { [weak self] run in self?.runFinished(run) }
        runSessions.insert(run, at: 0)
        presentedRun = run
    }

    /// Speicherorte, die im Import-Dialog gewählt wurden, im Workflow merken.
    private func rememberAlbumLocations(workflowID: UUID, albums: [UUID: AlbumInput]) {
        guard let i = workflows.firstIndex(where: { $0.id == workflowID }) else { return }
        for (nodeID, input) in albums {
            if let n = workflows[i].nodes.firstIndex(where: { $0.id == nodeID }), !input.location.isEmpty {
                workflows[i].nodes[n].config.albumLocation = input.location
            }
        }
        scheduleSave()
    }
}

enum FolderPicker {
    @MainActor
    static func pick(prompt: String = "Auswählen", startingAt path: String = "") -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        if !path.isEmpty { panel.directoryURL = URL(fileURLWithPath: path) }
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url.path
    }
}
