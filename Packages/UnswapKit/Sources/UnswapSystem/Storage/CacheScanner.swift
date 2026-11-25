import Darwin
import Foundation
import UnswapCore

/// Status and reclaimed size estimate for one allow-listed developer cache root on disk.
public struct CacheEntryStatus: Identifiable, Hashable, Sendable {
    public let root: DevToolCacheRoot
    public let fullPath: String
    public let displayPath: String
    public let sizeBytes: UInt64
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
        eligibility: CacheCleanupOutcome
    ) {
        self.root = root
        self.fullPath = fullPath
        self.displayPath = displayPath
        self.sizeBytes = sizeBytes
        self.eligibility = eligibility
    }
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

            let sizeBytes = Self.directoryAllocatedBytes(atPath: fullPath)
            let eligibility = await sink.dryRun(path: fullPath)
            entries.append(
                CacheEntryStatus(
                    root: root,
                    fullPath: fullPath,
                    displayPath: "~/\(root.relativePath)",
                    sizeBytes: sizeBytes,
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
    public func clean(
        rootID: String,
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
        return await sink.clean(path: "\(normalizedHome)/\(root.relativePath)")
    }

    private static func directoryAllocatedBytes(atPath path: String) -> UInt64 {
        var rootStatus = stat()
        guard lstat(path, &rootStatus) == 0 else { return 0 }
        let fileType = rootStatus.st_mode & S_IFMT
        if fileType == S_IFLNK { return 0 }
        if fileType != S_IFDIR {
            return UInt64(max(rootStatus.st_size, 0))
        }

        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey
        ]
        let enumerator = FileManager.default.enumerator(
            at: URL(fileURLWithPath: path),
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: nil
        )
        var total: UInt64 = 0
        while let itemURL = enumerator?.nextObject() as? URL {
            guard let values = try? itemURL.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isSymbolicLink == true {
                enumerator?.skipDescendants()
                continue
            }
            if values.isRegularFile == true {
                let bytes = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0
                total &+= UInt64(max(bytes, 0))
            }
        }
        return total
    }
}
