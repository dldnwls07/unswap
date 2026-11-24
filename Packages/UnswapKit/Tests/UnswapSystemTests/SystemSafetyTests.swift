import Darwin
import Foundation
import Synchronization
import Testing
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
    #expect(fileGuard.resolveSymlinks(atPath: missingLeaf.path)
        == cleanTarget.resolvingSymlinksInPath().appendingPathComponent("nonexistent/child").path)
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
            let response = HTTPURLResponse(
                url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil
            )!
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
