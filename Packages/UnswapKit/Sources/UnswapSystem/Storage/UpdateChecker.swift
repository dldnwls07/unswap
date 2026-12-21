import Foundation
import UnswapCore

public enum UpdateCadence: String, CaseIterable, Sendable {
    case atLaunch
    case weekly
    case never
}

public enum UpdateCheckState: Equatable, Sendable {
    case idle
    case upToDate(checkedAt: Date)
    case available(UpdateOffer, checkedAt: Date)
    case rateLimited
    case failed(String)
}

public struct UpdateChecker: Sendable {
    private static let lastCheckKey = "lastUpdateCheckAt"
    private static let lastAutomaticAttemptKey = "lastAutomaticUpdateAttemptAt"
    private static let skippedVersionKey = "skippedUpdateVersion"
    private static let cadenceKey = "updateCheckCadence"
    private static let ephemeralSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration)
    }()

    public let currentVersion: String
    public let policy: UpdatePolicy
    private let suiteName: String
    private let currentBundleID: String?
    private let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public init(
        currentVersion: String,
        policy: UpdatePolicy = UpdatePolicy(),
        suiteName: String = "io.github.dldnwls07.unswap",
        currentBundleID: String? = Bundle.main.bundleIdentifier,
        fetch: (@Sendable (URLRequest) async throws -> (Data, URLResponse))? = nil
    ) {
        self.currentVersion = currentVersion
        self.policy = policy
        self.suiteName = suiteName
        self.currentBundleID = currentBundleID
        self.fetch = fetch ?? { try await Self.ephemeralSession.data(for: $0) }
    }

    var resolvedDefaults: UserDefaults? { appDefaults(suiteName: suiteName, currentBundleID: currentBundleID) }

    public var lastCheckedAt: Date? {
        guard let seconds = resolvedDefaults?.object(forKey: Self.lastCheckKey) as? Double else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    public var cadence: UpdateCadence {
        resolvedDefaults?.string(forKey: Self.cadenceKey).flatMap(UpdateCadence.init(rawValue:)) ?? .weekly
    }

    public func setCadence(_ cadence: UpdateCadence) {
        resolvedDefaults?.set(cadence.rawValue, forKey: Self.cadenceKey)
    }

    public func resetPreferences() {
        resolvedDefaults?.removeObject(forKey: Self.cadenceKey)
        resolvedDefaults?.removeObject(forKey: Self.skippedVersionKey)
    }

    public var skippedVersion: String? {
        resolvedDefaults?.string(forKey: Self.skippedVersionKey)
    }

    public func skip(version: String) {
        let normalized = SemanticVersion(version)?.normalized ?? version
        resolvedDefaults?.set(normalized, forKey: Self.skippedVersionKey)
    }

    public func checkIfDue(now: Date = Date(), atLaunch: Bool = false) async -> UpdateCheckState? {
        guard !Task.isCancelled else { return nil }
        switch cadence {
        case .never:
            return nil
        case .atLaunch:
            guard atLaunch else { return nil }
        case .weekly:
            let intervalSeconds = Double(policy.checkInterval.components.seconds)
                + Double(policy.checkInterval.components.attoseconds) / 1e18
            let lastCheck = lastCheckedAt?.timeIntervalSince1970 ?? -.infinity
            let lastAttempt = resolvedDefaults?.object(forKey: Self.lastAutomaticAttemptKey) as? Double ?? -.infinity
            guard now.timeIntervalSince1970 - max(lastCheck, lastAttempt) >= intervalSeconds else {
                return nil
            }
        }
        let result = await runCheck(includeSkipped: false, now: now)
        if case .weekly = cadence, result != .idle {
            resolvedDefaults?.set(now.timeIntervalSince1970, forKey: Self.lastAutomaticAttemptKey)
        }
        switch result {
        case .available, .upToDate:
            return result
        case .idle, .rateLimited, .failed:
            // Background checks fail silently when offline or rate limited.
            return nil
        }
    }

    public func checkNow(now: Date = Date()) async -> UpdateCheckState {
        await runCheck(includeSkipped: true, now: now)
    }

    private func runCheck(includeSkipped: Bool, now: Date) async -> UpdateCheckState {
        guard SemanticVersion(currentVersion) != nil else {
            return .failed("Invalid application version")
        }
        guard let url = URL(string: "https://api.github.com/repos/\(policy.repository)/releases?per_page=100") else {
            return .failed("Invalid update URL")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Unswap/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            try Task.checkCancellation()
            let (data, response) = try await fetch(request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse else {
                return .failed("Invalid server response")
            }
            if http.statusCode == 403 || http.statusCode == 429 {
                return .rateLimited
            }
            guard http.statusCode == 200 else {
                return .failed("HTTP \(http.statusCode)")
            }

            let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
            resolvedDefaults?.set(now.timeIntervalSince1970, forKey: Self.lastCheckKey)
            if let offer = policy.selectUpdate(
                from: releases,
                currentVersion: currentVersion,
                skippedVersion: skippedVersion,
                includeSkipped: includeSkipped
            ) {
                return .available(offer, checkedAt: now)
            }
            return .upToDate(checkedAt: now)
        } catch is CancellationError {
            return .idle
        } catch let error as URLError where error.code == .cancelled {
            return .idle
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
