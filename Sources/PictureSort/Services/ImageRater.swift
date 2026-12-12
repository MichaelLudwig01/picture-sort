import Foundation
import CoreGraphics
import Vision

/// Gewichtung der Bewertung.
enum RatingWeights: String, Codable, CaseIterable, Identifiable, Sendable {
    case balanced, sharpness, aesthetics
    var id: String { rawValue }
    var title: String {
        switch self {
        case .balanced: return "Ausgewogen"
        case .sharpness: return "Schärfe wichtiger"
        case .aesthetics: return "Bildwirkung wichtiger"
        }
    }

    /// (Bildwirkung, Schärfe, Belichtung)
    fileprivate var factors: (Double, Double, Double) {
        switch self {
        case .balanced: return (0.40, 0.35, 0.25)
        case .sharpness: return (0.25, 0.50, 0.25)
        case .aesthetics: return (0.60, 0.20, 0.20)
        }
    }
}

/// Messwerte eines Bildes, jeweils 0…1 (höher = besser). Unabhängig von der Gewichtung.
struct RatingComponents: Hashable, Sendable {
    var aesthetics: Double?
    var sharpness: Double
    var exposure: Double
    var faceQuality: Double?
    var eyesClosed: Bool
    var isUtility: Bool
    var overexposed: Bool
    var underexposed: Bool
}

/// Ergebnis: 1–5 Sterne, Gründe und die Einzelwerte.
struct PhotoRating: Hashable, Sendable {
    var stars: Int
    var score: Double
    var reasons: [String]
    var components: RatingComponents

    var starText: String { String(repeating: "★", count: stars) + String(repeating: "☆", count: 5 - stars) }
}

/// Bewertet Fotos komplett lokal:
/// Vision-Ästhetik (Bildwirkung), Schärfe (Laplace-Varianz, schärfster Bildbereich zählt),
/// Belichtung (Histogramm) und – falls Gesichter da sind – Gesichtsqualität und geschlossene Augen.
enum ImageRater {
    static func rate(url: URL, weights: RatingWeights) -> PhotoRating? {
        guard let components = RatingCache.shared.components(for: url) ?? analyse(url: url) else { return nil }
        RatingCache.shared.store(components, for: url)
        return score(components, weights: weights)
    }

    static func cachedRating(url: URL, weights: RatingWeights) -> PhotoRating? {
        RatingCache.shared.components(for: url).map { score($0, weights: weights) }
    }

    // MARK: Gesamtnote

    static func score(_ c: RatingComponents, weights: RatingWeights) -> PhotoRating {
        var (wa, ws, we) = weights.factors
        var total = c.sharpness * ws + c.exposure * we
        if let a = c.aesthetics {
            total += a * wa
        } else {
            let sum = ws + we
            ws /= sum; we /= sum; wa = 0
            total = c.sharpness * ws + c.exposure * we
        }
        // Gesichtsqualität fließt nicht in die Note ein (Vision liefert sie nur relativ),
        // geschlossene Augen aber schon – siehe unten.
        var stars: Int
        switch total {
        case ..<0.30: stars = 1
        case ..<0.45: stars = 2
        case ..<0.60: stars = 3
        case ..<0.75: stars = 4
        default: stars = 5
        }
        // Harte Grenzen: deutlich unscharf oder Augen zu ist nie ein Top-Bild.
        if c.sharpness < 0.2 { stars = min(stars, 2) } else if c.sharpness < 0.3 { stars = min(stars, 3) }
        // Fast schwarz (Rauschen wirkt sonst „scharf“) bzw. stark ausgefressen
        if c.exposure < 0.1 && c.underexposed { stars = min(stars, 2) }
        if c.exposure < 0.1 && c.overexposed { stars = min(stars, 3) }
        if c.eyesClosed { stars = max(1, min(stars - 1, 3)) }
        if c.isUtility { stars = min(stars, 2) }

        var reasons: [String] = []
        if c.sharpness < 0.3 { reasons.append("unscharf") } else if c.sharpness > 0.8 { reasons.append("knackscharf") }
        if c.overexposed { reasons.append("überbelichtet") }
        if c.underexposed { reasons.append("unterbelichtet") }
        if c.eyesClosed { reasons.append("Augen zu") }
        if let face = c.faceQuality, face > 0.5, !c.eyesClosed { reasons.append("Gesicht gut getroffen") }
        if let a = c.aesthetics {
            if a > 0.82 { reasons.append("starke Bildwirkung") } else if a < 0.35 { reasons.append("wenig Bildwirkung") }
        }
        if c.isUtility { reasons.append("Schnappschuss/Dokument") }
        return PhotoRating(stars: stars, score: total, reasons: reasons, components: c)
    }

    // MARK: Analyse

    static func analyse(url: URL) -> RatingComponents? {
        guard let image = ThumbnailCache.makeCGImage(url: url, maxPixel: 1024) else { return nil }
        guard let gray = GrayImage(image, maxSide: 1024) else { return nil }

        let sharp = gray.sharpness()
        let exposure = gray.exposure()

        var aesthetics: Double?
        var isUtility = false
        var faceQuality: Double?
        var eyesClosed = false

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let aestheticsRequest = VNCalculateImageAestheticsScoresRequest()
        let faceRequest = VNDetectFaceCaptureQualityRequest()
        let landmarksRequest = VNDetectFaceLandmarksRequest()
        try? handler.perform([aestheticsRequest, faceRequest, landmarksRequest])

        if let obs = aestheticsRequest.results?.first {
            aesthetics = min(max((Double(obs.overallScore) + 1) / 2, 0), 1)
            isUtility = obs.isUtility
        }
        // Nur nennenswert große Gesichter zählen (keine Passanten im Hintergrund).
        let faces = (faceRequest.results ?? []).filter { $0.boundingBox.width * $0.boundingBox.height > 0.01 }
        let qualities = faces.compactMap { $0.faceCaptureQuality.map(Double.init) }
        if !qualities.isEmpty { faceQuality = qualities.max() }
        for face in landmarksRequest.results ?? [] where face.boundingBox.width * face.boundingBox.height > 0.01 {
            guard let landmarks = face.landmarks else { continue }
            let ratios = [landmarks.leftEye, landmarks.rightEye].compactMap { $0.map(eyeOpenness) }
            if ratios.count == 2, ratios.allSatisfy({ $0 < 0.12 }) {
                eyesClosed = true
            }
        }

        return RatingComponents(
            aesthetics: aesthetics,
            sharpness: sharp,
            exposure: exposure.score,
            faceQuality: faceQuality,
            eyesClosed: eyesClosed,
            isUtility: isUtility,
            overexposed: exposure.over,
            underexposed: exposure.under
        )
    }

    /// Höhe ÷ Breite der Augenkontur: offen ≈ 0,25–0,4, geschlossen < 0,12.
    private static func eyeOpenness(_ region: VNFaceLandmarkRegion2D) -> Double {
        let points = region.normalizedPoints
        guard points.count >= 4 else { return 1 }
        let xs = points.map(\.x), ys = points.map(\.y)
        let width = (xs.max() ?? 0) - (xs.min() ?? 0)
        let height = (ys.max() ?? 0) - (ys.min() ?? 0)
        guard width > 0 else { return 1 }
        return Double(height / width)
    }
}

/// Graustufenbild für Schärfe und Belichtung.
private struct GrayImage {
    let width: Int
    let height: Int
    let pixels: [UInt8]

    init?(_ image: CGImage, maxSide: Int) {
        let scale = min(1, Double(maxSide) / Double(max(image.width, image.height)))
        let w = max(Int(Double(image.width) * scale), 8)
        let h = max(Int(Double(image.height) * scale), 8)
        var buffer = [UInt8](repeating: 0, count: w * h)
        let ok = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        width = w; height = h; pixels = buffer
    }

    /// Laplace-Varianz, global und im schärfsten Feld eines 3×3-Rasters –
    /// so wird Freistellung (scharfes Motiv, unscharfer Hintergrund) nicht bestraft.
    func sharpness() -> Double {
        var sums = [Double](repeating: 0, count: 9)
        var squares = [Double](repeating: 0, count: 9)
        var counts = [Double](repeating: 0, count: 9)
        for y in 1..<(height - 1) {
            let cellY = min(y * 3 / height, 2)
            for x in 1..<(width - 1) {
                let i = y * width + x
                let lap = 4 * Double(pixels[i]) - Double(pixels[i - 1]) - Double(pixels[i + 1])
                    - Double(pixels[i - width]) - Double(pixels[i + width])
                let cell = cellY * 3 + min(x * 3 / width, 2)
                sums[cell] += lap
                squares[cell] += lap * lap
                counts[cell] += 1
            }
        }
        func variance(_ s: Double, _ q: Double, _ n: Double) -> Double {
            guard n > 0 else { return 0 }
            let mean = s / n
            return max(q / n - mean * mean, 0)
        }
        let cells = (0..<9).map { variance(sums[$0], squares[$0], counts[$0]) }
        let global = variance(sums.reduce(0, +), squares.reduce(0, +), counts.reduce(0, +))
        let best = cells.max() ?? global
        // log-Skala (bei 1024 px): Varianz ≤ 30 = unscharf, ≥ 800 = knackscharf
        func normalize(_ v: Double) -> Double {
            min(max((log10(max(v, 1)) - log10(30.0)) / (log10(800.0) - log10(30.0)), 0), 1)
        }
        return normalize(best) * 0.8 + normalize(global) * 0.2
    }

    func exposure() -> (score: Double, over: Bool, under: Bool) {
        var high = 0, low = 0, total = 0
        var sum = 0.0
        for p in pixels {
            if p >= 250 { high += 1 }
            if p <= 5 { low += 1 }
            sum += Double(p)
            total += 1
        }
        let n = Double(max(total, 1))
        let hi = Double(high) / n
        let lo = Double(low) / n
        let mean = sum / n / 255
        var penalty = max(0, hi - 0.03) * 4 + max(0, lo - 0.10) * 3
        penalty += max(0, abs(mean - 0.47) - 0.22) * 2.5
        let over = hi > 0.12 || mean > 0.8
        let under = lo > 0.3 || mean < 0.15
        return (min(max(1 - penalty, 0), 1), over, under)
    }
}

/// Merkt sich Messwerte pro Datei, damit Vorschau und Import nicht doppelt rechnen.
final class RatingCache: @unchecked Sendable {
    static let shared = RatingCache()
    private let lock = NSLock()
    private var entries: [String: RatingComponents] = [:]

    func components(for url: URL) -> RatingComponents? {
        lock.lock(); defer { lock.unlock() }
        return entries[url.standardizedFileURL.path]
    }

    func store(_ c: RatingComponents, for url: URL) {
        lock.lock(); defer { lock.unlock() }
        entries[url.standardizedFileURL.path] = c
    }
}
