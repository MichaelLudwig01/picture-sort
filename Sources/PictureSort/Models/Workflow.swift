import Foundation
import CoreGraphics

// MARK: - Bausteine

enum NodeCategory: String, Codable, Sendable, CaseIterable {
    case source, organize, filter, transform, output, finish

    var title: String {
        switch self {
        case .source: return "Quelle"
        case .organize: return "Organisieren"
        case .filter: return "Filter"
        case .transform: return "Bearbeiten"
        case .output: return "Ausgabe"
        case .finish: return "Abschluss"
        }
    }
}

enum NodeKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case source
    case album
    case filterType, filterDate, filterCamera, filterFlagged, filterNew, filterRating
    case rename, dateFolders, metadata, aiTags, aiRating
    case copy, verify, finderTag, photosImport
    case playSound, openFinder, ejectCard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .source: return "SD-Karte"
        case .album: return "Album anlegen"
        case .filterType: return "Dateityp"
        case .filterDate: return "Aufnahmedatum"
        case .filterCamera: return "Kamera"
        case .filterFlagged: return "Nur Favoriten"
        case .filterNew: return "Nur neue Dateien"
        case .filterRating: return "Mindestens Sterne"
        case .rename: return "Umbenennen"
        case .dateFolders: return "Nach Datum sortieren"
        case .metadata: return "Metadaten schreiben"
        case .aiTags: return "KI-Stichwörter"
        case .aiRating: return "KI-Bewertung"
        case .copy: return "Kopieren"
        case .verify: return "Prüfsumme prüfen"
        case .finderTag: return "Finder-Tag"
        case .photosImport: return "In Fotos importieren"
        case .playSound: return "Sound abspielen"
        case .openFinder: return "Im Finder öffnen"
        case .ejectCard: return "Karte auswerfen"
        }
    }

    var blurb: String {
        switch self {
        case .source: return "Startpunkt: alle Fotos & Videos der gewählten Karte."
        case .album: return "Benennt das Album und legt den Albumordner auf dem Ziellaufwerk fest."
        case .filterType: return "Trennt nach RAW, JPEG, HEIF, Video. Treffer oben, Rest unten."
        case .filterDate: return "Nur Fotos von heute, den letzten Tagen oder einem Zeitraum."
        case .filterCamera: return "Nur Fotos einer bestimmten Kamera (bei mehreren Bodies)."
        case .filterFlagged: return "Nur Motive, die du in der Vorschau mit ★ markiert hast."
        case .filterNew: return "Überspringt alles, was schon einmal importiert wurde."
        case .filterRating: return "Nur Motive ab einer bestimmten Sternezahl (bewertet bei Bedarf selbst)."
        case .rename: return "Neue Dateinamen aus Datum, Album, Nummer, Kamera …"
        case .dateFolders: return "Legt Unterordner pro Aufnahmetag an."
        case .metadata: return "Ort, Stichwörter, Beschreibung, Urheber in die Kopien schreiben (RAW als .xmp)."
        case .aiTags: return "Erkennt Motive lokal auf dem Mac und erzeugt Stichwörter + Beschreibung."
        case .aiRating: return "Bewertet jedes Motiv mit 1–5 Sternen (Schärfe, Belichtung, Bildwirkung, Augen) und schreibt sie in die Metadaten."
        case .copy: return "Kopiert die Dateien in den Album- oder Zielordner."
        case .verify: return "Vergleicht SHA-256 von Original und Kopie, Bit für Bit."
        case .finderTag: return "Versieht die Kopien mit einem Finder-Tag."
        case .photosImport: return "Importiert in die Fotos-Mediathek, RAW+JPEG als ein Foto."
        case .playSound: return "Kleiner Sound, wenn alles fertig ist."
        case .openFinder: return "Öffnet am Ende den Albumordner."
        case .ejectCard: return "Wirft die SD-Karte aus, sobald alles sicher kopiert ist."
        }
    }

    var symbol: String {
        switch self {
        case .source: return "sdcard.fill"
        case .album: return "folder.fill.badge.plus"
        case .filterType: return "line.3.horizontal.decrease.circle.fill"
        case .filterDate: return "calendar"
        case .filterCamera: return "camera.fill"
        case .filterFlagged: return "star.fill"
        case .filterNew: return "sparkles"
        case .filterRating: return "line.3.horizontal.decrease.circle"
        case .rename: return "character.cursor.ibeam"
        case .dateFolders: return "square.stack.3d.up.fill"
        case .metadata: return "tag.square.fill"
        case .aiTags: return "apple.intelligence"
        case .aiRating: return "star.leadinghalf.filled"
        case .copy: return "doc.on.doc.fill"
        case .verify: return "checkmark.seal.fill"
        case .finderTag: return "tag.fill"
        case .photosImport: return "photo.on.rectangle.angled"
        case .playSound: return "speaker.wave.2.fill"
        case .openFinder: return "macwindow"
        case .ejectCard: return "eject.fill"
        }
    }

    var category: NodeCategory {
        switch self {
        case .source: return .source
        case .album: return .organize
        case .filterType, .filterDate, .filterCamera, .filterFlagged, .filterNew, .filterRating: return .filter
        case .rename, .dateFolders, .metadata, .aiTags, .aiRating: return .transform
        case .copy, .verify, .finderTag, .photosImport: return .output
        case .playSound, .openFinder, .ejectCard: return .finish
        }
    }

    var inputs: [String] {
        switch self {
        case .source: return []
        case .verify, .finderTag: return ["Kopiert"]
        case .playSound, .openFinder, .ejectCard: return ["Auslöser"]
        default: return ["Dateien"]
        }
    }

    var outputs: [String] {
        switch self {
        case .filterType, .filterDate, .filterCamera, .filterFlagged, .filterNew, .filterRating: return ["Treffer", "Rest"]
        case .copy: return ["Kopiert"]
        case .verify: return ["OK", "Fehler"]
        case .playSound, .openFinder, .ejectCard: return []
        default: return ["Dateien"]
        }
    }

    /// Abschluss-Bausteine laufen ganz am Ende, nach allen anderen.
    var isFinisher: Bool { category == .finish }
}

// MARK: - Einstellungen eines Bausteins

enum DateFilterMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case today, lastDays, range
    var id: String { rawValue }
    var title: String {
        switch self {
        case .today: return "Heute"
        case .lastDays: return "Letzte Tage"
        case .range: return "Zeitraum"
        }
    }
}

enum ConflictPolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case skipIdentical, rename, overwrite
    var id: String { rawValue }
    var title: String {
        switch self {
        case .skipIdentical: return "Gleiche überspringen"
        case .rename: return "Umbenennen (2)"
        case .overwrite: return "Überschreiben"
        }
    }
}

struct NodeConfig: Codable, Hashable, Sendable {
    var kinds: Set<FileKind> = [.raw]
    var dateMode: DateFilterMode = .today
    var lastDays: Int = 7
    var fromDate: Date = Date().addingTimeInterval(-7 * 86_400)
    var toDate: Date = Date()
    var cameraContains: String = ""
    var albumName: String = "{datum} Neues Album"
    var albumLocation: String = ""
    var askAlbumName: Bool = true
    var subfolder: String = ""
    var copyLocation: String = ""
    var conflict: ConflictPolicy = .skipIdentical
    var renamePattern: String = "{datum}_{nr}"
    var dateFolderFormat: String = "yyyy-MM-dd"
    var tagName: String = "Importiert"
    var onlyIfNoErrors: Bool = true
    var soundName: String = "Glass"
    // Metadaten
    var metaPlace: String = ""
    var metaCountry: String = ""
    var metaKeywords: String = ""
    var metaDescription: String = ""
    var metaCreator: String = ""
    var askMetaOnRun: Bool = true
    var geocodePlace: Bool = true
    // KI
    var aiUseLanguageModel: Bool = true
    var aiMaxKeywords: Int = 6
    // Fotos
    var photosUseAlbum: Bool = true
    var photosAlbumName: String = "{album}"
    // Bewertung
    var ratingWeights: RatingWeights = .balanced
    var ratingWriteMetadata: Bool = true
    var ratingFavoriteInPhotos: Bool = true
    var ratingReasonsAsKeywords: Bool = false
    var minStars: Int = 3

    init() {}

    // Robust decodieren: fehlende Felder (ältere Workflows) bekommen Standardwerte.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = NodeConfig.init()
        kinds = try c.decodeIfPresent(Set<FileKind>.self, forKey: .kinds) ?? d.kinds
        dateMode = try c.decodeIfPresent(DateFilterMode.self, forKey: .dateMode) ?? d.dateMode
        lastDays = try c.decodeIfPresent(Int.self, forKey: .lastDays) ?? d.lastDays
        fromDate = try c.decodeIfPresent(Date.self, forKey: .fromDate) ?? d.fromDate
        toDate = try c.decodeIfPresent(Date.self, forKey: .toDate) ?? d.toDate
        cameraContains = try c.decodeIfPresent(String.self, forKey: .cameraContains) ?? d.cameraContains
        albumName = try c.decodeIfPresent(String.self, forKey: .albumName) ?? d.albumName
        albumLocation = try c.decodeIfPresent(String.self, forKey: .albumLocation) ?? d.albumLocation
        askAlbumName = try c.decodeIfPresent(Bool.self, forKey: .askAlbumName) ?? d.askAlbumName
        subfolder = try c.decodeIfPresent(String.self, forKey: .subfolder) ?? d.subfolder
        copyLocation = try c.decodeIfPresent(String.self, forKey: .copyLocation) ?? d.copyLocation
        conflict = try c.decodeIfPresent(ConflictPolicy.self, forKey: .conflict) ?? d.conflict
        renamePattern = try c.decodeIfPresent(String.self, forKey: .renamePattern) ?? d.renamePattern
        dateFolderFormat = try c.decodeIfPresent(String.self, forKey: .dateFolderFormat) ?? d.dateFolderFormat
        tagName = try c.decodeIfPresent(String.self, forKey: .tagName) ?? d.tagName
        onlyIfNoErrors = try c.decodeIfPresent(Bool.self, forKey: .onlyIfNoErrors) ?? d.onlyIfNoErrors
        soundName = try c.decodeIfPresent(String.self, forKey: .soundName) ?? d.soundName
        metaPlace = try c.decodeIfPresent(String.self, forKey: .metaPlace) ?? d.metaPlace
        metaCountry = try c.decodeIfPresent(String.self, forKey: .metaCountry) ?? d.metaCountry
        metaKeywords = try c.decodeIfPresent(String.self, forKey: .metaKeywords) ?? d.metaKeywords
        metaDescription = try c.decodeIfPresent(String.self, forKey: .metaDescription) ?? d.metaDescription
        metaCreator = try c.decodeIfPresent(String.self, forKey: .metaCreator) ?? d.metaCreator
        askMetaOnRun = try c.decodeIfPresent(Bool.self, forKey: .askMetaOnRun) ?? d.askMetaOnRun
        geocodePlace = try c.decodeIfPresent(Bool.self, forKey: .geocodePlace) ?? d.geocodePlace
        aiUseLanguageModel = try c.decodeIfPresent(Bool.self, forKey: .aiUseLanguageModel) ?? d.aiUseLanguageModel
        aiMaxKeywords = try c.decodeIfPresent(Int.self, forKey: .aiMaxKeywords) ?? d.aiMaxKeywords
        photosUseAlbum = try c.decodeIfPresent(Bool.self, forKey: .photosUseAlbum) ?? d.photosUseAlbum
        photosAlbumName = try c.decodeIfPresent(String.self, forKey: .photosAlbumName) ?? d.photosAlbumName
        ratingWeights = try c.decodeIfPresent(RatingWeights.self, forKey: .ratingWeights) ?? d.ratingWeights
        ratingWriteMetadata = try c.decodeIfPresent(Bool.self, forKey: .ratingWriteMetadata) ?? d.ratingWriteMetadata
        ratingFavoriteInPhotos = try c.decodeIfPresent(Bool.self, forKey: .ratingFavoriteInPhotos) ?? d.ratingFavoriteInPhotos
        ratingReasonsAsKeywords = try c.decodeIfPresent(Bool.self, forKey: .ratingReasonsAsKeywords) ?? d.ratingReasonsAsKeywords
        minStars = try c.decodeIfPresent(Int.self, forKey: .minStars) ?? d.minStars
    }
}

// MARK: - Graph

struct WorkflowNode: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var kind: NodeKind
    var x: Double
    var y: Double
    var config = NodeConfig()

    init(kind: NodeKind, x: Double, y: Double, configure: (inout NodeConfig) -> Void = { _ in }) {
        self.kind = kind
        self.x = x
        self.y = y
        var c = NodeConfig()
        configure(&c)
        self.config = c
    }

    var position: CGPoint {
        get { CGPoint(x: x, y: y) }
        set { x = newValue.x; y = newValue.y }
    }
}

struct Connection: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var from: UUID
    var fromPort: Int
    var to: UUID
    var toPort: Int = 0
}

struct Workflow: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var symbol: String = "point.3.connected.trianglepath.dotted"
    var nodes: [WorkflowNode] = []
    var connections: [Connection] = []

    func node(_ id: UUID) -> WorkflowNode? { nodes.first { $0.id == id } }

    var validConnections: [Connection] {
        let ids = Set(nodes.map(\.id))
        return connections.filter { ids.contains($0.from) && ids.contains($0.to) }
    }

    /// Reihenfolge, in der die Bausteine ausgeführt werden. `nil` bei einer Schleife.
    func topologicalOrder() -> [WorkflowNode]? {
        let conns = validConnections
        var indegree: [UUID: Int] = [:]
        for n in nodes { indegree[n.id] = 0 }
        for c in conns { indegree[c.to, default: 0] += 1 }
        var queue = nodes.filter { indegree[$0.id] == 0 }.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        var result: [WorkflowNode] = []
        var index = 0
        while index < queue.count {
            let n = queue[index]
            index += 1
            result.append(n)
            for c in conns where c.from == n.id {
                indegree[c.to, default: 0] -= 1
                if indegree[c.to] == 0, let target = node(c.to) {
                    queue.append(target)
                }
            }
        }
        return result.count == nodes.count ? result : nil
    }

    /// Würde eine Verbindung a → b eine Schleife erzeugen?
    func wouldCreateCycle(from a: UUID, to b: UUID) -> Bool {
        if a == b { return true }
        var stack = [b]
        var seen: Set<UUID> = []
        while let current = stack.popLast() {
            if current == a { return true }
            guard seen.insert(current).inserted else { continue }
            stack.append(contentsOf: connections.filter { $0.from == current }.map(\.to))
        }
        return false
    }

    func ancestors(of id: UUID) -> Set<UUID> {
        var result: Set<UUID> = []
        var stack = [id]
        while let current = stack.popLast() {
            for c in connections where c.to == current {
                if result.insert(c.from).inserted { stack.append(c.from) }
            }
        }
        return result
    }

    mutating func removeNode(_ id: UUID) {
        nodes.removeAll { $0.id == id }
        connections.removeAll { $0.from == id || $0.to == id }
    }
}

// MARK: - Layout (für Editor und Kanten)

enum NodeLayout {
    static let width: CGFloat = 236
    static let header: CGFloat = 50
    static let row: CGFloat = 26
    static let footer: CGFloat = 44

    static func rows(_ kind: NodeKind) -> Int { max(kind.inputs.count, kind.outputs.count, 1) }

    static func height(_ kind: NodeKind) -> CGFloat {
        header + CGFloat(rows(kind)) * row + footer
    }

    static func portY(_ index: Int) -> CGFloat {
        header + row / 2 + CGFloat(index) * row
    }

    static func inputPoint(_ node: WorkflowNode, _ index: Int) -> CGPoint {
        CGPoint(x: node.x, y: node.y + portY(index))
    }

    static func outputPoint(_ node: WorkflowNode, _ index: Int) -> CGPoint {
        CGPoint(x: node.x + width, y: node.y + portY(index))
    }
}

// MARK: - Kurztext auf dem Baustein

extension WorkflowNode {
    var summary: String {
        let c = config
        switch kind {
        case .source:
            return "Alle Fotos & Videos der Karte"
        case .album:
            let loc = c.albumLocation.isEmpty ? "Ziel noch wählen" : (c.albumLocation as NSString).lastPathComponent
            return "„\(c.albumName)“ in \(loc)"
        case .filterType:
            let list = FileKind.allCases.filter { c.kinds.contains($0) }.map(\.label)
            return list.isEmpty ? "Kein Typ gewählt" : list.joined(separator: ", ")
        case .filterDate:
            switch c.dateMode {
            case .today: return "Heute aufgenommen"
            case .lastDays: return "Letzte \(c.lastDays) Tage"
            case .range: return "\(Format.shortDate.string(from: c.fromDate)) – \(Format.shortDate.string(from: c.toDate))"
            }
        case .filterCamera:
            return c.cameraContains.isEmpty ? "Alle Kameras" : "Kamera enthält „\(c.cameraContains)“"
        case .filterFlagged:
            return "Nur mit ★ markierte Motive"
        case .filterNew:
            return "Überspringt bereits Importiertes"
        case .filterRating:
            return "Ab " + String(repeating: "★", count: c.minStars) + " (\(c.minStars) von 5)"
        case .rename:
            return "\(c.renamePattern).ext"
        case .dateFolders:
            return "Unterordner „\(c.dateFolderFormat)“"
        case .metadata:
            let parts = [c.metaPlace, c.metaKeywords].filter { !$0.isEmpty }
            if parts.isEmpty { return c.askMetaOnRun ? "Wird beim Start abgefragt" : "Noch keine Angaben" }
            return parts.joined(separator: " · ")
        case .aiTags:
            return c.aiUseLanguageModel ? "Vision + Apple Intelligence" : "Vision-Erkennung"
        case .aiRating:
            return "1–5 ★ · \(c.ratingWeights.title)" + (c.ratingWriteMetadata ? " · in Metadaten" : "")
        case .copy:
            return "→ " + (c.subfolder.isEmpty ? "Album-Hauptordner" : c.subfolder)
        case .verify:
            return "SHA-256 Original ↔ Kopie"
        case .finderTag:
            return "Tag „\(c.tagName)“"
        case .photosImport:
            return c.photosUseAlbum ? "Album „\(c.photosAlbumName)“" : "Nur Mediathek"
        case .playSound:
            return "Sound „\(c.soundName)“"
        case .openFinder:
            return "Zeigt das Album im Finder"
        case .ejectCard:
            return c.onlyIfNoErrors ? "Nur wenn alles fehlerfrei war" : "Immer am Ende"
        }
    }
}
