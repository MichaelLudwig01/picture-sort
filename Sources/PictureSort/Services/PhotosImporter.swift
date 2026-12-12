import Foundation
import Photos
import CoreLocation

/// Import in die Fotos-Mediathek über PhotoKit.
/// RAW+JPEG wird als *ein* Foto angelegt (JPEG als Hauptbild, RAW als Alternative) –
/// genau wie beim Import direkt in Fotos.
enum PhotosImporter {
    struct Asset: Sendable {
        var photo: URL?
        var raw: URL?
        var video: URL?
        var latitude: Double?
        var longitude: Double?
        var favorite = false

        var isEmpty: Bool { photo == nil && raw == nil && video == nil }
    }

    private final class IDBox: @unchecked Sendable { var id: String? }

    static func authorize() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    static func findOrCreateAlbum(named name: String) async throws -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title = %@", name)
        let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: options)
        if let first = existing.firstObject { return first }

        let box = IDBox()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
            box.id = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let id = box.id else { return nil }
        return PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
    }

    /// Importiert in Paketen zu je 25 Fotos. Gibt die Anzahl importierter Fotos zurück.
    static func importAssets(
        _ assets: [Asset],
        albumName: String?,
        progress: @Sendable (Int) async -> Void
    ) async throws -> Int {
        let usable = assets.filter { !$0.isEmpty }
        var album: UncheckedBox<PHAssetCollection?> = UncheckedBox(value: nil)
        if let albumName, !albumName.isEmpty {
            let found = try await findOrCreateAlbum(named: albumName)
            album = UncheckedBox(value: found)
        }
        let albumBox = album

        var done = 0
        for batch in usable.chunked(25) {
            if Task.isCancelled { break }
            try await PHPhotoLibrary.shared().performChanges {
                var placeholders: [PHObjectPlaceholder] = []
                for asset in batch {
                    let request = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.shouldMoveFile = false
                    if let photo = asset.photo {
                        request.addResource(with: .photo, fileURL: photo, options: options)
                        if let raw = asset.raw {
                            let rawOptions = PHAssetResourceCreationOptions()
                            rawOptions.shouldMoveFile = false
                            request.addResource(with: .alternatePhoto, fileURL: raw, options: rawOptions)
                        }
                    } else if let raw = asset.raw {
                        request.addResource(with: .photo, fileURL: raw, options: options)
                    } else if let video = asset.video {
                        request.addResource(with: .video, fileURL: video, options: options)
                    }
                    if let lat = asset.latitude, let lon = asset.longitude {
                        request.location = CLLocation(latitude: lat, longitude: lon)
                    }
                    if asset.favorite { request.isFavorite = true }
                    if let placeholder = request.placeholderForCreatedAsset {
                        placeholders.append(placeholder)
                    }
                }
                if let collection = albumBox.value,
                   let change = PHAssetCollectionChangeRequest(for: collection) {
                    change.addAssets(placeholders as NSArray)
                }
            }
            done += batch.count
            await progress(done)
        }
        return done
    }
}
