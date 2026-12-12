import SwiftUI

struct NodePalette: View {
    let onAdd: (NodeKind) -> Void
    @State private var collapsed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Bausteine", systemImage: "square.grid.2x2.fill")
                    .font(.headline)
                Spacer()
                Button {
                    withAnimation(.snappy) { collapsed.toggle() }
                } label: {
                    Image(systemName: collapsed ? "chevron.down" : "chevron.up")
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }
            if !collapsed {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(NodeCategory.allCases, id: \.self) { category in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(category.title.uppercased())
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(category.color)
                                    .padding(.leading, 4)
                                ForEach(NodeKind.allCases.filter { $0.category == category }) { kind in
                                    PaletteItem(kind: kind)
                                        .onTapGesture { onAdd(kind) }
                                        .draggable(kind.rawValue) {
                                            PaletteItem(kind: kind)
                                                .frame(width: 200)
                                                .background(.regularMaterial, in: .rect(cornerRadius: 10))
                                        }
                                        .help(kind.blurb)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.never)
                .frame(maxHeight: 540)
                Text("Ziehen oder antippen zum Hinzufügen")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 226)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

private struct PaletteItem: View {
    let kind: NodeKind
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: kind.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(kind.category.color.gradient, in: .rect(cornerRadius: 7))
            Text(kind.title)
                .font(.callout)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(hovering ? Color.primary.opacity(0.08) : .clear, in: .rect(cornerRadius: 9))
        .contentShape(.rect)
        .onHover { hovering = $0 }
    }
}
