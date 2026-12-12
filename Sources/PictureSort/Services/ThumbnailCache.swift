import AppKit
import ImageIO
import QuickLookThumbnailing

struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
}

/// Erzeugt und cached Vorschaubilder. Nutzt bei RAWs das eingebettete Vorschau-JPEG
/// (schnell), bei Videos QuickLook.
final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSString, NSImage>()

    init() {
        cache.countLimit = 1500
    }

    func cached(for url: URL, maxPixel: Int) -> NSImage? {
        cache.object(forKey: key(url, maxPixel))
    }

    func thumbnail(for url: URL, maxPixel: Int) async -> NSImage? {
        let k = key(url, maxPixel)
        if let hit = cache.object(forKey: k) { return hit }

        let box = await Task.detached(priority: .utility) { () -> UncheckedBox<NSImage?> in
            guard let cg = Self.makeCGImage(url: url, maxPixel: maxPixel) else { return UncheckedBox(value: nil) }
            return UncheckedBox(value: NSImage(cgImage: cg, size: .zero))
        }.value

        var image = box.value
        if image == nil {
            image = await quickLook(url: url, maxPixel: maxPixel)
        }
        if let image { cache.setObject(image, forKey: k) }
        return image
    }

    static func makeCGImage(url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        func thumbnail(always: Bool) -> CGImage? {
            let options: [CFString: Any] = [
                (always ? kCGImageSourceCreateThumbnailFromImageAlways : kCGImageSourceCreateThumbnailFromImageIfAbsent): true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                kCGImageSourceShouldCacheImmediately: true
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        // Eingebettete Vorschau ist schnell – bei JPEGs aber oft nur das 160-px-EXIF-Thumbnail.
        // Ist sie deutlich kleiner als gewünscht (und das Bild größer), aus dem Bild selbst rechnen.
        guard let quick = thumbnail(always: false) else { return thumbnail(always: true) }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let fullSide = max(props?[kCGImagePropertyPixelWidth] as? Int ?? 0, props?[kCGImagePropertyPixelHeight] as? Int ?? 0)
        let wanted = fullSide > 0 ? min(maxPixel, fullSide) : maxPixel
        if Double(max(quick.width, quick.height)) < Double(wanted) * 0.75 {
            return thumbnail(always: true) ?? quick
        }
        return quick
    }

    private func quickLook(url: URL, maxPixel: Int) async -> NSImage? {
        let side = CGFloat(maxPixel) / 2
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: side, height: side),
            scale: 2,
            representationTypes: .all
        )
        let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        return rep?.nsImage
    }

    private func key(_ url: URL, _ maxPixel: Int) -> NSString {
        "\(url.path)#\(maxPixel)" as NSString
    }
}
