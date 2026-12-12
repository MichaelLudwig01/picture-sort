import Foundation

/// Eine Datei auf ihrem Weg durch den Workflow.
struct ImportItem: Sendable, Hashable {
    let file: MediaFile
    let groupID: String
    let metadataURL: URL?
    var metadata: PhotoMetadata?
    var flagged: Bool
    var albumBase: URL?
    var albumRoot: URL?
    var albumName: String?
    var targetBaseName: String
    var extraPath: [String] = []
    var destination: URL?
    var annotations = Annotations()

    var date: Date { metadata?.captureDate ?? file.fileDate }

    var dedupeKey: String { file.url.path + "→" + (destination?.path ?? "") }
}

struct AlbumInput: Sendable, Hashable {
    var name: String
    var location: String
}

struct RunOptions: Sendable {
    var dryRun: Bool
    var albums: [UUID: AlbumInput]
    var metadata: [UUID: Annotations]
    var flagged: Set<String>
    var sourceRoot: URL
    var expectedUnits: Int = 0
}

struct LogEntry: Identifiable, Sendable {
    enum Level: Sendable { case info, success, warning, error }
    let id = UUID()
    let level: Level
    let text: String
    let date = Date()
}

enum EngineEvent: Sendable {
    case log(LogEntry)
    case progress(Double, String)
}

struct FolderSummary: Identifiable, Sendable, Hashable {
    let path: String
    var files: Int
    var bytes: Int64
    var id: String { path }
}

struct RunReport: Sendable {
    var dryRun: Bool
    var copied = 0
    var skipped = 0
    var failed = 0
    var bytes: Int64 = 0
    var verifiedOK = 0
    var verifyFailed = 0
    var tagged = 0
    var aiTagged = 0
    var rated = 0
    var metadataWritten = 0
    var photosImported = 0
    var folders: [String: FolderSummary] = [:]
    var bytesByLocation: [String: Int64] = [:]
    var errors: [String] = []
    var albumRoots: [URL] = []
    var ejected = false
    var cancelled = false
    var units = 0
    var duration: TimeInterval = 0

    var sortedFolders: [FolderSummary] { folders.values.sorted { $0.path < $1.path } }
    var hasErrors: Bool { failed > 0 || verifyFailed > 0 || !errors.isEmpty }
}

enum SpaceCheck {
    /// Prüft, ob auf den Ziellaufwerken genug Platz ist.
    static func problem(for plan: RunReport) -> String? {
        var needed: [URL: Int64] = [:]
        var names: [URL: String] = [:]
        for (path, bytes) in plan.bytesByLocation {
            let url = URL(fileURLWithPath: path)
            let values = try? url.resourceValues(forKeys: [.volumeURLKey, .volumeNameKey])
            let volume = values?.volume ?? url
            needed[volume, default: 0] += bytes
            names[volume] = values?.volumeName ?? volume.lastPathComponent
        }
        for (volume, bytes) in needed {
            let values = try? volume.resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey
            ])
            var available: Int64?
            if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
                available = important
            } else if let plain = values?.volumeAvailableCapacity {
                available = Int64(plain)
            }
            if let available, bytes > available {
                let name = names[volume] ?? volume.path
                return "Nicht genug Platz auf „\(name)“: benötigt \(Format.bytes(bytes)), frei \(Format.bytes(available))."
            }
        }
        return nil
    }
}

/// Zählt, wie viele Importe gerade von einer Quelle lesen –
/// damit ein Import die Karte nicht auswirft, während ein anderer noch kopiert.
final class SourceUsage: @unchecked Sendable {
    static let shared = SourceUsage()

    private let lock = NSLock()
    private var counts: [String: Int] = [:]

    private static func key(_ url: URL) -> String { url.standardizedFileURL.path }

    func acquire(_ url: URL) {
        lock.lock(); defer { lock.unlock() }
        counts[Self.key(url), default: 0] += 1
    }

    func release(_ url: URL) {
        lock.lock(); defer { lock.unlock() }
        let key = Self.key(url)
        let value = (counts[key] ?? 0) - 1
        counts[key] = value > 0 ? value : nil
    }

    func count(for url: URL) -> Int {
        lock.lock(); defer { lock.unlock() }
        return counts[Self.key(url)] ?? 0
    }
}
