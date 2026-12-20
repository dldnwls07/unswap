import Foundation
import UnswapCore

public struct DiagnosticReport: Sendable {
    private let appVersion: String
    private let settings: CoreSettings
    private let autoCleanEnabled: Bool
    private let updateCadence: UpdateCadence
    private let launchAtLogin: Bool
    private let backgroundMode: String

    public init(
        appVersion: String, settings: CoreSettings, autoCleanEnabled: Bool,
        updateCadence: UpdateCadence, launchAtLogin: Bool, backgroundMode: String
    ) {
        self.appVersion = appVersion
        self.settings = settings
        self.autoCleanEnabled = autoCleanEnabled
        self.updateCadence = updateCadence
        self.launchAtLogin = launchAtLogin
        self.backgroundMode = backgroundMode
    }

    public func collect() async throws -> Data {
        let scan = try await ScanSample.take(interval: 3, settings: settings)
        let memory = try await MemoryReader().read()
        return try encode(scan: scan, memory: memory)
    }

    func encode(scan: ScanSample, memory: MemoryStats) throws -> Data {
        let ruleIDs = Set(RuleRegistry.standard.rules.map(\.id))
        let backgroundModes = ["alwaysKeepRunning", "closeWindowOnly", "allowSystemQuit"]
        let settingsValues: [String: Any] = [
            "idleMinutes": Int(settings.idleThreshold / .seconds(60)),
            "autoCleanEnabled": autoCleanEnabled,
            "protectedTools": settings.protectedTools.intersection(ruleIDs).map(\.rawValue).sorted(),
            "disabledRules": settings.disabledRules.intersection(ruleIDs).map(\.rawValue).sorted(),
            "updateCadence": updateCadence.rawValue,
            "launchAtLogin": launchAtLogin,
            "backgroundMode": backgroundModes.contains(backgroundMode) ? backgroundMode : "alwaysKeepRunning"
        ]
        let hardware = HardwareInfoReader.read()
        guard let modelIdentifier = hardware.modelIdentifier else {
            throw CocoaError(.fileReadUnknown)
        }
        guard let bootTime = hardware.bootTime else { throw POSIXError(.EIO) }
        let uptimeSeconds = Int64(max(0, Date().timeIntervalSince(bootTime)))
        return try encodeScanJSON([
            "appVersion": SemanticVersion(appVersion)?.normalized ?? "unknown",
            "macOSVersion": hardware.osVersion,
            "modelIdentifier": modelIdentifier,
            "uptimeSeconds": uptimeSeconds,
            "settings": settingsValues,
            "scan": scan.jsonObject(memory: memory, mode: .report)
        ])
    }
}
