import AppKit
import ServiceManagement
import SwiftUI
import UnswapCore
import UnswapSystem

struct AppSettingsView: View {

    let monitor: UnswapMonitor
    @AppStorage(BackgroundMode.storageKey) private var backgroundModeRaw = BackgroundMode.alwaysKeepRunning.rawValue
    @State private var status = SMAppService.mainApp.status
    @State private var loginError: String?
    @State private var resetError: String?
    @State private var idleMinutesText: String
    @FocusState private var idleFieldFocused: Bool
    private var launchAtLogin: Bool { status == .enabled || status == .requiresApproval }

    init(monitor: UnswapMonitor) {
        self.monitor = monitor
        _idleMinutesText = State(initialValue: String(monitor.idleMinutes))
    }

    private var cleanupTools: [ToolID] {
        RuleRegistry.standard.rules.filter { $0.support.isCleanupSupported }.map(\.id)
    }

    private var backgroundModeBinding: Binding<BackgroundMode> {
        Binding(
            get: { BackgroundMode(rawValue: backgroundModeRaw) ?? .alwaysKeepRunning },
            set: { backgroundModeRaw = $0.rawValue }
        )
    }

    var body: some View {
        Form {
            updateHeader
            Section("General") {
                Picker("Automatically check for updates", selection: Binding(
                    get: { monitor.updates.cadence },
                    set: { monitor.updates.setCadence($0) }
                )) {
                    Text("At launch").tag(UpdateCadence.atLaunch)
                    Text("Weekly").tag(UpdateCadence.weekly)
                    Text("Never").tag(UpdateCadence.never)
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier(UnswapAccessibilityID.settingsUpdateCadence)
                MenuBarStylePicker()
                Toggle("Start at Mac login", isOn: Binding(
                    get: { launchAtLogin },
                    set: update
                ))
                .accessibilityIdentifier(UnswapAccessibilityID.settingsLaunchAtLogin)
                if status == .requiresApproval {
                    Button("Approve in System Settings") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let loginError {
                    Text(verbatim: loginError).foregroundStyle(UnswapTone.caution.color)
                }
            }
            Section("Background") {
                BackgroundModePicker(selection: backgroundModeBinding)
            }
            Section {
                LabeledContent("Idle threshold") {
                    HStack(spacing: 6) {
                        // Typed values are clamped to IdlePolicy.idleMinutesRange on commit and save.
                        TextField("Idle threshold", text: $idleMinutesText)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 58)
                            .accessibilityIdentifier(UnswapAccessibilityID.settingsIdleThreshold)
                            .focused($idleFieldFocused)
                            .onSubmit(commitIdleMinutes)
                            .onChange(of: idleFieldFocused) { _, focused in
                                if !focused { commitIdleMinutes() }
                            }
                            .onChange(of: monitor.idleMinutes) { _, updated in
                                idleMinutesText = String(updated)
                            }
                        Text("min")
                            .foregroundStyle(.secondary)
                        Stepper("Idle threshold", value: idleMinutesBinding, in: IdlePolicy.idleMinutesRange, step: 5)
                            .labelsHidden()
                    }
                }
            } header: {
                Text("Cleanup criteria")
            } footer: {
                // Same footer style as Automatic cleanup, so hints never read as settings.
                VStack(alignment: .leading, spacing: 2) {
                    let minIdle = IdlePolicy.idleMinutesRange.lowerBound
                    let maxIdle = IdlePolicy.idleMinutesRange.upperBound
                    Text("Valid range: \(minIdle)–\(maxIdle) min.")
                    Text(
                        "Applies to Gradle and Kotlin only. Unswap counts from when it started observing the process."
                    )
                }
            }
            Section {
                Toggle("Clean idle Gradle and Kotlin daemons automatically", isOn: Binding(
                    get: { monitor.autoCleanEnabled },
                    set: { monitor.setAutoClean($0) }
                ))
                .accessibilityIdentifier(UnswapAccessibilityID.settingsAutoCleanToggle)
            } header: {
                Text("Automatic cleanup")
            } footer: {
                Text("""
                Off by default. Only daemons that reach the idle threshold and pass the safety check \
                right before stopping are cleaned. Protected tools are never touched.
                """)
            }
            MemoryAlertsSection(monitor: monitor)
            Section("Protected tools") {
                ForEach(cleanupTools, id: \.self) { tool in
                    Toggle("Protect \(tool.englishLabel)", isOn: protection(for: tool))
                        .accessibilityIdentifier(UnswapAccessibilityID.settingsProtect(for: tool))
                }
            }
            Section {
                ForEach(RuleRegistry.standard.optionalRuleIDs, id: \.self) { tool in
                    Toggle(tool.displayName, isOn: detection(for: tool))
                        .accessibilityIdentifier(UnswapAccessibilityID.settingsDetect(for: tool))
                }
            } header: {
                Text("Detection only")
            } footer: {
                Text("These tools are monitored for memory visibility only and are never stopped automatically.")
            }
            SettingsDataSection(
                monitor: monitor,
                backgroundMode: backgroundModeBinding.wrappedValue,
                launchAtLogin: launchAtLogin,
                resetError: resetError,
                resetSettings: resetSettings
            )
        }
        .formStyle(.grouped)
        .onAppear { status = SMAppService.mainApp.status }
        .onDisappear { commitIdleMinutes() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }
}

private extension AppSettingsView {
    var updateHeader: some View {
        VStack(spacing: 8) {
            if let icon = NSApplication.shared.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
            }
            Text("Unswap").font(.title2.weight(.semibold))
            Text("Version \(AppUpdateMonitor.version)").foregroundStyle(.secondary)
            Button("Check for Updates") {
                Task { await monitor.checkForUpdates() }
            }
            .disabled(monitor.updates.checkingManually)
            .accessibilityIdentifier(UnswapAccessibilityID.settingsCheckForUpdates)
            if monitor.updates.checkingManually {
                ProgressView().controlSize(.small).motionActionTransition()
            }
            updateStatusView
                .motionActionTransition()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .motionSpringAnimation(value: monitor.updates.checkingManually)
        .motionSpringAnimation(value: monitor.updates.state)
    }

    func commitIdleMinutes() {
        let trimmed = idleMinutesText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = Int(trimmed) else {
            idleMinutesText = String(monitor.idleMinutes)
            return
        }
        let clamped = IdlePolicy.clampedIdleMinutes(parsed)
        idleMinutesText = String(clamped)
        guard clamped != monitor.idleMinutes else { return }
        monitor.updateGuardian(
            idleMinutes: clamped,
            protectedTools: monitor.settings.protectedTools,
            disabledRules: monitor.settings.disabledRules
        )
    }

    var idleMinutesBinding: Binding<Int> {
        Binding {
            monitor.idleMinutes
        } set: {
            monitor.updateGuardian(idleMinutes: $0, protectedTools: monitor.settings.protectedTools,
                                   disabledRules: monitor.settings.disabledRules)
        }
    }

    func protection(for tool: ToolID) -> Binding<Bool> {
        Binding {
            monitor.settings.protectedTools.contains(tool)
        } set: { enabled in
            monitor.setProtection(enabled, for: tool)
        }
    }

    func detection(for tool: ToolID) -> Binding<Bool> {
        Binding {
            !monitor.settings.disabledRules.contains(tool)
        } set: { enabled in
            var disabled = monitor.settings.disabledRules
            if enabled { disabled.remove(tool) } else { disabled.insert(tool) }
            monitor.updateGuardian(idleMinutes: monitor.idleMinutes, protectedTools: monitor.settings.protectedTools,
                                   disabledRules: disabled)
        }
    }

    func update(_ enabled: Bool) {
        let service = SMAppService.mainApp
        loginError = nil
        defer { status = service.status }
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {
            loginError = error.localizedDescription
        }
    }

    func resetSettings() {
        loginError = nil
        resetError = nil
        [BackgroundMode.storageKey, MenuBarStyle.storageKey].forEach(UserDefaults.standard.removeObject(forKey:))
        monitor.resetGuardianSettings()
        monitor.updates.resetPreferences()
        let service = SMAppService.mainApp
        defer { status = service.status }
        if service.status == .enabled || service.status == .requiresApproval {
            do {
                try service.unregister()
            } catch {
                resetError = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    var updateStatusView: some View {
        switch monitor.updates.state {
        case .idle:
            EmptyView()
        case .upToDate:
            Label {
                Text("Unswap is up to date.")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(UnswapTone.safe.color)
                    .morphSymbol()
            }
            .foregroundStyle(.secondary)
        case .rateLimited:
            Text("GitHub rate limit reached. Try again later.")
                .foregroundStyle(.secondary)
        case .failed(let message):
            Text(verbatim: message)
                .foregroundStyle(.secondary)
        case .available(let offer, _):
            VStack(alignment: .leading, spacing: 6) {
                Text("Version \(offer.version) is available.")
                    .fontWeight(.semibold)
                Text("Ad-hoc builds update manually. Verify the SHA-256 checksum after downloading.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let notes = offer.notes {
                    let snippet = Self.truncatedReleaseNotes(notes)
                    if let attributed = try? AttributedString(
                        markdown: snippet,
                        options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                    ) {
                        Text(attributed)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(verbatim: snippet)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 8) {
                    Button("Open Release Page") {
                        NSWorkspace.shared.open(offer.releaseURL)
                    }
                    if let downloadURL = offer.downloadURL {
                        Button("Download") {
                            NSWorkspace.shared.open(downloadURL)
                        }
                    }
                    Button("Skip This Version") {
                        monitor.updates.skip(version: offer.version)
                    }
                }
            }
            .frame(maxWidth: 420, alignment: .leading)
        }
    }

    static func truncatedReleaseNotes(_ notes: String, maxLength: Int = 300) -> String {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else { return trimmed }

        var candidate = String(trimmed.prefix(maxLength))
        if let lastNewline = candidate.lastIndex(of: "\n"),
           candidate.distance(from: candidate.startIndex, to: lastNewline) > maxLength / 2 {
            candidate = String(candidate[..<lastNewline])
        } else if let boundary = safeMarkdownBoundary(in: candidate) {
            candidate = String(candidate[..<boundary])
        } else if let lastSpace = candidate.lastIndex(where: \.isWhitespace) {
            candidate = String(candidate[..<lastSpace])
        }
        while let boundary = safeMarkdownBoundary(in: candidate) {
            candidate = String(candidate[..<boundary])
        }
        let cleaned = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? String(trimmed.prefix(maxLength)) + "…" : cleaned + "…"
    }

    static func safeMarkdownBoundary(in text: String) -> String.Index? {
        var scanner = MarkdownBoundaryScanner(text: text)
        return scanner.earliestUnclosedIndex()
    }

    private struct MarkdownBoundaryScanner {
        let text: String
        var codeOpen: (index: String.Index, tickCount: Int)?
        var openMarkers: [String: String.Index] = [:]
        var brackets: [String.Index] = []
        var unclosedLinks: [String.Index] = []
        mutating func earliestUnclosedIndex() -> String.Index? {
            var index = text.startIndex
            while index < text.endIndex { index = advance(from: index) }
            let all = Array(openMarkers.values) + brackets + unclosedLinks + (codeOpen.map { [$0.index] } ?? [])
            guard var first = all.filter({ $0 > text.startIndex }).min() else { return nil }
            let marker = text[first]
            while marker == "*" || marker == "_", first > text.startIndex,
                  text[text.index(before: first)] == marker { first = text.index(before: first) }
            return first > text.startIndex ? first : nil
        }
        private mutating func advance(from index: String.Index) -> String.Index {
            let char = text[index]
            if char == "`" { return consumeBackticks(from: index) }
            if codeOpen != nil { return text.index(after: index) }
            if char == "\\" { return text.index(index, offsetBy: 2, limitedBy: text.endIndex) ?? text.endIndex }
            if char == "[" || char == "]" { return consumeBracket(char, at: index) }
            if char == "*" || char == "_" { return consumeEmphasis(char, at: index) }
            return text.index(after: index)
        }
        private mutating func consumeBackticks(from start: String.Index) -> String.Index {
            var end = start
            while end < text.endIndex, text[end] == "`" { end = text.index(after: end) }
            let count = text.distance(from: start, to: end)
            if let open = codeOpen { if count == open.tickCount { codeOpen = nil } } else { codeOpen = (start, count) }
            return end
        }
        private mutating func consumeBracket(_ char: Character, at index: String.Index) -> String.Index {
            let next = text.index(after: index)
            if char == "[" { brackets.append(index) } else if let open = brackets.popLast(),
                next < text.endIndex, text[next] == "(", !text[text.index(after: next)...].contains(")") {
                unclosedLinks.append(open)
            }
            return next
        }
        private mutating func consumeEmphasis(_ char: Character, at index: String.Index) -> String.Index {
            let next = text.index(after: index)
            let isDouble = next < text.endIndex && text[next] == char
            let step = isDouble ? text.index(after: next) : next
            let skip = (char == "*" && !isDouble && isBulletMarker(at: index))
                || (char == "_" && isIntraword(from: index, to: step))
            if !skip, openMarkers.removeValue(forKey: isDouble ? "\(char)\(char)" : "\(char)") == nil {
                openMarkers[isDouble ? "\(char)\(char)" : "\(char)"] = index
            }
            return step
        }

        private func isBulletMarker(at index: String.Index) -> Bool {
            let next = text.index(after: index)
            guard next < text.endIndex, text[next] == " " || text[next] == "\t" else { return false }
            let start = text[..<index].lastIndex(of: "\n").map { text.index(after: $0) } ?? text.startIndex
            return text[start..<index].allSatisfy { $0 == " " || $0 == "\t" }
        }

        private func isIntraword(from start: String.Index, to end: String.Index) -> Bool {
            guard start > text.startIndex, end < text.endIndex else { return false }
            let prev = text[text.index(before: start)], next = text[end]
            return (prev.isLetter || prev.isNumber) && (next.isLetter || next.isNumber)
        }
    }
}
