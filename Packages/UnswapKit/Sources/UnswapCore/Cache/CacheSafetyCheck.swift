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
