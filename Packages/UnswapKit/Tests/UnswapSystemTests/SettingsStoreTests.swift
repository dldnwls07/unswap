import Foundation
import Testing
import UnswapCore
@testable import UnswapSystem

@Test func savesGuardianSettingsAcrossStoreInstances() throws {
    let suite = "unswap-tests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let app = SettingsStore(suiteName: suite)
    #expect(app.current().idleThreshold == .seconds(60 * 60))
    app.save(idleMinutes: 30, protectedTools: [.gradle], disabledRules: [.node, .gradle])

    let cli = SettingsStore(suiteName: suite).current()
    #expect(cli.idleThreshold == .seconds(30 * 60))
    #expect(cli.protectedTools == [.gradle])
    #expect(cli.disabledRules == [.node])

    app.reset()
    #expect(SettingsStore(suiteName: suite).current() == CoreSettings())
}

@Test func autoCleanIsOffByDefaultSurvivesGuardianSaveAndClearsOnReset() throws {
    let suite = "unswap-tests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let store = SettingsStore(suiteName: suite)
    #expect(store.autoCleanEnabled == false)

    store.setAutoCleanEnabled(true)
    store.save(idleMinutes: 30, protectedTools: [], disabledRules: [])
    #expect(SettingsStore(suiteName: suite).autoCleanEnabled)

    store.reset()
    #expect(SettingsStore(suiteName: suite).autoCleanEnabled == false)
}

@Test func usesStandardDefaultsWhenSuiteMatchesOwnBundleID() {
    let store = SettingsStore(
        suiteName: "io.github.dldnwls07.unswap",
        currentBundleID: "io.github.dldnwls07.unswap"
    )
    #expect(store.resolvedDefaults === UserDefaults.standard)
}
