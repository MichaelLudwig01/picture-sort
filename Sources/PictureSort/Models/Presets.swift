import Foundation

enum Presets {
    static var all: [Workflow] { [albumRawCopy, travelAlbum, quickBackup, favorites] }

    /// Michas Standard: Album benennen → JPEGs oben, RAW doppelt in „RAW Original“ und „RAW Kopie“.
    static var albumRawCopy: Workflow {
        let source = WorkflowNode(kind: .source, x: 40, y: 260)
        let album = WorkflowNode(kind: .album, x: 320, y: 260) {
            $0.albumName = "{datum} Neues Album"
            $0.askAlbumName = true
        }
        let isRaw = WorkflowNode(kind: .filterType, x: 600, y: 260) { $0.kinds = [.raw] }
        let rawOriginal = WorkflowNode(kind: .copy, x: 900, y: 80) { $0.subfolder = "RAW Original" }
        let rawCopy = WorkflowNode(kind: .copy, x: 900, y: 260) { $0.subfolder = "RAW Kopie" }
        let isJpeg = WorkflowNode(kind: .filterType, x: 900, y: 440) { $0.kinds = [.jpeg, .heif, .video] }
        let jpegCopy = WorkflowNode(kind: .copy, x: 1180, y: 440) { $0.subfolder = "" }
        let verify = WorkflowNode(kind: .verify, x: 1460, y: 260)
        let sound = WorkflowNode(kind: .playSound, x: 1760, y: 120)
        let finder = WorkflowNode(kind: .openFinder, x: 1760, y: 280)
        let eject = WorkflowNode(kind: .ejectCard, x: 1760, y: 440)

        return Workflow(
            name: "Album · RAW Original + Kopie",
            symbol: "rectangle.stack.badge.plus",
            nodes: [source, album, isRaw, rawOriginal, rawCopy, isJpeg, jpegCopy, verify, sound, finder, eject],
            connections: [
                Connection(from: source.id, fromPort: 0, to: album.id),
                Connection(from: album.id, fromPort: 0, to: isRaw.id),
                Connection(from: isRaw.id, fromPort: 0, to: rawOriginal.id),
                Connection(from: isRaw.id, fromPort: 0, to: rawCopy.id),
                Connection(from: isRaw.id, fromPort: 1, to: isJpeg.id),
                Connection(from: isJpeg.id, fromPort: 0, to: jpegCopy.id),
                Connection(from: rawOriginal.id, fromPort: 0, to: verify.id),
                Connection(from: rawCopy.id, fromPort: 0, to: verify.id),
                Connection(from: jpegCopy.id, fromPort: 0, to: verify.id),
                Connection(from: verify.id, fromPort: 0, to: sound.id),
                Connection(from: verify.id, fromPort: 0, to: finder.id),
                Connection(from: verify.id, fromPort: 0, to: eject.id)
            ]
        )
    }

    /// Wie oben, plus KI-Stichwörter, Reise-Metadaten und Import in die Fotos-Mediathek.
    static var travelAlbum: Workflow {
        let source = WorkflowNode(kind: .source, x: 40, y: 260)
        let album = WorkflowNode(kind: .album, x: 320, y: 260)
        let isRaw = WorkflowNode(kind: .filterType, x: 600, y: 260) { $0.kinds = [.raw] }
        let rawOriginal = WorkflowNode(kind: .copy, x: 900, y: 80) { $0.subfolder = "RAW Original" }
        let rawCopy = WorkflowNode(kind: .copy, x: 900, y: 260) { $0.subfolder = "RAW Kopie" }
        let jpegCopy = WorkflowNode(kind: .copy, x: 900, y: 440) { $0.subfolder = "" }
        let verify = WorkflowNode(kind: .verify, x: 1180, y: 260)
        let ai = WorkflowNode(kind: .aiTags, x: 1460, y: 260)
        let rating = WorkflowNode(kind: .aiRating, x: 1740, y: 260)
        let meta = WorkflowNode(kind: .metadata, x: 2020, y: 260)
        let good = WorkflowNode(kind: .filterRating, x: 2300, y: 260) { $0.minStars = 3 }
        let photos = WorkflowNode(kind: .photosImport, x: 2580, y: 200)
        let sound = WorkflowNode(kind: .playSound, x: 2880, y: 160)
        let eject = WorkflowNode(kind: .ejectCard, x: 2880, y: 340)

        return Workflow(
            name: "Reise-Album · KI + Fotos",
            symbol: "airplane.departure",
            nodes: [source, album, isRaw, rawOriginal, rawCopy, jpegCopy, verify, ai, rating, meta, good, photos, sound, eject],
            connections: [
                Connection(from: source.id, fromPort: 0, to: album.id),
                Connection(from: album.id, fromPort: 0, to: isRaw.id),
                Connection(from: isRaw.id, fromPort: 0, to: rawOriginal.id),
                Connection(from: isRaw.id, fromPort: 0, to: rawCopy.id),
                Connection(from: isRaw.id, fromPort: 1, to: jpegCopy.id),
                Connection(from: rawOriginal.id, fromPort: 0, to: verify.id),
                Connection(from: rawCopy.id, fromPort: 0, to: verify.id),
                Connection(from: jpegCopy.id, fromPort: 0, to: verify.id),
                Connection(from: verify.id, fromPort: 0, to: ai.id),
                Connection(from: ai.id, fromPort: 0, to: rating.id),
                Connection(from: rating.id, fromPort: 0, to: meta.id),
                Connection(from: meta.id, fromPort: 0, to: good.id),
                Connection(from: good.id, fromPort: 0, to: photos.id),
                Connection(from: good.id, fromPort: 1, to: sound.id),
                Connection(from: good.id, fromPort: 1, to: eject.id),
                Connection(from: photos.id, fromPort: 0, to: sound.id),
                Connection(from: photos.id, fromPort: 0, to: eject.id)
            ]
        )
    }

    static var quickBackup: Workflow {
        let source = WorkflowNode(kind: .source, x: 40, y: 200)
        let fresh = WorkflowNode(kind: .filterNew, x: 320, y: 200)
        let byDate = WorkflowNode(kind: .dateFolders, x: 600, y: 160)
        let copy = WorkflowNode(kind: .copy, x: 880, y: 160)
        let verify = WorkflowNode(kind: .verify, x: 1160, y: 160)
        let sound = WorkflowNode(kind: .playSound, x: 1440, y: 160) { $0.soundName = "Hero" }
        return Workflow(
            name: "Schnell-Backup nach Datum",
            symbol: "externaldrive.badge.timemachine",
            nodes: [source, fresh, byDate, copy, verify, sound],
            connections: [
                Connection(from: source.id, fromPort: 0, to: fresh.id),
                Connection(from: fresh.id, fromPort: 0, to: byDate.id),
                Connection(from: byDate.id, fromPort: 0, to: copy.id),
                Connection(from: copy.id, fromPort: 0, to: verify.id),
                Connection(from: verify.id, fromPort: 0, to: sound.id)
            ]
        )
    }

    static var favorites: Workflow {
        let source = WorkflowNode(kind: .source, x: 40, y: 200)
        let flagged = WorkflowNode(kind: .filterFlagged, x: 320, y: 200)
        let jpeg = WorkflowNode(kind: .filterType, x: 600, y: 200) { $0.kinds = [.jpeg, .heif] }
        let rename = WorkflowNode(kind: .rename, x: 880, y: 160) { $0.renamePattern = "{datum}_Favorit_{nr}" }
        let copy = WorkflowNode(kind: .copy, x: 1160, y: 160) { $0.subfolder = "Favoriten {datum}" }
        let tag = WorkflowNode(kind: .finderTag, x: 1440, y: 160) { $0.tagName = "Favorit" }
        let finder = WorkflowNode(kind: .openFinder, x: 1720, y: 160)
        return Workflow(
            name: "Favoriten exportieren",
            symbol: "star.square.on.square",
            nodes: [source, flagged, jpeg, rename, copy, tag, finder],
            connections: [
                Connection(from: source.id, fromPort: 0, to: flagged.id),
                Connection(from: flagged.id, fromPort: 0, to: jpeg.id),
                Connection(from: jpeg.id, fromPort: 0, to: rename.id),
                Connection(from: rename.id, fromPort: 0, to: copy.id),
                Connection(from: copy.id, fromPort: 0, to: tag.id),
                Connection(from: tag.id, fromPort: 0, to: finder.id)
            ]
        )
    }

    static func empty(named name: String) -> Workflow {
        Workflow(name: name, nodes: [WorkflowNode(kind: .source, x: 60, y: 200)])
    }
}
