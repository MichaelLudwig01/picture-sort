import SwiftUI
import MapKit

struct PhotoInspector: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let group = model.selectedGroup {
            GroupDetail(group: group, isFlagged: model.flagged.contains(group.id), rating: model.ratings[group.id]) {
                model.toggleFlag(group.id)
            }
            .id(group.id)
        } else {
            ContentUnavailableView("Kein Foto gewählt", systemImage: "photo",
                                   description: Text("Klick ein Motiv an, um Vorschau und Metadaten zu sehen."))
        }
    }
}

private struct GroupDetail: View {
    let group: PhotoGroup
    let isFlagged: Bool
    let rating: PhotoRating?
    let onFlag: () -> Void

    @State private var previewFile: MediaFile?
    @State private var image: NSImage?
    @State private var allRows: [MetadataRow] = []
    @State private var showAll = false
    @State private var liveMetadata: PhotoMetadata?

    private var meta: PhotoMetadata? { group.metadata ?? liveMetadata }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                preview
                header
                if let rating { ratingSection(rating) }
                filesSection
                if let meta { exifSection(meta) }
                if let meta, let lat = meta.latitude, let lon = meta.longitude {
                    mapSection(lat: lat, lon: lon)
                }
                allMetadataSection
            }
            .padding(16)
        }
        .task(id: previewFile?.url ?? group.previewFile?.url) {
            guard let url = (previewFile ?? group.previewFile)?.url else { return }
            image = ThumbnailCache.shared.cached(for: url, maxPixel: 480)
            image = await ThumbnailCache.shared.thumbnail(for: url, maxPixel: 1600) ?? image
        }
        .task {
            if group.metadata == nil, let url = group.metadataFile?.url {
                liveMetadata = await Task.detached { MetadataReader.read(url: url) }.value
            }
        }
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18).fill(.quaternary)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 18))
            } else {
                ProgressView()
            }
        }
        .frame(minHeight: 200)
        .frame(maxHeight: 300)
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(group.baseName).font(.title2.weight(.semibold))
                if let date = meta?.captureDate {
                    Text(Format.dateTime.string(from: date)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(action: onFlag) {
                Image(systemName: isFlagged ? "star.fill" : "star")
                    .foregroundStyle(isFlagged ? .yellow : .primary)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.glass)
            .help("Als Favorit markieren")
        }
    }

    private var filesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Dateien", symbol: "doc.on.doc")
            ForEach(group.sortedFiles) { file in
                Button {
                    previewFile = file
                } label: {
                    HStack {
                        KindBadge(kind: file.kind)
                        Text(file.name).lineLimit(1)
                        Spacer()
                        Text(Format.bytes(file.size)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .glassEffect(
                    (previewFile ?? group.previewFile)?.id == file.id ? Glass.regular.tint(file.kind.color.opacity(0.3)) : Glass.regular,
                    in: .rect(cornerRadius: 10)
                )
            }
            if group.isPair {
                Label("RAW + JPEG-Paar – perfekt für „RAW Original / RAW Kopie“.", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
    }

    private func ratingSection(_ r: PhotoRating) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("KI-Bewertung", symbol: "star.leadinghalf.filled")
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 3) {
                    ForEach(1...5, id: \.self) { i in
                        Image(systemName: i <= r.stars ? "star.fill" : "star")
                            .foregroundStyle(i <= r.stars ? .yellow : .secondary)
                    }
                    Spacer()
                    Text("\(r.stars) von 5").foregroundStyle(.secondary)
                }
                .font(.title3)
                if !r.reasons.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(r.reasons, id: \.self) { reason in
                            Text(reason)
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .glassEffect(.regular, in: .capsule)
                        }
                    }
                }
                let c = r.components
                if let a = c.aesthetics { scoreBar("Bildwirkung", a, .purple) }
                scoreBar("Schärfe", c.sharpness, .blue)
                scoreBar("Belichtung", c.exposure, .orange)
                if let f = c.faceQuality { scoreBar("Gesicht", f, .pink) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.tint(.yellow.opacity(0.08)), in: .rect(cornerRadius: 14))
        }
    }

    private func scoreBar(_ title: String, _ value: Double, _ color: Color) -> some View {
        HStack {
            Text(title).font(.caption).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
            ProgressView(value: value).tint(color)
            Text("\(Int(value * 100))").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 28, alignment: .trailing)
        }
    }

    private func exifSection(_ m: PhotoMetadata) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Aufnahme", symbol: "camera.aperture")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                row("Kamera", m.camera)
                row("Objektiv", m.lens)
                row("Blende", m.apertureText)
                row("Belichtung", m.shutterText)
                row("ISO", m.iso.map(String.init))
                row("Brennweite", m.focalText)
                row("Korrektur", m.exposureBias.map { String(format: "%+.1f EV", $0) })
                row("Blitz", m.flashFired.map { $0 ? "ausgelöst" : "aus" })
                row("Auflösung", m.resolutionText)
                row("Farbprofil", m.profile)
            }
            .font(.callout)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 14))
        }
    }

    @ViewBuilder
    private func row(_ title: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            GridRow {
                Text(title).foregroundStyle(.secondary)
                Text(value).textSelection(.enabled)
            }
        }
    }

    private func mapSection(lat: Double, lon: Double) -> some View {
        let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        return VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Ort", symbol: "mappin.and.ellipse")
            Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 3000, longitudinalMeters: 3000))) {
                Marker(group.baseName, coordinate: coordinate)
            }
            .frame(height: 170)
            .clipShape(.rect(cornerRadius: 14))
            Text(String(format: "%.5f, %.5f", lat, lon))
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    private var allMetadataSection: some View {
        DisclosureGroup(isExpanded: $showAll) {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(allRows) { item in
                    HStack(alignment: .top) {
                        Text(item.key).foregroundStyle(.secondary).frame(width: 150, alignment: .leading)
                        Text(item.value).textSelection(.enabled)
                    }
                    .font(.caption)
                }
            }
            .padding(.top, 6)
        } label: {
            sectionTitle("Alle Metadaten", symbol: "list.bullet.rectangle")
        }
        .onChange(of: showAll) { _, open in
            guard open, allRows.isEmpty, let url = (previewFile ?? group.metadataFile)?.url else { return }
            Task {
                allRows = await Task.detached { MetadataReader.allProperties(url: url) }.value
            }
        }
    }

    private func sectionTitle(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.headline)
    }
}
