import AppKit
import Charts
import SwiftUI
import UnswapCore
import UnswapSystem

@Observable
final class UnswapMonitor {
    struct Sample: Identifiable {
        let id: Double
        let usedBytes: UInt64
    }

    private let started = ContinuousClock().now
    private(set) var hardware = HardwareInfoReader.read()
    private(set) var current: MemoryStats?
    private(set) var samples: [Sample] = []
    private(set) var failed = false
    private(set) var processes: [GuardianProcess]?
    private(set) var processScanFailed = false
    private(set) var settings = SettingsStore().current()
    private(set) var cleaningIdentity: ProcessIdentity?
    private(set) var cleaningBatch = false
    private(set) var lastCleanupResult: CleanupResult?
    private(set) var lastBatchSummary: BatchCleanupSummary?
    private(set) var scanDelayed = false
    private(set) var history: [CleanupHistoryEntry] = []
    private(set) var caches: [CacheEntryStatus]?
    private(set) var cleaningCacheID: String?
    private(set) var lastCacheOutcome: CacheCleanupOutcome?
    private(set) var updateState: UpdateCheckState = .idle
    private(set) var checkingUpdates = false
    private let guardian = GuardianScanner()
    private let cacheScanner = CacheScanner()
    private let memoryReader = MemoryReader()
    private let settingsStore = SettingsStore()
    private let updateChecker = UpdateChecker(
        currentVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    )
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    @ObservationIgnored private var cacheTask: Task<Void, Never>?
    @ObservationIgnored private var panelVisible = false
    @ObservationIgnored private var checkingDueUpdates = false
    @ObservationIgnored private var consecutiveProcessScanFailures = 0

    var isCleaning: Bool { cleaningIdentity != nil || cleaningBatch }

    init() {
        startPolling()
        reloadHistory()
        refreshCaches()
    }

    /// Re-reads hardware summary and triggers an immediate memory and process refresh.
    func refreshNow() {
        hardware = HardwareInfoReader.read()
        startPolling()
        reloadHistory()
        refreshCaches()
    }

    func setPanelVisible(_ visible: Bool) {
        guard visible != panelVisible else { return }
        panelVisible = visible
        startPolling()
    }

    var idleMinutes: Int { Int(settings.idleThreshold / .seconds(60)) }

    func setProtection(_ protected: Bool, for tool: ToolID) {
        var tools = settings.protectedTools
        if protected { tools.insert(tool) } else { tools.remove(tool) }
        updateGuardian(idleMinutes: idleMinutes, protectedTools: tools, disabledRules: settings.disabledRules)
    }

    func updateGuardian(idleMinutes: Int, protectedTools: Set<ToolID>, disabledRules: Set<ToolID>) {
        settingsStore.save(idleMinutes: idleMinutes, protectedTools: protectedTools, disabledRules: disabledRules)
        settings = settingsStore.current()
        processes = nil
        processScanFailed = false
        startPolling()
    }

    func clean(identity: ProcessIdentity) async {
        guard !isCleaning else { return }
        cleaningIdentity = identity
        polling?.cancel()
        let cleanSettings = settings
        let outcome = await guardian.clean(identity: identity, settings: cleanSettings)
        lastBatchSummary = nil
        lastCleanupResult = outcome.result
        cleaningIdentity = nil
        startPolling()
        let guardian = guardian
        Task { [weak self] in
            let updated = await guardian.recordCleanup(
                result: outcome.result,
                beforeSnapshots: outcome.beforeSnapshots,
                settings: cleanSettings
            )
            self?.history = updated
        }
    }

    func cleanAllReady() async {
        guard !isCleaning else { return }
        cleaningBatch = true
        polling?.cancel()
        let cleanSettings = settings
        let outcome = await guardian.cleanAllReady(settings: cleanSettings)
        lastCleanupResult = nil
        lastBatchSummary = outcome.results.isEmpty ? nil : BatchCleanupSummary(results: outcome.results)
        cleaningBatch = false
        startPolling()
        guard !outcome.results.isEmpty else { return }
        let guardian = guardian
        Task { [weak self] in
            let updated = await guardian.recordBatchCleanup(
                results: outcome.results,
                beforeSnapshots: outcome.beforeSnapshots,
                settings: cleanSettings
            )
            self?.history = updated
        }
    }

    private func reloadHistory() {
        historyTask?.cancel()
        let guardian = guardian
        historyTask = Task { [weak self] in
            let entries = await guardian.loadHistory(limit: 50)
            guard !Task.isCancelled else { return }
            self?.history = entries
        }
    }

    func dismissCleanupResult() {
        lastCleanupResult = nil
        lastBatchSummary = nil
    }

    func refreshCaches() {
        cacheTask?.cancel()
        let scanner = cacheScanner
        cacheTask = Task { [weak self] in
            let entries = await Task.detached(priority: .utility) {
                await scanner.scan()
            }.value
            guard !Task.isCancelled else { return }
            self?.caches = entries
        }
    }

    func cleanCache(rootID: String) async {
        guard cleaningCacheID == nil else { return }
        cleaningCacheID = rootID
        let scanner = cacheScanner
        let outcome = await Task.detached(priority: .userInitiated) {
            await scanner.clean(rootID: rootID)
        }.value
        lastCacheOutcome = outcome
        cleaningCacheID = nil
        refreshCaches()
    }

    func dismissCacheOutcome() {
        lastCacheOutcome = nil
    }

    func checkForUpdates() async {
        guard !checkingUpdates else { return }
        checkingUpdates = true
        let state = await updateChecker.checkNow()
        updateState = state
        checkingUpdates = false
    }

    func skipUpdate(version: String) {
        updateChecker.skip(version: version)
        updateState = .idle
    }

    private func triggerDueUpdateCheckIfNeeded() {
        guard !checkingDueUpdates else { return }
        checkingDueUpdates = true
        Task { [weak self] in
            guard let self else { return }
            if let state = await self.updateChecker.checkIfDue() {
                self.updateState = state
            }
            self.checkingDueUpdates = false
        }
    }

    private func startPolling() {
        polling?.cancel()
        let interval: Duration = .seconds(panelVisible ? 3 : 30)
        let guardian = guardian
        let reader = memoryReader
        polling = Task { [weak self] in
            while let settings = self?.settings, !Task.isCancelled {
                self?.triggerDueUpdateCheckIfNeeded()
                await self?.pollMemory(using: reader)
                await self?.pollProcesses(using: guardian, settings: settings)
                do { try await Task.sleep(for: interval) } catch { return }
            }
        }
    }

    private func pollMemory(using reader: MemoryReader) async {
        do {
            let stats = try await reader.read()
            guard !Task.isCancelled else { return }
            record(stats)
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
            current = nil
        }
    }

    private func pollProcesses(using guardian: GuardianScanner, settings: CoreSettings) async {
        do {
            let rows = try await guardian.scan(settings: settings)
            guard !Task.isCancelled else { return }
            processes = rows
            processScanFailed = false
            consecutiveProcessScanFailures = 0
            scanDelayed = false
        } catch {
            guard !Task.isCancelled else { return }
            consecutiveProcessScanFailures += 1
            if processes == nil {
                processScanFailed = true
            }
            scanDelayed = consecutiveProcessScanFailures >= 3
        }
    }

    private func record(_ stats: MemoryStats) {
        current = stats
        failed = false
        let elapsed = started.duration(to: ContinuousClock().now) / .seconds(1)
        samples.append(Sample(id: elapsed, usedBytes: stats.usedBytes))
        let cutoff = elapsed - 15 * 60
        samples.removeAll { $0.id < cutoff }
        if samples.count > 301 { samples.removeFirst(samples.count - 301) }
    }
}

struct MemoryStatusView: View {
    let monitor: UnswapMonitor

    var body: some View {
        if let stats = monitor.current {
            VStack(alignment: .leading, spacing: 10) {
                headerRow(for: stats)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(bytes(stats.usedBytes)).font(.title2.weight(.semibold))
                    Text("of \(bytes(stats.totalBytes))").foregroundStyle(.secondary)
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
                if monitor.samples.count > 1 {
                    chart(for: stats)
                }
                if let breakdown = stats.breakdown, stats.totalBytes > 0 {
                    MemoryBreakdownView(breakdown: breakdown, totalBytes: stats.totalBytes)
                }
                LabeledContent("Swap used", value: bytes(stats.swapUsedBytes))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        } else if monitor.failed {
            Label("Memory information is unavailable", systemImage: "exclamationmark.circle")
                .foregroundStyle(.secondary)
        } else {
            ProgressView("Reading memory…").controlSize(.small)
        }
    }

    private func headerRow(for stats: MemoryStats) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Memory usage")
                .font(.subheadline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HStack(spacing: 6) {
                Label(stats.pressure.title, systemImage: "circle.fill")
                    .foregroundStyle(Color(nsColor: stats.pressure.color))
                    .font(.subheadline.weight(.semibold))
                if let percent = stats.pressurePercent {
                    Text(verbatim: "\(percent)%")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                        .monospacedDigit()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pressureAccessibilityLabel(for: stats))
        }
    }

    private func pressureAccessibilityLabel(for stats: MemoryStats) -> Text {
        if let percent = stats.pressurePercent {
            Text("Memory pressure") + Text(" ") + Text(stats.pressure.title) + Text(verbatim: ", \(percent)%")
        } else {
            Text("Memory pressure") + Text(" ") + Text(stats.pressure.title)
        }
    }

    private func chart(for stats: MemoryStats) -> some View {
        let accent = Color(nsColor: stats.pressure.color)
        return Chart(monitor.samples) { sample in
            AreaMark(x: .value("Time", sample.id), y: .value("Memory usage", Double(sample.usedBytes)))
                .foregroundStyle(accent.opacity(0.14))
            LineMark(x: .value("Time", sample.id), y: .value("Memory usage", Double(sample.usedBytes)))
                .foregroundStyle(accent)
        }
        .chartYScale(domain: 0...Double(max(stats.totalBytes, 1)))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 44)
        .accessibilityLabel("Memory usage over recent samples")
    }

    private func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory)
    }
}

struct MemoryMenuLabel: View {
    let pressure: MemoryStats.Pressure?
    let pressurePercent: Int?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let pressure, let image = statusDotImage(for: pressure) {
            Label {
                if let pressurePercent {
                    Text(verbatim: "\(pressurePercent)%").monospacedDigit()
                } else {
                    Text("Unswap")
                }
            } icon: {
                Image(nsImage: image).renderingMode(.original)
            }
            .accessibilityLabel(menuAccessibilityLabel(for: pressure))
        } else {
            Label("Unswap", systemImage: "memorychip")
        }
    }

    private func statusDotImage(for pressure: MemoryStats.Pressure) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .regular)
            .applying(.init(paletteColors: [pressure.color(forDark: colorScheme == .dark)]))
        return NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    private func menuAccessibilityLabel(for pressure: MemoryStats.Pressure) -> Text {
        if let pressurePercent {
            Text("Unswap") + Text(verbatim: ", ") + Text("Memory pressure") + Text(" ") + Text(pressure.title)
                + Text(verbatim: ", \(pressurePercent)%")
        } else {
            Text("Unswap") + Text(" ") + Text(pressure.title)
        }
    }
}

private extension MemoryStats.Pressure {
    var title: LocalizedStringKey {
        switch self {
        case .normal: "Room available"
        case .warning: "Under some pressure"
        case .critical: "Under heavy pressure"
        }
    }

    var color: NSColor {
        NSColor(name: nil) { appearance in
            self.color(forDark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
        }
    }

    func color(forDark dark: Bool) -> NSColor {
        switch (self, dark) {
        case (.normal, true): NSColor(srgbRed: 0.47, green: 0.89, blue: 0.65, alpha: 1)
        case (.warning, true): NSColor(srgbRed: 0.96, green: 0.84, blue: 0.42, alpha: 1)
        case (.critical, true): NSColor(srgbRed: 1, green: 0.59, blue: 0.58, alpha: 1)
        case (.normal, false): NSColor(srgbRed: 0.09, green: 0.40, blue: 0.24, alpha: 1)
        case (.warning, false): NSColor(srgbRed: 0.47, green: 0.33, blue: 0, alpha: 1)
        case (.critical, false): NSColor(srgbRed: 0.62, green: 0.17, blue: 0.20, alpha: 1)
        }
    }
}
