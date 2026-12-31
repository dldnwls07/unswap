import Foundation

public protocol FileSystemGuard: Sendable {
    func exists(atPath path: String) -> Bool
    func isProtectedFromDeletion(atPath path: String) -> Bool
    func hasSymlinkBelowHome(_ path: String, home: String) -> Bool
    func resolveSymlinks(atPath path: String) -> String
    /// Modification time of a regular file, without following a final symlink; nil for anything else.
    func regularFileModificationDate(atPath path: String) -> Date?
    func trashItem(atPath path: String) throws
    func removeItem(atPath path: String) throws
}

public enum CacheCleanupOutcome: Hashable, Sendable {
    case wouldClean(DevToolCacheRoot)
    case cleaned(DevToolCacheRoot, trashed: Bool)
    case refused(CacheRefusalReason)
    case failed(String)
}

public struct CacheCleanupSink: Sendable {
    public let fileSystem: any FileSystemGuard
    public let home: String
    public let excludedPaths: [String]
    public let gradleOwnerProbe: @Sendable () async -> OwnerPresence
    /// Owners other than Gradle. Unwired callers refuse those roots (`CacheOwner.unverifiedProbe`).
    public let toolOwnerProbe: @Sendable (CacheOwner) async -> OwnerPresence
    public let beforeMutationRecheck: @Sendable (String) -> Void

    public init(
        fileSystem: any FileSystemGuard,
        home: String,
        excludedPaths: [String] = [],
        gradleOwnerProbe: @escaping @Sendable () async -> OwnerPresence,
        toolOwnerProbe: @escaping @Sendable (CacheOwner) async -> OwnerPresence = CacheOwner.unverifiedProbe,
        beforeMutationRecheck: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.fileSystem = fileSystem
        self.home = home
        self.excludedPaths = excludedPaths
        self.gradleOwnerProbe = gradleOwnerProbe
        self.toolOwnerProbe = toolOwnerProbe
        self.beforeMutationRecheck = beforeMutationRecheck
    }

    public func dryRun(path: String) async -> CacheCleanupOutcome {
        switch await evaluate(path: path) {
        case .success(let root):
            return .wouldClean(root)
        case .failure(let reason):
            return .refused(reason)
        }
    }

    public func clean(path: String) async -> CacheCleanupOutcome {
        switch await evaluate(path: path) {
        case .failure(let reason):
            return .refused(reason)
        case .success:
            break
        }

        // Test seam allows exercising TOCTOU swaps between first check and sink recheck.
        beforeMutationRecheck(path)

        let root: DevToolCacheRoot
        switch await evaluate(path: path) {
        case .failure(let reason):
            return .refused(reason)
        case .success(let revalidated):
            root = revalidated
        }
        // The rest of such a root belongs to tools that may still need it; see `cleanPartialDownload`.
        guard !root.partialDownloadsOnly else { return .refused(.notInAllowList) }

        do {
            if root.trashPreferred {
                try fileSystem.trashItem(atPath: path)
                return .cleaned(root, trashed: true)
            } else {
                try fileSystem.removeItem(atPath: path)
                return .cleaned(root, trashed: false)
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Checks one abandoned partial download inside a `partialDownloadsOnly` root without moving it.
    public func dryRunPartialDownload(path: String, in root: DevToolCacheRoot, now: Date) async -> CacheCleanupOutcome {
        if let reason = await evaluatePartialDownload(path: path, in: root, now: now) {
            return .refused(reason)
        }
        return .wouldClean(root)
    }

    /// Moves one abandoned partial download inside a `partialDownloadsOnly` root to Trash. The root passes
    /// the same checks as a whole-root cleanup, and the file is checked again right before it moves.
    public func cleanPartialDownload(path: String, in root: DevToolCacheRoot, now: Date) async -> CacheCleanupOutcome {
        if let reason = await evaluatePartialDownload(path: path, in: root, now: now) {
            return .refused(reason)
        }
        beforeMutationRecheck(path)
        if let reason = await evaluatePartialDownload(path: path, in: root, now: now) {
            return .refused(reason)
        }
        do {
            try fileSystem.trashItem(atPath: path)
            return .cleaned(root, trashed: true)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func evaluatePartialDownload(
        path: String,
        in root: DevToolCacheRoot,
        now: Date
    ) async -> CacheRefusalReason? {
        guard root.partialDownloadsOnly,
              let normalizedHome = DevToolCacheCatalog.normalizeLexicalPath(home), normalizedHome != "/" else {
            return .notInAllowList
        }
        let rootPath = "\(normalizedHome)/\(root.relativePath)"
        switch await evaluate(path: rootPath) {
        case .failure(let reason): return reason
        case .success(let catalogRoot): guard catalogRoot == root else { return .notInAllowList }
        }
        guard DevToolCacheCatalog.normalizeLexicalPath(path) == path, path.hasPrefix(rootPath + "/") else {
            return .notInAllowList
        }
        return evaluatePartialDownloadFile(path: path, home: normalizedHome, now: now)
    }

    private func evaluatePartialDownloadFile(path: String, home: String, now: Date) -> CacheRefusalReason? {
        let resolvedPath = fileSystem.resolveSymlinks(atPath: path)
        let resolvedHome = DevToolCacheCatalog.normalizeLexicalPath(fileSystem.resolveSymlinks(atPath: home)) ?? home
        if DevToolCacheCatalog.isSensitivePath(path, home: home)
            || DevToolCacheCatalog.isSensitivePath(resolvedPath, home: home)
            || DevToolCacheCatalog.isSensitivePath(resolvedPath, home: resolvedHome) {
            return .sensitivePathProtected
        }
        if isExcluded(path, resolvedPath: resolvedPath) { return .excludedByUser }
        guard fileSystem.exists(atPath: path) else { return .missing }
        guard !fileSystem.hasSymlinkBelowHome(path, home: home) else { return .symlinkInPath }
        guard !fileSystem.isProtectedFromDeletion(atPath: path) else { return .systemProtected }
        let fileName = String(path[path.index(after: path.lastIndex(of: "/") ?? path.startIndex)...])
        guard let modifiedAt = fileSystem.regularFileModificationDate(atPath: path),
              PartialDownloadRule.isAbandoned(fileName: fileName, modifiedAt: modifiedAt, now: now) else {
            return .notInAllowList
        }
        return nil
    }

    private func evaluate(path: String) async -> Result<DevToolCacheRoot, CacheRefusalReason> {
        switch evaluatePaths(path: path) {
        case .failure(let reason):
            return .failure(reason)
        case .success(let root):
            if let reason = await evaluateLiveState(for: root, path: path) {
                return .failure(reason)
            }
            return .success(root)
        }
    }

    private func evaluatePaths(path: String) -> Result<DevToolCacheRoot, CacheRefusalReason> {
        guard let normalizedHome = DevToolCacheCatalog.normalizeLexicalPath(home),
              normalizedHome != "/" else {
            return .failure(.outsideHome)
        }
        guard let normalizedPath = DevToolCacheCatalog.normalizeLexicalPath(path) else {
            return .failure(.notInAllowList)
        }
        guard normalizedPath.hasPrefix(normalizedHome + "/") else {
            return .failure(.outsideHome)
        }

        let resolvedHome = DevToolCacheCatalog.normalizeLexicalPath(fileSystem.resolveSymlinks(atPath: normalizedHome))
            ?? normalizedHome
        let resolvedPath = fileSystem.resolveSymlinks(atPath: path)
        if DevToolCacheCatalog.isSensitivePath(normalizedPath, home: normalizedHome)
            || DevToolCacheCatalog.isSensitivePath(resolvedPath, home: normalizedHome)
            || DevToolCacheCatalog.isSensitivePath(resolvedPath, home: resolvedHome) {
            return .failure(.sensitivePathProtected)
        }
        if DevToolCacheCatalog.isContainerUserFolderAlias(
            lexicalPath: normalizedPath, resolvedPath: resolvedPath, home: normalizedHome
        ) || (resolvedHome != normalizedHome && DevToolCacheCatalog.isContainerUserFolderAlias(
            lexicalPath: normalizedPath, resolvedPath: resolvedPath, home: resolvedHome
        )) {
            return .failure(.containerUserFolderAlias)
        }
        guard let root = DevToolCacheCatalog.exactRoot(forPath: path, home: normalizedHome) else {
            return .failure(.notInAllowList)
        }
        if isExcluded(normalizedPath, resolvedPath: resolvedPath) {
            return .failure(.excludedByUser)
        }
        return .success(root)
    }

    private func evaluateLiveState(for root: DevToolCacheRoot, path: String) async -> CacheRefusalReason? {
        guard let normalizedHome = DevToolCacheCatalog.normalizeLexicalPath(home) else {
            return .outsideHome
        }
        guard fileSystem.exists(atPath: path) else { return .missing }
        guard !fileSystem.hasSymlinkBelowHome(path, home: normalizedHome) else { return .symlinkInPath }
        guard !fileSystem.isProtectedFromDeletion(atPath: path) else { return .systemProtected }

        if let owner = root.owner {
            let presence = owner == .gradle ? await gradleOwnerProbe() : await toolOwnerProbe(owner)
            switch presence {
            case .absent: return nil
            case .present(let info): return .ownerActive(info)
            case .unknown(let reason): return .ownerUnknown(reason)
            }
        }
        return nil
    }

    private func isExcluded(_ lexicalPath: String, resolvedPath: String) -> Bool {
        let candidatePaths = [lexicalPath.lowercased(), resolvedPath.lowercased()]
        return excludedPaths.contains { excluded in
            guard let normalizedExcluded = DevToolCacheCatalog.normalizeLexicalPath(excluded) else {
                return false
            }
            let excludedVariants = [
                normalizedExcluded.lowercased(),
                fileSystem.resolveSymlinks(atPath: normalizedExcluded).lowercased()
            ]
            return excludedVariants.contains { excludedRoot in
                candidatePaths.contains { candidate in
                    excludedRoot == "/"
                        || candidate == excludedRoot
                        || candidate.hasPrefix(excludedRoot + "/")
                        || excludedRoot.hasPrefix(candidate + "/")
                }
            }
        }
    }
}
