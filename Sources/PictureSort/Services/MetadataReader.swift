import Foundation
import ImageIO

struct MetadataRow: Identifiable, Hashable, Sendable {
    let id = UUID()
    let key: String
    let value: String
}

/// Liest EXIF/TIFF/GPS über ImageIO – funktioniert auch mit fast allen RAW-Formaten.
enum MetadataReader {
    private static let exifDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f
    }()

    static func read(url: URL) -> PhotoMetadata? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }

        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any] ?? [:]
        let aux = props[kCGImagePropertyExifAuxDictionary] as? [CFString: Any] ?? [:]

        func number(_ dict: [CFString: Any], _ key: CFString) -> Double? {
            (dict[key] as? NSNumber)?.doubleValue
        }

        var m = PhotoMetadata()
        m.cameraMake = (tiff[kCGImagePropertyTIFFMake] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        m.cameraModel = (tiff[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        m.lens = (exif[kCGImagePropertyExifLensModel] as? String) ?? (aux[kCGImagePropertyExifAuxLensModel] as? String)
        if let isoList = exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber] {
            m.iso = isoList.first?.intValue
        }
        m.fNumber = number(exif, kCGImagePropertyExifFNumber)
        m.exposureTime = number(exif, kCGImagePropertyExifExposureTime)
        m.exposureBias = number(exif, kCGImagePropertyExifExposureBiasValue)
        m.focalLength = number(exif, kCGImagePropertyExifFocalLength)
        m.focalLength35 = (exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber)?.intValue
        if let flash = (exif[kCGImagePropertyExifFlash] as? NSNumber)?.intValue {
            m.flashFired = flash & 1 == 1
        }
        if let s = exif[kCGImagePropertyExifDateTimeOriginal] as? String ?? tiff[kCGImagePropertyTIFFDateTime] as? String {
            m.captureDate = exifDate.date(from: s)
        }
        m.pixelWidth = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
            ?? (exif[kCGImagePropertyExifPixelXDimension] as? NSNumber)?.intValue
        m.pixelHeight = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
            ?? (exif[kCGImagePropertyExifPixelYDimension] as? NSNumber)?.intValue
        m.orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue
        m.colorModel = props[kCGImagePropertyColorModel] as? String
        m.profile = props[kCGImagePropertyProfileName] as? String

        if var lat = number(gps, kCGImagePropertyGPSLatitude),
           var lon = number(gps, kCGImagePropertyGPSLongitude) {
            if (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" { lat = -lat }
            if (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" { lon = -lon }
            m.latitude = lat
            m.longitude = lon
            m.altitude = number(gps, kCGImagePropertyGPSAltitude)
        }
        return m
    }

    /// Liest viele Dateien parallel (außerhalb des Main Actors).
    static func readBatch(_ items: [(String, URL)]) async -> [(String, PhotoMetadata?)] {
        await withTaskGroup(of: (String, PhotoMetadata?).self) { group in
            for (id, url) in items {
                group.addTask { (id, MetadataReader.read(url: url)) }
            }
            var collected: [(String, PhotoMetadata?)] = []
            for await result in group { collected.append(result) }
            return collected
        }
    }

    /// Alle Rohdaten für die „Alle Metadaten“-Ansicht.
    static func allProperties(url: URL) -> [MetadataRow] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        else { return [] }

        var rows: [MetadataRow] = []

        func describe(_ value: Any) -> String {
            if let array = value as? [Any] { return array.map { describe($0) }.joined(separator: ", ") }
            if let number = value as? NSNumber { return number.stringValue }
            if let string = value as? String { return string }
            return String(describing: value)
        }

        func walk(_ dict: [String: Any], prefix: String) {
            for key in dict.keys.sorted() {
                guard let value = dict[key] else { continue }
                if let nested = value as? [String: Any] {
                    let name = key.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
                    walk(nested, prefix: prefix + name + " › ")
                } else {
                    rows.append(MetadataRow(key: prefix + key, value: describe(value)))
                }
            }
        }

        walk(props, prefix: "")
        return rows
    }
}
