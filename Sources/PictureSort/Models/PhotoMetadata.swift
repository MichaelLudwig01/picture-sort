import Foundation

/// Die wichtigsten EXIF-/TIFF-/GPS-Angaben eines Fotos.
struct PhotoMetadata: Hashable, Sendable, Codable {
    var cameraMake: String?
    var cameraModel: String?
    var lens: String?
    var iso: Int?
    var fNumber: Double?
    var exposureTime: Double?
    var exposureBias: Double?
    var focalLength: Double?
    var focalLength35: Int?
    var captureDate: Date?
    var pixelWidth: Int?
    var pixelHeight: Int?
    var latitude: Double?
    var longitude: Double?
    var altitude: Double?
    var orientation: Int?
    var flashFired: Bool?
    var colorModel: String?
    var profile: String?

    /// „Canon EOS R6“ statt „Canon Canon EOS R6“.
    var camera: String? {
        let make = cameraMake?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let model = cameraModel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if model.isEmpty { return make.isEmpty ? nil : make }
        if make.isEmpty { return model }
        let firstWord = make.split(separator: " ").first.map(String.init) ?? make
        if model.lowercased().hasPrefix(firstWord.lowercased()) { return model }
        return "\(firstWord) \(model)"
    }

    var apertureText: String? {
        guard let fNumber else { return nil }
        return String(format: "ƒ/%.1f", fNumber).replacingOccurrences(of: ".0", with: "")
    }

    var shutterText: String? {
        guard let t = exposureTime, t > 0 else { return nil }
        if t >= 1 { return String(format: "%.1f s", t).replacingOccurrences(of: ".0", with: "") }
        return "1/\(Int((1 / t).rounded())) s"
    }

    var focalText: String? {
        guard let focalLength else { return nil }
        var s = "\(Int(focalLength.rounded())) mm"
        if let f35 = focalLength35, f35 != Int(focalLength.rounded()) { s += " (KB \(f35) mm)" }
        return s
    }

    var resolutionText: String? {
        guard let w = pixelWidth, let h = pixelHeight else { return nil }
        let mp = Double(w * h) / 1_000_000
        return "\(w) × \(h) (\(String(format: "%.1f", mp)) MP)"
    }

    var hasLocation: Bool { latitude != nil && longitude != nil }

    /// Kurze Zeile für Karten/Kacheln: „ƒ/2.8 · 1/250 s · ISO 400“
    var exposureLine: String {
        [apertureText, shutterText, iso.map { "ISO \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }
}
