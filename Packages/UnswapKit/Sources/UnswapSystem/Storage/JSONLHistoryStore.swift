import Darwin
import Foundation
import UnswapCore

/// JSON-lines history store backed by `~/Library/Application Support/Unswap/history.jsonl`.
public actor JSONLHistoryStore: HistoryStore {
    static let maxReadBytes = 8 * 1024 * 1024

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

        let flags = O_RDWR | O_CREAT | O_APPEND | O_CLOEXEC | O_NOFOLLOW
        let descriptor = open(fileURL.path, flags, mode_t(0o600))
        guard descriptor >= 0 else { throw posixError() }
        do {
            var info = stat()
            guard fstat(descriptor, &info) == 0 else { throw posixError() }
            guard (info.st_mode & S_IFMT) == S_IFREG else { throw POSIXError(.EPERM) }
            if (info.st_mode & 0o777) != 0o600 {
                guard fchmod(descriptor, mode_t(0o600)) == 0 else { throw posixError() }
            }
            if info.st_size > 0, !(try endsWithNewline(descriptor: descriptor, size: info.st_size)) {
                lineData.insert(0x0A, at: 0)
            }
            try writeAll(descriptor: descriptor, data: lineData)
            _ = close(descriptor)
        } catch {
            _ = close(descriptor)
            throw error
        }

        compactIfNeeded()
    }

    public func recent(limit: Int = 50) async throws -> [CleanupHistoryEntry] {
        guard limit > 0 else { return [] }
        return try await recentWithSummary(limit: limit).entries
    }

    /// Returns up to `limit` newest entries and summary totals.
    ///
    /// When the backing file exceeds 8 MiB, only the tail is read, so `summary` reflects
    /// entries within that bounded tail rather than older truncated records.
    public func recentWithSummary(
        limit: Int = 50
    ) async throws -> (entries: [CleanupHistoryEntry], summary: CleanupHistorySummary) {
        guard let data = try readBoundedData(from: fileURL) else {
            return ([], CleanupHistorySummary())
        }
        guard let text = String(bytes: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        let entries = try decodeEntries(in: text)
        let totalReclaimed = entries.reduce(UInt64(0)) { sum, entry in
            let (next, overflow) = sum.addingReportingOverflow(entry.reclaimedMemoryBytes ?? 0)
            return overflow ? .max : next
        }
        let summary = CleanupHistorySummary(
            totalCount: entries.count,
            totalReclaimedMemoryBytes: totalReclaimed
        )
        let slice = limit > 0 ? Array(entries.reversed().prefix(limit)) : []
        return (slice, summary)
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

    private func endsWithNewline(descriptor: Int32, size: off_t) throws -> Bool {
        var byte: UInt8 = 0
        while true {
            let bytesRead = pread(descriptor, &byte, 1, size - 1)
            if bytesRead < 0 {
                if errno == EINTR { continue }
                throw posixError()
            }
            guard bytesRead == 1 else { throw POSIXError(.EIO) }
            return byte == 0x0A
        }
    }

    private func writeAll(descriptor: Int32, data: Data) throws {
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var written = 0
            while written < raw.count {
                let result = write(descriptor, base.advanced(by: written), raw.count - written)
                if result < 0 {
                    if errno == EINTR { continue }
                    throw posixError()
                }
                written += result
            }
        }
    }

    private func readBoundedData(from url: URL) throws -> Data? {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        if descriptor < 0 {
            if errno == ENOENT { return nil }
            throw posixError()
        }
        defer { _ = close(descriptor) }

        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw posixError() }
        let fileType = info.st_mode & S_IFMT
        if fileType == S_IFDIR { throw POSIXError(.EISDIR) }
        guard fileType == S_IFREG else { throw POSIXError(.EPERM) }
        guard info.st_size > 0 else { return Data() }

        let maxBytes = Int64(Self.maxReadBytes)
        let truncated = info.st_size > maxBytes
        let offset: off_t = truncated ? info.st_size - maxBytes : 0
        // Peek one byte before the tail boundary so landing right after a newline keeps the first full line.
        let readOffset: off_t = truncated ? offset - 1 : 0
        let length = Int(info.st_size - readOffset)
        if truncated, lseek(descriptor, readOffset, SEEK_SET) < 0 {
            throw posixError()
        }

        var buffer = try readAllBytes(descriptor: descriptor, length: length)
        if truncated {
            if buffer.first == 0x0A {
                buffer.removeFirst()
            } else if let newlineIndex = buffer.firstIndex(of: 0x0A) {
                // Drop the partial leading line when tail-reading an oversized file.
                buffer.removeSubrange(buffer.startIndex...newlineIndex)
            }
        }
        return buffer
    }

    private func readAllBytes(descriptor: Int32, length: Int) throws -> Data {
        var buffer = Data(count: length)
        let totalRead = try buffer.withUnsafeMutableBytes { raw -> Int in
            guard let base = raw.baseAddress else { return 0 }
            var received = 0
            while received < length {
                let count = read(descriptor, base.advanced(by: received), length - received)
                if count < 0 {
                    if errno == EINTR { continue }
                    throw posixError()
                }
                if count == 0 { break }
                received += count
            }
            return received
        }
        buffer.removeSubrange(totalRead..<buffer.count)
        return buffer
    }

    private func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    /// Skips a torn or unknown line, but a file where no line decodes is unreadable, not empty.
    private func decodeEntries(in text: String) throws -> [CleanupHistoryEntry] {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let entries = lines.compactMap { try? decoder.decode(CleanupHistoryEntry.self, from: Data($0.utf8)) }
        if entries.isEmpty, !lines.isEmpty { throw CocoaError(.fileReadCorruptFile) }
        return entries
    }

    private func hasUnsupportedSchemaVersion(_ line: String) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let rawVersion = object["schemaVersion"] else {
            return false
        }
        guard let number = rawVersion as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(),
              let version = Int(exactly: number.doubleValue) else {
            return true
        }
        return version != 1
    }

    private func compactIfNeeded() {
        guard let data = try? readBoundedData(from: fileURL),
              let text = String(bytes: data, encoding: .utf8) else {
            return
        }
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard lines.count > maxEntries * 2 else { return }

        // Preserve the file when any record carries a schemaVersion other than 1 (e.g. from a newer build)
        // so compaction never drops future-schema entries.
        guard !lines.contains(where: hasUnsupportedSchemaVersion) else { return }

        // Nothing decodes (e.g. lines from a newer version): leave the file alone rather than empty it.
        guard let validEntries = try? decodeEntries(in: text) else { return }
        let kept = validEntries.suffix(maxEntries)
        let encodedLines = kept.compactMap { entry -> String? in
            guard let jsonData = try? encoder.encode(entry) else { return nil }
            return String(bytes: jsonData, encoding: .utf8)
        }
        let outputText = encodedLines.isEmpty ? "" : encodedLines.joined(separator: "\n") + "\n"
        let tempURL = fileURL.deletingLastPathComponent()
            .appendingPathComponent(".\(fileURL.lastPathComponent).tmp.\(UUID().uuidString)")
        let flags = O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW
        let descriptor = open(tempURL.path, flags, mode_t(0o600))
        guard descriptor >= 0 else { return }
        do {
            guard fchmod(descriptor, mode_t(0o600)) == 0 else { throw posixError() }
            try writeAll(descriptor: descriptor, data: Data(outputText.utf8))
            _ = close(descriptor)
            if rename(tempURL.path, fileURL.path) != 0 {
                _ = unlink(tempURL.path)
            }
        } catch {
            _ = close(descriptor)
            _ = unlink(tempURL.path)
        }
    }
}
