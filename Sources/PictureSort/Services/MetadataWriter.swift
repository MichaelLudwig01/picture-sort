import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreLocation

/// Zusätzliche Angaben, die PictureSort an Fotos hängt.
struct Annotations: Hashable, Sendable {
    var place: String = ""
    var country: String = ""
    var keywords: [String] = []
    var caption: String = ""
    var creator: String = ""
    var category: String = ""
    var latitude: Double?
    var longitude: Double?
    /// 1–5 Sterne (xmp:Rating)
    var rating: Int?
    /// In der Fotos-Mediathek als Favorit markieren
    var photosFavorite = false

    var isEmpty: Bool {
        place.isEmpty && country.isEmpty && keywords.isEmpty && caption.isEmpty && creator.isEmpty && latitude == nil && rating == nil
    }

    mutating func merge(_ other: Annotations) {
        if !other.place.isEmpty { place = other.place }
        if !other.country.isEmpty { country = other.country }
        if !other.caption.isEmpty { caption = other.caption }
        if !other.creator.isEmpty { creator = other.creator }
        if !other.category.isEmpty { category = other.category }
        if other.latitude != nil { latitude = other.latitude; longitude = other.longitude }
        if other.rating != nil { rating = other.rating }
        if other.photosFavorite { photosFavorite = true }
        for k in other.keywords where !keywords.contains(where: { $0.caseInsensitiveCompare(k) == .orderedSame }) {
            keywords.append(k)
        }
    }

    static func keywords(from text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

enum MetadataWriter {
    /// JPEG/HEIF: verlustfrei in die Datei schreiben (ohne neu zu komprimieren).
    /// RAW & Video: eine .xmp-Begleitdatei daneben legen – das RAW bleibt unberührt.
    static func write(_ a: Annotations, to url: URL, kind: FileKind, hasOwnGPS: Bool) throws {
        switch kind {
        case .jpeg, .heif:
            try embed(a, in: url, hasOwnGPS: hasOwnGPS)
        case .raw, .video:
            try writeSidecar(a, for: url, hasOwnGPS: hasOwnGPS)
        case .sidecar:
            break
        }
    }

    private static func embed(_ a: Annotations, in url: URL, hasOwnGPS: Bool) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source) else {
            throw WriterError.unreadable(url.lastPathComponent)
        }
        let metadata = CGImageMetadataCreateMutable()

        func set(_ dict: CFString, _ key: CFString, _ value: CFTypeRef) {
            _ = CGImageMetadataSetValueMatchingImageProperty(metadata, dict, key, value)
        }

        if !a.keywords.isEmpty { set(kCGImagePropertyIPTCDictionary, kCGImagePropertyIPTCKeywords, a.keywords as CFArray) }
        if !a.caption.isEmpty {
            set(kCGImagePropertyIPTCDictionary, kCGImagePropertyIPTCCaptionAbstract, a.caption as CFString)
            set(kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFImageDescription, a.caption as CFString)
        }
        if !a.place.isEmpty {
            set(kCGImagePropertyIPTCDictionary, kCGImagePropertyIPTCSubLocation, a.place as CFString)
            set(kCGImagePropertyIPTCDictionary, kCGImagePropertyIPTCCity, a.place as CFString)
        }
        if !a.country.isEmpty {
            set(kCGImagePropertyIPTCDictionary, kCGImagePropertyIPTCCountryPrimaryLocationName, a.country as CFString)
        }
        if !a.creator.isEmpty {
            set(kCGImagePropertyIPTCDictionary, kCGImagePropertyIPTCByline, [a.creator] as CFArray)
            set(kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFArtist, a.creator as CFString)
        }
        if !hasOwnGPS, let lat = a.latitude, let lon = a.longitude {
            set(kCGImagePropertyGPSDictionary, kCGImagePropertyGPSLatitude, NSNumber(value: abs(lat)))
            set(kCGImagePropertyGPSDictionary, kCGImagePropertyGPSLatitudeRef, (lat >= 0 ? "N" : "S") as CFString)
            set(kCGImagePropertyGPSDictionary, kCGImagePropertyGPSLongitude, NSNumber(value: abs(lon)))
            set(kCGImagePropertyGPSDictionary, kCGImagePropertyGPSLongitudeRef, (lon >= 0 ? "E" : "W") as CFString)
        }

        if let rating = a.rating {
            CGImageMetadataRegisterNamespaceForPrefix(metadata, kCGImageMetadataNamespaceXMPBasic, kCGImageMetadataPrefixXMPBasic, nil)
            if !CGImageMetadataSetValueWithPath(metadata, nil, "xmp:Rating" as CFString, NSNumber(value: rating)) {
                set(kCGImagePropertyIPTCDictionary, kCGImagePropertyIPTCStarRating, NSNumber(value: rating))
            }
        }

        let temp = url.deletingLastPathComponent()
            .appendingPathComponent(".picturesort-\(UUID().uuidString).\(url.pathExtension)")
        guard let destination = CGImageDestinationCreateWithURL(temp as CFURL, type, 1, nil) else {
            throw WriterError.unwritable(url.lastPathComponent)
        }
        let options: [CFString: Any] = [
            kCGImageDestinationMetadata: metadata,
            kCGImageDestinationMergeMetadata: true
        ]
        var error: Unmanaged<CFError>?
        guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, &error) else {
            try? FileManager.default.removeItem(at: temp)
            throw WriterError.unwritable(url.lastPathComponent)
        }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
    }

    private static func writeSidecar(_ a: Annotations, for url: URL, hasOwnGPS: Bool) throws {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
        }
        func gps(_ value: Double, positive: String, negative: String) -> String {
            let v = abs(value)
            let deg = Int(v)
            let minutes = (v - Double(deg)) * 60
            return "\(deg),\(String(format: "%.6f", minutes))\(value >= 0 ? positive : negative)"
        }

        var body = ""
        if !a.caption.isEmpty {
            body += "   <dc:description><rdf:Alt><rdf:li xml:lang=\"x-default\">\(esc(a.caption))</rdf:li></rdf:Alt></dc:description>\n"
        }
        if !a.keywords.isEmpty {
            body += "   <dc:subject><rdf:Bag>" + a.keywords.map { "<rdf:li>\(esc($0))</rdf:li>" }.joined() + "</rdf:Bag></dc:subject>\n"
        }
        if !a.creator.isEmpty {
            body += "   <dc:creator><rdf:Seq><rdf:li>\(esc(a.creator))</rdf:li></rdf:Seq></dc:creator>\n"
        }
        if !a.place.isEmpty {
            body += "   <photoshop:City>\(esc(a.place))</photoshop:City>\n"
            body += "   <Iptc4xmpCore:Location>\(esc(a.place))</Iptc4xmpCore:Location>\n"
        }
        if !a.country.isEmpty {
            body += "   <photoshop:Country>\(esc(a.country))</photoshop:Country>\n"
        }
        if let rating = a.rating {
            body += "   <xmp:Rating>\(rating)</xmp:Rating>\n"
        }
        if !hasOwnGPS, let lat = a.latitude, let lon = a.longitude {
            body += "   <exif:GPSLatitude>\(gps(lat, positive: "N", negative: "S"))</exif:GPSLatitude>\n"
            body += "   <exif:GPSLongitude>\(gps(lon, positive: "E", negative: "W"))</exif:GPSLongitude>\n"
        }

        let xml = """
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="PictureSort">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about=""
            xmlns:dc="http://purl.org/dc/elements/1.1/"
            xmlns:photoshop="http://ns.adobe.com/photoshop/1.0/"
            xmlns:Iptc4xmpCore="http://iptc.org/std/Iptc4xmpCore/1.0/xmlns/"
            xmlns:xmp="http://ns.adobe.com/xap/1.0/"
            xmlns:exif="http://ns.adobe.com/exif/1.0/">
        \(body)  </rdf:Description>
         </rdf:RDF>
        </x:xmpmeta>
        <?xpacket end="w"?>
        """
        let sidecar = url.deletingPathExtension().appendingPathExtension("xmp")
        try xml.write(to: sidecar, atomically: true, encoding: .utf8)
    }

    enum WriterError: LocalizedError {
        case unreadable(String), unwritable(String)
        var errorDescription: String? {
            switch self {
            case .unreadable(let n): return "\(n) konnte nicht gelesen werden"
            case .unwritable(let n): return "Metadaten für \(n) konnten nicht geschrieben werden"
            }
        }
    }
}

/// Wandelt „Seceda, Dolomiten“ in Koordinaten um (benötigt Internet).
enum PlaceGeocoder {
    static func coordinate(for place: String) async -> CLLocationCoordinate2D? {
        guard !place.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let geocoder = CLGeocoder()
        let marks = try? await geocoder.geocodeAddressString(place)
        return marks?.first?.location?.coordinate
    }
}
