import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var runHint: String?

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 340)
        } detail: {
            ZStack {
                switch model.mode {
                case .browse: PhotoBrowserView()
                case .workflow: WorkflowEditorView()
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Ansicht", selection: $model.mode) {
                    ForEach(AppMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelStyle(.titleAndIcon)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ForEach(model.workflows) { wf in
                        Button {
                            model.selectedWorkflowID = wf.id
                        } label: {
                            if wf.id == model.selectedWorkflowID {
                                Label(wf.name, systemImage: "checkmark")
                            } else {
                                Text(wf.name)
                            }
                        }
                    }
                } label: {
                    Label(model.selectedWorkflow?.name ?? "Workflow wählen", systemImage: model.selectedWorkflow?.symbol ?? "point.3.connected.trianglepath.dotted")
                        .labelStyle(.titleAndIcon)
                }
                .help("Workflow, der beim Import benutzt wird")
            }
            if !model.runSessions.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    RunsToolbarButton()
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    runHint = model.requestRun()
                } label: {
                    Label("Importieren", systemImage: "square.and.arrow.down.on.square.fill")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.glassProminent)
                .tint(.orange)
                .disabled(model.presentedRun != nil)
                .help(model.runBlocker ?? "Workflow auf die Karte anwenden")
                .popover(isPresented: Binding(get: { runHint != nil }, set: { if !$0 { runHint = nil } }), arrowEdge: .bottom) {
                    Label(runHint ?? "", systemImage: "info.circle.fill")
                        .padding(14)
                        .frame(maxWidth: 300)
                }
            }
        }
        .sheet(item: $model.presentedRun) { session in
            RunSheet(session: session)
        }
        .overlay(alignment: .top) {
            if let run = model.toastRun {
                RunToast(run: run) { model.show(run) }
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.4), value: model.toastRun?.id)
        .onChange(of: model.sidebarSelection) { _, newValue in
            model.handleSidebarSelection(newValue)
        }
    }
}
