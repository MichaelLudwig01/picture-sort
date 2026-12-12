import SwiftUI

struct RunSheet: View {
    @Bindable var session: RunSession
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.4)
            Group {
                switch session.phase {
                case .setup: setup
                case .running: running
                case .finished: finished
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 640, height: 600)
        .background(AuroraBackground().opacity(0.5))
    }

    private func close() {
        // Einrichtung → verworfen; fertig → bleibt in der Import-Liste
        model.presentedRun = nil
        dismiss()
    }

    // MARK: Kopf

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: session.workflow.symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(Color.orange.gradient, in: .rect(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 3) {
                Text(session.workflow.name).font(.title2.weight(.semibold))
                Label("\(session.source.name) · \(session.groups.count) Motive · \(session.fileCount) Dateien · \(Format.bytes(session.totalBytes))",
                      systemImage: session.source.symbol)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(20)
    }

    // MARK: Einrichtung

    private var setup: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(session.albumNodes) { node in
                        albumCard(node)
                    }
                    ForEach(session.metadataNodes) { node in
                        metadataCard(node)
                    }
                    if session.albumNodes.isEmpty && session.metadataNodes.isEmpty {
                        Label("Keine Eingaben nötig – der Workflow ist startklar.", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .padding()
                    }
                    if !session.problems.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(session.problems, id: \.self) { problem in
                                Label(problem, systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassEffect(.regular.tint(.orange.opacity(0.2)), in: .rect(cornerRadius: 16))
                    }
                }
                .padding(20)
            }
            footer {
                Button("Abbrechen", role: .cancel) { close() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    session.start(dryRun: true)
                } label: {
                    Label("Probelauf", systemImage: "eye")
                }
                .buttonStyle(.glass)
                .help("Zeigt, was passieren würde – ohne etwas zu kopieren")
                Button {
                    session.start(dryRun: false)
                } label: {
                    Label("Import starten", systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.glassProminent)
                .tint(.orange)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func albumCard(_ node: WorkflowNode) -> some View {
        let nameBinding = Binding(
            get: { session.albums[node.id]?.name ?? "" },
            set: { session.albums[node.id, default: AlbumInput(name: "", location: "")].name = $0 }
        )
        let locationBinding = Binding(
            get: { session.albums[node.id]?.location ?? "" },
            set: { session.albums[node.id, default: AlbumInput(name: "", location: "")].location = $0 }
        )
        let location = locationBinding.wrappedValue
        let preview = location.isEmpty ? "…" : ((location as NSString).abbreviatingWithTildeInPath + "/" + TemplateRenderer.sanitize(nameBinding.wrappedValue))

        return VStack(alignment: .leading, spacing: 12) {
            Label("Album", systemImage: "folder.fill.badge.plus")
                .font(.headline)
            TextField("Albumname", text: nameBinding, prompt: Text("z. B. 2026-12-11 Dolomiten"))
                .textFieldStyle(.roundedBorder)
                .font(.title3)
            FolderField(title: "Speicherort", path: locationBinding)
            Label(preview, systemImage: "arrow.turn.down.right")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    private func metadataCard(_ node: WorkflowNode) -> some View {
        func binding(_ key: WritableKeyPath<Annotations, String>) -> Binding<String> {
            Binding(
                get: { session.metadata[node.id]?[keyPath: key] ?? "" },
                set: { session.metadata[node.id, default: Annotations()][keyPath: key] = $0 }
            )
        }
        let keywords = Binding(
            get: { session.metadataKeywordText[node.id] ?? "" },
            set: { session.metadataKeywordText[node.id] = $0 }
        )
        return VStack(alignment: .leading, spacing: 10) {
            Label("Wo warst du unterwegs?", systemImage: "mappin.and.ellipse")
                .font(.headline)
            HStack {
                TextField("Ort", text: binding(\.place), prompt: Text("Ort, z. B. Seceda"))
                TextField("Land", text: binding(\.country), prompt: Text("Land"))
                    .frame(width: 150)
            }
            TextField("Stichwörter", text: keywords, prompt: Text("Stichwörter, mit Komma getrennt"))
            TextField("Beschreibung", text: binding(\.caption), prompt: Text("Beschreibung (optional)"), axis: .vertical)
                .lineLimit(1...3)
            TextField("Urheber", text: binding(\.creator), prompt: Text("Urheber (optional)"))
        }
        .textFieldStyle(.roundedBorder)
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    // MARK: Läuft

    private var running: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(session.isDryRun ? "Probelauf …" : "Importiere …").font(.title3.weight(.semibold))
                    Spacer()
                    Text("\(Int(session.progress * 100)) %").monospacedDigit().foregroundStyle(.secondary)
                }
                ProgressView(value: session.progress)
                    .tint(.orange)
                Text(session.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(20)
            logView
            footer {
                Button("Abbrechen", role: .destructive) { session.cancel() }
                Spacer()
                Button {
                    model.sendToBackground()
                } label: {
                    Label("Im Hintergrund weiterlaufen", systemImage: "arrow.down.right.and.arrow.up.left")
                }
                .buttonStyle(.glass)
                .keyboardShortcut(.cancelAction)
                .help("Fenster schließen – der Import läuft weiter. Über „Importe“ in der Symbolleiste kommst du zurück.")
            }
        }
    }

    private var logView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(session.log) { entry in
                        LogRow(entry: entry).id(entry.id)
                    }
                }
                .padding(14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
            .padding(.horizontal, 20)
            .onChange(of: session.log.count) {
                if let last = session.log.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }

    // MARK: Fertig

    private var finished: some View {
        VStack(spacing: 0) {
            ScrollView {
                if let report = session.report {
                    VStack(alignment: .leading, spacing: 16) {
                        resultHeader(report)
                        statsGrid(report)
                        if !report.sortedFolders.isEmpty { folderList(report) }
                        if !report.errors.isEmpty { errorList(report) }
                        DisclosureGroup("Protokoll") {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(session.log) { LogRow(entry: $0) }
                            }
                            .padding(.top, 6)
                        }
                    }
                    .padding(20)
                }
            }
            footer {
                if let report = session.report, !report.albumRoots.isEmpty, !report.dryRun {
                    Button("Im Finder zeigen", systemImage: "folder") {
                        for url in report.albumRoots { NSWorkspace.shared.open(url) }
                    }
                }
                Spacer()
                if session.report?.dryRun == true {
                    Button("Zurück") { session.backToSetup() }
                    Button {
                        session.start(dryRun: false)
                    } label: {
                        Label("Jetzt wirklich importieren", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.orange)
                } else {
                    Button("Fertig") { close() }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    private func resultHeader(_ r: RunReport) -> some View {
        let symbol: String
        let color: Color
        let title: String
        if r.cancelled {
            symbol = "stop.circle.fill"; color = .gray; title = "Abgebrochen"
        } else if r.dryRun {
            symbol = "eye.circle.fill"; color = .blue; title = "So würde der Import aussehen"
        } else if r.hasErrors {
            symbol = "exclamationmark.triangle.fill"; color = .orange; title = "Fertig – mit Hinweisen"
        } else {
            symbol = "checkmark.seal.fill"; color = .green; title = "Alles sicher kopiert"
        }
        return HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 40))
                .foregroundStyle(color.gradient)
                .symbolEffect(.bounce, value: session.phase == .finished)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title2.weight(.bold))
                Text(r.dryRun ? "Es wurde nichts verändert." : "Dauer: \(Int(r.duration)) Sekunden\(r.ejected ? " · Karte ausgeworfen" : "")")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func statsGrid(_ r: RunReport) -> some View {
        let tiles: [(String, String, String, Color)] = [
            ("doc.on.doc.fill", "\(r.copied)", r.dryRun ? "würden kopiert" : "kopiert", .green),
            ("internaldrive.fill", Format.bytes(r.bytes), "Datenmenge", .blue),
            ("arrow.uturn.forward", "\(r.skipped)", "übersprungen", .gray),
            ("checkmark.seal.fill", "\(r.verifiedOK)", "geprüft", .teal),
            ("xmark.octagon.fill", "\(r.failed + r.verifyFailed)", "Fehler", .red),
            ("photo.on.rectangle.angled", "\(r.photosImported)", "in Fotos", .orange),
            ("tag.square.fill", "\(r.metadataWritten)", "Metadaten", .purple),
            ("apple.intelligence", "\(r.aiTagged)", "KI-Motive", .pink)
        ]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            ForEach(tiles.indices, id: \.self) { i in
                let tile = tiles[i]
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: tile.0).foregroundStyle(tile.3)
                    Text(tile.1).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(tile.2).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .glassEffect(.regular.tint(tile.3.opacity(0.12)), in: .rect(cornerRadius: 14))
            }
        }
    }

    private func folderList(_ r: RunReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Ordner", systemImage: "folder.fill").font(.headline)
            ForEach(r.sortedFolders) { folder in
                HStack {
                    Image(systemName: "folder").foregroundStyle(.blue)
                    Text((folder.path as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .help(folder.path)
                    Spacer()
                    Text("\(folder.files) Dateien · \(Format.bytes(folder.bytes))")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: .rect(cornerRadius: 12))
            }
        }
    }

    private func errorList(_ r: RunReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Hinweise", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            ForEach(Array(r.errors.prefix(30).enumerated()), id: \.offset) { _, error in
                Text("• \(error)").font(.callout).textSelection(.enabled)
            }
            if r.errors.count > 30 {
                Text("… und \(r.errors.count - 30) weitere").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func footer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 10) {
            content()
        }
        .padding(16)
    }
}

private struct LogRow: View {
    let entry: LogEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).font(.caption)
            Text(entry.text).font(.callout).textSelection(.enabled)
        }
    }

    private var symbol: String {
        switch entry.level {
        case .info: return "circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private var color: Color {
        switch entry.level {
        case .info: return .secondary
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }
}
