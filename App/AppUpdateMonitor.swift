import Foundation
import Observation
import UnswapSystem

@Observable
final class AppUpdateMonitor {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"

    private let checker = UpdateChecker(currentVersion: AppUpdateMonitor.version)
    private(set) var cadence: UpdateCadence
    private(set) var state: UpdateCheckState = .idle
    private(set) var checkingManually = false
    @ObservationIgnored nonisolated(unsafe) private var automaticCheck: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false

    init() {
        cadence = checker.cadence
    }

    deinit {
        automaticCheck?.cancel()
    }

    func setCadence(_ cadence: UpdateCadence) {
        guard self.cadence != cadence else { return }
        checker.setCadence(cadence)
        self.cadence = cadence
        cancelAutomaticCheck()
    }

    func checkIfDue() {
        let atLaunch = !hasStarted
        hasStarted = true
        guard !checkingManually, automaticCheck == nil,
              cadence == .weekly || (cadence == .atLaunch && atLaunch) else { return }

        automaticCheck = Task { [weak self, checker] in
            let result = await checker.checkIfDue(atLaunch: atLaunch)
            guard !Task.isCancelled else { return }
            if let result { self?.state = result }
            self?.automaticCheck = nil
        }
    }

    func cancelAutomaticCheck() {
        automaticCheck?.cancel()
        automaticCheck = nil
    }

    func resetPreferences() {
        cancelAutomaticCheck()
        checker.resetPreferences()
        cadence = checker.cadence
        state = .idle
    }

    func checkNow() async {
        guard !checkingManually else { return }
        cancelAutomaticCheck()
        checkingManually = true
        state = await checker.checkNow()
        checkingManually = false
    }

    func skip(version: String) {
        checker.skip(version: version)
        state = .idle
    }
}
