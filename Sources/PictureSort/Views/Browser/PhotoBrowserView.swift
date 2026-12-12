import SwiftUI

struct PhotoBrowserView: View {
    @Environment(AppModel.self) private var model
    @State private var showInspector = true

    var body: some View {
        @Bindable var model = model
        content
            .background(AuroraBackground().opacity(0.6))
            .inspector(isPresented: $showInspector) {
                PhotoInspector()
                    .inspectorColumnWidth(min: 290, ideal: 340, max: 460)
            }
            .searchable(text: $model.searchText, placement: .toolbar, prompt: "Name, Kamera, Objektiv …")
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Button {
                        showInspector.toggle()
                    } label: {
                        Label("Informationen", systemImage: "info.circle")
                    }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.currentSource == nil {
            ContentUnavailableView {
                Label("Keine Karte ausgewählt", systemImage: "sdcard")
            } description: {
                Text("Steck eine SD-Karte ein oder öffne links einen Ordner mit Fotos.")
            } actions: {
                Button("Ordner öffnen …") { model.openFolder() }
                    .buttonStyle(.glass)
            }
        } else if model.isScanning {
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text("Karte wird gelesen …").font(.title3)
            }
            .padding(40)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
        } else if model.groups.isEmpty {
            ContentUnavailableView("Keine Fotos gefunden", systemImage: "photo.badge.exclamationmark",
                                   description: Text("Auf „\(model.currentSource?.name ?? "")“ liegen keine Fotos oder Videos."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    BrowserHeader()
                    PhotoGrid()
                }
                .padding(20)
            }
        }
    }
}

struct BrowserHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let stats = model.stats
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: model.currentSource?.symbol ?? "sdcard.fill")
                    .foregroundStyle(.orange)
                Text(model.currentSource?.name ?? "")
                    .font(.largeTitle.weight(.bold))
                Spacer()
                if model.metadataProgress < 1 {
                    HStack(spacing: 6) {
                        ProgressView(value: model.metadataProgress).frame(width: 80)
                        Text("EXIF wird gelesen").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            GlassEffectContainer(spacing: 8) {
                FlowLayout(spacing: 8) {
                    GlassChip(symbol: "photo.stack", text: "\(stats.motifs) Motive · \(stats.files) Dateien")
                    GlassChip(symbol: "square.on.square", text: "\(stats.pairs) RAW+JPEG", tint: .orange)
                    if stats.videos > 0 {
                        GlassChip(symbol: "video.fill", text: "\(stats.videos) Videos", tint: .pink)
                    }
                    GlassChip(symbol: "internaldrive", text: Format.bytes(stats.bytes), tint: .blue)
                    if let camera = stats.cameras.first {
                        GlassChip(symbol: "camera.fill", text: stats.cameras.count > 1 ? "\(camera) +\(stats.cameras.count - 1)" : camera, tint: .purple)
                    }
                    if let first = stats.firstDate, let last = stats.lastDate {
                        let range = Calendar.current.isDate(first, inSameDayAs: last)
                            ? Format.shortDate.string(from: first)
                            : "\(Format.shortDate.string(from: first)) – \(Format.shortDate.string(from: last))"
                        GlassChip(symbol: "calendar", text: range, tint: .teal)
                    }
                    if !model.flagged.isEmpty {
                        GlassChip(symbol: "star.fill", text: "\(model.flagged.count) Favoriten", tint: .yellow)
                    }
                }
            }

            HStack(spacing: 16) {
                Picker("Filter", selection: $model.browserFilter) {
                    ForEach(BrowserFilter.allCases) { f in Text(f.title).tag(f) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 560)

                Picker("Sterne", selection: $model.minStars) {
                    Text("Alle Sterne").tag(0)
                    ForEach((2...5).reversed(), id: \.self) { n in
                        Text(String(repeating: "★", count: n) + (n < 5 ? " und besser" : "")).tag(n)
                    }
                }
                .labelsHidden()
                .frame(width: 160)
                .disabled(model.ratings.isEmpty)
                .help(model.ratings.isEmpty ? "Erst „Bewerten“ klicken" : "Nur Motive ab dieser Bewertung zeigen")

                Button {
                    model.rateAll()
                } label: {
                    if let progress = model.ratingProgress {
                        HStack(spacing: 6) {
                            ProgressView(value: progress).progressViewStyle(.circular).controlSize(.small)
                            Text("Bewerte … \(Int(progress * 100)) %").monospacedDigit()
                        }
                    } else {
                        Label(model.ratings.isEmpty ? "Bewerten" : "Bewertet (\(model.ratings.count))", systemImage: "star.leadinghalf.filled")
                    }
                }
                .buttonStyle(.glass)
                .help(model.ratingProgress == nil
                      ? "Alle Motive lokal mit 1–5 Sternen bewerten (Schärfe, Belichtung, Bildwirkung, Augen)"
                      : "Klicken zum Abbrechen")

                Spacer()
                Image(systemName: "photo").font(.caption).foregroundStyle(.secondary)
                Slider(value: $model.thumbnailSize, in: 110...320)
                    .frame(width: 140)
                Image(systemName: "photo").font(.title3).foregroundStyle(.secondary)
            }
        }
    }
}

struct PhotoGrid: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let size = model.thumbnailSize
        let columns = [GridItem(.adaptive(minimum: size, maximum: size * 1.35), spacing: 14)]
        LazyVGrid(columns: columns, alignment: .leading, spacing: 14, pinnedViews: [.sectionHeaders]) {
            ForEach(model.daySections) { section in
                Section {
                    ForEach(section.groups) { group in
                        PhotoCell(
                            group: group,
                            height: size * 0.72,
                            isSelected: model.selectedGroupID == group.id,
                            isFlagged: model.flagged.contains(group.id),
                            rating: model.ratings[group.id]?.stars,
                            onFlag: { model.toggleFlag(group.id) }
                        )
                        .onTapGesture { model.selectedGroupID = group.id }
                        .contextMenu {
                            Button(model.flagged.contains(group.id) ? "Favorit entfernen" : "Als Favorit markieren",
                                   systemImage: "star") { model.toggleFlag(group.id) }
                            Button("Im Finder zeigen", systemImage: "folder") {
                                NSWorkspace.shared.activateFileViewerSelecting(group.files.map(\.url))
                            }
                        }
                    }
                } header: {
                    DayHeader(day: section.day, count: section.groups.count) {
                        for g in section.groups { model.flagged.insert(g.id) }
                    }
                }
            }
        }
        if model.daySections.isEmpty {
            ContentUnavailableView("Nichts passt zum Filter", systemImage: "line.3.horizontal.decrease.circle")
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
        }
    }
}

struct DayHeader: View {
    let day: Date
    let count: Int
    let onFlagAll: () -> Void

    var body: some View {
        HStack {
            Text(Format.dayFormatter.string(from: day))
                .font(.headline)
            Text("\(count)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Alle ★", action: onFlagAll)
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Alle Motive dieses Tages als Favorit markieren")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .padding(.vertical, 4)
    }
}
