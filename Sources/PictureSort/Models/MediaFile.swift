import Foundation

/// Welche Art von Datei liegt auf der Karte?
enum FileKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case raw, jpeg, heif, video, sidecar

    var id: String { rawValue }

    var label: String {
        switch self {
        case .raw: return "RAW"
        case .jpeg: return "JPEG"
        case .heif: return "HEIF"
        case .video: return "Video"
        case .sidecar: return "XMP"
        }
    }

    var shortLabel: String {
        switch self {
        case .raw: return "RAW"
        case .jpeg: return "JPG"
        case .heif: return "HEIF"
        case .video: return "VID"
        case .sidecar: return "XMP"
        }
    }

    var symbol: String {
        switch self {
        case .raw: return "camera.aperture"
        case .jpeg: return "photo"
        case .heif: return "photo.stack"
        case .video: return "video"
        case .sidecar: return "doc.text"
        }
    }

    static let rawExtensions: Set<String> = [
        "cr2", "cr3", "crw", "nef", "nrw", "arw", "srf", "sr2", "raf", "orf", "rw2",
        "pef", "dng", "srw", "x3f", "3fr", "iiq", "rwl", "erf", "mef", "mos", "kdc", "gpr"
    ]
    static let jpegExtensions: Set<String> = ["jpg", "jpeg", "jpe"]
    static let heifExtensions: Set<String> = ["heic", "heif", "hif"]
    static let videoExtensions: Set<String> = ["mov", "mp4", "m4v", "mts", "m2ts", "avi", "mxf"]

    static func detect(_ url: URL) -> FileKind? {
        let ext = url.pathExtension.lowercased()
        if rawExtensions.contains(ext) { return .raw }
        if jpegExtensions.contains(ext) { return .jpeg }
        if heifExtensions.contains(ext) { return .heif }
        if videoExtensions.contains(ext) { return .video }
        if ext == "xmp" { return .sidecar }
        return nil
    }

    var isImage: Bool { self == .raw || self == .jpeg || self == .heif }
}

/// Eine einzelne Datei auf der Karte.
struct MediaFile: Identifiable, Hashable, Sendable {
    let url: URL
    let kind: FileKind
    let size: Int64
    let fileDate: Date

    var id: URL { url }
    var name: String { url.lastPathComponent }
    var baseName: String { url.deletingPathExtension().lastPathComponent }
    var ext: String { url.pathExtension }
}

/// Ein „Motiv“: alle Dateien mit gleichem Namen im gleichen Ordner,
/// z. B. IMG_0042.CR3 + IMG_0042.JPG.
struct PhotoGroup: Identifiable, Hashable, Sendable {
    let id: String
    let baseName: String
    var files: [MediaFile] = []
    var metadata: PhotoMetadata?

    var kinds: Set<FileKind> { Set(files.map(\.kind)) }

    var date: Date {
        metadata?.captureDate ?? files.map(\.fileDate).min() ?? .distantPast
    }

    var totalSize: Int64 { files.reduce(0) { $0 + $1.size } }

    var isPair: Bool {
        kinds.contains(.raw) && (kinds.contains(.jpeg) || kinds.contains(.heif))
    }

    /// Datei, die sich am schnellsten als Vorschau eignet.
    var previewFile: MediaFile? {
        for kind in [FileKind.jpeg, .heif, .raw, .video] {
            if let f = files.first(where: { $0.kind == kind }) { return f }
        }
        return files.first
    }

    /// Datei, aus der Metadaten gelesen werden.
    var metadataFile: MediaFile? {
        for kind in [FileKind.jpeg, .heif, .raw] {
            if let f = files.first(where: { $0.kind == kind }) { return f }
        }
        return nil
    }

    var sortedFiles: [MediaFile] {
        files.sorted { $0.kind.rawValue < $1.kind.rawValue }
    }
}

extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}

enum Format {
    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEEE, d. MMMM yyyy"
        return f
    }()

    static let shortDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    static let dateTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateStyle = .medium
        f.timeStyle = .medium
        return f
    }()
}
