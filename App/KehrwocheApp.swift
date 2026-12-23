import AppKit
import KehrwocheKit
import SwiftUI

@main
struct KehrwocheApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Kehrwoche", id: "main") {
            MainView()
                .environment(model)
                .frame(minWidth: 860, minHeight: 540)
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .toolbar) {
                Button("Analyze") { model.startScan() }
                    .keyboardShortcut("r")
                    .disabled(model.isBusy)
                Button("Select Suggestions") { model.selectSuggestions() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(model.isBusy || model.findings.isEmpty)
                Divider()
            }
            CommandGroup(after: .help) {
                Button("Show Cleanup History") { model.openHistory() }
                    .disabled(!model.hasHistory)
            }
        }

        Settings {
            SettingsView().environment(model)
        }
    }
}
