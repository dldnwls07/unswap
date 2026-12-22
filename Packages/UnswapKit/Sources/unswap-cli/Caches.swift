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

struct CachesJSONEntry: Encodable, Equatable {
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
    /// What left a sweep root's partial downloads behind, largest first. Omitted for whole roots.
    var partialDownloadSources: [PartialDownloadSource]?

    init(
        id: String,
        path: String,
        category: String,
        safety: String,
        recovery: String,
        sizeBytes: UInt64,
        fileCount: Int,
        lastModifiedAt: String?,
        eligible: Bool,
        refusalReason: String?
    ) {
        self.id = id
        self.path = path
        self.category = category
        self.safety = safety
        self.recovery = recovery
        self.sizeBytes = sizeBytes
        self.fileCount = fileCount
        self.lastModifiedAt = lastModifiedAt
        self.eligible = eligible
        self.refusalReason = refusalReason
    }

    init(entry: CacheEntryStatus) {
        self.init(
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
        partialDownloadSources = entry.partialDownloadSources.isEmpty ? nil : entry.partialDownloadSources
    }
}

func runCaches(_ command: CachesCommand) async throws -> Int32 {
    switch command {
    case .list(let json):
        let entries = await CacheScanner().scan().map(CachesJSONEntry.init(entry:))
        if json {
            return printJSON(entries)
        }
        print(formatCachesList(entries))
        return 0
    case .clean(let rootID, let dryRun):
        return await cleanCache(rootID: rootID, dryRun: dryRun)
    }
}

func encodeCachesJSON(_ payload: [CachesJSONEntry]) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(payload)
}

private func printJSON(_ payload: [CachesJSONEntry]) -> Int32 {
    do {
        let data = try encodeCachesJSON(payload)
        guard let text = String(bytes: data, encoding: .utf8) else {
            writeCLIStderr("Failed to encode caches JSON: output was not valid UTF-8.")
            return 1
        }
        print(text)
        return 0
    } catch {
        writeCLIStderr("Failed to encode caches JSON: \(error.localizedDescription)")
        return 1
    }
}

func formatCachesList(_ entries: [CachesJSONEntry]) -> String {
    guard !entries.isEmpty else {
        return "No allow-listed developer caches found."
    }
    var lines: [String] = []
    var totalReclaimable: UInt64 = 0
    for entry in entries {
        let sizeText = ByteCountFormatter.string(fromByteCount: Int64(clamping: entry.sizeBytes), countStyle: .file)
        let statusText = entry.refusalReason.map { "refused: \($0)" } ?? "eligible"
        if entry.eligible { totalReclaimable &+= entry.sizeBytes }
        let source = entry.partialDownloadSources?.first.map { top in
            "\tmostly from \(top.name) (\(top.fileCount) file\(top.fileCount == 1 ? "" : "s"))"
        }
        lines.append("\(entry.id)\t\(entry.safety)\t\(sizeText)\t\(entry.path)\t\(statusText)\(source ?? "")")
    }
    let totalText = ByteCountFormatter.string(fromByteCount: Int64(clamping: totalReclaimable), countStyle: .file)
    lines.append("Total reclaimable: \(totalText)")
    return lines.joined(separator: "\n")
}

func formatUnknownCacheError(rootID: String) -> String {
    "Refused: unknown cache id '\(rootID)'."
}

func formatCacheRefusal(displayPath: String, reason: String) -> String {
    "Refused \(displayPath): \(reason)."
}

func formatCacheFailure(displayPath: String, message: String) -> String {
    "Failed to clean \(displayPath): \(message)"
}

func formatCacheCleaned(displayPath: String, trashed: Bool, dryRun: Bool) -> String {
    if dryRun {
        return "Dry run: would move \(displayPath) to Trash."
    }
    return trashed ? "Moved \(displayPath) to Trash." : "Removed \(displayPath)."
}

/// A sweep root moves only its abandoned partial downloads, so the message must not name the whole folder.
func cleanupTargetDescription(for root: DevToolCacheRoot) -> String {
    root.partialDownloadsOnly
        ? "abandoned partial downloads in ~/\(root.relativePath)"
        : "~/\(root.relativePath)"
}

private func cleanCache(rootID: String, dryRun: Bool) async -> Int32 {
    guard let root = DevToolCacheCatalog.roots.first(where: { $0.id == rootID }) else {
        writeCLIStderr(formatUnknownCacheError(rootID: rootID))
        return 1
    }
    let displayPath = cleanupTargetDescription(for: root)

    switch await CacheScanner().clean(rootID: rootID, dryRun: dryRun) {
    case .wouldClean:
        print(formatCacheCleaned(displayPath: displayPath, trashed: true, dryRun: true))
        return 0
    case .cleaned(_, let trashed):
        print(formatCacheCleaned(displayPath: displayPath, trashed: trashed, dryRun: false))
        return 0
    case .refused(let reason):
        writeCLIStderr(formatCacheRefusal(displayPath: displayPath, reason: describeRefusal(reason)))
        return 1
    case .failed(let message):
        writeCLIStderr(formatCacheFailure(displayPath: displayPath, message: message))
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
