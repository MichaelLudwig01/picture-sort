import Foundation
import CryptoKit

enum AppPaths {
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("PictureSort", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

/// Speichert die Workflows als JSON in ~/Library/Application Support/PictureSort.
struct WorkflowStore: Sendable {
    private var url: URL { AppPaths.support.appendingPathComponent("workflows.json") }

    func load() -> [Workflow]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        return try? decoder.decode([Workflow].self, from: data)
    }

    func save(_ workflows: [Workflow]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(workflows) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// Merkt sich, welche Dateien schon importiert wurden (Name + Größe + Datum).
final class ImportHistory: @unchecked Sendable {
    static let shared = ImportHistory()

    private let lock = NSLock()
    private var entries: Set<String> = []
    private var url: URL { AppPaths.support.appendingPathComponent("import-history.json") }

    init() {
        if let data = try? Data(contentsOf: url),
           let list = try? JSONDecoder().decode([String].self, from: data) {
            entries = Set(list)
        }
    }

    static func key(_ file: MediaFile) -> String {
        "\(file.name.lowercased())|\(file.size)|\(Int(file.fileDate.timeIntervalSince1970))"
    }

    func contains(_ file: MediaFile) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return entries.contains(Self.key(file))
    }

    func record(_ file: MediaFile) {
        lock.lock(); defer { lock.unlock() }
        entries.insert(Self.key(file))
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return entries.count
    }

    func save() {
        lock.lock()
        let list = Array(entries)
        lock.unlock()
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: url, options: .atomic)
        }
    }

    func reset() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
        save()
    }
}

enum FileHasher {
    /// SHA-256 einer Datei, in 8-MB-Blöcken gelesen.
    static func sha256(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data? = autoreleasepool { try? handle.read(upToCount: 8 * 1024 * 1024) }
            guard let data = chunk, !data.isEmpty else { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
