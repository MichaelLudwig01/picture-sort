import SwiftUI
import AppKit

struct NodeInspector: View {
    @Binding var workflow: Workflow
    let selectedNodeID: UUID?
    let cameras: [String]
    let onDelete: (UUID) -> Void
    let onDuplicate: (UUID) -> Void

    var body: some View {
        if let id = selectedNodeID, let binding = nodeBinding(id) {
            NodeConfigForm(
                node: binding,
                cameras: cameras,
                onDelete: { onDelete(id) },
                onDuplicate: { onDuplicate(id) }
            )
            .id(id)
        } else {
            WorkflowHelp(workflow: workflow)
        }
    }

    private func nodeBinding(_ id: UUID) -> Binding<WorkflowNode>? {
        guard let current = workflow.nodes.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { workflow.nodes.first(where: { $0.id == id }) ?? current },
            set: { newValue in
                if let i = workflow.nodes.firstIndex(where: { $0.id == id }) {
                    workflow.nodes[i] = newValue
                }
            }
        )
    }
}

private struct WorkflowHelp: View {
    let workflow: Workflow

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label(workflow.name, systemImage: workflow.symbol)
                        .font(.title3.weight(.semibold))
                    Text("Klick einen Baustein an, um ihn einzustellen.")
                        .foregroundStyle(.secondary)
                }
            }
            Section("So funktioniert’s") {
                Label("Dateien fließen von links nach rechts durch die Bausteine.", systemImage: "arrow.right")
                Label("Filter haben zwei Ausgänge: oben die Treffer, unten der Rest.", systemImage: "line.3.horizontal.decrease")
                Label("Ein Ausgang darf zu mehreren Bausteinen führen – so wird RAW doppelt kopiert.", systemImage: "arrow.triangle.branch")
                Label("Abschluss-Bausteine (Sound, Finder, Auswerfen) laufen ganz am Ende.", systemImage: "flag.checkered")
                Label("Klick auf einen Eingang oder eine Linie trennt die Verbindung. ⌫ löscht die Auswahl.", systemImage: "scissors")
                Label("Hintergrund ziehen verschiebt, Pinch zoomt.", systemImage: "hand.draw")
            }
            Section("Tipp") {
                Text("Mit „Importieren“ → „Probelauf“ siehst du vorher genau, welche Ordner entstehen und wie viel Platz gebraucht wird – ohne dass etwas kopiert wird.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct NodeConfigForm: View {
    @Binding var node: WorkflowNode
    let cameras: [String]
    let onDelete: () -> Void
    let onDuplicate: () -> Void

    private static let sounds = ["Glass", "Hero", "Ping", "Pop", "Purr", "Submarine", "Funk", "Blow", "Bottle", "Frog", "Morse", "Sosumi", "Tink", "Basso"]
    private static let finderColors = ["Rot", "Orange", "Gelb", "Grün", "Blau", "Lila", "Grau"]

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: node.kind.symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(node.kind.category.color.gradient, in: .rect(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(node.kind.title).font(.title3.weight(.semibold))
                        Text(node.kind.blurb)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }

            settings

            Section {
                HStack {
                    Button("Duplizieren", systemImage: "plus.square.on.square", action: onDuplicate)
                    Spacer()
                    Button("Löschen", systemImage: "trash", role: .destructive, action: onDelete)
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var settings: some View {
        switch node.kind {
        case .source:
            Section("Quelle") {
                Text("Liefert alle Fotos, RAWs und Videos der Karte (bzw. des geöffneten Ordners). Zusammengehörige RAW- und JPEG-Dateien bleiben ein Motiv.")
                    .foregroundStyle(.secondary)
            }

        case .album:
            Section("Album") {
                TextField("Name", text: $node.config.albumName)
                Toggle("Beim Import nach Name fragen", isOn: $node.config.askAlbumName)
                FolderField(title: "Speicherort", path: $node.config.albumLocation)
            }
            Section {
                TokenHelp(text: $node.config.albumName)
                Text("Beispiel: „\(TemplateRenderer.render(node.config.albumName, date: Date()))“")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .filterType:
            Section("Durchlassen") {
                ForEach(FileKind.allCases) { kind in
                    Toggle(isOn: kindBinding(kind)) {
                        HStack {
                            KindBadge(kind: kind)
                            Text(kind.label)
                        }
                    }
                }
            }
            Section {
                Text("Alles, was nicht passt, kommt am Ausgang „Rest“ heraus.")
                    .foregroundStyle(.secondary)
            }

        case .filterDate:
            Section("Zeitraum") {
                Picker("Modus", selection: $node.config.dateMode) {
                    ForEach(DateFilterMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                .pickerStyle(.segmented)
                if node.config.dateMode == .lastDays {
                    Stepper("Letzte \(node.config.lastDays) Tage", value: $node.config.lastDays, in: 1...365)
                }
                if node.config.dateMode == .range {
                    DatePicker("Von", selection: $node.config.fromDate, displayedComponents: .date)
                    DatePicker("Bis", selection: $node.config.toDate, displayedComponents: .date)
                }
            }

        case .filterCamera:
            Section("Kamera") {
                TextField("Name enthält", text: $node.config.cameraContains, prompt: Text("z. B. R6 oder X-T5"))
                if !cameras.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Auf der Karte gefunden:").font(.caption).foregroundStyle(.secondary)
                        FlowLayout(spacing: 6) {
                            ForEach(cameras, id: \.self) { camera in
                                Button(camera) { node.config.cameraContains = camera }
                                    .buttonStyle(.glass)
                                    .controlSize(.small)
                            }
                        }
                    }
                }
            }

        case .filterFlagged:
            Section {
                Text("Markier in der Foto-Ansicht Motive mit ★ – nur diese laufen hier oben weiter.")
                    .foregroundStyle(.secondary)
            }

        case .filterNew:
            Section("Import-Verlauf") {
                Text("PictureSort merkt sich jede kopierte Datei (Name, Größe, Datum). Steckst du dieselbe Karte nochmal ein, werden schon importierte Fotos übersprungen.")
                    .foregroundStyle(.secondary)
                Button("Verlauf zurücksetzen (\(ImportHistory.shared.count) Einträge)", role: .destructive) {
                    ImportHistory.shared.reset()
                }
            }

        case .filterRating:
            Section("Mindestbewertung") {
                Stepper(value: $node.config.minStars, in: 1...5) {
                    HStack(spacing: 2) {
                        ForEach(1...5, id: \.self) { i in
                            Image(systemName: i <= node.config.minStars ? "star.fill" : "star")
                                .foregroundStyle(i <= node.config.minStars ? .yellow : .secondary)
                        }
                        Text("und besser").foregroundStyle(.secondary).padding(.leading, 6)
                    }
                }
            }
            Section {
                Text("Oben laufen Motive mit mindestens so vielen Sternen weiter, unten der Rest. Ohne „KI-Bewertung“ davor bewertet der Filter selbst. Wurde in der Foto-Ansicht schon „Bewerten“ benutzt, wird das Ergebnis wiederverwendet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

        case .aiRating:
            Section("Bewertung") {
                Picker("Gewichtung", selection: $node.config.ratingWeights) {
                    ForEach(RatingWeights.allCases) { w in Text(w.title).tag(w) }
                }
                Toggle("Bewertung in Metadaten schreiben", isOn: $node.config.ratingWriteMetadata)
                Toggle("5 Sterne in Fotos als Favorit", isOn: $node.config.ratingFavoriteInPhotos)
                Toggle("Gründe als Stichwörter (z. B. „unscharf“)", isOn: $node.config.ratingReasonsAsKeywords)
            }
            Section {
                Text("Bewertet jedes Motiv lokal mit 1–5 Sternen: Bildwirkung (Apple Vision), Schärfe des schärfsten Bildbereichs, Belichtung und bei Personen Gesichtsqualität und geschlossene Augen. Die Sterne landen als xmp:Rating in den Dateien – Lightroom, Bridge, Capture One und der Finder zeigen sie an. Hinter „Kopieren“ schreibt der Baustein selbst, sonst übernimmt „Metadaten schreiben“.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

        case .rename:
            Section("Neuer Name") {
                TextField("Muster", text: $node.config.renamePattern)
                Text("Beispiel: \(TemplateRenderer.render(node.config.renamePattern, date: Date(), name: "IMG_0042", camera: cameras.first, album: "Mein Album", counter: 1)).CR3")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Section {
                TokenHelp(text: $node.config.renamePattern)
                Text("RAW und JPEG eines Motivs bekommen immer dieselbe Nummer.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .dateFolders:
            Section("Ordnerstruktur") {
                Picker("Struktur", selection: $node.config.dateFolderFormat) {
                    Text("2026-12-11").tag("yyyy-MM-dd")
                    Text("2026/12").tag("yyyy/MM")
                    Text("2026/12/11").tag("yyyy/MM/dd")
                    Text("2026/2026-12-11").tag("yyyy/yyyy-MM-dd")
                }
                .pickerStyle(.radioGroup)
            }

        case .metadata:
            Section("Angaben") {
                TextField("Ort", text: $node.config.metaPlace, prompt: Text("z. B. Seceda, Dolomiten"))
                TextField("Land", text: $node.config.metaCountry, prompt: Text("z. B. Italien"))
                TextField("Stichwörter", text: $node.config.metaKeywords, prompt: Text("Wandern, Berge, Herbst"))
                TextField("Beschreibung", text: $node.config.metaDescription, axis: .vertical)
                    .lineLimit(2...5)
                TextField("Urheber", text: $node.config.metaCreator)
            }
            Section("Optionen") {
                Toggle("Beim Import abfragen", isOn: $node.config.askMetaOnRun)
                Toggle("Ort als GPS-Position eintragen, wenn das Foto keine hat", isOn: $node.config.geocodePlace)
            }
            Section {
                Text("JPEG/HEIF: wird verlustfrei direkt in die Kopie geschrieben. RAW/Video: als .xmp-Datei daneben – das RAW selbst bleibt unangetastet. Lightroom, Capture One, Bridge und Fotos lesen das mit. Am besten hinter „Kopieren“ schalten.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

        case .aiTags:
            Section("Lokale KI") {
                Toggle("Apple Intelligence für deutsche Beschreibungen nutzen", isOn: $node.config.aiUseLanguageModel)
                Stepper("Höchstens \(node.config.aiMaxKeywords) Stichwörter", value: $node.config.aiMaxKeywords, in: 3...15)
                Label(AITagger.statusText, systemImage: AITagger.languageModelAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(AITagger.languageModelAvailable ? .green : .orange)
            }
            Section {
                Text("Vision erkennt das Motiv, das Sprachmodell formuliert Stichwörter, eine Beschreibung und eine Kategorie – alles offline auf deinem Mac. Danach „Metadaten schreiben“ anschließen, damit es in den Dateien landet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

        case .copy:
            Section("Ziel") {
                TextField("Unterordner", text: $node.config.subfolder, prompt: Text("leer = Album-Hauptordner"))
                FolderField(title: "Eigener Zielordner", path: $node.config.copyLocation)
                Text("Den eigenen Zielordner brauchst du nur, wenn kein „Album anlegen“ davor hängt.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Wenn die Datei schon existiert") {
                Picker("Konflikt", selection: $node.config.conflict) {
                    ForEach(ConflictPolicy.allCases) { p in Text(p.title).tag(p) }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            }
            Section {
                TokenHelp(text: $node.config.subfolder)
            }

        case .verify:
            Section {
                Text("Liest Original und Kopie komplett und vergleicht ihre SHA-256-Prüfsummen. Erst wenn alles stimmt, ist die Kopie sicher – ideal vor dem Auswerfen.")
                    .foregroundStyle(.secondary)
            }

        case .finderTag:
            Section("Tag") {
                TextField("Name", text: $node.config.tagName)
                FlowLayout(spacing: 6) {
                    ForEach(Self.finderColors, id: \.self) { color in
                        Button(color) { node.config.tagName = color }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                    }
                }
            }

        case .photosImport:
            Section("Fotos-Mediathek") {
                Toggle("In ein Album legen", isOn: $node.config.photosUseAlbum)
                if node.config.photosUseAlbum {
                    TextField("Albumname", text: $node.config.photosAlbumName)
                }
            }
            Section {
                Text("RAW + JPEG landen als ein Foto in Fotos (JPEG wird angezeigt, RAW ist als Original hinterlegt). Beim ersten Mal fragt macOS nach der Erlaubnis. Doppelte Kopien (z. B. „RAW Kopie“) werden automatisch nur einmal importiert.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

        case .playSound:
            Section("Sound") {
                Picker("Sound", selection: $node.config.soundName) {
                    ForEach(Self.sounds, id: \.self) { Text($0).tag($0) }
                }
                Button("Anhören", systemImage: "play.fill") {
                    _ = NSSound(named: NSSound.Name(node.config.soundName))?.play()
                }
            }

        case .openFinder:
            Section {
                Text("Öffnet nach dem Import den Albumordner im Finder.")
                    .foregroundStyle(.secondary)
            }

        case .ejectCard:
            Section("Sicherheit") {
                Toggle("Nur auswerfen, wenn alles fehlerfrei war", isOn: $node.config.onlyIfNoErrors)
                Text("Tipp: hinter „Prüfsumme prüfen“ hängen – dann wird erst ausgeworfen, wenn alle Kopien bitgenau stimmen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func kindBinding(_ kind: FileKind) -> Binding<Bool> {
        Binding(
            get: { node.config.kinds.contains(kind) },
            set: { on in
                if on { node.config.kinds.insert(kind) } else { node.config.kinds.remove(kind) }
            }
        )
    }
}
