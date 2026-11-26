import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UnswapSystem

struct SettingsDataSection: View {
    private enum Action {
        case clearHistory
        case resetSettings

        var title: LocalizedStringKey {
            switch self {
            case .clearHistory: "Clear cleanup history?"
            case .resetSettings: "Reset settings?"
            }
        }

        var buttonTitle: LocalizedStringKey {
            switch self {
            case .clearHistory: "Clear"
            case .resetSettings: "Reset"
            }
        }

        var message: LocalizedStringKey {
            switch self {
            case .clearHistory: "This permanently removes all cleanup history."
            case .resetSettings: "This restores Unswap’s default settings."
            }
        }
    }

    let monitor: UnswapMonitor
    let backgroundMode: BackgroundMode
    let launchAtLogin: Bool
    let resetSettings: () throws -> Void
    @State private var confirmation: Action?
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        Section("Data") {
            LabeledContent("Export diagnostic report") {
                Button("Save") { Task { await saveReport() } }
                    .disabled(saving)
            }
            LabeledContent("Clear cleanup history") {
                Button("Clear") { confirmation = .clearHistory }
                    .disabled(!monitor.canClearHistory)
            }
            LabeledContent("Reset settings") {
                Button("Reset") { confirmation = .resetSettings }
                    .disabled(monitor.updates.checkingManually)
            }
        }
        .alert(confirmation?.title ?? "", isPresented: Binding(
            get: { confirmation != nil },
            set: { if !$0 { confirmation = nil } }
        ), presenting: confirmation) { action in
            Button(action.buttonTitle, role: .destructive) { Task { await confirm(action) } }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            Text(action.message)
        }
        .alert("Unswap couldn’t complete the action", isPresented: Binding(
            get: { error != nil },
            set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: error ?? "")
        }
    }

    private func confirm(_ action: Action) async {
        do {
            switch action {
            case .clearHistory: try await monitor.clearHistory()
            case .resetSettings: try resetSettings()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveReport() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "unswap-diagnostic.json"
        let response: NSApplication.ModalResponse
        if let window = NSApplication.shared.keyWindow {
            response = await panel.beginSheetModal(for: window)
        } else {
            response = await panel.begin()
        }
        guard response == .OK, let url = panel.url else { return }

        let report = DiagnosticReport(
            appVersion: AppUpdateMonitor.version, settings: monitor.settings, updateCadence: monitor.updates.cadence,
            launchAtLogin: launchAtLogin, backgroundMode: backgroundMode.rawValue
        )
        do {
            let data = try await report.collect()
            try await Task.detached(priority: .userInitiated) {
                try data.write(to: url, options: .atomic)
            }.value
        } catch {
            self.error = error.localizedDescription
        }
    }
}
