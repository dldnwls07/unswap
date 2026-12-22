import Foundation

/// Recognizes files a downloader left behind when it was killed mid-write, such as a hook with a timeout
/// that restarts the same model download on every run. A live download keeps writing its file, so a
/// matching name that nobody wrote to for `staleAfter` is no longer in progress.
public enum PartialDownloadRule {
    public static let staleAfter: TimeInterval = 60 * 60

    public static func isAbandoned(fileName: String, modifiedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(modifiedAt) >= staleAfter && hasPartialName(fileName)
    }

    /// Only `<file>.tmp.<pid>.<random>`, the temp name atomic writers such as transformers.js use. The pid
    /// makes every attempt a new name, so nothing ever resumes it. Suffixes like `.part` or `.incomplete`
    /// are left out: downloaders resume them, and installed packages ship real files with those names.
    static func hasPartialName(_ fileName: String) -> Bool {
        let name = fileName.lowercased()
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 4, !parts[0].isEmpty, parts[parts.count - 3] == "tmp",
              let last = parts.last, !last.isEmpty else {
            return false
        }
        let pid = parts[parts.count - 2]
        return !pid.isEmpty && pid.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// What left a partial download behind: the first folder below the sweep root, such as `ruflo` in
    /// `~/.cache` or one npx run's folder in `~/.npm/_npx`. Nil for a file directly in the root.
    public static func sourceFolder(ofFile path: String, inRoot rootPath: String) -> String? {
        guard path.hasPrefix(rootPath + "/") else { return nil }
        let parts = path.dropFirst(rootPath.count + 1).split(separator: "/", maxSplits: 1)
        return parts.count == 2 ? String(parts[0]) : nil
    }
}

/// One source of abandoned partial downloads in a sweep root, as found by the last scan.
public struct PartialDownloadSource: Hashable, Sendable, Codable {
    public let name: String
    public let fileCount: Int
    public let sizeBytes: UInt64

    public init(name: String, fileCount: Int, sizeBytes: UInt64) {
        self.name = name
        self.fileCount = fileCount
        self.sizeBytes = sizeBytes
    }
}
