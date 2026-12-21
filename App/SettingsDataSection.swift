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

    private enum ExportState: Equatable { case idle, saving, saved }

    let monitor: UnswapMonitor
    let backgroundMode: BackgroundMode
    let launchAtLogin: Bool
    let resetError: String?
    let resetSettings: () -> Void
    @State private var confirmation: Action?
    @State private var exportState: ExportState = .idle
    @State private var isPresentingSavePanel = false
    @State private var resetTask: Task<Void, Never>?
    @State private var error: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Section("Data") {
            LabeledContent("Export diagnostic report") {
                Button {
                    Task { await saveReport() }
                } label: {
                    exportLabel
                }
                .disabled(exportState == .saving || isPresentingSavePanel)
                .motionSpringAnimation(value: exportState)
                .accessibilityIdentifier(UnswapAccessibilityID.settingsExportDiagnostics)
            }
            LabeledContent("Clear cleanup history") {
                VStack(alignment: .trailing, spacing: 3) {
                    Button("Clear") { confirmation = .clearHistory }
                        .disabled(!monitor.canClearHistory)
                        .accessibilityIdentifier(UnswapAccessibilityID.settingsClearHistory)
                    if monitor.isMeasuringCleanup {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.mini)
                            Text("Measuring reclaimed memory…")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            LabeledContent("Reset settings") {
                Button("Reset") { confirmation = .resetSettings }
                    .disabled(monitor.updates.checkingManually)
                    .accessibilityIdentifier(UnswapAccessibilityID.settingsResetSettings)
            }
            if let resetError {
                Text(verbatim: resetError)
                    .font(.caption)
                    .foregroundStyle(UnswapTone.caution.color)
            }
        }
        .alert(confirmation?.title ?? "Unswap", isPresented: Binding(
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
        .onDisappear { resetTask?.cancel() }
    }

    @ViewBuilder
    private var exportLabel: some View {
        switch exportState {
        case .idle:
            Label("Save", systemImage: "square.and.arrow.down")
                .morphSymbol()
                .motionActionTransition()
        case .saving:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Save")
            }
            .motionActionTransition()
        case .saved:
            Label {
                Text("Saved")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(UnswapTone.safe.color)
                    .morphSymbol()
            }
            .motionActionTransition()
        }
    }

    private func confirm(_ action: Action) async {
        do {
            switch action {
            case .clearHistory: try await monitor.clearHistory()
            case .resetSettings: resetSettings()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveReport() async {
        guard exportState != .saving, !isPresentingSavePanel else { return }
        resetTask?.cancel()
        isPresentingSavePanel = true
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "unswap-diagnostic.json"
        let response: NSApplication.ModalResponse
        if let window = NSApplication.shared.mainWindow ?? NSApplication.shared.keyWindow {
            response = await panel.beginSheetModal(for: window)
        } else {
            response = await panel.begin()
        }
        isPresentingSavePanel = false
        guard response == .OK, let url = panel.url else {
            return
        }
        withAnimation(UnswapMotion.spring(reduceMotion: reduceMotion)) { exportState = .saving }

        let report = DiagnosticReport(
            appVersion: AppUpdateMonitor.version,
            settings: monitor.settings,
            autoCleanEnabled: monitor.autoCleanEnabled,
            updateCadence: monitor.updates.cadence,
            launchAtLogin: launchAtLogin,
            backgroundMode: backgroundMode.rawValue
        )
        do {
            let data = try await report.collect()
            try await Task.detached(priority: .userInitiated) {
                try data.write(to: url, options: .atomic)
            }.value
            withAnimation(UnswapMotion.spring(reduceMotion: reduceMotion)) { exportState = .saved }
            resetTask = Task {
                do { try await Task.sleep(for: .seconds(1.8)) } catch { return }
                guard !Task.isCancelled else { return }
                withAnimation(UnswapMotion.spring(reduceMotion: reduceMotion)) { exportState = .idle }
            }
        } catch {
            withAnimation(UnswapMotion.spring(reduceMotion: reduceMotion)) { exportState = .idle }
            self.error = error.localizedDescription
        }
    }
}
