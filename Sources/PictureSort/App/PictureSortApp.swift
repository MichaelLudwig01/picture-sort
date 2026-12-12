import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Nötig, wenn die App direkt per `swift run` gestartet wird.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Nicht still beenden, solange Importe im Hintergrund laufen.
    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = model?.activeRuns.count ?? 0
        guard running > 0 else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = running == 1 ? "Ein Import läuft noch" : "\(running) Importe laufen noch"
        alert.informativeText = "Wenn du PictureSort jetzt beendest, werden die Importe abgebrochen. Bereits kopierte Dateien bleiben erhalten."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Weiterlaufen lassen")
        alert.addButton(withTitle: "Trotzdem beenden")
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

@main
struct PictureSortApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("PictureSort") {
            ContentView()
                .environment(model)
                .frame(minWidth: 1100, minHeight: 700)
                .onAppear { delegate.model = model }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Neuer Workflow") { model.addWorkflow() }
                    .keyboardShortcut("n")
                Button("Ordner als Quelle öffnen …") { model.openFolder() }
                    .keyboardShortcut("o")
            }
            CommandMenu("Import") {
                Button("Importieren …") { model.startRun() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(!model.canRun)
                Button("Karte neu einlesen") { model.rescan() }
                    .keyboardShortcut("r")
                    .disabled(model.currentSource == nil)
                Divider()
                Button("Alle Favoriten-Markierungen entfernen") { model.flagged.removeAll() }
                Button("Import-Verlauf zurücksetzen") { ImportHistory.shared.reset() }
            }
        }
    }
}
