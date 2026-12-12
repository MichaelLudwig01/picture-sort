import AppKit
import Observation

/// Ein Laufwerk oder Ordner, aus dem importiert werden kann.
struct SourceVolume: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let isVolume: Bool
    let isEjectable: Bool
    let hasDCIM: Bool
    let capacity: Int64?
    let available: Int64?

    var id: URL { url }

    var symbol: String {
        if !isVolume { return "folder.fill" }
        return hasDCIM ? "sdcard.fill" : "externaldrive.fill"
    }

    static func folder(_ url: URL) -> SourceVolume {
        SourceVolume(
            url: url,
            name: url.lastPathComponent,
            isVolume: false,
            isEjectable: false,
            hasDCIM: FileManager.default.fileExists(atPath: url.appendingPathComponent("DCIM").path),
            capacity: nil,
            available: nil
        )
    }
}

/// Beobachtet eingesteckte Karten und Laufwerke.
@MainActor
@Observable
final class VolumeMonitor {
    private(set) var volumes: [SourceVolume] = []

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                    self?.onChange?()
                }
            }
            observers.append(token)
        }
    }

    func refresh() {
        let keys: [URLResourceKey] = [
            .volumeNameKey, .volumeIsRemovableKey, .volumeIsEjectableKey,
            .volumeIsInternalKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey
        ]
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) ?? []

        var result: [SourceVolume] = []
        for url in urls where url.path != "/" {
            let values = try? url.resourceValues(forKeys: Set(keys))
            let removable = values?.volumeIsRemovable ?? false
            let ejectable = values?.volumeIsEjectable ?? false
            let internalDisk = values?.volumeIsInternal ?? false
            let hasDCIM = FileManager.default.fileExists(atPath: url.appendingPathComponent("DCIM").path)
            // Nur externe Medien anzeigen (Karten, USB-Platten), keine Systemvolumes.
            guard removable || ejectable || hasDCIM || !internalDisk else { continue }
            if url.path.hasPrefix("/System") { continue }
            result.append(SourceVolume(
                url: url,
                name: values?.volumeName ?? url.lastPathComponent,
                isVolume: true,
                isEjectable: ejectable || removable,
                hasDCIM: hasDCIM,
                capacity: values?.volumeTotalCapacity.map(Int64.init),
                available: values?.volumeAvailableCapacity.map(Int64.init)
            ))
        }
        // Karten zuerst, dann Festplatten
        volumes = result.sorted {
            if $0.hasDCIM != $1.hasDCIM { return $0.hasDCIM }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}
