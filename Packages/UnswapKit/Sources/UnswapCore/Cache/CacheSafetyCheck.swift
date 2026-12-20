import Foundation

/// The checks `CacheCleanupSink` runs, in the order it runs them. It stops at the first failure, so a
/// refusal says which check failed and that later ones never ran.
public enum CacheSafetyCheck: Int, CaseIterable, Hashable, Sendable {
    case notSensitive
    case allowListed
    case realFolder
    case ownerAbsent
}

public enum CacheCheckOutcome: Hashable, Sendable {
    case passed, failed, notChecked
}

extension CacheRefusalReason {
    /// ponytail: `outsideHome` and an unparsable path fail before the sensitivity check; they are reported
    /// as allow-list failures, which only misplaces checks for paths outside the catalog.
    public var failedCheck: CacheSafetyCheck {
        switch self {
        case .sensitivePathProtected, .containerUserFolderAlias: .notSensitive
        case .outsideHome, .notInAllowList, .excludedByUser: .allowListed
        case .missing, .symlinkInPath, .systemProtected: .realFolder
        case .ownerActive, .ownerUnknown: .ownerAbsent
        }
    }
}

extension CacheSafetyCheck {
    /// `refusal` is nil when every check passed.
    public func outcome(for refusal: CacheRefusalReason?) -> CacheCheckOutcome {
        guard let failed = refusal?.failedCheck else { return .passed }
        if rawValue < failed.rawValue { return .passed }
        return rawValue == failed.rawValue ? .failed : .notChecked
    }
}

/// How recently a cache was written. Recent caches are still safe to delete but cost a re-download soon;
/// stale ones are the best candidates for freeing space.
public enum CacheUsageRecency: Hashable, Sendable {
    case recent, stale, normal

    public static let recentWithin: TimeInterval = 24 * 60 * 60
    public static let staleAfter: TimeInterval = 14 * 24 * 60 * 60

    public init(lastModifiedAt: Date?, now: Date) {
        guard let lastModifiedAt else { self = .normal; return }
        let age = now.timeIntervalSince(lastModifiedAt)
        self = age < Self.recentWithin ? .recent : age >= Self.staleAfter ? .stale : .normal
    }
}
