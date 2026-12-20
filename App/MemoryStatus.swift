import AppKit
import Charts
import SwiftUI
import UnswapCore
import UnswapSystem

enum LiveSurface { case panel, mainWindow }

@Observable
final class UnswapMonitor {
    struct Sample: Identifiable {
        let id: Double
        let usedBytes: UInt64
    }

    private let started = ContinuousClock().now
    private(set) var hardware = HardwareInfoReader.read()
    /// Reread every poll: cache cleanup, emptying the Trash and builds all change free space.
    private(set) var disk = HardwareInfoReader.readDiskInfo()
    private(set) var current: MemoryStats?
    private(set) var samples: [Sample] = []
    private(set) var failed = false
    private(set) var processes: [GuardianProcess]?
    private(set) var processScanFailed = false
    private(set) var settings = SettingsStore().current()
    private(set) var autoCleanEnabled = SettingsStore().autoCleanEnabled
    private(set) var cleaningIdentity: ProcessIdentity?
    private(set) var cleaningBatch = false
    private(set) var lastCleanupResult: CleanupResult?
    private(set) var lastBatchSummary: BatchCleanupSummary?
    private(set) var scanDelayed = false
    /// Rows were judged with settings that changed since; cleanup waits for the rescan.
    private(set) var rowsPredateSettings = false
    private(set) var history: [CleanupHistoryEntry] = []
    private var historyWrites = 0
    private var clearingHistory = false
    private(set) var caches: [CacheEntryStatus]?
    private(set) var isRefreshingCaches = false
    private(set) var cleaningCacheID: String?
    private(set) var lastCacheOutcome: CacheCleanupOutcome?
    let updates = AppUpdateMonitor()
    private(set) var isPaused = false
    private let guardian = GuardianScanner()
    private let cacheScanner = CacheScanner()
    private let memoryReader = MemoryReader()
    private let settingsStore = SettingsStore()
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    @ObservationIgnored private var cacheTask: Task<Void, Never>?
    @ObservationIgnored private var lastCacheScanAt: ContinuousClock.Instant?
    /// Surfaces showing live data; any of them switches polling to 3 s.
    @ObservationIgnored private var visibleSurfaces: Set<LiveSurface> = []
    @ObservationIgnored private var consecutiveProcessScanFailures = 0
    @ObservationIgnored private var autoCleanGate = AutoCleanGate()

    var isCleaning: Bool { cleaningIdentity != nil || cleaningBatch }
    var canClearHistory: Bool { !isCleaning && historyWrites == 0 && !clearingHistory }
    /// Paused rows and rows judged under old settings are stale, so cleanup waits for a fresh scan.
    var canClean: Bool { !isCleaning && !isPaused && !rowsPredateSettings }

    init() {
        startPolling()
        reloadHistory()
        refreshCaches()
    }

    func setVisible(_ visible: Bool, surface: LiveSurface) {
        let wasVisible = !visibleSurfaces.isEmpty
        if visible { visibleSurfaces.insert(surface) } else { visibleSurfaces.remove(surface) }
        guard wasVisible != !visibleSurfaces.isEmpty else { return }
        // Showing scans now; hiding only slows down, so closing the panel costs no extra scan.
        startPolling(scanNow: visible)
    }

    /// Stops all polling. Resuming forgets activity history so the paused gap never counts as idle.
    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        guard !paused else {
            polling?.cancel()
            updates.cancelAutomaticCheck()
            return
        }
        processes = nil
        let guardian = guardian
        Task { [weak self] in
            await guardian.resetActivity()
            self?.startPolling()
        }
    }

    var idleMinutes: Int { Int(settings.idleThreshold / .seconds(60)) }

    func setProtection(_ protected: Bool, for tool: ToolID) {
        var tools = settings.protectedTools
        if protected { tools.insert(tool) } else { tools.remove(tool) }
        updateGuardian(idleMinutes: idleMinutes, protectedTools: tools, disabledRules: settings.disabledRules)
    }

    func updateGuardian(idleMinutes: Int, protectedTools: Set<ToolID>, disabledRules: Set<ToolID>) {
        settingsStore.save(idleMinutes: idleMinutes, protectedTools: protectedTools, disabledRules: disabledRules)
        applyGuardianSettings()
    }

    func resetGuardianSettings() {
        settingsStore.reset()
        applyGuardianSettings()
    }

    func setAutoClean(_ enabled: Bool) {
        settingsStore.setAutoCleanEnabled(enabled)
        autoCleanEnabled = enabled
        autoCleanGate.reset()
    }

    /// Keeps the current rows until the rescan replaces them: clearing them left a spinner while paused
    /// and made every stepper click flash. Their ready state used the old threshold, so cleanup waits.
    private func applyGuardianSettings() {
        settings = settingsStore.current()
        autoCleanEnabled = settingsStore.autoCleanEnabled
        processScanFailed = false
        rowsPredateSettings = processes != nil
        startPolling()
    }

    func clean(identity: ProcessIdentity, tool: ToolID) async {
        guard canClean else { return }
        cleaningIdentity = identity
        polling?.cancel()
        let cleanSettings = settings
        let outcome = await guardian.clean(identity: identity, tool: tool, settings: settingsStore)
        lastBatchSummary = nil
        lastCleanupResult = outcome.result
        cleaningIdentity = nil
        startPolling()
        recordHistory([outcome.result], before: outcome.beforeSnapshots, settings: cleanSettings)
    }

    /// `only` limits an automatic batch to the identities the gate just offered.
    func cleanAllReady(only identities: Set<ProcessIdentity>? = nil) async {
        // An automatic batch queued before the toggle was turned off must not run.
        guard canClean, identities == nil || autoCleanEnabled else { return }
        cleaningBatch = true
        polling?.cancel()
        let cleanSettings = settings
        let outcome = await guardian.cleanAllReady(settings: settingsStore, only: identities)
        lastCleanupResult = nil
        lastBatchSummary = outcome.results.isEmpty ? nil : BatchCleanupSummary(results: outcome.results)
        cleaningBatch = false
        startPolling()
        guard !outcome.results.isEmpty else { return }
        recordHistory(outcome.results, before: outcome.beforeSnapshots, settings: cleanSettings)
    }

    private func recordHistory(_ results: [CleanupResult], before: [ProcessSnapshot], settings: CoreSettings) {
        historyWrites += 1
        let guardian = guardian
        Task { [weak self] in
            let updated = await guardian.recordBatchCleanup(
                results: results, beforeSnapshots: before, settings: settings
            )
            self?.historyWrites -= 1
            self?.history = updated
        }
    }

    func clearHistory() async throws {
        guard canClearHistory else { return }
        clearingHistory = true
        defer { clearingHistory = false }
        try await guardian.clearHistory()
        history = []
        reloadHistory()
    }

    func refreshHistory() { if historyWrites == 0, !clearingHistory { reloadHistory() } }
    private func reloadHistory() {
        historyTask?.cancel()
        let guardian = guardian
        historyTask = Task { [weak self] in
            let entries = await guardian.loadHistory(limit: 50)
            guard !Task.isCancelled else { return }
            self?.history = entries
        }
    }

    func dismissCleanupResult() { lastCleanupResult = nil; lastBatchSummary = nil }

    func refreshCaches(ifOlderThan maxAge: Duration? = nil) {
        if let maxAge, caches != nil, let last = lastCacheScanAt, last.duration(to: ContinuousClock().now) < maxAge {
            return
        }
        cacheTask?.cancel()
        isRefreshingCaches = true
        let scanner = cacheScanner
        cacheTask = Task { [weak self] in
            let entries = await Task.detached(priority: .utility) { await scanner.scan() }.value
            guard !Task.isCancelled else { return }
            self?.caches = entries
            self?.lastCacheScanAt = ContinuousClock().now
            self?.isRefreshingCaches = false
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

    func dismissCacheOutcome() { lastCacheOutcome = nil }
    func checkForUpdates() async { await updates.checkNow() }
    private func triggerDueUpdateCheckIfNeeded() { updates.checkIfDue() }

    private func startPolling(scanNow: Bool = true) {
        polling?.cancel()
        guard !isPaused, !isCleaning else { return }
        let interval: Duration = .seconds(visibleSurfaces.isEmpty ? 30 : 3)
        let guardian = guardian
        let reader = memoryReader
        polling = Task { [weak self] in
            if !scanNow { do { try await Task.sleep(for: interval) } catch { return } }
            while let settings = self?.settings, !Task.isCancelled {
                self?.triggerDueUpdateCheckIfNeeded()
                // Processes first: the disk read can be slow, and a rescan after cleanup waits on the rows.
                await self?.pollProcesses(using: guardian, settings: settings)
                await self?.pollMemory(using: reader)
                do { try await Task.sleep(for: interval) } catch { return }
            }
        }
    }

    private func pollMemory(using reader: MemoryReader) async {
        do {
            let stats = try await reader.read()
            guard !Task.isCancelled else { return }
            record(stats)
            // Off the main actor: the important-usage capacity key can block on a system service.
            let latestDisk = await Task.detached(priority: .utility) { HardwareInfoReader.readDiskInfo() }.value
            if latestDisk != disk { disk = latestDisk }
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
            rowsPredateSettings = false
            processScanFailed = false
            consecutiveProcessScanFailures = 0
            scanDelayed = false
            // Same batch path as the "Clean ready" button, so every target is revalidated right before SIGTERM.
            // A separate Task: cleanAllReady cancels this polling task, and cancellation must not reach the executor.
            // The gate offers each ready daemon once, so one that survives SIGTERM is not re-signaled.
            if autoCleanEnabled, canClean {
                let fresh = autoCleanGate.freshIdentities(ready: rows.filter { $0.ready && $0.cleanupTool }.map(\.id))
                if !fresh.isEmpty { Task { await cleanAllReady(only: fresh) } }
            }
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
    var chartHeight: CGFloat = 72

    var body: some View {
        Group {
            if let stats = monitor.current {
                VStack(alignment: .leading, spacing: 10) {
                    headerRow(for: stats)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(bytes(stats.usedBytes))
                            .font(.title2.weight(.semibold))
                            .rollingNumber(value: stats.usedBytes)
                        Text("of \(bytes(stats.totalBytes))")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    if monitor.samples.count > 1 { chart(for: stats) }
                    if let breakdown = stats.breakdown, stats.totalBytes > 0 {
                        MemoryBreakdownView(breakdown: breakdown, totalBytes: stats.totalBytes)
                    }
                    HStack {
                        Text("Swap used")
                        Spacer()
                        Text(verbatim: bytes(stats.swapUsedBytes)).rollingNumber(value: stats.swapUsedBytes)
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityElement(children: .combine)
                }
            } else if monitor.failed {
                Label("Memory information is unavailable", systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
            } else {
                MemoryStatusSkeleton(chartHeight: chartHeight)
            }
        }
        .motionStateAnimation(value: monitor.current != nil)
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
                    .motionStateAnimation(value: stats.pressure)
                if let percent = stats.pressurePercent {
                    // Labelled: a bare "24%" next to "Room available" read as 24% of memory free.
                    Text("Pressure \(percent)%")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                        .rollingNumber(value: percent)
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
        let shape = UnswapTokens.Shape.card(UnswapTokens.Radius.chart)
        return VStack(alignment: .trailing, spacing: 3) {
            Chart(monitor.samples) { sample in
                AreaMark(x: .value("Time", sample.id), y: .value("Memory usage", Double(sample.usedBytes)))
                    .foregroundStyle(LinearGradient(
                        colors: [accent.opacity(0.26), accent.opacity(0.03)],
                        startPoint: .top, endPoint: .bottom
                    ))
                LineMark(x: .value("Time", sample.id), y: .value("Memory usage", Double(sample.usedBytes)))
                    .foregroundStyle(accent)
                    .lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
            }
            .chartXScale(domain: Self.xDomain(for: monitor.samples))
            .chartYScale(domain: 0...Double(max(stats.totalBytes, 1)))
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .chartPlotStyle { $0.frame(maxWidth: .infinity) }
            .frame(maxWidth: .infinity).frame(height: chartHeight)
            .background(.quaternary.opacity(0.22), in: shape).clipShape(shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
            Text("Last 15 min").font(.caption2).foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memory usage over the last 15 minutes")
        .accessibilityValue(Text("\(bytes(stats.usedBytes)) of \(bytes(stats.totalBytes))"))
    }

    private static func xDomain(for samples: [UnswapMonitor.Sample]) -> ClosedRange<Double> {
        guard let first = samples.first?.id, let last = samples.last?.id else { return 0...1 }
        return first...max(last, first + 1)
    }

    private func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory)
    }
}
