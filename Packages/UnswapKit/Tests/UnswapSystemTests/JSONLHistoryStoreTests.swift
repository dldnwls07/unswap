import Darwin
import Foundation
import Testing
@testable import UnswapCore
@testable import UnswapSystem

struct JSONLHistoryStoreTests {
    private func entry(epoch: Int64, pid: PID, outcome: CleanupHistoryOutcome) -> CleanupHistoryEntry {
        CleanupHistoryEntry(
            recordedAtEpochSeconds: epoch,
            process: CleanupHistoryProcess(pid: pid, startMicros: UInt64(pid), tool: .gradle, beforeMemoryBytes: 100),
            outcome: outcome
        )
    }

    @Test func preservesFutureSchemaLinesWhenCompactingMixedFiles() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("unswap-hist-mixed-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("history.jsonl")
        let futureLine = """
        {"schemaVersion":2,"recordedAtEpochSeconds":50,\
        "process":{"pid":999,"startMicros":9,"tool":"gradle","beforeMemoryBytes":10},"outcome":"exited"}
        """
        try Data((futureLine + "\n").utf8).write(to: fileURL)

        let store = JSONLHistoryStore(fileURL: fileURL, maxEntries: 2)
        // 1 v2 entry + 4 v1 entries = 5 lines (> maxEntries * 2 = 4).
        for index in 1...4 {
            try await store.append(entry(epoch: Int64(index * 100), pid: PID(100 + index), outcome: .exited))
        }

        let raw = try #require(String(bytes: Data(contentsOf: fileURL), encoding: .utf8))
        #expect(raw.contains("\"schemaVersion\":2"))
        #expect(try await store.recent(limit: 10).map(\.pid) == [104, 103, 102, 101])
    }

    @Test func preservesLineStartingExactlyAtTailBoundary() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("unswap-hist-boundary-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let item = CleanupHistoryEntry(
            recordedAtEpochSeconds: 100,
            process: CleanupHistoryProcess(pid: 321, startMicros: 7, tool: .gradle, beforeMemoryBytes: 500),
            outcome: .exited,
            measurement: CleanupHistoryMeasurement(
                reclaimedMemoryBytes: 300, respawned: false, measuredAfterSeconds: 10
            )
        )
        let entryLine = try JSONEncoder().encode(item) + Data([0x0A])
        let prefix = Data("padding\n".utf8)
        let fillerCount = JSONLHistoryStore.maxReadBytes - entryLine.count
        let filler = Data(repeating: 0x20, count: fillerCount - 1) + Data([0x0A])
        let boundaryData = prefix + entryLine + filler
        #expect(boundaryData.count == prefix.count + JSONLHistoryStore.maxReadBytes)
        #expect(boundaryData[prefix.count - 1] == 0x0A)

        let fileURL = dir.appendingPathComponent("boundary.jsonl")
        try boundaryData.write(to: fileURL)
        let result = try await JSONLHistoryStore(fileURL: fileURL).recentWithSummary(limit: 10)
        #expect(result.entries == [item])
        #expect(result.summary == CleanupHistorySummary(totalCount: 1, totalReclaimedMemoryBytes: 300))
    }

    @Test func tightensPermissionsAndSeparatesLinesWithoutTrailingNewline() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("unswap-hist-perms-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let first = entry(epoch: 100, pid: 101, outcome: .exited)
        let second = entry(epoch: 200, pid: 102, outcome: .exited)
        let fileURL = dir.appendingPathComponent("history.jsonl")
        try JSONEncoder().encode(first).write(to: fileURL)
        #expect(chmod(fileURL.path, mode_t(0o644)) == 0)

        let store = JSONLHistoryStore(fileURL: fileURL)
        try await store.append(second)

        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        #expect(attrs[.posixPermissions] as? Int == 0o600)
        #expect(try await store.recent(limit: 10) == [second, first])
    }
}
