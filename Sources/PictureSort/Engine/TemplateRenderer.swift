import Foundation

/// Ersetzt Platzhalter wie {datum}, {album}, {nr} in Namen und Pfaden.
enum TemplateRenderer {
    static let tokens: [(token: String, info: String)] = [
        ("{datum}", "Aufnahmedatum 2026-12-11"),
        ("{jahr}", "2026"),
        ("{monat}", "12"),
        ("{tag}", "11"),
        ("{zeit}", "Uhrzeit 143005"),
        ("{album}", "Albumname"),
        ("{name}", "Originalname IMG_0042"),
        ("{nr}", "Laufende Nummer 0001"),
        ("{kamera}", "Kameramodell")
    ]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var formatters: [String: DateFormatter] = [:]

    static func format(_ date: Date, _ pattern: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        let formatter: DateFormatter
        if let cached = formatters[pattern] {
            formatter = cached
        } else {
            formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = pattern
            formatters[pattern] = formatter
        }
        return formatter.string(from: date)
    }

    static func render(
        _ template: String,
        date: Date,
        name: String = "",
        camera: String? = nil,
        album: String? = nil,
        counter: Int? = nil
    ) -> String {
        guard template.contains("{") else { return template }
        let values: [String: String] = [
            "{datum}": format(date, "yyyy-MM-dd"),
            "{jahr}": format(date, "yyyy"),
            "{monat}": format(date, "MM"),
            "{tag}": format(date, "dd"),
            "{zeit}": format(date, "HHmmss"),
            "{name}": name,
            "{kamera}": camera ?? "Kamera",
            "{album}": album ?? "Album",
            "{nr}": counter.map { String(format: "%04d", $0) } ?? "0001"
        ]
        var result = template
        for (token, value) in values {
            result = result.replacingOccurrences(of: token, with: value)
        }
        return result
    }

    /// Ein einzelner Datei-/Ordnername ohne verbotene Zeichen.
    static func sanitize(_ name: String) -> String {
        name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Pfad-Vorlage („RAW/{jahr}“) in einzelne Ordnernamen zerlegen.
    static func pathComponents(_ rendered: String) -> [String] {
        rendered.split(separator: "/")
            .map { sanitize(String($0)) }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}
