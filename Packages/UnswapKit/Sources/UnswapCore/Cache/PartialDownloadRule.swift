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
}
