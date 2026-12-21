import Darwin
import Foundation
import Synchronization
import Testing
@testable import UnswapCore
@testable import UnswapSystem

@Test func fileSystemGuardDetectsSymlinksAndImmutableFlags() throws {
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory.appendingPathComponent("unswap-guard-\(UUID())")
    try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: root) }

    let fileGuard = DarwinFileSystemGuard()
    let realParent = root.appendingPathComponent("real/nested")
    try fileManager.createDirectory(at: realParent, withIntermediateDirectories: true)
    let cleanTarget = realParent.appendingPathComponent("cache")
    try fileManager.createDirectory(at: cleanTarget, withIntermediateDirectories: true)

    #expect(fileGuard.exists(atPath: cleanTarget.path))
    #expect(!fileGuard.hasSymlinkBelowHome(cleanTarget.path, home: root.path))

    let symlinkTarget = root.appendingPathComponent("link-target")
    try fileManager.createSymbolicLink(at: symlinkTarget, withDestinationURL: cleanTarget)
    #expect(fileGuard.exists(atPath: symlinkTarget.path))
    #expect(fileGuard.hasSymlinkBelowHome(symlinkTarget.path, home: root.path))

    let nestedUnderSymlink = symlinkTarget.appendingPathComponent("deep")
    #expect(fileGuard.hasSymlinkBelowHome(nestedUnderSymlink.path, home: root.path))

    let missingLeaf = symlinkTarget.appendingPathComponent("nonexistent/child")
    let resolvedPtr = try #require(realpath(cleanTarget.path, nil))
    defer { free(resolvedPtr) }
    let resolvedClean = String(cString: resolvedPtr)
    #expect(fileGuard.resolveSymlinks(atPath: missingLeaf.path) == resolvedClean + "/nonexistent/child")
    #expect(fileGuard.hasSymlinkBelowHome(missingLeaf.path, home: root.path))

    let lockedFile = root.appendingPathComponent("immutable.txt")
    #expect(fileManager.createFile(atPath: lockedFile.path, contents: Data("locked".utf8)))
    #expect(chflags(lockedFile.path, UInt32(UF_IMMUTABLE)) == 0)
    defer { _ = chflags(lockedFile.path, 0) }
    #expect(fileGuard.isProtectedFromDeletion(atPath: lockedFile.path))
}

private let sampleReleaseJSON = """
[
  {
    "tag_name": "v0.3.0",
    "html_url": "https://github.com/dldnwls07/unswap/releases/tag/v0.3.0",
    "body": "Notes",
    "draft": false,
    "prerelease": false,
    "assets": [
      {
        "name": "Unswap-0.3.0.dmg",
        "browser_download_url": "https://github.com/dldnwls07/unswap/releases/download/v0.3.0/Unswap-0.3.0.dmg"
      }
    ]
  }
]
"""

private final class StubFetchState: Sendable {
    let requestCount = Mutex(0)
    let statusCode = Mutex(200)
}

private func makeStubUpdateChecker(suite: String, state: StubFetchState) -> UpdateChecker {
    UpdateChecker(
        currentVersion: "0.1.0",
        suiteName: suite,
        fetch: { request in
            state.requestCount.withLock { $0 += 1 }
            let code = state.statusCode.withLock { $0 }
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(
                url: url, statusCode: code, httpVersion: nil, headerFields: nil
            ))
            return (Data(sampleReleaseJSON.utf8), response)
        }
    )
}

@Test func updateCheckerEnforcesWeeklyIntervalRateLimitAndSkip() async throws {
    let suite = "unswap-update-tests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let fetchState = StubFetchState()
    let checker = makeStubUpdateChecker(suite: suite, state: fetchState)

    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let firstDue = await checker.checkIfDue(now: start)
    if case .available(let offer, _) = firstDue {
        #expect(offer.version == "0.3.0")
    } else {
        Issue.record("expected update available on first check, got \(String(describing: firstDue))")
    }
    #expect(fetchState.requestCount.withLock { $0 } == 1)

    let oneDayLater = start.addingTimeInterval(24 * 60 * 60)
    #expect(await checker.checkIfDue(now: oneDayLater) == nil)
    #expect(fetchState.requestCount.withLock { $0 } == 1)

    checker.skip(version: "0.3.0")
    #expect(checker.skippedVersion == "0.3.0")
    let eightDaysLater = start.addingTimeInterval(8 * 24 * 60 * 60)
    #expect(await checker.checkIfDue(now: eightDaysLater) == .upToDate(checkedAt: eightDaysLater))
    #expect(fetchState.requestCount.withLock { $0 } == 2)

    fetchState.statusCode.withLock { $0 = 429 }
    #expect(await checker.checkNow(now: eightDaysLater) == .rateLimited)

    fetchState.statusCode.withLock { $0 = 500 }
    if case .failed = await checker.checkNow(now: eightDaysLater) {} else {
        Issue.record("expected HTTP 500 to fail")
    }

    let invalidChecker = UpdateChecker(
        currentVersion: "not-a-semver",
        suiteName: suite,
        fetch: { _ in
            Issue.record("invalid currentVersion should fail before network call")
            throw URLError(.badURL)
        }
    )
    if case .failed = await invalidChecker.checkNow(now: eightDaysLater) {} else {
        Issue.record("expected invalid version to fail")
    }
}

@Test func updateCadencePersistsAndNeverMakesAnAutomaticRequestWhenDisabled() async throws {
    let suite = "unswap-update-tests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let fetchState = StubFetchState()
    let checker = makeStubUpdateChecker(suite: suite, state: fetchState)

    #expect(checker.cadence == .weekly)
    checker.setCadence(.never)
    let reopened = makeStubUpdateChecker(suite: suite, state: fetchState)
    #expect(reopened.cadence == .never)
    #expect(await reopened.checkIfDue(atLaunch: true) == nil)
    #expect(await reopened.checkIfDue() == nil)
    #expect(fetchState.requestCount.withLock { $0 } == 0)

    _ = await reopened.checkNow()
    checker.setCadence(.atLaunch)
    #expect(await checker.checkIfDue() == nil)
    #expect(await checker.checkIfDue(atLaunch: true) != nil)
    #expect(await checker.checkIfDue() == nil)
    #expect(fetchState.requestCount.withLock { $0 } == 2)

    checker.setCadence(.weekly)
    fetchState.statusCode.withLock { $0 = 429 }
    let nextWeek = Date().addingTimeInterval(8 * 24 * 60 * 60)
    #expect(await checker.checkIfDue(now: nextWeek) == nil)
    #expect(await checker.checkIfDue(now: nextWeek) == nil)
    #expect(fetchState.requestCount.withLock { $0 } == 3)
}

private func historyTestEntry(epoch: Int64, pid: PID, outcome: CleanupHistoryOutcome) -> CleanupHistoryEntry {
    CleanupHistoryEntry(
        recordedAtEpochSeconds: epoch,
        process: CleanupHistoryProcess(pid: pid, startMicros: UInt64(pid), tool: .gradle, beforeMemoryBytes: 100),
        outcome: outcome
    )
}

@Test func jsonlHistoryStoreAppendsReadsNewestFirstHandlesCorruptLinesAndCompacts() async throws {
    let baseDir = FileManager.default.temporaryDirectory
    let dir = baseDir.appendingPathComponent("unswap-history-\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let fileURL = dir.appendingPathComponent("history.jsonl")
    let store = JSONLHistoryStore(fileURL: fileURL, maxEntries: 3)

    let first = CleanupHistoryEntry(
        recordedAtEpochSeconds: 100,
        process: CleanupHistoryProcess(pid: 101, startMicros: 11, tool: .gradle, beforeMemoryBytes: 400_000_000),
        outcome: .exited,
        measurement: CleanupHistoryMeasurement(
            reclaimedMemoryBytes: 400_000_000, respawned: false, measuredAfterSeconds: 10
        )
    )
    let second = CleanupHistoryEntry(
        recordedAtEpochSeconds: 200,
        process: CleanupHistoryProcess(pid: 102, startMicros: 22, tool: .kotlinDaemon, beforeMemoryBytes: 250_000_000),
        outcome: .skipped,
        skipReasonCode: "protected"
    )
    try await store.append(first)
    try await store.append(second)

    let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
    #expect(attrs[.posixPermissions] as? Int == 0o600)
    #expect(try await store.recent(limit: 10) == [second, first])

    let handle = try FileHandle(forWritingTo: fileURL)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("{not-valid-json}\n".utf8))
    try handle.close()
    #expect(try await store.recent(limit: 10) == [second, first])

    for index in 3...6 {
        try await store.append(historyTestEntry(epoch: Int64(index * 100), pid: PID(100 + index), outcome: .exited))
    }

    let compacted = try await store.recent(limit: 10)
    #expect(compacted.map(\.pid) == [106, 105, 104])

    for index in 7...8 {
        try await store.append(historyTestEntry(epoch: Int64(index * 100), pid: PID(100 + index), outcome: .exited))
    }
    let afterExtra = try await store.recent(limit: 10)
    #expect(afterExtra.map(\.pid) == [108, 107, 106, 105, 104])

    let rawText = try #require(String(bytes: Data(contentsOf: fileURL), encoding: .utf8))
    #expect(!rawText.contains("not-valid-json"))
    #expect(!rawText.contains("executablePath") && !rawText.contains("workingDirectory"))
    #expect(!rawText.contains("arguments"))
}

@Test func historyClearWorksAcrossStoresAndRefusesDirectories() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("unswap-history-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let fileURL = dir.appendingPathComponent("history.jsonl")
    let store = JSONLHistoryStore(fileURL: fileURL)
    let appStore = JSONLHistoryStore(fileURL: fileURL)
    let first = historyTestEntry(epoch: 100, pid: 101, outcome: .exited)
    try await appStore.clear()
    try await store.append(first)
    try await appStore.clear()
    try await appStore.clear()
    #expect(try await store.recent().isEmpty)
    #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    try await store.append(first)
    #expect(try await appStore.recent() == [first])
    try await appStore.clear()
    try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: false)
    await #expect(throws: POSIXError.self) { try await store.clear() }
    #expect(FileManager.default.fileExists(atPath: fileURL.path))
}

@Test func historyStoreReflectsExternalRewrite() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("unswap-history-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let fileURL = dir.appendingPathComponent("history.jsonl")
    let store = JSONLHistoryStore(fileURL: fileURL)
    let first = historyTestEntry(epoch: 100, pid: 101, outcome: .exited)
    let second = historyTestEntry(epoch: 200, pid: 102, outcome: .exited)
    try await store.append(first)
    try await store.append(second)
    #expect(try await store.recent(limit: 10) == [second, first])

    let keptLine = try JSONEncoder().encode(first) + Data([0x0A])
    try keptLine.write(to: fileURL, options: .atomic)
    #expect(try await store.recent(limit: 10) == [first])
}

@Test func unreadableHistoryThrowsInsteadOfLookingEmpty() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let fileURL = directory.appendingPathComponent("history.jsonl")
    try Data([0xFF, 0xFE, 0xFD]).write(to: fileURL)
    await #expect(throws: (any Error).self) {
        _ = try await JSONLHistoryStore(fileURL: fileURL).recent(limit: 10)
    }
    // Valid UTF-8 where no line decodes is unreadable too, not "no history".
    try Data("{\"schemaVersion\": 99}\nnot json\n".utf8).write(to: fileURL)
    await #expect(throws: (any Error).self) {
        _ = try await JSONLHistoryStore(fileURL: fileURL).recent(limit: 10)
    }
}

@Test func historyStoreHandlesTornLinesSymlinksFutureSchemaAndSummary() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("unswap-hist-hardening-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let fileURL = dir.appendingPathComponent("history.jsonl")
    try Data("{\"truncated".utf8).write(to: fileURL)
    let store = JSONLHistoryStore(fileURL: fileURL, maxEntries: 50)
    let first = CleanupHistoryEntry(
        recordedAtEpochSeconds: 100,
        process: CleanupHistoryProcess(pid: 101, startMicros: 1, tool: .gradle, beforeMemoryBytes: 500),
        outcome: .exited,
        measurement: CleanupHistoryMeasurement(reclaimedMemoryBytes: 400, respawned: false, measuredAfterSeconds: 10)
    )
    let second = CleanupHistoryEntry(
        recordedAtEpochSeconds: 100,
        process: CleanupHistoryProcess(pid: 101, startMicros: 1, tool: .gradle, beforeMemoryBytes: 300),
        outcome: .exited,
        measurement: CleanupHistoryMeasurement(reclaimedMemoryBytes: 250, respawned: false, measuredAfterSeconds: 10)
    )
    try await store.append(first)
    try await store.append(second)
    let result = try await store.recentWithSummary(limit: 1)
    #expect(result.entries == [second])
    #expect(result.summary == CleanupHistorySummary(totalCount: 2, totalReclaimedMemoryBytes: 650))

    let symlinkURL = dir.appendingPathComponent("link.jsonl")
    try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: fileURL)
    let symlinkStore = JSONLHistoryStore(fileURL: symlinkURL)
    await #expect(throws: POSIXError.self) {
        try await symlinkStore.append(first)
    }
    await #expect(throws: POSIXError.self) {
        _ = try await symlinkStore.recent(limit: 10)
    }

    let futureURL = dir.appendingPathComponent("future.jsonl")
    let futureJSON = """
    {"schemaVersion":99,"recordedAtEpochSeconds":100,\
    "process":{"pid":1,"startMicros":1,"tool":"gradle","beforeMemoryBytes":10},"outcome":"exited"}
    """
    try Data((futureJSON + "\n").utf8).write(to: futureURL)
    await #expect(throws: (any Error).self) {
        _ = try await JSONLHistoryStore(fileURL: futureURL).recent(limit: 10)
    }
}

@Test func historyStoreTailReadsOversizedFilesAndSerializesConcurrentAccess() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("unswap-hist-big-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let entry = CleanupHistoryEntry(
        recordedAtEpochSeconds: 100,
        process: CleanupHistoryProcess(pid: 101, startMicros: 1, tool: .gradle, beforeMemoryBytes: 500),
        outcome: .exited,
        measurement: CleanupHistoryMeasurement(reclaimedMemoryBytes: 400, respawned: false, measuredAfterSeconds: 10)
    )
    let bigURL = dir.appendingPathComponent("big.jsonl")
    var bigData = Data((String(repeating: "x", count: 8 * 1024 * 1024 + 1024) + "\n").utf8)
    bigData.append(try JSONEncoder().encode(entry))
    bigData.append(0x0A)
    try bigData.write(to: bigURL)
    let tail = try await JSONLHistoryStore(fileURL: bigURL).recentWithSummary(limit: 10)
    #expect(tail.entries == [entry])
    #expect(tail.summary == CleanupHistorySummary(totalCount: 1, totalReclaimedMemoryBytes: 400))

    let concurrentURL = dir.appendingPathComponent("concurrent.jsonl")
    let writer = JSONLHistoryStore(fileURL: concurrentURL, maxEntries: 50)
    let clearer = JSONLHistoryStore(fileURL: concurrentURL, maxEntries: 50)
    await withTaskGroup(of: Void.self) { group in
        for index in 0..<10 {
            group.addTask {
                let item = historyTestEntry(epoch: Int64(100 + index), pid: PID(200 + index), outcome: .exited)
                try? await writer.append(item)
            }
            if index.isMultiple(of: 3) {
                group.addTask { try? await clearer.clear() }
            }
        }
    }
    if FileManager.default.fileExists(atPath: concurrentURL.path) {
        let attrs = try FileManager.default.attributesOfItem(atPath: concurrentURL.path)
        #expect(attrs[.posixPermissions] as? Int == 0o600)
    }
}

@Test func updateCheckerCancellationDoesNotBurnWeeklyBackoff() async throws {
    let suite = "unswap-update-tests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let requestCount = Mutex(0)
    let cancelledChecker = UpdateChecker(
        currentVersion: "0.1.0",
        suiteName: suite,
        fetch: { _ in
            requestCount.withLock { $0 += 1 }
            throw CancellationError()
        }
    )
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(await cancelledChecker.checkIfDue(now: now) == nil)
    #expect(requestCount.withLock { $0 } == 1)

    let recoveredChecker = makeStubUpdateChecker(suite: suite, state: StubFetchState())
    let offered = await recoveredChecker.checkIfDue(now: now.addingTimeInterval(60))
    if case .available(let offer, _) = offered {
        #expect(offer.version == "0.3.0")
    } else {
        Issue.record("expected retry after cancellation, got \(String(describing: offered))")
    }
}
