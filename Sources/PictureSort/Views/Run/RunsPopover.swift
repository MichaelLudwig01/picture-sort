import SwiftUI

// MARK: Zustand eines Imports als Symbol

extension RunSession {
    var stateSymbol: String {
        switch phase {
        case .setup: return "slider.horizontal.3"
        case .running: return isDryRun ? "eye" : "arrow.down.circle"
        case .finished:
            guard let report else { return "checkmark.circle.fill" }
            if report.cancelled { return "stop.circle.fill" }
            if report.dryRun { return "eye.circle.fill" }
            if report.hasErrors { return "exclamationmark.triangle.fill" }
            return "checkmark.circle.fill"
        }
    }

    var stateColor: Color {
        switch phase {
        case .setup: return .secondary
        case .running: return .orange
        case .finished:
            guard let report else { return .green }
            if report.cancelled { return .gray }
            if report.dryRun { return .blue }
            if report.hasErrors { return .orange }
            return .green
        }
    }

    var stateText: String {
        switch phase {
        case .setup: return "Wartet auf Start"
        case .running: return statusText.isEmpty ? (isDryRun ? "Probelauf …" : "Importiere …") : statusText
        case .finished:
            guard let report else { return "Fertig" }
            if report.cancelled { return "Abgebrochen" }
            if report.dryRun { return "Probelauf fertig" }
            if report.hasErrors { return "Fertig – mit Hinweisen" }
            return "Fertig · \(report.copied) Dateien kopiert"
        }
    }
}

// MARK: Symbolleiste

struct RunsToolbarButton: View {
    @Environment(AppModel.self) private var model
    @State private var showList = false

    var body: some View {
        let active = model.activeRuns.count
        let unseen = model.runSessions.filter(\.needsAttention).count
        Button {
            showList.toggle()
        } label: {
            HStack(spacing: 6) {
                if active > 0 {
                    ProgressView(value: model.activeProgress)
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                        .tint(.orange)
                } else {
                    Image(systemName: unseen > 0 ? "checkmark.circle.fill" : "tray.full")
                        .foregroundStyle(unseen > 0 ? .green : .secondary)
                }
                Text(active > 0 ? "\(active) aktiv" : "Importe")
                    .monospacedDigit()
            }
        }
        .help(active > 0 ? "\(active) Import(e) laufen im Hintergrund" : "Letzte Importe")
        .popover(isPresented: $showList, arrowEdge: .bottom) {
            RunsList { showList = false }
                .environment(model)
        }
    }
}

struct RunsList: View {
    @Environment(AppModel.self) private var model
    var onOpen: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Importe").font(.headline)
                Spacer()
                if model.runSessions.contains(where: { $0.phase == .finished }) {
                    Button("Erledigte entfernen") { model.removeFinishedRuns() }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
            }
            if model.runSessions.isEmpty {
                Text("Keine Importe.").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    GlassEffectContainer(spacing: 8) {
                        VStack(spacing: 8) {
                            ForEach(model.runSessions) { run in
                                RunRow(run: run, onOpen: onOpen)
                            }
                        }
                    }
                }
                .frame(maxHeight: 420)
            }
        }
        .padding(16)
        .frame(width: 400)
    }
}

private struct RunRow: View {
    @Environment(AppModel.self) private var model
    let run: RunSession
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: run.stateSymbol)
                    .font(.title3)
                    .foregroundStyle(run.stateColor)
                    .symbolEffect(.pulse, isActive: run.isRunning)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(run.displayName).font(.callout.weight(.semibold)).lineLimit(1)
                        if run.needsAttention {
                            Circle().fill(.orange).frame(width: 7, height: 7)
                        }
                    }
                    Label("\(run.workflow.name) · \(run.source.name)", systemImage: run.workflow.symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(run.createdAt, style: .time)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            if run.isRunning {
                ProgressView(value: run.progress).tint(.orange)
            }
            Text(run.stateText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 8) {
                Spacer()
                if run.isRunning {
                    Button("Abbrechen", role: .destructive) { run.cancel() }
                        .controlSize(.small)
                } else if run.phase == .finished {
                    Button("Entfernen") { model.remove(run) }
                        .controlSize(.small)
                }
                Button("Öffnen") {
                    onOpen()
                    model.show(run)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
        }
        .padding(12)
        .glassEffect(.regular.tint(run.stateColor.opacity(run.isRunning ? 0.10 : 0.06)), in: .rect(cornerRadius: 14))
    }
}

// MARK: Hinweis, wenn ein Hintergrund-Import fertig ist

struct RunToast: View {
    let run: RunSession
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                Image(systemName: run.stateSymbol)
                    .font(.title3)
                    .foregroundStyle(run.stateColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.callout.weight(.semibold))
                    Text("Zum Ansehen klicken").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
    }

    private var title: String {
        let name = "„\(run.displayName)“"
        guard let report = run.report else { return "Import \(name) fertig" }
        if report.cancelled { return "Import \(name) abgebrochen" }
        if report.dryRun { return "Probelauf \(name) fertig" }
        if report.hasErrors { return "Import \(name) fertig – mit Fehlern" }
        return "Import \(name) fertig"
    }
}
