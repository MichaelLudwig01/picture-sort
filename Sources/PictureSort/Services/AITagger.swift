import Foundation
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

struct AITagResult: Sendable {
    var keywords: [String]
    var caption: String
    var category: String
}

#if canImport(FoundationModels)
@Generable
struct GeneratedPhotoTags {
    @Guide(description: "Deutsche Stichwörter für das Foto, jeweils ein oder zwei Wörter, ohne Dopplungen")
    var keywords: [String]

    @Guide(description: "Ein kurzer, natürlicher deutscher Satz, der das Foto beschreibt")
    var caption: String

    @Guide(description: "Genau eine Kategorie aus: Landschaft, Natur, Stadt, Architektur, Menschen, Porträt, Tiere, Essen, Sport, Event, Reise, Nacht, Sonstiges")
    var category: String
}
#endif

/// Bildverstehen komplett auf dem Mac:
/// 1. Vision klassifiziert das Motiv (Berg, Strand, Hund …)
/// 2. Das lokale Apple-Intelligence-Modell macht daraus deutsche Stichwörter,
///    eine Beschreibung und eine Kategorie.
enum AITagger {
    static var languageModelAvailable: Bool {
        #if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    static var statusText: String {
        languageModelAvailable
            ? "Apple Intelligence ist verfügbar – Beschreibungen werden lokal formuliert."
            : "Apple Intelligence ist nicht verfügbar (ausgeschaltet oder nicht unterstützt). Es werden nur die Vision-Stichwörter verwendet."
    }

    /// Vision-Klassifizierung, gibt Labels mit Konfidenz zurück (Englisch).
    static func labels(for url: URL, limit: Int = 10) -> [String] {
        guard let image = ThumbnailCache.makeCGImage(url: url, maxPixel: 768) else { return [] }
        let request = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        let observations = (request.results ?? [])
            .filter { $0.confidence > 0.2 }
            .sorted { $0.confidence > $1.confidence }
        return observations.prefix(limit).map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
    }

    static func tags(for url: URL, context: String, maxKeywords: Int, useLanguageModel: Bool) async -> AITagResult? {
        let found = labels(for: url)
        guard !found.isEmpty else { return nil }

        if useLanguageModel, let generated = await describe(labels: found, context: context, maxKeywords: maxKeywords) {
            return generated
        }
        // Ohne Sprachmodell: Labels übersetzen, so gut es geht.
        let keywords = found.prefix(maxKeywords).map { translations[$0.lowercased()] ?? $0 }
        return AITagResult(keywords: Array(keywords), caption: "", category: "")
    }

    private static func describe(labels: [String], context: String, maxKeywords: Int) async -> AITagResult? {
        #if canImport(FoundationModels)
        guard languageModelAvailable else { return nil }
        let session = LanguageModelSession(instructions: """
            Du verschlagwortest Fotos für ein privates Fotoarchiv. Antworte immer auf Deutsch.
            Erfinde nichts, was nicht aus den erkannten Motiven oder dem Kontext folgt.
            """)
        let prompt = """
            Ein Bildklassifizierer hat auf dem Foto erkannt (englisch, wichtigstes zuerst): \(labels.joined(separator: ", ")).
            Kontext: \(context)
            Erzeuge höchstens \(maxKeywords) Stichwörter, eine kurze Bildbeschreibung und eine Kategorie.
            """
        do {
            let response = try await session.respond(to: prompt, generating: GeneratedPhotoTags.self)
            let t = response.content
            return AITagResult(
                keywords: Array(t.keywords.prefix(maxKeywords)),
                caption: t.caption,
                category: t.category
            )
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    private static let translations: [String: String] = [
        "outdoor": "Draußen", "indoor": "Innen", "sky": "Himmel", "cloudy": "Wolken", "clouds": "Wolken",
        "mountain": "Berge", "mountains": "Berge", "hill": "Hügel", "water": "Wasser", "lake": "See",
        "sea": "Meer", "ocean": "Meer", "beach": "Strand", "river": "Fluss", "waterfall": "Wasserfall",
        "forest": "Wald", "tree": "Baum", "trees": "Bäume", "plant": "Pflanze", "flower": "Blume",
        "grass": "Gras", "snow": "Schnee", "sunset": "Sonnenuntergang", "sunrise": "Sonnenaufgang",
        "night sky": "Nachthimmel", "people": "Menschen", "adult": "Person", "child": "Kind",
        "portrait": "Porträt", "animal": "Tier", "dog": "Hund", "cat": "Katze", "bird": "Vogel",
        "horse": "Pferd", "food": "Essen", "drink": "Getränk", "structure": "Bauwerk",
        "building": "Gebäude", "architecture": "Architektur", "city": "Stadt", "street": "Straße",
        "car": "Auto", "vehicle": "Fahrzeug", "bicycle": "Fahrrad", "boat": "Boot", "road": "Straße",
        "bridge": "Brücke", "church": "Kirche", "landscape": "Landschaft", "rocks": "Felsen", "desert": "Wüste"
    ]
}
