import Darwin
import Foundation
import UnswapCore

/// Status and reclaimed size estimate for one allow-listed developer cache root on disk.
public struct CacheEntryStatus: Identifiable, Hashable, Sendable {
    public let root: DevToolCacheRoot
    public let fullPath: String
    public let displayPath: String
    public let sizeBytes: UInt64
    public let fileCount: Int
    public let lastModifiedAt: Date?
    public let eligibility: CacheCleanupOutcome

    public var id: String { root.id }

    public var canClean: Bool {
        if case .wouldClean = eligibility { return true }
        return false
    }

    public var refusalReason: CacheRefusalReason? {
        if case .refused(let reason) = eligibility { return reason }
        return nil
    }

    public init(
        root: DevToolCacheRoot,
        fullPath: String,
        displayPath: String,
        sizeBytes: UInt64,
        fileCount: Int = 0,
        lastModifiedAt: Date? = nil,
        eligibility: CacheCleanupOutcome
    ) {
        self.root = root
        self.fullPath = fullPath
        self.displayPath = displayPath
        self.sizeBytes = sizeBytes
        self.fileCount = fileCount
        self.lastModifiedAt = lastModifiedAt
        self.eligibility = eligibility
    }
}

private struct DirectoryMetrics {
    let sizeBytes: UInt64
    let fileCount: Int
    let lastModifiedAt: Date?
}

/// Scans allow-listed developer cache roots and routes cleanups through `CacheCleanupSink`.
public struct CacheScanner: Sendable {
    public let fileSystem: any FileSystemGuard
    public let home: String
    public let excludedPaths: [String]
    public let gradleOwnerProbe: @Sendable () async -> OwnerPresence

    public init(
        fileSystem: any FileSystemGuard = DarwinFileSystemGuard(),
        home: String = NSHomeDirectory(),
        excludedPaths: [String] = [],
        gradleOwnerProbe: @escaping @Sendable () async -> OwnerPresence = DarwinFileSystemGuard.liveGradleOwnerProbe()
    ) {
        self.fileSystem = fileSystem
        self.home = home
        self.excludedPaths = excludedPaths
        self.gradleOwnerProbe = gradleOwnerProbe
    }

    /// Scans existing allow-listed cache roots without descending into symlinks or spawning subprocesses.
    public func scan(roots: [DevToolCacheRoot] = DevToolCacheCatalog.roots) async -> [CacheEntryStatus] {
        guard let normalizedHome = DevToolCacheCatalog.normalizeLexicalPath(home),
              normalizedHome != "/" else {
            return []
        }

        let cachedGradleState: OwnerPresence = roots.contains(where: \.requiresGradleAbsent)
            ? await gradleOwnerProbe()
            : .absent
        let sink = CacheCleanupSink(
            fileSystem: fileSystem,
            home: normalizedHome,
            excludedPaths: excludedPaths,
            gradleOwnerProbe: { cachedGradleState }
        )

        var entries: [CacheEntryStatus] = []
        for root in roots {
            if Task.isCancelled { break }
            let fullPath = "\(normalizedHome)/\(root.relativePath)"
            guard fileSystem.exists(atPath: fullPath) else { continue }

            let eligibility = await sink.dryRun(path: fullPath)
            if case .refused(.missing) = eligibility { continue }
            let metrics: DirectoryMetrics
            if Self.shouldMeasure(eligibility: eligibility) {
                guard let measured = Self.measureDirectory(atPath: fullPath), !Task.isCancelled else { break }
                metrics = measured
            } else {
                metrics = DirectoryMetrics(sizeBytes: 0, fileCount: 0, lastModifiedAt: nil)
            }
            entries.append(
                CacheEntryStatus(
                    root: root,
                    fullPath: fullPath,
                    displayPath: "~/\(root.relativePath)",
                    sizeBytes: metrics.sizeBytes,
                    fileCount: metrics.fileCount,
                    lastModifiedAt: metrics.lastModifiedAt,
                    eligibility: eligibility
                )
            )
        }

        return entries.sorted { lhs, rhs in
            if lhs.sizeBytes != rhs.sizeBytes { return lhs.sizeBytes > rhs.sizeBytes }
            return lhs.root.id < rhs.root.id
        }
    }

    /// Revalidates live state (including live Gradle owner probe) and cleans one allow-listed cache root.
    /// `dryRun` runs every check and reports `.wouldClean` instead of moving anything.
    public func clean(
        rootID: String,
        dryRun: Bool = false,
        roots: [DevToolCacheRoot] = DevToolCacheCatalog.roots
    ) async -> CacheCleanupOutcome {
        guard let root = roots.first(where: { $0.id == rootID }) else {
            return .refused(.notInAllowList)
        }
        guard let normalizedHome = DevToolCacheCatalog.normalizeLexicalPath(home),
              normalizedHome != "/" else {
            return .refused(.outsideHome)
        }

        let sink = CacheCleanupSink(
            fileSystem: fileSystem,
            home: normalizedHome,
            excludedPaths: excludedPaths,
            gradleOwnerProbe: gradleOwnerProbe
        )
        let path = "\(normalizedHome)/\(root.relativePath)"
        return dryRun ? await sink.dryRun(path: path) : await sink.clean(path: path)
    }

    private static func shouldMeasure(eligibility: CacheCleanupOutcome) -> Bool {
        switch eligibility {
        case .wouldClean:
            return true
        case .refused(let reason):
            switch reason {
            case .ownerActive, .ownerUnknown:
                return true
            case .outsideHome, .notInAllowList, .sensitivePathProtected,
                 .containerUserFolderAlias, .symlinkInPath, .systemProtected,
                 .excludedByUser, .missing:
                return false
            }
        case .cleaned, .failed:
            return false
        }
    }

    private static func measureDirectory(atPath path: String) -> DirectoryMetrics? {
        guard !Task.isCancelled else { return nil }
        var rootStatus = stat()
        guard lstat(path, &rootStatus) == 0 else {
            return DirectoryMetrics(sizeBytes: 0, fileCount: 0, lastModifiedAt: nil)
        }
        let fileType = rootStatus.st_mode & S_IFMT
        if fileType == S_IFLNK {
            return DirectoryMetrics(sizeBytes: 0, fileCount: 0, lastModifiedAt: nil)
        }
        let rootModified = Date(
            timeIntervalSince1970: Double(rootStatus.st_mtimespec.tv_sec)
                + Double(rootStatus.st_mtimespec.tv_nsec) / 1_000_000_000
        )
        if fileType != S_IFDIR {
            return DirectoryMetrics(
                sizeBytes: UInt64(max(rootStatus.st_size, 0)),
                fileCount: 1,
                lastModifiedAt: rootModified
            )
        }
        return scanRegularDirectory(atPath: path, rootModified: rootModified)
    }

    private static func scanRegularDirectory(atPath path: String, rootModified: Date) -> DirectoryMetrics? {
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .contentModificationDateKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey
        ]
        let keySet = Set(keys)
        let enumerator = FileManager.default.enumerator(
            at: URL(fileURLWithPath: path),
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: nil
        )
        var total: UInt64 = 0
        var fileCount = 0
        var latestModified = rootModified
        while let itemURL = enumerator?.nextObject() as? URL {
            if Task.isCancelled { return nil }
            guard let values = try? itemURL.resourceValues(forKeys: keySet) else { continue }
            if values.isSymbolicLink == true {
                enumerator?.skipDescendants()
                continue
            }
            if let modified = values.contentModificationDate, modified > latestModified {
                latestModified = modified
            }
            if values.isRegularFile == true {
                fileCount += 1
                let bytes = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0
                total &+= UInt64(max(bytes, 0))
            }
        }
        guard !Task.isCancelled else { return nil }
        return DirectoryMetrics(sizeBytes: total, fileCount: fileCount, lastModifiedAt: latestModified)
    }
}
