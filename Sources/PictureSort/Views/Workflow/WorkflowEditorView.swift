import SwiftUI

struct WorkflowEditorView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let binding = model.selectedWorkflowBinding {
            WorkflowCanvas(workflow: binding, isRunning: model.isRunning(workflowID: binding.wrappedValue.id))
                .id(binding.wrappedValue.id)
        } else {
            ContentUnavailableView {
                Label("Kein Workflow gewählt", systemImage: "point.3.connected.trianglepath.dotted")
            } description: {
                Text("Wähle links einen Workflow oder leg einen neuen an.")
            } actions: {
                Button("Neuer Workflow") { model.addWorkflow() }
                    .buttonStyle(.glassProminent)
            }
        }
    }
}

private struct PendingLink {
    let from: UUID
    let port: Int
    let start: CGPoint
    var point: CGPoint
}

private struct PortRef: Equatable {
    let node: UUID
    let port: Int
}

struct WorkflowCanvas: View {
    @Binding var workflow: Workflow
    let isRunning: Bool

    static let space = "workflow-canvas"

    @Environment(AppModel.self) private var model
    @State private var scale: CGFloat = 0.85
    @State private var pan: CGSize = CGSize(width: 260, height: 70)
    @State private var panStart: CGSize?
    @State private var scaleStart: CGFloat?
    @State private var selectedNodeID: UUID?
    @State private var selectedConnectionID: UUID?
    @State private var dragNodeID: UUID?
    @State private var dragOrigin: CGPoint = .zero
    @State private var pending: PendingLink?
    @State private var hoverTarget: PortRef?
    @State private var showInspector = true
    @State private var showPalette = true
    @State private var viewSize: CGSize = .zero
    @State private var didFit = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                CanvasGrid(scale: scale, pan: pan)
                    .contentShape(.rect)
                    .gesture(panGesture)
                    .onTapGesture { clearSelection() }

                world
                    .scaleEffect(scale, anchor: .topLeading)
                    .offset(pan)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
            .coordinateSpace(.named(Self.space))
            .simultaneousGesture(magnifyGesture)
            .dropDestination(for: String.self) { items, location in
                var added = false
                for raw in items {
                    if let kind = NodeKind(rawValue: raw) {
                        addNode(kind, atScreen: location)
                        added = true
                    }
                }
                return added
            }
            .onAppear {
                viewSize = geo.size
                fitIfNeeded()
            }
            .onChange(of: geo.size) { _, newSize in
                viewSize = newSize
                fitIfNeeded()
            }
        }
        .background(AuroraBackground())
        .overlay(alignment: .topLeading) {
            if showPalette {
                NodePalette { kind in
                    addNode(kind, atScreen: CGPoint(x: viewSize.width / 2, y: viewSize.height / 2))
                }
                .padding(14)
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) { titleBar.padding(.top, 14) }
        .overlay(alignment: .bottom) { zoomBar.padding(.bottom, 16) }
        .overlay {
            if workflow.nodes.count <= 1 { emptyHint.allowsHitTesting(false) }
        }
        .inspector(isPresented: $showInspector) {
            NodeInspector(
                workflow: $workflow,
                selectedNodeID: selectedNodeID,
                cameras: model.stats.cameras,
                onDelete: deleteNode,
                onDuplicate: duplicateNode
            )
            .inspectorColumnWidth(min: 300, ideal: 340, max: 440)
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    showInspector.toggle()
                } label: {
                    Label("Inspektor", systemImage: "slider.horizontal.3")
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onDeleteCommand { deleteSelection() }
    }

    // MARK: Welt (skaliert & verschoben)

    private var world: some View {
        ZStack(alignment: .topLeading) {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isRunning)) { timeline in
                let phase = isRunning
                    ? CGFloat(timeline.date.timeIntervalSinceReferenceDate * 40).truncatingRemainder(dividingBy: 18)
                    : 0
                ZStack(alignment: .topLeading) {
                    ForEach(workflow.validConnections) { connection in
                        edge(connection, phase: phase)
                    }
                }
            }

            if let pending {
                EdgeView(from: pending.start, to: pending.point, color: .accentColor,
                         selected: true, dashed: true, dashPhase: 0)
                    .allowsHitTesting(false)
            }

            ForEach(workflow.nodes) { node in
                nodeView(node)
            }

            if let id = selectedConnectionID,
               let connection = workflow.connections.first(where: { $0.id == id }),
               let ends = endpoints(connection) {
                Button {
                    removeConnection(id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.red.opacity(0.4)).interactive(), in: .circle)
                .position(EdgeView.midpoint(from: ends.0, to: ends.1))
                .help("Verbindung löschen")
            }
        }
        .frame(width: max(viewSize.width, 1), height: max(viewSize.height, 1), alignment: .topLeading)
    }

    private func endpoints(_ c: Connection) -> (CGPoint, CGPoint)? {
        guard let a = workflow.node(c.from), let b = workflow.node(c.to) else { return nil }
        return (NodeLayout.outputPoint(a, c.fromPort), NodeLayout.inputPoint(b, c.toPort))
    }

    @ViewBuilder
    private func edge(_ connection: Connection, phase: CGFloat) -> some View {
        if let ends = endpoints(connection), let source = workflow.node(connection.from) {
            EdgeView(
                from: ends.0,
                to: ends.1,
                color: source.kind.category.color,
                selected: selectedConnectionID == connection.id,
                dashed: isRunning,
                dashPhase: phase
            )
            .onTapGesture {
                selectedConnectionID = connection.id
                selectedNodeID = nil
            }
            .contextMenu {
                Button("Verbindung löschen", systemImage: "scissors", role: .destructive) {
                    removeConnection(connection.id)
                }
            }
        }
    }

    private func nodeView(_ node: WorkflowNode) -> some View {
        let connections = workflow.validConnections
        let inputs = Set(connections.filter { $0.to == node.id }.map(\.toPort))
        let outputs = Set(connections.filter { $0.from == node.id }.map(\.fromPort))
        return NodeView(
            node: node,
            isSelected: selectedNodeID == node.id,
            connectedInputs: inputs,
            connectedOutputs: outputs,
            highlightedInput: hoverTarget?.node == node.id ? hoverTarget?.port : nil,
            space: Self.space,
            onOutputDrag: { port, location in dragLink(from: node, port: port, location: location) },
            onOutputEnd: { _, _ in finishLink() },
            onInputTap: { port in disconnectInput(node.id, port: port) }
        )
        .gesture(nodeDrag(node))
        .onTapGesture {
            selectedNodeID = node.id
            selectedConnectionID = nil
        }
        .contextMenu {
            Button("Duplizieren", systemImage: "plus.square.on.square") { duplicateNode(node.id) }
            Button("Alle Verbindungen trennen", systemImage: "scissors") {
                workflow.connections.removeAll { $0.from == node.id || $0.to == node.id }
            }
            Divider()
            Button("Löschen", systemImage: "trash", role: .destructive) { deleteNode(node.id) }
        }
        .position(x: node.x + NodeLayout.width / 2, y: node.y + NodeLayout.height(node.kind) / 2)
        .zIndex(selectedNodeID == node.id ? 1 : 0)
    }

    // MARK: Gesten

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                if panStart == nil { panStart = pan }
                let start = panStart ?? pan
                pan = CGSize(width: start.width + value.translation.width, height: start.height + value.translation.height)
            }
            .onEnded { _ in panStart = nil }
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if scaleStart == nil { scaleStart = scale }
                zoom(to: (scaleStart ?? scale) * value.magnification,
                     anchor: CGPoint(x: viewSize.width / 2, y: viewSize.height / 2))
            }
            .onEnded { _ in scaleStart = nil }
    }

    private func nodeDrag(_ node: WorkflowNode) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if dragNodeID != node.id {
                    dragNodeID = node.id
                    dragOrigin = node.position
                    selectedNodeID = node.id
                    selectedConnectionID = nil
                }
                let p = CGPoint(
                    x: dragOrigin.x + value.translation.width / scale,
                    y: dragOrigin.y + value.translation.height / scale
                )
                updateNode(node.id) { $0.position = p }
            }
            .onEnded { _ in
                if let id = dragNodeID {
                    updateNode(id) { n in
                        n.x = (n.x / 10).rounded() * 10
                        n.y = (n.y / 10).rounded() * 10
                    }
                }
                dragNodeID = nil
            }
    }

    private func toWorld(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - pan.width) / scale, y: (p.y - pan.height) / scale)
    }

    private func dragLink(from node: WorkflowNode, port: Int, location: CGPoint) {
        let world = toWorld(location)
        if pending == nil {
            pending = PendingLink(from: node.id, port: port, start: NodeLayout.outputPoint(node, port), point: world)
        } else {
            pending?.point = world
        }
        hoverTarget = nearestInput(to: world, excluding: node.id)
    }

    private func finishLink() {
        defer {
            pending = nil
            hoverTarget = nil
        }
        guard let link = pending, let target = nearestInput(to: link.point, excluding: link.from) else { return }
        let exists = workflow.connections.contains {
            $0.from == link.from && $0.fromPort == link.port && $0.to == target.node && $0.toPort == target.port
        }
        guard !exists else { return }
        if workflow.wouldCreateCycle(from: link.from, to: target.node) {
            NSSound.beep()
            return
        }
        withAnimation(.snappy) {
            workflow.connections.append(Connection(from: link.from, fromPort: link.port, to: target.node, toPort: target.port))
        }
    }

    private func nearestInput(to p: CGPoint, excluding: UUID) -> PortRef? {
        var best: (ref: PortRef, distance: CGFloat)?
        for n in workflow.nodes where n.id != excluding {
            for i in n.kind.inputs.indices {
                let pt = NodeLayout.inputPoint(n, i)
                let d = hypot(pt.x - p.x, pt.y - p.y)
                if d < 40 && d < (best?.distance ?? .infinity) {
                    best = (PortRef(node: n.id, port: i), d)
                }
            }
            // Loslassen über dem Baustein verbindet mit dem ersten Eingang
            let rect = CGRect(x: n.x, y: n.y, width: NodeLayout.width, height: NodeLayout.height(n.kind))
            if best == nil, !n.kind.inputs.isEmpty, rect.contains(p) {
                best = (PortRef(node: n.id, port: 0), 39)
            }
        }
        return best?.ref
    }

    // MARK: Aktionen

    private func updateNode(_ id: UUID, _ change: (inout WorkflowNode) -> Void) {
        guard let i = workflow.nodes.firstIndex(where: { $0.id == id }) else { return }
        change(&workflow.nodes[i])
    }

    private func addNode(_ kind: NodeKind, atScreen point: CGPoint) {
        let w = toWorld(point)
        var node = WorkflowNode(kind: kind, x: w.x - NodeLayout.width / 2, y: w.y - 40)
        node.x = (node.x / 10).rounded() * 10
        node.y = (node.y / 10).rounded() * 10
        if kind == .filterType { node.config.kinds = [.raw] }
        withAnimation(.snappy) {
            workflow.nodes.append(node)
        }
        selectedNodeID = node.id
        selectedConnectionID = nil
    }

    private func duplicateNode(_ id: UUID) {
        guard let original = workflow.node(id) else { return }
        var copy = original
        copy.id = UUID()
        copy.x += 40
        copy.y += 40
        withAnimation(.snappy) { workflow.nodes.append(copy) }
        selectedNodeID = copy.id
    }

    private func deleteNode(_ id: UUID) {
        if selectedNodeID == id { selectedNodeID = nil }
        withAnimation(.snappy) { workflow.removeNode(id) }
    }

    private func removeConnection(_ id: UUID) {
        selectedConnectionID = nil
        withAnimation(.snappy) { workflow.connections.removeAll { $0.id == id } }
    }

    private func disconnectInput(_ node: UUID, port: Int) {
        withAnimation(.snappy) {
            workflow.connections.removeAll { $0.to == node && $0.toPort == port }
        }
    }

    private func deleteSelection() {
        if let id = selectedConnectionID {
            removeConnection(id)
        } else if let id = selectedNodeID {
            deleteNode(id)
        }
    }

    private func clearSelection() {
        selectedNodeID = nil
        selectedConnectionID = nil
    }

    // MARK: Zoom

    private func zoom(to newScale: CGFloat, anchor: CGPoint) {
        let s = min(max(newScale, 0.3), 2.0)
        let w = toWorld(anchor)
        scale = s
        pan = CGSize(width: anchor.x - w.x * s, height: anchor.y - w.y * s)
    }

    private func fitIfNeeded() {
        guard !didFit, viewSize.width > 100, viewSize.height > 100 else { return }
        didFit = true
        fit(animated: false)
    }

    private func fit(animated: Bool = true) {
        guard !workflow.nodes.isEmpty, viewSize.width > 100 else { return }
        let minX = workflow.nodes.map(\.x).min() ?? 0
        let minY = workflow.nodes.map(\.y).min() ?? 0
        let maxX = workflow.nodes.map { $0.x + NodeLayout.width }.max() ?? 1
        let maxY = workflow.nodes.map { $0.y + NodeLayout.height($0.kind) }.max() ?? 1
        let left: CGFloat = showPalette ? 260 : 40
        let top: CGFloat = 80
        let available = CGSize(width: max(viewSize.width - left - 40, 100), height: max(viewSize.height - top - 90, 100))
        let contentW = max(maxX - minX, 1)
        let contentH = max(maxY - minY, 1)
        let s = min(max(min(available.width / contentW, available.height / contentH), 0.3), 1.1)
        let newPan = CGSize(
            width: left + (available.width - contentW * s) / 2 - minX * s,
            height: top + (available.height - contentH * s) / 2 - minY * s
        )
        if animated {
            withAnimation(.smooth) { scale = s; pan = newPan }
        } else {
            scale = s
            pan = newPan
        }
    }

    // MARK: Overlays

    private var titleBar: some View {
        HStack(spacing: 10) {
            Image(systemName: workflow.symbol)
                .foregroundStyle(.tint)
            TextField("Workflow-Name", text: $workflow.name)
                .textFieldStyle(.plain)
                .font(.headline)
                .frame(width: 260)
            Text("\(workflow.nodes.count) Bausteine · \(workflow.validConnections.count) Verbindungen")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
    }

    private var zoomBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.snappy) { showPalette.toggle() }
                } label: {
                    Image(systemName: "square.grid.2x2").frame(width: 30, height: 30)
                }
                .help("Bausteine ein-/ausblenden")

                HStack(spacing: 2) {
                    Button {
                        withAnimation(.snappy) { zoom(to: scale - 0.15, anchor: CGPoint(x: viewSize.width / 2, y: viewSize.height / 2)) }
                    } label: { Image(systemName: "minus").frame(width: 30, height: 30) }
                    Text("\(Int((scale * 100).rounded())) %")
                        .font(.callout.monospacedDigit())
                        .frame(width: 54)
                    Button {
                        withAnimation(.snappy) { zoom(to: scale + 0.15, anchor: CGPoint(x: viewSize.width / 2, y: viewSize.height / 2)) }
                    } label: { Image(systemName: "plus").frame(width: 30, height: 30) }
                }

                Button {
                    fit()
                } label: {
                    Label("Einpassen", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                        .padding(.horizontal, 6)
                        .frame(height: 30)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
    }

    private var emptyHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "hand.draw.fill")
                .font(.system(size: 34))
                .foregroundStyle(.tint)
            Text("Bau dir deinen Import-Workflow")
                .font(.title3.weight(.semibold))
            Text("Zieh Bausteine aus der Palette auf die Fläche.\nZieh dann vom Ausgang (rechts) zu einem Eingang (links), um sie zu verbinden.\nKlick auf einen Eingang trennt ihn wieder.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding(28)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .offset(y: 60)
    }
}

/// Punktraster, das mit Zoom und Verschiebung mitwandert.
struct CanvasGrid: View {
    let scale: CGFloat
    let pan: CGSize

    var body: some View {
        Canvas { context, size in
            let spacing = 24 * scale
            guard spacing >= 8 else { return }
            let startX = pan.width.truncatingRemainder(dividingBy: spacing) - spacing
            let startY = pan.height.truncatingRemainder(dividingBy: spacing) - spacing
            let dot = max(1.2, 1.6 * scale)
            var path = Path()
            var x = startX
            while x < size.width + spacing {
                var y = startY
                while y < size.height + spacing {
                    path.addEllipse(in: CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot))
                    y += spacing
                }
                x += spacing
            }
            context.fill(path, with: .color(.primary.opacity(0.13)))
        }
    }
}
