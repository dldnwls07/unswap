import Darwin
import Foundation
import UnswapCore

// MARK: - Partial download sweep

extension CacheScanner {
    /// Walks the root again at cleanup time (and for dry runs), so only files that are abandoned now are
    /// offered to the sink, which checks each one again before moving it.
    func cleanPartialDownloads(
        in root: DevToolCacheRoot,
        path: String,
        home: String,
        sink: CacheCleanupSink,
        dryRun: Bool
    ) async -> CacheCleanupOutcome {
        let eligibility = await sink.dryRun(path: path)
        guard case .wouldClean = eligibility else { return eligibility }
        let now = Date()
        guard let matches = Self.findPartialDownloads(atPath: path, home: home, now: now) else {
            return .failed("Cleanup was cancelled.")
        }
        if dryRun {
            for file in matches.paths {
                if case .wouldClean = await sink.dryRunPartialDownload(path: file, in: root, now: now) {
                    return .wouldClean(root)
                }
            }
            return .refused(.missing)
        }
        var cleanedCount = 0
        var firstFailure: String?
        for file in matches.paths {
            switch await sink.cleanPartialDownload(path: file, in: root, now: now) {
            case .cleaned: cleanedCount += 1
            case .failed(let message): firstFailure = firstFailure ?? message
            case .refused, .wouldClean: continue
            }
        }
        if let firstFailure {
            return .failed("Moved \(cleanedCount) of \(matches.paths.count) files to Trash; \(firstFailure)")
        }
        return cleanedCount > 0 ? .cleaned(root, trashed: true) : .refused(.missing)
    }

    /// Finds abandoned partial downloads below `path` without following symlinks or entering protected
    /// folders such as `~/.cache/huggingface`. Hardlinked files are skipped: trashing one frees nothing.
    static func findPartialDownloads(atPath path: String, home: String, now: Date) -> PartialDownloadMatches? {
        path.withCString { cPath in
            var pathPointers: [UnsafeMutablePointer<CChar>?] = [UnsafeMutablePointer(mutating: cPath), nil]
            guard let tree = pathPointers.withUnsafeMutableBufferPointer({ buffer in
                fts_open(buffer.baseAddress, FTS_PHYSICAL | FTS_NOCHDIR, nil)
            }) else {
                return PartialDownloadMatches(
                    metrics: DirectoryMetrics(sizeBytes: 0, fileCount: 0, lastModifiedAt: nil), paths: []
                )
            }
            defer { fts_close(tree) }
            return collectPartialDownloads(tree, home: home, now: now)
        }
    }

    private static func collectPartialDownloads(
        _ tree: UnsafeMutablePointer<FTS>,
        home: String,
        now: Date
    ) -> PartialDownloadMatches? {
        var total: UInt64 = 0
        var latestModified: Date?
        var paths: [String] = []
        var sizes: [UInt64] = []
        var entryCount = 0
        let ownRootPaths = Set(DevToolCacheCatalog.roots.filter { !$0.partialDownloadsOnly }.map {
            "\(home)/\($0.relativePath)"
        })

        while let entryPointer = fts_read(tree) {
            entryCount &+= 1
            if entryCount & 63 == 0, Task.isCancelled { return nil }
            let entry = entryPointer.pointee
            let info = Int32(entry.fts_info)
            guard info == FTS_D || info == FTS_F, let statPointer = entry.fts_statp,
                  let cEntryPath = entry.fts_path else { continue }
            let entryPath = String(cString: cEntryPath)
            if info == FTS_D {
                // Other catalog roots are measured and cleaned whole; counting their files here too would
                // add them to the total twice.
                if DevToolCacheCatalog.isSensitivePath(entryPath, home: home) || ownRootPaths.contains(entryPath) {
                    fts_set(tree, entryPointer, FTS_SKIP)
                }
                continue
            }
            let fileStat = statPointer.pointee
            guard fileStat.st_nlink <= 1 else { continue }
            let modifiedAt = makeDate(from: fileStat.st_mtimespec)
            let fileName = (entryPath as NSString).lastPathComponent
            guard PartialDownloadRule.isAbandoned(fileName: fileName, modifiedAt: modifiedAt, now: now) else {
                continue
            }
            paths.append(entryPath)
            sizes.append(allocatedBytes(for: fileStat))
            total &+= sizes[sizes.count - 1]
            if latestModified.map({ modifiedAt > $0 }) ?? true { latestModified = modifiedAt }
        }

        guard !Task.isCancelled else { return nil }
        return PartialDownloadMatches(
            metrics: DirectoryMetrics(sizeBytes: total, fileCount: paths.count, lastModifiedAt: latestModified),
            paths: paths,
            sizes: sizes
        )
    }
}
