import SwiftUI
import UnswapCore
import UnswapSystem

enum LiveSurface { case panel, mainWindow }

@Observable
final class UnswapMonitor {
    struct Sample: Identifiable, Equatable {
        /// Seconds since the monitor started.
        let id: Double
        let usedBytes: UInt64
    }

    private static let diskRefreshInterval: Duration = .seconds(30)

    private let started = ContinuousClock().now
    private(set) var hardware = HardwareInfoReader.read()
    /// Reread at most every 30 s while polling (the capacity key can block on a system service),
    /// and right after cache cleanups through `refreshDiskInfo()`.
    private(set) var disk = HardwareInfoReader.readDiskInfo()
    @ObservationIgnored private var lastDiskRefresh = ContinuousClock.now
    private(set) var current: MemoryStats?
    private(set) var samples: [Sample] = []
    private(set) var failed = false
    private(set) var processes: [GuardianProcess]?
    private(set) var processScanFailed = false
    private(set) var settings = SettingsStore().current()
    private(set) var autoCleanEnabled = SettingsStore().autoCleanEnabled
    private(set) var memoryAlertsEnabled = SettingsStore().memoryAlertsEnabled
    private(set) var cleaningIdentity: ProcessIdentity?
    private(set) var cleaningBatch = false
    private(set) var lastCleanupResult: CleanupResult?
    private(set) var lastBatchSummary: BatchCleanupSummary?
    private(set) var scanDelayed = false
    /// Rows were judged with settings that changed since; cleanup waits for the rescan.
    private(set) var rowsPredateSettings = false
    private(set) var history: [CleanupHistoryEntry] = []
    private(set) var historySummary = CleanupHistorySummary()
    /// Set when the history file could not be written or read; the History page shows it.
    private(set) var historyIssue: HistoryIssue?
    private var historyWrites = 0
    private var clearingHistory = false
    /// Developer caches: their own state and refresh, independent of process polling.
    let cacheMonitor: CacheMonitor
    let updates = AppUpdateMonitor()
    private(set) var isPaused = false
    private let guardian: GuardianScanner
    private let memoryReader: any MemorySource
    private let settingsStore = SettingsStore()
    @ObservationIgnored nonisolated(unsafe) private var polling: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) private var historyTask: Task<Void, Never>?
    /// Surfaces showing live data; any of them switches polling to 3 s.
    @ObservationIgnored private var visibleSurfaces: Set<LiveSurface> = []
    @ObservationIgnored private var consecutiveProcessScanFailures = 0
    @ObservationIgnored private var autoCleanGate = AutoCleanGate()
    @ObservationIgnored private var memoryAlertGate = MemoryAlertGate()
    @ObservationIgnored private var deferredAutoCleanIDs: Set<ProcessIdentity> = []
    @ObservationIgnored private var manuallyAttemptedIDs: Set<ProcessIdentity> = []

    var isCleaning: Bool { cleaningIdentity != nil || cleaningBatch }
    var isMeasuringCleanup: Bool { historyWrites > 0 }
    var readyProcesses: [GuardianProcess] { processes?.filter(\.ready) ?? [] }
    var readyCount: Int { processes?.filter(\.ready).count ?? 0 }
    var canClearHistory: Bool { !isCleaning && historyWrites == 0 && !clearingHistory }
    /// Paused rows and rows judged under old settings are stale, so cleanup waits for a fresh scan.
    var canClean: Bool { !isCleaning && !isPaused && !rowsPredateSettings }

    /// The defaults are the live adapters; tests and previews pass fakes.
    init(
        guardian: GuardianScanner = GuardianScanner(),
        memoryReader: any MemorySource = MemoryReader(),
        cacheMonitor: CacheMonitor = CacheMonitor()
    ) {
        self.guardian = guardian
        self.memoryReader = memoryReader
        self.cacheMonitor = cacheMonitor
        startPolling()
        reloadHistory()
        cacheMonitor.onDiskChanged = { [weak self] in self?.refreshDiskInfo() }
        cacheMonitor.refreshCaches()
    }

    deinit {
        polling?.cancel()
        historyTask?.cancel()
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
        deferredAutoCleanIDs.removeAll()
        manuallyAttemptedIDs.removeAll()
    }

    /// Keeps the current rows until the rescan replaces them: clearing them left a spinner while paused
    /// and made every stepper click flash. Their ready state used the old threshold, so cleanup waits.
    private func applyGuardianSettings() {
        settings = settingsStore.current()
        autoCleanEnabled = settingsStore.autoCleanEnabled
        memoryAlertsEnabled = settingsStore.memoryAlertsEnabled
        processScanFailed = false
        rowsPredateSettings = processes != nil
        startPolling()
    }

    func clean(identity: ProcessIdentity, tool: ToolID) async {
        guard canClean else { return }
        manuallyAttemptedIDs.insert(identity)
        deferredAutoCleanIDs.remove(identity)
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

    /// `only` limits cleanup to confirmed targets (manual confirmation) or the gate's batch (automatic).
    func cleanAllReady(only identities: Set<ProcessIdentity>? = nil, automatic: Bool = false) async {
        // An automatic batch queued before the toggle was turned off must not run.
        guard canClean, !automatic || autoCleanEnabled else {
            if automatic, autoCleanEnabled, let identities {
                deferredAutoCleanIDs.formUnion(identities.subtracting(manuallyAttemptedIDs))
            }
            return
        }
        let targetIdentities: Set<ProcessIdentity>?
        if automatic, let identities {
            let eligible = identities.subtracting(manuallyAttemptedIDs)
            guard !eligible.isEmpty else { return }
            targetIdentities = eligible
        } else {
            if let identities {
                manuallyAttemptedIDs.formUnion(identities)
                deferredAutoCleanIDs.subtract(identities)
            } else {
                deferredAutoCleanIDs.removeAll()
            }
            targetIdentities = identities
        }
        cleaningBatch = true
        polling?.cancel()
        let cleanSettings = settings
        let outcome = await guardian.cleanAllReady(settings: settingsStore, only: targetIdentities)
        lastCleanupResult = nil
        if outcome.results.isEmpty {
            lastBatchSummary = (!automatic && targetIdentities != nil) ? .allUnavailable : nil
        } else {
            let unavailableCount = !automatic ? max(0, (targetIdentities?.count ?? 0) - outcome.results.count) : 0
            lastBatchSummary = BatchCleanupSummary(results: outcome.results, unavailableCount: unavailableCount)
        }
        cleaningBatch = false
        startPolling()
        guard !outcome.results.isEmpty else { return }
        recordHistory(outcome.results, before: outcome.beforeSnapshots, settings: cleanSettings)
    }

    func dismissCleanupResult() { lastCleanupResult = nil; lastBatchSummary = nil }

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

    private func pollMemory(using reader: any MemorySource) async {
        do {
            let stats = try await reader.read()
            guard !Task.isCancelled else { return }
            record(stats)
            if lastDiskRefresh.duration(to: .now) >= Self.diskRefreshInterval {
                await readDiskInfo()
            }
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
            current = nil
        }
    }

    /// Rereads free space now, outside the 30 s poll cadence (after cache cleanups).
    func refreshDiskInfo() {
        Task { [weak self] in await self?.readDiskInfo() }
    }

    private func readDiskInfo() async {
        lastDiskRefresh = .now
        // Off the main actor: the important-usage capacity key can block on a system service.
        let latestDisk = await Task.detached(priority: .utility) { HardwareInfoReader.readDiskInfo() }.value
        guard !Task.isCancelled else { return }
        if latestDisk != disk { disk = latestDisk }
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
            let readyIDs = Set(rows.lazy.filter(\.ready).map(\.id))
            deferredAutoCleanIDs.formIntersection(readyIDs)
            manuallyAttemptedIDs.formIntersection(readyIDs)
            let returning = Set(respawnPatterns.keys)
            deferredAutoCleanIDs.subtract(rows.lazy.filter { returning.contains($0.match.tool) }.map(\.id))
            var fresh = autoCleanGate.batch(
                states: rows.map(\.state), enabled: autoCleanEnabled, allowed: canClean, excluding: returning)
            if autoCleanEnabled, canClean, !deferredAutoCleanIDs.isEmpty {
                fresh.formUnion(deferredAutoCleanIDs)
                deferredAutoCleanIDs.removeAll()
            }
            fresh.subtract(manuallyAttemptedIDs)
            if !fresh.isEmpty { Task { await cleanAllReady(only: fresh, automatic: true) } }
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
        let uptime = started.duration(to: ContinuousClock().now)
        alertIfDue(stats, uptime: uptime)
        let elapsed = uptime / .seconds(1)
        samples.append(Sample(id: elapsed, usedBytes: stats.usedBytes))
        let cutoff = elapsed - 15 * 60
        samples.removeAll { $0.id < cutoff }
        if samples.count > 301 { samples.removeFirst(samples.count - 301) }
    }
}

// MARK: - Memory alerts

extension UnswapMonitor {
    /// Turning alerts on asks macOS for permission first; they stay off when it is declined.
    /// The gate is kept, so switching off and on again does not skip the cooldown.
    func setMemoryAlerts(_ enabled: Bool) async -> Bool {
        let allowed = enabled ? await MemoryAlertNotifier.requestAuthorization() : false
        settingsStore.setMemoryAlertsEnabled(allowed)
        memoryAlertsEnabled = allowed
        return allowed || !enabled
    }

    /// Posts the notification the gate asks for; it only informs and never cleans.
    fileprivate func alertIfDue(_ stats: MemoryStats, uptime: Duration) {
        guard memoryAlertsEnabled, let reason = memoryAlertGate.evaluate(stats, now: uptime) else { return }
        let ready = readyProcesses
        Task {
            guard await !dropMemoryAlertsIfRevoked() else { return }
            MemoryAlertNotifier.post(reason, stats: stats, ready: ready)
        }
    }

    /// Turns alerts off when banners were disabled in System Settings since; true when that happened.
    func dropMemoryAlertsIfRevoked() async -> Bool {
        guard memoryAlertsEnabled, await !MemoryAlertNotifier.canShowBanners() else { return false }
        settingsStore.setMemoryAlertsEnabled(false)
        memoryAlertsEnabled = false
        return true
    }
}

// MARK: - Cleanup history

extension UnswapMonitor {
    private func recordHistory(_ results: [CleanupResult], before: [ProcessSnapshot], settings: CoreSettings) {
        historyWrites += 1
        let guardian = guardian
        Task { [weak self] in
            let recorded = await guardian.recordBatchCleanup(
                results: results, beforeSnapshots: before, settings: settings
            )
            self?.historyWrites -= 1
            if let loaded = recorded.history {
                self?.history = loaded.entries
                self?.historySummary = loaded.summary
            }
            self?.noteHistory(saved: recorded.saved, read: recorded.history != nil)
        }
    }

    func clearHistory() async throws {
        guard canClearHistory else { return }
        clearingHistory = true
        defer { clearingHistory = false }
        try await guardian.clearHistory()
        history = []
        historySummary = CleanupHistorySummary()
        historyIssue = nil
        reloadHistory()
    }

    /// A missed save stays reported until history is cleared: a later good read does not bring the entry back.
    private func noteHistory(saved: Bool, read: Bool) {
        if !saved {
            historyIssue = .notSaved
        } else if historyIssue != .notSaved {
            historyIssue = read ? nil : .notRead
        }
    }

    func refreshHistory() { if historyWrites == 0, !clearingHistory { reloadHistory() } }
    private func reloadHistory() {
        historyTask?.cancel()
        let guardian = guardian
        historyTask = Task { [weak self] in
            let loaded = try? await guardian.loadHistoryWithSummary(limit: 50)
            guard !Task.isCancelled else { return }
            if let loaded {
                self?.history = loaded.entries
                self?.historySummary = loaded.summary
            }
            self?.noteHistory(saved: true, read: loaded != nil)
        }
    }
}

enum HistoryIssue {
    case notSaved, notRead
}
