import Darwin
import Foundation
import UnswapCore

/// JSON-lines history store backed by `~/Library/Application Support/Unswap/history.jsonl`.
public actor JSONLHistoryStore: HistoryStore {
    public let fileURL: URL
    private let maxEntries: Int
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(fileURL: URL? = nil, maxEntries: Int = 500) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.fileURL = base
                .appendingPathComponent("Unswap", isDirectory: true)
                .appendingPathComponent("history.jsonl")
        }
        self.maxEntries = max(1, maxEntries)
    }

    public func append(_ entry: CleanupHistoryEntry) async throws {
        let dirURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: dirURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        try withHistoryLock {
            try appendLocked(entry)
        }
    }

    private func appendLocked(_ entry: CleanupHistoryEntry) throws {
        var lineData = try encoder.encode(entry)
        lineData.append(0x0A)
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            guard FileManager.default.createFile(
                atPath: fileURL.path,
                contents: lineData,
                attributes: [.posixPermissions: 0o600]
            ) else { throw CocoaError(.fileWriteUnknown) }
            return
        }

        let handle = try FileHandle(forWritingTo: fileURL)
        do {
            try handle.seekToEnd()
            try handle.write(contentsOf: lineData)
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }

        compactIfNeeded()
    }

    public func recent(limit: Int = 50) async throws -> [CleanupHistoryEntry] {
        guard limit > 0, FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        guard let text = String(bytes: data, encoding: .utf8) else {
            return []
        }
        let entries = decodeEntries(in: text)
        return Array(entries.reversed().prefix(limit))
    }

    public func clear() throws {
        do {
            try withHistoryLock {
                guard unlink(fileURL.path) == 0 else { throw posixError() }
            }
        } catch let error as POSIXError where error.code == .ENOENT {
            // A history directory or file that has never been created is already empty.
        }
    }

    private func withHistoryLock(_ operation: () throws -> Void) throws {
        // CLI writes and app clears share this path even when compaction replaces the log's inode.
        let lockPath = fileURL.appendingPathExtension("lock").path
        let descriptor = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        guard descriptor >= 0 else { throw posixError() }
        defer { _ = close(descriptor) }
        while flock(descriptor, LOCK_EX) != 0 {
            guard errno == EINTR else { throw posixError() }
        }
        try operation()
    }

    private func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private func decodeEntries(in text: String) -> [CleanupHistoryEntry] {
        text.split(whereSeparator: \.isNewline).compactMap { rawLine in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return nil }
            return try? decoder.decode(CleanupHistoryEntry.self, from: Data(line.utf8))
        }
    }

    private func compactIfNeeded() {
        guard let data = try? Data(contentsOf: fileURL),
              let text = String(bytes: data, encoding: .utf8) else {
            return
        }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.count > maxEntries * 2 else { return }

        let validEntries = decodeEntries(in: text)
        let kept = validEntries.suffix(maxEntries)
        let encodedLines = kept.compactMap { entry -> String? in
            guard let jsonData = try? encoder.encode(entry) else { return nil }
            return String(bytes: jsonData, encoding: .utf8)
        }
        let outputText = encodedLines.isEmpty ? "" : encodedLines.joined(separator: "\n") + "\n"
        try? Data(outputText.utf8).write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
