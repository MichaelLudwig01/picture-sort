import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @State private var renaming: UUID?
    @State private var renameText = ""

    var body: some View {
        @Bindable var model = model
        List(selection: $model.sidebarSelection) {
            Section("Karten & Ordner") {
                ForEach(model.allSources) { source in
                    SourceRow(source: source, isActive: model.currentSource?.url == source.url, isScanning: model.isScanning)
                        .tag(SidebarItem.source(source.url))
                        .contextMenu {
                            Button("Neu einlesen") {
                                model.open(source: source)
                            }
                            if source.isEjectable {
                                Button("Auswerfen", systemImage: "eject") { model.eject(source) }
                            }
                            if !source.isVolume {
                                Button("Aus Liste entfernen", role: .destructive) { model.removeCustomSource(source) }
                            }
                        }
                }
                if model.allSources.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Keine Karte gefunden", systemImage: "sdcard")
                            .foregroundStyle(.secondary)
                        Text("Steck die SD-Karte ein – sie erscheint hier automatisch.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 4)
                }
                Button {
                    model.openFolder()
                } label: {
                    Label("Ordner öffnen …", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            Section("Workflows") {
                ForEach(model.workflows) { wf in
                    Group {
                        if renaming == wf.id {
                            TextField("Name", text: $renameText)
                                .onSubmit { commitRename(wf) }
                        } else {
                            Label(wf.name, systemImage: wf.symbol)
                        }
                    }
                    .tag(SidebarItem.workflow(wf.id))
                    .contextMenu {
                        Button("Umbenennen") {
                            renameText = wf.name
                            renaming = wf.id
                        }
                        Button("Duplizieren") { model.duplicate(wf) }
                        Divider()
                        Button("Löschen", role: .destructive) { model.delete(wf) }
                    }
                }
                Button {
                    model.addWorkflow()
                } label: {
                    Label("Neuer Workflow", systemImage: "plus")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            if let name = model.lastEjectedName {
                Label("„\(name)“ ausgeworfen", systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.green)
                    .padding(10)
                    .frame(maxWidth: .infinity)
                    .glassEffect(.regular, in: .rect(cornerRadius: 14))
                    .padding(10)
            }
        }
    }

    private func commitRename(_ wf: Workflow) {
        if let i = model.workflows.firstIndex(where: { $0.id == wf.id }) {
            let trimmed = renameText.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                model.workflows[i].name = trimmed
                model.scheduleSave()
            }
        }
        renaming = nil
    }
}

struct SourceRow: View {
    let source: SourceVolume
    let isActive: Bool
    let isScanning: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: source.symbol)
                .font(.title3)
                .foregroundStyle(source.hasDCIM ? .orange : .secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name).lineLimit(1)
                if let capacity = source.capacity, let available = source.available, capacity > 0 {
                    ProgressView(value: Double(capacity - available), total: Double(capacity))
                        .progressViewStyle(.linear)
                        .controlSize(.mini)
                        .tint(source.hasDCIM ? .orange : .blue)
                    Text("\(Format.bytes(available)) frei von \(Format.bytes(capacity))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if !source.isVolume {
                    Text("Ordner").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if isActive && isScanning {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.vertical, 3)
    }
}
