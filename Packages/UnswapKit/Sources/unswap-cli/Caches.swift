import Foundation
import UnswapCore
import UnswapSystem

enum CachesCommand: Equatable {
    case list(json: Bool)
    case clean(rootID: String, dryRun: Bool)

    static func parse(_ arguments: ArraySlice<String>) throws(ArgumentError) -> CachesCommand {
        guard let first = arguments.first else {
            return .list(json: false)
        }
        if first == "--json" {
            if let extra = arguments.dropFirst().first { throw .unexpected(extra) }
            return .list(json: true)
        }
        if first == "clean" {
            return try parseClean(arguments.dropFirst())
        }
        throw .unexpected(first)
    }

    private static func parseClean(_ arguments: ArraySlice<String>) throws(ArgumentError) -> CachesCommand {
        var rootID: String?
        var dryRun = false
        for arg in arguments {
            if arg == "--dry-run" {
                dryRun = true
            } else if rootID == nil, !arg.hasPrefix("-") {
                rootID = arg
            } else {
                throw .unexpected(arg)
            }
        }
        guard let id = rootID else { throw ArgumentError(reason: "Missing <id>.") }
        return .clean(rootID: id, dryRun: dryRun)
    }
}

private struct CachesJSONEntry: Encodable {
    let id: String
    let path: String
    let category: String
    let safety: String
    let recovery: String
    let sizeBytes: UInt64
    let fileCount: Int
    let lastModifiedAt: String?
    let eligible: Bool
    let refusalReason: String?
}

func runCaches(_ command: CachesCommand) async throws -> Int32 {
    switch command {
    case .list(let json):
        let entries = await CacheScanner().scan()
        if json {
            try printJSON(entries)
        } else {
            printList(entries)
        }
        return 0
    case .clean(let rootID, let dryRun):
        return await cleanCache(rootID: rootID, dryRun: dryRun)
    }
}

private func printJSON(_ entries: [CacheEntryStatus]) throws {
    let payload = entries.map { entry in
        CachesJSONEntry(
            id: entry.id,
            path: entry.displayPath,
            category: entry.root.category.rawValue,
            safety: entry.root.safetyLevel.rawValue,
            recovery: entry.root.recoveryMode.rawValue,
            sizeBytes: entry.sizeBytes,
            fileCount: entry.fileCount,
            lastModifiedAt: entry.lastModifiedAt?.ISO8601Format(),
            eligible: entry.canClean,
            refusalReason: entry.refusalReason.map(describeRefusal)
        )
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(payload)
    if let text = String(bytes: data, encoding: .utf8) {
        print(text)
    }
}

private func printList(_ entries: [CacheEntryStatus]) {
    guard !entries.isEmpty else {
        print("No allow-listed developer caches found.")
        return
    }
    var totalReclaimable: UInt64 = 0
    for entry in entries {
        let sizeText = ByteCountFormatter.string(fromByteCount: Int64(clamping: entry.sizeBytes), countStyle: .file)
        let statusText = entry.refusalReason.map { "refused: \(describeRefusal($0))" } ?? "eligible"
        if entry.canClean { totalReclaimable &+= entry.sizeBytes }
        let safetyText = entry.root.safetyLevel.rawValue
        print("\(entry.id)\t\(safetyText)\t\(sizeText)\t\(entry.displayPath)\t\(statusText)")
    }
    let totalText = ByteCountFormatter.string(fromByteCount: Int64(clamping: totalReclaimable), countStyle: .file)
    print("Total reclaimable: \(totalText)")
}

private func cleanCache(rootID: String, dryRun: Bool) async -> Int32 {
    guard let root = DevToolCacheCatalog.roots.first(where: { $0.id == rootID }) else {
        writeCLIStderr("Refused: unknown cache id '\(rootID)'.")
        return 1
    }
    let displayPath = "~/\(root.relativePath)"

    if dryRun {
        guard let normalizedHome = DevToolCacheCatalog.normalizeLexicalPath(NSHomeDirectory()),
              normalizedHome != "/" else {
            writeCLIStderr("Refused: invalid home directory.")
            return 1
        }
        let sink = CacheCleanupSink(
            fileSystem: DarwinFileSystemGuard(),
            home: normalizedHome,
            gradleOwnerProbe: DarwinFileSystemGuard.liveGradleOwnerProbe()
        )
        switch await sink.dryRun(path: "\(normalizedHome)/\(root.relativePath)") {
        case .wouldClean:
            print("Dry run: would move \(displayPath) to Trash.")
            return 0
        case .refused(let reason):
            writeCLIStderr("Refused \(displayPath): \(describeRefusal(reason)).")
            return 1
        case .cleaned, .failed:
            return 1
        }
    }

    switch await CacheScanner().clean(rootID: rootID) {
    case .cleaned(_, let trashed):
        print(trashed ? "Moved \(displayPath) to Trash." : "Removed \(displayPath).")
        return 0
    case .refused(let reason):
        writeCLIStderr("Refused \(displayPath): \(describeRefusal(reason)).")
        return 1
    case .failed(let message):
        writeCLIStderr("Failed to clean \(displayPath): \(message)")
        return 1
    case .wouldClean:
        return 1
    }
}

private func describeRefusal(_ reason: CacheRefusalReason) -> String {
    switch reason {
    case .outsideHome: "outside home"
    case .notInAllowList: "not in allow-list"
    case .sensitivePathProtected: "sensitive path"
    case .containerUserFolderAlias: "container user folder alias"
    case .symlinkInPath: "symlink in path"
    case .systemProtected: "protected by macOS"
    case .excludedByUser: "excluded by user"
    case .ownerActive(let info): "owner active (\(info))"
    case .ownerUnknown(let detail): "owner unknown (\(detail))"
    case .missing: "missing on disk"
    }
}
