import SwiftUI

struct PhotoCell: View {
    let group: PhotoGroup
    let height: CGFloat
    let isSelected: Bool
    let isFlagged: Bool
    var rating: Int? = nil
    let onFlag: () -> Void

    @State private var image: NSImage?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .frame(height: height)
                .frame(maxWidth: .infinity)
                .overlay {
                    if let image {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            Rectangle().fill(.quaternary)
                            Image(systemName: group.previewFile?.kind.symbol ?? "photo")
                                .font(.title)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .clipShape(.rect(cornerRadius: 14))
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 3) {
                        ForEach(FileKind.allCases.filter { group.kinds.contains($0) }) { kind in
                            KindBadge(kind: kind)
                        }
                    }
                    .padding(7)
                }
                .overlay(alignment: .topLeading) {
                    if let rating {
                        StarBadge(stars: rating)
                            .padding(7)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if hovering || isFlagged {
                        Button(action: onFlag) {
                            Image(systemName: isFlagged ? "star.fill" : "star")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(isFlagged ? .yellow : .white)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .padding(6)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(isSelected ? Color.accentColor : .white.opacity(0.08), lineWidth: isSelected ? 3 : 1)
                }
                .shadow(color: .black.opacity(isSelected ? 0.25 : 0.12), radius: isSelected ? 10 : 4, y: 2)
                .scaleEffect(hovering ? 1.015 : 1)

            VStack(alignment: .leading, spacing: 1) {
                Text(group.baseName)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Text(group.metadata?.exposureLine.isEmpty == false ? group.metadata!.exposureLine : Format.bytes(group.totalSize))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .contentShape(.rect)
        .onHover { inside in
            withAnimation(.snappy(duration: 0.18)) { hovering = inside }
        }
        .task(id: group.previewFile?.url) {
            guard let url = group.previewFile?.url else { return }
            if let cached = ThumbnailCache.shared.cached(for: url, maxPixel: 480) {
                image = cached
                return
            }
            image = await ThumbnailCache.shared.thumbnail(for: url, maxPixel: 480)
        }
    }
}

/// Kleine Sterne auf dem Vorschaubild.
struct StarBadge: View {
    let stars: Int

    var body: some View {
        HStack(spacing: 1) {
            ForEach(1...5, id: \.self) { i in
                Image(systemName: i <= stars ? "star.fill" : "star")
                    .foregroundStyle(i <= stars ? Color.yellow : Color.white.opacity(0.5))
            }
        }
        .font(.system(size: 8, weight: .bold))
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .glassEffect(.regular, in: .capsule)
        .help("\(stars) von 5 Sternen")
    }
}
