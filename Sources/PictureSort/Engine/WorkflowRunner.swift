import AppKit

/// Führt einen Workflow aus. Jede Datei fließt als `ImportItem` von Baustein zu Baustein.
/// Im Probelauf (`dryRun`) wird nichts geschrieben, aber alles genau so geplant.
final class WorkflowRunner {
    typealias EventSink = @Sendable (EngineEvent) async -> Void

    private let workflow: Workflow
    private let groups: [PhotoGroup]
    private let options: RunOptions
    private let emit: EventSink
    private var report: RunReport
    private let fm = FileManager.default
    private let started = Date()

    private var metadataCache: [String: PhotoMetadata] = [:]
    private var sourceHashes: [String: String] = [:]
    private var aiCache: [String: AITagResult] = [:]
    private var ratingCache: [String: PhotoRating] = [:]
    private var createdDirectories: Set<String> = []
    private var claimedDestinations: Set<String> = []
    private var albumRootSet: Set<URL> = []
    private var unitsDone = 0

    init(workflow: Workflow, groups: [PhotoGroup], options: RunOptions, events: @escaping EventSink) {
        self.workflow = workflow
        self.groups = groups
        self.options = options
        self.emit = events
        self.report = RunReport(dryRun: options.dryRun)
    }

    static func execute(workflow: Workflow, groups: [PhotoGroup], options: RunOptions, events: @escaping EventSink) async -> RunReport {
        let runner = WorkflowRunner(workflow: workflow, groups: groups, options: options, events: events)
        return await runner.run()
    }

    // MARK: - Ablauf

    private func run() async -> RunReport {
        guard let order = workflow.topologicalOrder() else {
            report.errors.append("Der Workflow enthält eine Schleife.")
            await log(.error, "Der Workflow enthält eine Schleife.")
            return report
        }

        await log(.info, options.dryRun ? "Probelauf gestartet – es wird nichts kopiert." : "Import gestartet.")
        var inbox: [UUID: [ImportItem]] = [:]
        let connections = workflow.validConnections

        for node in order where !node.kind.isFinisher {
            if Task.isCancelled { report.cancelled = true; break }
            let input: [ImportItem]
            if node.kind == .source {
                input = makeSourceItems()
            } else {
                input = dedupe(inbox[node.id] ?? [])
            }
            if input.isEmpty && node.kind != .source { continue }

            let outputs = await process(node, input)
            for c in connections where c.from == node.id && c.fromPort < outputs.count {
                inbox[c.to, default: []].append(contentsOf: outputs[c.fromPort])
            }
        }

        if !report.cancelled {
            for node in order where node.kind.isFinisher {
                if Task.isCancelled { report.cancelled = true; break }
                let items = inbox[node.id] ?? []
                guard !items.isEmpty else {
                    await log(.info, "\(node.kind.title): nicht ausgelöst (keine Dateien angekommen).")
                    continue
                }
                await finish(node, items)
            }
        }

        if !options.dryRun && report.copied > 0 {
            ImportHistory.shared.save()
        }
        report.albumRoots = Array(albumRootSet).sorted { $0.path < $1.path }
        report.units = unitsDone
        report.duration = Date().timeIntervalSince(started)
        if report.cancelled {
            await log(.warning, "Abgebrochen.")
        } else {
            await log(report.hasErrors ? .warning : .success,
                      options.dryRun ? "Probelauf fertig." : "Fertig in \(Int(report.duration)) s.")
        }
        await emit(.progress(1, "Fertig"))
        return report
    }

    private func makeSourceItems() -> [ImportItem] {
        groups.flatMap { group in
            group.files.map { file in
                ImportItem(
                    file: file,
                    groupID: group.id,
                    metadataURL: group.metadataFile?.url,
                    metadata: group.metadata,
                    flagged: options.flagged.contains(group.id),
                    targetBaseName: file.baseName
                )
            }
        }
    }

    private func dedupe(_ items: [ImportItem]) -> [ImportItem] {
        var seen: Set<String> = []
        return items.filter { seen.insert($0.dedupeKey).inserted }
    }

    // MARK: - Bausteine

    private func process(_ node: WorkflowNode, _ items: [ImportItem]) async -> [[ImportItem]] {
        let c = node.config
        switch node.kind {
        case .source:
            await log(.info, "Karte: \(items.count) Dateien in \(groups.count) Motiven.")
            return [items]

        case .album:
            let input = options.albums[node.id]
            let name = TemplateRenderer.sanitize(input?.name ?? TemplateRenderer.render(c.albumName, date: earliestDate(items)))
            let location = input?.location ?? c.albumLocation
            guard !location.isEmpty, !name.isEmpty else {
                report.errors.append("Album: kein Name oder Speicherort.")
                return [[]]
            }
            let base = URL(fileURLWithPath: location, isDirectory: true)
            let root = base.appendingPathComponent(name, isDirectory: true)
            albumRootSet.insert(root)
            await log(.info, "Album „\(name)“ → \(root.path)")
            return [items.map {
                var item = $0
                item.albumBase = base
                item.albumRoot = root
                item.albumName = name
                return item
            }]

        case .filterType:
            return await split(node, items) { c.kinds.contains($0.file.kind) }

        case .filterDate:
            let filled = await withMetadata(items)
            let calendar = Calendar.current
            return await split(node, filled) { item in
                switch c.dateMode {
                case .today:
                    return calendar.isDateInToday(item.date)
                case .lastDays:
                    let start = calendar.date(byAdding: .day, value: -max(c.lastDays, 1), to: Date()) ?? .distantPast
                    return item.date >= start
                case .range:
                    let from = calendar.startOfDay(for: c.fromDate)
                    let to = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: c.toDate)) ?? c.toDate
                    return item.date >= from && item.date < to
                }
            }

        case .filterCamera:
            let filled = await withMetadata(items)
            let needle = c.cameraContains.trimmingCharacters(in: .whitespaces)
            return await split(node, filled) { item in
                needle.isEmpty || (item.metadata?.camera ?? "").localizedCaseInsensitiveContains(needle)
            }

        case .filterFlagged:
            return await split(node, items) { $0.flagged }

        case .filterNew:
            return await split(node, items) { !ImportHistory.shared.contains($0.file) }

        case .filterRating:
            let rated = await ensureRatings(items, weights: .balanced, computeInDryRun: false)
            let unknown = rated.filter { $0.annotations.rating == nil && $0.file.kind.isImage }.count
            if options.dryRun && unknown > 0 {
                await log(.info, "Mindestens Sterne: \(unknown) Dateien noch unbewertet – im Probelauf zählen sie als Treffer.")
            }
            return await split(node, rated) { item in
                guard let stars = item.annotations.rating else { return !item.file.kind.isImage || self.options.dryRun }
                return stars >= c.minStars
            }

        case .rename:
            let filled = await withMetadata(items)
            // Nummer pro Motiv, damit RAW und JPEG denselben Namen behalten.
            var numbers: [String: Int] = [:]
            for item in filled.sorted(by: { $0.date < $1.date }) where numbers[item.groupID] == nil {
                numbers[item.groupID] = numbers.count + 1
            }
            let renamed = filled.map { item -> ImportItem in
                var out = item
                let name = TemplateRenderer.render(
                    c.renamePattern,
                    date: item.date,
                    name: item.file.baseName,
                    camera: item.metadata?.camera,
                    album: item.albumName,
                    counter: numbers[item.groupID]
                )
                let clean = TemplateRenderer.sanitize(name)
                out.targetBaseName = clean.isEmpty ? item.file.baseName : clean
                return out
            }
            await log(.info, "Umbenennen: \(renamed.count) Dateien, z. B. \(renamed.first.map { $0.targetBaseName + "." + $0.file.ext } ?? "–")")
            return [renamed]

        case .dateFolders:
            let filled = await withMetadata(items)
            return [filled.map { item in
                var out = item
                out.extraPath += TemplateRenderer.pathComponents(TemplateRenderer.format(item.date, c.dateFolderFormat))
                return out
            }]

        case .metadata:
            return [await writeMetadata(node, items)]

        case .aiTags:
            return [await aiTag(node, items)]

        case .aiRating:
            return [await aiRate(node, items)]

        case .copy:
            var copied: [ImportItem] = []
            for item in items {
                if Task.isCancelled { report.cancelled = true; break }
                if let out = await copy(item, node: node) { copied.append(out) }
            }
            let target = c.subfolder.isEmpty ? "Album-Hauptordner" : c.subfolder
            await log(.success, "Kopieren → \(target): \(copied.count) von \(items.count) Dateien.")
            return [copied]

        case .verify:
            var ok: [ImportItem] = []
            var bad: [ImportItem] = []
            for item in items {
                if Task.isCancelled { report.cancelled = true; break }
                if await verify(item) { ok.append(item) } else { bad.append(item) }
            }
            report.verifiedOK += ok.count
            report.verifyFailed += bad.count
            if bad.isEmpty {
                await log(.success, "Prüfsummen: alle \(ok.count) Kopien identisch.")
            } else {
                await log(.error, "Prüfsummen: \(bad.count) Kopien weichen ab!")
            }
            return [ok, bad]

        case .finderTag:
            var count = 0
            for item in items {
                guard let dest = item.destination else { continue }
                if options.dryRun { count += 1; continue }
                do {
                    var tags = (try? dest.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
                    if !tags.contains(c.tagName) { tags.append(c.tagName) }
                    try (dest as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
                    count += 1
                } catch {
                    report.errors.append("Tag für \(dest.lastPathComponent): \(error.localizedDescription)")
                }
            }
            report.tagged += count
            await log(.info, "Finder-Tag „\(c.tagName)“ an \(count) Dateien.")
            return [items]

        case .photosImport:
            await importToPhotos(node, items)
            return [items]

        case .playSound, .openFinder, .ejectCard:
            return [items]
        }
    }

    private func split(_ node: WorkflowNode, _ items: [ImportItem], _ predicate: (ImportItem) -> Bool) async -> [[ImportItem]] {
        var hit: [ImportItem] = []
        var rest: [ImportItem] = []
        for item in items {
            if predicate(item) { hit.append(item) } else { rest.append(item) }
        }
        await log(.info, "\(node.kind.title) (\(node.summary)): \(hit.count) Treffer, \(rest.count) Rest.")
        return [hit, rest]
    }

    private func earliestDate(_ items: [ImportItem]) -> Date {
        items.map(\.date).min() ?? Date()
    }

    private func withMetadata(_ items: [ImportItem]) async -> [ImportItem] {
        var result: [ImportItem] = []
        result.reserveCapacity(items.count)
        for item in items {
            var out = item
            if out.metadata == nil, let url = item.metadataURL {
                if let cached = metadataCache[item.groupID] {
                    out.metadata = cached
                } else if let read = MetadataReader.read(url: url) {
                    metadataCache[item.groupID] = read
                    out.metadata = read
                }
            }
            result.append(out)
        }
        return result
    }

    // MARK: Kopieren

    private func copy(_ item: ImportItem, node: WorkflowNode) async -> ImportItem? {
        let c = node.config
        let base: URL
        let locationKey: String
        if let root = item.albumRoot, let albumBase = item.albumBase {
            base = root
            locationKey = albumBase.path
        } else if !c.copyLocation.isEmpty {
            base = URL(fileURLWithPath: c.copyLocation, isDirectory: true)
            locationKey = c.copyLocation
        } else {
            report.failed += 1
            report.errors.append("\(item.file.name): Kopieren hat kein Ziel (Album davor schalten oder Zielordner wählen).")
            return nil
        }

        var directory = base
        let sub = TemplateRenderer.render(
            c.subfolder, date: item.date, name: item.file.baseName,
            camera: item.metadata?.camera, album: item.albumName
        )
        for part in TemplateRenderer.pathComponents(sub) + item.extraPath {
            directory.appendPathComponent(part, isDirectory: true)
        }
        if item.albumRoot == nil {
            albumRootSet.insert(base)
        }

        let fileName = item.file.ext.isEmpty ? item.targetBaseName : "\(item.targetBaseName).\(item.file.ext)"
        var destination = directory.appendingPathComponent(fileName)
        var overwrite = false

        if claimedDestinations.contains(destination.path) {
            destination = uniqueURL(for: destination)
        } else if fm.fileExists(atPath: destination.path) {
            switch c.conflict {
            case .skipIdentical:
                let existingSize = (try? destination.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
                if existingSize == item.file.size {
                    report.skipped += 1
                    claimedDestinations.insert(destination.path)
                    var out = item
                    out.destination = destination
                    await tick("Übersprungen: \(fileName)")
                    return out
                }
                destination = uniqueURL(for: destination)
            case .rename:
                destination = uniqueURL(for: destination)
            case .overwrite:
                overwrite = true
            }
        }
        claimedDestinations.insert(destination.path)

        if !options.dryRun {
            do {
                if !createdDirectories.contains(directory.path) {
                    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
                    createdDirectories.insert(directory.path)
                }
                if overwrite { try? fm.removeItem(at: destination) }
                try fm.copyItem(at: item.file.url, to: destination)
                ImportHistory.shared.record(item.file)
            } catch {
                report.failed += 1
                report.errors.append("\(item.file.name): \(error.localizedDescription)")
                await log(.error, "Fehler bei \(item.file.name): \(error.localizedDescription)")
                await tick("Fehler: \(fileName)")
                return nil
            }
        }

        report.copied += 1
        report.bytes += item.file.size
        report.bytesByLocation[locationKey, default: 0] += item.file.size
        var summary = report.folders[directory.path] ?? FolderSummary(path: directory.path, files: 0, bytes: 0)
        summary.files += 1
        summary.bytes += item.file.size
        report.folders[directory.path] = summary

        var out = item
        out.destination = destination
        await tick("\(options.dryRun ? "Plane" : "Kopiere") \(fileName)")
        return out
    }

    private func uniqueURL(for url: URL) -> URL {
        let dir = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let name = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
            let candidate = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) && !claimedDestinations.contains(candidate.path) {
                return candidate
            }
            n += 1
        }
    }

    // MARK: Prüfen

    private func verify(_ item: ImportItem) async -> Bool {
        guard let destination = item.destination else { return false }
        if options.dryRun {
            await tick("Prüfe \(destination.lastPathComponent)")
            return true
        }
        let sourcePath = item.file.url.path
        let sourceHash: String?
        if let cached = sourceHashes[sourcePath] {
            sourceHash = cached
        } else {
            sourceHash = FileHasher.sha256(item.file.url)
            if let sourceHash { sourceHashes[sourcePath] = sourceHash }
        }
        let destinationHash = FileHasher.sha256(destination)
        await tick("Prüfe \(destination.lastPathComponent)")
        let ok = sourceHash != nil && sourceHash == destinationHash
        if !ok {
            report.errors.append("Prüfsumme weicht ab: \(destination.path)")
        }
        return ok
    }

    // MARK: KI

    private func aiTag(_ node: WorkflowNode, _ items: [ImportItem]) async -> [ImportItem] {
        let c = node.config
        let filled = await withMetadata(items)
        let useLLM = c.aiUseLanguageModel && AITagger.languageModelAvailable
        if c.aiUseLanguageModel && !useLLM {
            await log(.warning, "Apple Intelligence nicht verfügbar – nutze nur Vision-Stichwörter.")
        }
        if options.dryRun {
            let motifs = Set(filled.map(\.groupID)).count
            await log(.info, "KI-Stichwörter: würde \(motifs) Motive analysieren.")
            return filled
        }

        var result: [ImportItem] = []
        var analysed = 0
        for item in filled {
            if Task.isCancelled { report.cancelled = true; break }
            var out = item
            if aiCache[item.groupID] == nil, item.file.kind.isImage {
                let imageURL = item.metadataURL ?? item.file.url
                var context: [String] = []
                if let camera = item.metadata?.camera { context.append("Kamera \(camera)") }
                context.append("Aufnahme am \(Format.shortDate.string(from: item.date))")
                if let album = item.albumName { context.append("Album „\(album)“") }
                if let tags = await AITagger.tags(
                    for: imageURL,
                    context: context.joined(separator: ", "),
                    maxKeywords: c.aiMaxKeywords,
                    useLanguageModel: useLLM
                ) {
                    aiCache[item.groupID] = tags
                    analysed += 1
                    await emit(.progress(min(Double(analysed) / Double(max(Set(filled.map(\.groupID)).count, 1)), 1),
                                         "KI analysiert \(item.file.baseName) …"))
                }
            }
            if let tags = aiCache[item.groupID] {
                var a = Annotations()
                a.keywords = tags.keywords + (tags.category.isEmpty ? [] : [tags.category])
                a.caption = tags.caption
                a.category = tags.category
                out.annotations.merge(a)
            }
            result.append(out)
        }
        report.aiTagged += analysed
        await log(.success, "KI-Stichwörter für \(analysed) Motive erzeugt.")
        return result
    }

    // MARK: Bewertung

    /// Bewertet alle Motive (einmal pro Motiv) und hängt die Sterne an die Items.
    /// Im Probelauf werden nur bereits bekannte Bewertungen (z. B. aus der Foto-Ansicht) verwendet.
    private func ensureRatings(_ items: [ImportItem], weights: RatingWeights, computeInDryRun: Bool) async -> [ImportItem] {
        let motifs = Set(items.filter { $0.file.kind.isImage && $0.annotations.rating == nil }.map(\.groupID))
        var done = 0
        var result: [ImportItem] = []
        result.reserveCapacity(items.count)
        for item in items {
            if Task.isCancelled { report.cancelled = true; break }
            var out = item
            if out.annotations.rating == nil, item.file.kind.isImage {
                let url = item.metadataURL ?? item.file.url
                if ratingCache[item.groupID] == nil {
                    let rating: PhotoRating?
                    if options.dryRun && !computeInDryRun {
                        rating = ImageRater.cachedRating(url: url, weights: weights)
                    } else {
                        rating = await Task.detached(priority: .userInitiated) { ImageRater.rate(url: url, weights: weights) }.value
                        done += 1
                        await emit(.progress(min(Double(done) / Double(max(motifs.count, 1)), 1), "Bewerte \(item.file.baseName) …"))
                    }
                    if let rating { ratingCache[item.groupID] = rating }
                }
                if let rating = ratingCache[item.groupID] {
                    out.annotations.rating = rating.stars
                }
            }
            result.append(out)
        }
        return result
    }

    private func aiRate(_ node: WorkflowNode, _ items: [ImportItem]) async -> [ImportItem] {
        let c = node.config
        let filled = await withMetadata(items)
        if options.dryRun {
            let motifs = Set(filled.filter { $0.file.kind.isImage }.map(\.groupID)).count
            await log(.info, "KI-Bewertung: würde \(motifs) Motive mit 1–5 Sternen bewerten.")
        }
        var result = await ensureRatings(filled, weights: c.ratingWeights, computeInDryRun: false)
        if report.cancelled { return result }

        var distribution = [Int](repeating: 0, count: 6)
        var counted: Set<String> = []
        for i in result.indices {
            let item = result[i]
            guard let rating = ratingCache[item.groupID], item.file.kind.isImage else { continue }
            if counted.insert(item.groupID).inserted { distribution[rating.stars] += 1 }
            if c.ratingReasonsAsKeywords {
                var a = Annotations()
                a.keywords = rating.reasons
                result[i].annotations.merge(a)
            }
            if c.ratingFavoriteInPhotos && rating.stars == 5 {
                result[i].annotations.photosFavorite = true
            }
        }
        report.rated += counted.count
        if !counted.isEmpty {
            let summary = (1...5).reversed().filter { distribution[$0] > 0 }
                .map { "\(String(repeating: "★", count: $0)) \(distribution[$0])" }
                .joined(separator: " · ")
            await log(.success, "KI-Bewertung: \(counted.count) Motive – \(summary)")
        }

        // Steht der Baustein hinter „Kopieren“ und folgt kein „Metadaten schreiben“, schreibt er selbst.
        guard c.ratingWriteMetadata, !options.dryRun, !hasDownstream(node, kind: .metadata) else { return result }
        var written = 0
        var writtenSidecars: Set<String> = []
        for item in result {
            guard let destination = item.destination, item.annotations.rating != nil else { continue }
            let sidecarKey = destination.deletingPathExtension().path
            if (item.file.kind == .raw || item.file.kind == .video), !writtenSidecars.insert(sidecarKey).inserted { continue }
            do {
                try MetadataWriter.write(item.annotations, to: destination, kind: item.file.kind,
                                         hasOwnGPS: item.metadata?.hasLocation ?? false)
                written += 1
            } catch {
                report.errors.append(error.localizedDescription)
            }
        }
        if written > 0 {
            report.metadataWritten += written
            await log(.info, "Sterne in \(written) Dateien geschrieben.")
        }
        return result
    }

    private func hasDownstream(_ node: WorkflowNode, kind: NodeKind) -> Bool {
        var stack = [node.id]
        var seen: Set<UUID> = []
        while let current = stack.popLast() {
            for c in workflow.validConnections where c.from == current {
                if workflow.node(c.to)?.kind == kind { return true }
                if seen.insert(c.to).inserted { stack.append(c.to) }
            }
        }
        return false
    }

    // MARK: Metadaten

    private func writeMetadata(_ node: WorkflowNode, _ items: [ImportItem]) async -> [ImportItem] {
        let c = node.config
        var base = Annotations()
        base.place = c.metaPlace
        base.country = c.metaCountry
        base.keywords = Annotations.keywords(from: c.metaKeywords)
        base.caption = c.metaDescription
        base.creator = c.metaCreator
        if let runInput = options.metadata[node.id] { base.merge(runInput) }

        if c.geocodePlace, base.latitude == nil, !base.place.isEmpty {
            let query = [base.place, base.country].filter { !$0.isEmpty }.joined(separator: ", ")
            if let coordinate = await PlaceGeocoder.coordinate(for: query) {
                base.latitude = coordinate.latitude
                base.longitude = coordinate.longitude
                await log(.info, "Ort „\(query)“ gefunden: \(String(format: "%.4f, %.4f", coordinate.latitude, coordinate.longitude))")
            } else {
                await log(.warning, "Ort „\(query)“ konnte nicht in Koordinaten umgewandelt werden.")
            }
        }

        let filled = await withMetadata(items)
        var result: [ImportItem] = []
        var written = 0
        var writtenSidecars: Set<String> = []
        for item in filled {
            var out = item
            var combined = item.annotations
            // Eigene Angaben ergänzen die KI – die Beschreibung des Nutzers gewinnt.
            let userCaption = base.caption
            combined.merge(base)
            if !userCaption.isEmpty { combined.caption = userCaption }
            out.annotations = combined

            guard let destination = item.destination else {
                result.append(out)
                continue
            }
            if combined.isEmpty { result.append(out); continue }
            if options.dryRun {
                written += 1
            } else {
                let sidecarKey = destination.deletingPathExtension().path
                if (item.file.kind == .raw || item.file.kind == .video), writtenSidecars.contains(sidecarKey) {
                    result.append(out); continue
                }
                do {
                    try MetadataWriter.write(combined, to: destination, kind: item.file.kind,
                                             hasOwnGPS: item.metadata?.hasLocation ?? false)
                    written += 1
                    writtenSidecars.insert(sidecarKey)
                } catch {
                    report.errors.append(error.localizedDescription)
                }
            }
            result.append(out)
        }
        let withoutDestination = filled.filter { $0.destination == nil }.count
        if withoutDestination > 0 {
            await log(.warning, "Metadaten: \(withoutDestination) Dateien noch nicht kopiert – nur vorgemerkt (Baustein hinter „Kopieren“ schalten, um sie zu schreiben).")
        }
        report.metadataWritten += written
        await log(.success, "Metadaten in \(written) Dateien \(options.dryRun ? "würden geschrieben" : "geschrieben").")
        return result
    }

    // MARK: Fotos

    private func importToPhotos(_ node: WorkflowNode, _ items: [ImportItem]) async {
        let c = node.config
        // Pro Motiv ein Foto: erstes JPEG/HEIF als Hauptbild, erstes RAW als Alternative.
        var order: [String] = []
        var assets: [String: PhotosImporter.Asset] = [:]
        for item in items {
            let url = item.destination ?? item.file.url
            var asset = assets[item.groupID] ?? PhotosImporter.Asset()
            if assets[item.groupID] == nil { order.append(item.groupID) }
            switch item.file.kind {
            case .jpeg, .heif: if asset.photo == nil { asset.photo = url }
            case .raw: if asset.raw == nil { asset.raw = url }
            case .video: if asset.video == nil { asset.video = url }
            case .sidecar: break
            }
            if item.annotations.photosFavorite { asset.favorite = true }
            if asset.latitude == nil, item.metadata?.hasLocation != true,
               let lat = item.annotations.latitude, let lon = item.annotations.longitude {
                asset.latitude = lat
                asset.longitude = lon
            }
            assets[item.groupID] = asset
        }
        let list = order.compactMap { assets[$0] }.filter { !$0.isEmpty }
        let albumName: String? = c.photosUseAlbum
            ? TemplateRenderer.sanitize(TemplateRenderer.render(c.photosAlbumName, date: earliestDate(items), album: items.first?.albumName))
            : nil

        if options.dryRun {
            await log(.info, "Fotos: würde \(list.count) Fotos importieren\(albumName.map { " in Album „\($0)“" } ?? "").")
            return
        }
        guard await PhotosImporter.authorize() else {
            report.errors.append("Kein Zugriff auf die Fotos-Mediathek (Systemeinstellungen › Datenschutz › Fotos).")
            await log(.error, "Kein Zugriff auf die Fotos-Mediathek.")
            return
        }
        await log(.info, "Importiere \(list.count) Fotos in die Mediathek …")
        let total = list.count
        let sink = emit
        do {
            let count = try await PhotosImporter.importAssets(list, albumName: albumName) { done in
                await sink(.progress(Double(done) / Double(max(total, 1)), "Fotos: \(done) von \(total)"))
            }
            report.photosImported += count
            await log(.success, "\(count) Fotos in der Mediathek\(albumName.map { " (Album „\($0)“)" } ?? "").")
        } catch {
            report.errors.append("Fotos-Import: \(error.localizedDescription)")
            await log(.error, "Fotos-Import fehlgeschlagen: \(error.localizedDescription)")
        }
    }

    // MARK: Abschluss

    private func finish(_ node: WorkflowNode, _ items: [ImportItem]) async {
        let c = node.config
        switch node.kind {
        case .playSound:
            let name = c.soundName
            await MainActor.run {
                if let sound = NSSound(named: NSSound.Name(name)) {
                    _ = sound.play()
                } else {
                    NSSound.beep()
                }
            }
        case .openFinder:
            var targets = albumRootSet
            if targets.isEmpty {
                targets = Set(items.compactMap { $0.destination?.deletingLastPathComponent() })
            }
            if options.dryRun {
                await log(.info, "Würde \(targets.count) Ordner im Finder öffnen.")
                return
            }
            let urls = Array(targets).sorted { $0.path < $1.path }
            await MainActor.run {
                for url in urls { NSWorkspace.shared.open(url) }
            }
        case .ejectCard:
            if c.onlyIfNoErrors && report.hasErrors {
                await log(.warning, "Karte bleibt drin – es gab Fehler.")
                return
            }
            if options.dryRun {
                await log(.info, "Würde die Karte auswerfen.")
                return
            }
            let isVolume = (try? options.sourceRoot.resourceValues(forKeys: [.isVolumeKey]))?.isVolume ?? false
            guard isVolume else {
                await log(.info, "Quelle ist ein Ordner – nichts auszuwerfen.")
                return
            }
            let root = options.sourceRoot
            if SourceUsage.shared.count(for: root) > 1 {
                await log(.warning, "Karte bleibt drin – ein anderer Import liest noch von ihr.")
                return
            }
            do {
                try await MainActor.run {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: root)
                }
                report.ejected = true
                await log(.success, "Karte ausgeworfen. Du kannst sie jetzt herausnehmen.")
            } catch {
                report.errors.append("Auswerfen: \(error.localizedDescription)")
                await log(.error, "Karte konnte nicht ausgeworfen werden: \(error.localizedDescription)")
            }
        default:
            break
        }
    }

    // MARK: Hilfen

    private func tick(_ text: String) async {
        unitsDone += 1
        let total = max(options.expectedUnits, 1)
        let fraction = options.expectedUnits > 0 ? min(Double(unitsDone) / Double(total), 0.99) : 0
        if unitsDone % 3 == 0 || options.expectedUnits < 200 {
            await emit(.progress(fraction, text))
        }
    }

    private func log(_ level: LogEntry.Level, _ text: String) async {
        await emit(.log(LogEntry(level: level, text: text)))
    }
}
