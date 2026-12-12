import SwiftUI

struct NodeView: View {
    let node: WorkflowNode
    let isSelected: Bool
    let connectedInputs: Set<Int>
    let connectedOutputs: Set<Int>
    let highlightedInput: Int?
    let space: String
    let onOutputDrag: (Int, CGPoint) -> Void
    let onOutputEnd: (Int, CGPoint) -> Void
    let onInputTap: (Int) -> Void

    private var color: Color { node.kind.category.color }
    private var height: CGFloat { NodeLayout.height(node.kind) }

    var body: some View {
        let kind = node.kind
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(color.gradient, in: .rect(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 1) {
                    Text(kind.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(kind.category.title.uppercased())
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(color)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: NodeLayout.header)

            ForEach(0..<NodeLayout.rows(kind), id: \.self) { i in
                HStack {
                    Text(i < kind.inputs.count ? kind.inputs[i] : "")
                    Spacer()
                    Text(i < kind.outputs.count ? kind.outputs[i] : "")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .frame(height: NodeLayout.row)
            }

            Text(node.summary)
                .font(.system(size: 11))
                .foregroundStyle(.primary.opacity(0.85))
                .lineLimit(2)
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: NodeLayout.width, height: height, alignment: .topLeading)
        .glassEffect(.regular.tint(color.opacity(isSelected ? 0.22 : 0.08)), in: .rect(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(isSelected ? color : Color.white.opacity(0.14), lineWidth: isSelected ? 2 : 1)
        }
        .shadow(color: color.opacity(isSelected ? 0.4 : 0), radius: 16)
        .overlay(alignment: .topLeading) { ports }
        .animation(.snappy(duration: 0.2), value: isSelected)
    }

    private var ports: some View {
        let kind = node.kind
        return ZStack(alignment: .topLeading) {
            ForEach(Array(kind.inputs.indices), id: \.self) { i in
                PortDot(color: color, filled: connectedInputs.contains(i), highlighted: highlightedInput == i)
                    .onTapGesture { onInputTap(i) }
                    .help(connectedInputs.contains(i) ? "Klicken zum Trennen" : "Eingang „\(kind.inputs[i])“")
                    .position(x: 0, y: NodeLayout.portY(i))
            }
            ForEach(Array(kind.outputs.indices), id: \.self) { i in
                PortDot(color: color, filled: connectedOutputs.contains(i), highlighted: false)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
                            .onChanged { value in onOutputDrag(i, value.location) }
                            .onEnded { value in onOutputEnd(i, value.location) }
                    )
                    .help("Ausgang „\(kind.outputs[i])“ – ziehen zum Verbinden")
                    .position(x: NodeLayout.width, y: NodeLayout.portY(i))
            }
        }
        .frame(width: NodeLayout.width, height: height, alignment: .topLeading)
    }
}

struct PortDot: View {
    let color: Color
    let filled: Bool
    let highlighted: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(filled ? AnyShapeStyle(color.gradient) : AnyShapeStyle(Color(nsColor: .windowBackgroundColor)))
            Circle()
                .strokeBorder(color, lineWidth: 2)
        }
        .frame(width: highlighted ? 20 : 13, height: highlighted ? 20 : 13)
        .shadow(color: color.opacity(highlighted ? 0.8 : 0.3), radius: highlighted ? 8 : 2)
        .frame(width: 28, height: 28)
        .contentShape(Circle())
        .animation(.snappy(duration: 0.15), value: highlighted)
    }
}

struct EdgeView: View {
    let from: CGPoint
    let to: CGPoint
    let color: Color
    let selected: Bool
    let dashed: Bool
    let dashPhase: CGFloat

    var body: some View {
        let path = Self.path(from: from, to: to)
        ZStack {
            path.stroke(color.opacity(selected ? 0.35 : 0.18),
                        style: StrokeStyle(lineWidth: selected ? 12 : 8, lineCap: .round))
            path.stroke(color,
                        style: StrokeStyle(lineWidth: selected ? 3.5 : 2.5, lineCap: .round,
                                           dash: dashed ? [10, 8] : [], dashPhase: -dashPhase))
        }
        .contentShape(path.strokedPath(StrokeStyle(lineWidth: 16, lineCap: .round)))
    }

    private static func controls(from: CGPoint, to: CGPoint) -> (CGPoint, CGPoint) {
        let dx = max(abs(to.x - from.x) * 0.5, 70)
        return (CGPoint(x: from.x + dx, y: from.y), CGPoint(x: to.x - dx, y: to.y))
    }

    static func path(from: CGPoint, to: CGPoint) -> Path {
        let (c1, c2) = controls(from: from, to: to)
        var p = Path()
        p.move(to: from)
        p.addCurve(to: to, control1: c1, control2: c2)
        return p
    }

    static func midpoint(from: CGPoint, to: CGPoint) -> CGPoint {
        let (c1, c2) = controls(from: from, to: to)
        return CGPoint(
            x: 0.125 * from.x + 0.375 * c1.x + 0.375 * c2.x + 0.125 * to.x,
            y: 0.125 * from.y + 0.375 * c1.y + 0.375 * c2.y + 0.125 * to.y
        )
    }
}
