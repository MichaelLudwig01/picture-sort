import Foundation

/// Liest alle Foto- und Videodateien von einer Karte und bildet RAW/JPEG-Paare.
enum CardScanner {
    static func scan(root: URL) -> [PhotoGroup] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var groups: [String: PhotoGroup] = [:]
        let keySet = Set(keys)

        for case let url as URL in enumerator {
            guard let kind = FileKind.detect(url) else { continue }
            guard let values = try? url.resourceValues(forKeys: keySet), values.isRegularFile == true else { continue }
            let file = MediaFile(
                url: url,
                kind: kind,
                size: Int64(values.fileSize ?? 0),
                fileDate: values.creationDate ?? values.contentModificationDate ?? Date()
            )
            let key = url.deletingLastPathComponent().path + "/" + file.baseName.lowercased()
            groups[key, default: PhotoGroup(id: key, baseName: file.baseName)].files.append(file)
        }

        // Reine XMP-Begleitdateien ohne Foto ignorieren
        return groups.values
            .filter { $0.kinds != [.sidecar] }
            .sorted { $0.date < $1.date }
    }
}
