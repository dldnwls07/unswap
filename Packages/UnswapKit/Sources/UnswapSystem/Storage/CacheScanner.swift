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
    /// For a partial download sweep: what left the files behind, largest first (at most three).
    public let partialDownloadSources: [PartialDownloadSource]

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
        eligibility: CacheCleanupOutcome,
        partialDownloadSources: [PartialDownloadSource] = []
    ) {
        self.root = root
        self.fullPath = fullPath
        self.displayPath = displayPath
        self.sizeBytes = sizeBytes
        self.fileCount = fileCount
        self.lastModifiedAt = lastModifiedAt
        self.eligibility = eligibility
        self.partialDownloadSources = partialDownloadSources
    }
}

struct DirectoryMetrics {
    let sizeBytes: UInt64
    let fileCount: Int
    let lastModifiedAt: Date?
}

struct PartialDownloadMatches {
    let metrics: DirectoryMetrics
    let paths: [String]
    /// Allocated bytes of each file in `paths`, in the same order.
    var sizes: [UInt64] = []
}

private struct InodeKey: Hashable {
    let dev: dev_t
    let ino: ino_t
}

/// Scans allow-listed developer cache roots and routes cleanups through `CacheCleanupSink`.
public struct CacheScanner: Sendable {
    public let fileSystem: any FileSystemGuard
    public let home: String
    public let excludedPaths: [String]
    public let gradleOwnerProbe: @Sendable () async -> OwnerPresence
    public let toolOwnerProbe: @Sendable (CacheOwner) async -> OwnerPresence

    public init(
        fileSystem: any FileSystemGuard = DarwinFileSystemGuard(),
        home: String = NSHomeDirectory(),
        excludedPaths: [String] = [],
        gradleOwnerProbe: @escaping @Sendable () async -> OwnerPresence = DarwinFileSystemGuard.liveGradleOwnerProbe(),
        toolOwnerProbe: @escaping @Sendable (CacheOwner) async -> OwnerPresence =
            DarwinFileSystemGuard.liveToolOwnerProbe()
    ) {
        self.fileSystem = fileSystem
        self.home = home
        self.excludedPaths = excludedPaths
        self.gradleOwnerProbe = gradleOwnerProbe
        self.toolOwnerProbe = toolOwnerProbe
    }

    /// A sink whose owner probes answer from one process listing per owner, taken once for this scan and
    /// only for owners whose cache exists. Cleanup itself always probes again.
    private func snapshotSink(for roots: [DevToolCacheRoot], home: String) async -> CacheCleanupSink {
        let gradleState: OwnerPresence = roots.contains(where: \.requiresGradleAbsent)
            ? await gradleOwnerProbe()
            : .absent
        var toolStates: [CacheOwner: OwnerPresence] = [:]
        for root in roots {
            guard let owner = root.owner, owner != .gradle, toolStates[owner] == nil,
                  fileSystem.exists(atPath: "\(home)/\(root.relativePath)") else { continue }
            toolStates[owner] = await toolOwnerProbe(owner)
        }
        let cachedToolStates = toolStates
        return CacheCleanupSink(
            fileSystem: fileSystem,
            home: home,
            excludedPaths: excludedPaths,
            gradleOwnerProbe: { gradleState },
            toolOwnerProbe: { cachedToolStates[$0] ?? .unknown("\($0.displayName) status not checked") }
        )
    }

    /// Scans existing allow-listed cache roots without descending into symlinks or spawning subprocesses.
    public func scan(roots: [DevToolCacheRoot] = DevToolCacheCatalog.roots) async -> [CacheEntryStatus] {
        guard let normalizedHome = DevToolCacheCatalog.normalizeLexicalPath(home),
              normalizedHome != "/" else {
            return []
        }

        let sink = await snapshotSink(for: roots, home: normalizedHome)
        let now = Date()
        var entries: [CacheEntryStatus] = []
        for root in roots {
            if Task.isCancelled { return [] }
            guard let entry = await scanRoot(root, home: normalizedHome, sink: sink, now: now) else { continue }
            entries.append(entry)
        }

        guard !Task.isCancelled else { return [] }
        return entries.sorted { lhs, rhs in
            if lhs.sizeBytes != rhs.sizeBytes { return lhs.sizeBytes > rhs.sizeBytes }
            return lhs.root.id < rhs.root.id
        }
    }

    private func scanRoot(
        _ root: DevToolCacheRoot, home normalizedHome: String, sink: CacheCleanupSink, now: Date
    ) async -> CacheEntryStatus? {
        let fullPath = "\(normalizedHome)/\(root.relativePath)"
        guard fileSystem.exists(atPath: fullPath) else { return nil }
        let eligibility = await sink.dryRun(path: fullPath)
        if Task.isCancelled { return nil }
        if case .refused(.missing) = eligibility { return nil }
        var metrics = DirectoryMetrics(sizeBytes: 0, fileCount: 0, lastModifiedAt: nil)
        var sources: [PartialDownloadSource] = []
        if Self.shouldMeasure(eligibility: eligibility) {
            let partial = root.partialDownloadsOnly
                ? Self.findPartialDownloads(atPath: fullPath, home: normalizedHome, now: now) : nil
            guard let measured = partial?.metrics ?? (root.partialDownloadsOnly
                ? nil : Self.measureDirectory(atPath: fullPath)), !Task.isCancelled else { return nil }
            metrics = measured
            // Only the scan names sources; cleanup needs just the paths.
            sources = partial.map {
                PartialDownloadSummary.sources(paths: $0.paths, sizes: $0.sizes, rootPath: fullPath)
            } ?? []
        }
        // A sweep root only matters when something was left behind in it.
        if root.partialDownloadsOnly, metrics.fileCount == 0 { return nil }
        return CacheEntryStatus(
            root: root, fullPath: fullPath, displayPath: "~/\(root.relativePath)",
            sizeBytes: metrics.sizeBytes, fileCount: metrics.fileCount,
            lastModifiedAt: metrics.lastModifiedAt, eligibility: eligibility,
            partialDownloadSources: sources
        )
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
            gradleOwnerProbe: gradleOwnerProbe,
            toolOwnerProbe: toolOwnerProbe
        )
        let path = "\(normalizedHome)/\(root.relativePath)"
        if root.partialDownloadsOnly {
            return await cleanPartialDownloads(in: root, path: path, home: normalizedHome, sink: sink, dryRun: dryRun)
        }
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
        let rootModified = rootStatus.st_mtimespec
        if fileType != S_IFDIR {
            return DirectoryMetrics(
                sizeBytes: allocatedBytes(for: rootStatus),
                fileCount: 1,
                lastModifiedAt: makeDate(from: rootModified)
            )
        }
        return scanRegularDirectory(atPath: path, rootModified: rootModified)
    }

    private static func scanRegularDirectory(atPath path: String, rootModified: timespec) -> DirectoryMetrics? {
        path.withCString { cPath in
            var pathPointers: [UnsafeMutablePointer<CChar>?] = [UnsafeMutablePointer(mutating: cPath), nil]
            guard let tree = pathPointers.withUnsafeMutableBufferPointer({ buffer in
                fts_open(buffer.baseAddress, FTS_PHYSICAL | FTS_NOCHDIR, nil)
            }) else {
                return DirectoryMetrics(sizeBytes: 0, fileCount: 0, lastModifiedAt: makeDate(from: rootModified))
            }
            defer { fts_close(tree) }
            return scanTree(tree, rootModified: rootModified)
        }
    }

    private static func scanTree(_ tree: UnsafeMutablePointer<FTS>, rootModified: timespec) -> DirectoryMetrics? {
        var total: UInt64 = 0
        // Counts unique regular files; hardlink duplicates sharing (st_dev, st_ino) are skipped.
        var fileCount = 0
        var latestModified = rootModified
        var seenHardlinks: Set<InodeKey> = []
        var entryCount = 0

        while let entryPointer = fts_read(tree) {
            entryCount &+= 1
            if entryCount & 63 == 0, Task.isCancelled { return nil }
            let entry = entryPointer.pointee
            let info = Int32(entry.fts_info)
            if info == FTS_SL || info == FTS_SLNONE { continue }
            guard info == FTS_D || info == FTS_F, let statPointer = entry.fts_statp else { continue }
            let fileStat = statPointer.pointee
            if isNewer(fileStat.st_mtimespec, than: latestModified) { latestModified = fileStat.st_mtimespec }
            guard info == FTS_F else { continue }
            if fileStat.st_nlink > 1 {
                let key = InodeKey(dev: fileStat.st_dev, ino: fileStat.st_ino)
                if !seenHardlinks.insert(key).inserted { continue }
            }
            fileCount += 1
            total &+= allocatedBytes(for: fileStat)
        }

        guard !Task.isCancelled else { return nil }
        return DirectoryMetrics(sizeBytes: total, fileCount: fileCount, lastModifiedAt: makeDate(from: latestModified))
    }

    static func allocatedBytes(for fileStat: stat) -> UInt64 {
        fileStat.st_blocks > 0 ? UInt64(fileStat.st_blocks) &* 512 : UInt64(max(fileStat.st_size, 0))
    }

    private static func isNewer(_ candidate: timespec, than current: timespec) -> Bool {
        if candidate.tv_sec != current.tv_sec {
            return candidate.tv_sec > current.tv_sec
        }
        return candidate.tv_nsec > current.tv_nsec
    }

    static func makeDate(from timestamp: timespec) -> Date {
        Date(
            timeIntervalSince1970: Double(timestamp.tv_sec)
                + Double(timestamp.tv_nsec) / 1_000_000_000
        )
    }
}
