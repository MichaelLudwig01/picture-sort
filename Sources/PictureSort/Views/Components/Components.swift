import SwiftUI

extension NodeCategory {
    var color: Color {
        switch self {
        case .source: return .blue
        case .organize: return .indigo
        case .filter: return .orange
        case .transform: return .purple
        case .output: return .green
        case .finish: return .pink
        }
    }
}

extension FileKind {
    var color: Color {
        switch self {
        case .raw: return .orange
        case .jpeg: return .blue
        case .heif: return .teal
        case .video: return .pink
        case .sidecar: return .gray
        }
    }
}

/// Kleines farbiges Etikett „RAW“ / „JPG“.
struct KindBadge: View {
    let kind: FileKind
    var body: some View {
        Text(kind.shortLabel)
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(kind.color.gradient, in: .capsule)
    }
}

/// Glas-Kapsel mit Symbol und Text für Statistiken.
struct GlassChip: View {
    let symbol: String
    let text: String
    var tint: Color = .clear

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassEffect(.regular.tint(tint.opacity(0.25)), in: .capsule)
    }
}

/// Ordnerauswahl für Formulare.
struct FolderField: View {
    let title: String
    @Binding var path: String

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                if path.isEmpty {
                    Text("Nicht gewählt").foregroundStyle(.secondary)
                } else {
                    Label((path as NSString).abbreviatingWithTildeInPath, systemImage: "folder.fill")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(path)
                }
                Button("Wählen …") {
                    if let picked = FolderPicker.pick(startingAt: path) { path = picked }
                }
            }
        }
    }
}

/// Liste der Platzhalter mit Tipp-zum-Einfügen.
struct TokenHelp: View {
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Platzhalter").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            FlowLayout(spacing: 6) {
                ForEach(TemplateRenderer.tokens.indices, id: \.self) { index in
                    let token = TemplateRenderer.tokens[index]
                    Button(token.token) { text += token.token }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .help(token.info)
                }
            }
        }
    }
}

/// Einfaches Fließlayout für Chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 400
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: min(widest, maxWidth), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// Weicher, farbiger Hintergrund, damit das Glas „leuchtet“.
struct AuroraBackground: View {
    var body: some View {
        MeshGradient(
            width: 3,
            height: 3,
            points: [
                SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
                SIMD2<Float>(0, 0.5), SIMD2<Float>(0.6, 0.45), SIMD2<Float>(1, 0.5),
                SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1)
            ],
            colors: [
                .indigo.opacity(0.35), .blue.opacity(0.22), .teal.opacity(0.3),
                .purple.opacity(0.22), .clear, .cyan.opacity(0.18),
                .pink.opacity(0.22), .orange.opacity(0.15), .blue.opacity(0.25)
            ]
        )
        .ignoresSafeArea()
    }
}
