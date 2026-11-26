import Foundation
import UnswapCore

public struct SettingsStore: SettingsSource {
    private static let key = "guardianSettings"
    private static let optionalRules: Set<ToolID> = [.mcp, .node, .python]
    private let suiteName: String
    private let currentBundleID: String?

    public init() { self.init(suiteName: "io.github.dldnwls07.unswap") }
    init(suiteName: String, currentBundleID: String? = Bundle.main.bundleIdentifier) {
        self.suiteName = suiteName
        self.currentBundleID = currentBundleID
    }

    var resolvedDefaults: UserDefaults? {
        if currentBundleID == suiteName { return .standard }
        return UserDefaults(suiteName: suiteName)
    }

    public func current() -> CoreSettings {
        let values = resolvedDefaults?.dictionary(forKey: Self.key) ?? [:]
        return CoreSettings(
            idleThreshold: .seconds(min(max(values["idleMinutes"] as? Int ?? 60, 15), 180) * 60),
            protectedTools: toolIDs(values["protectedTools"]),
            disabledRules: toolIDs(values["disabledRules"]).intersection(Self.optionalRules)
        )
    }

    public func save(idleMinutes: Int, protectedTools: Set<ToolID>, disabledRules: Set<ToolID>) {
        let values: [String: Any] = [
            "idleMinutes": min(max(idleMinutes, 15), 180),
            "protectedTools": protectedTools.map(\.rawValue).sorted(),
            "disabledRules": disabledRules.intersection(Self.optionalRules).map(\.rawValue).sorted()
        ]
        resolvedDefaults?.set(values, forKey: Self.key)
    }

    public func reset() {
        resolvedDefaults?.removeObject(forKey: Self.key)
    }

    private func toolIDs(_ value: Any?) -> Set<ToolID> {
        Set((value as? [String] ?? []).map(ToolID.init(rawValue:)))
    }
}
