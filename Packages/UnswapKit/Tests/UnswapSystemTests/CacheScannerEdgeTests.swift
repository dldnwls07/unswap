import Foundation
import Synchronization
import Testing
@testable import UnswapCore
@testable import UnswapSystem

private final class CancelingGuard: FileSystemGuard, Sendable {
    private let delegate = DarwinFileSystemGuard()
    private let state = Mutex<(checks: Int, cancelled: Bool)>((0, false))
    private let triggerPath: String

    var didCancel: Bool { state.withLock { $0.cancelled } }

    init(triggerPath: String) {
        self.triggerPath = triggerPath
    }

    func exists(atPath path: String) -> Bool {
        let found = delegate.exists(atPath: path)
        if path == triggerPath {
            let shouldCancel = state.withLock { value -> Bool in
                value.checks += 1
                if value.checks == 2 {
                    value.cancelled = true
                    return true
                }
                return false
            }
            if shouldCancel {
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        return found
    }

    func isProtectedFromDeletion(atPath path: String) -> Bool { delegate.isProtectedFromDeletion(atPath: path) }
    func hasSymlinkBelowHome(_ path: String, home: String) -> Bool {
        delegate.hasSymlinkBelowHome(path, home: home)
    }
    func resolveSymlinks(atPath path: String) -> String { delegate.resolveSymlinks(atPath: path) }
    func regularFileModificationDate(atPath path: String) -> Date? {
        delegate.regularFileModificationDate(atPath: path)
    }
    func trashItem(atPath path: String) throws { Issue.record("Unexpected trashItem: \(path)") }
    func removeItem(atPath path: String) throws { Issue.record("Unexpected removeItem: \(path)") }
}

@Test func partialDownloadDryRunMatchesCleanupWhenNoFilesExist() async throws {
    let baseTemp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let fakeHome = baseTemp.appendingPathComponent("unswap-partial-empty-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(
        at: fakeHome.appendingPathComponent(".cache", isDirectory: true), withIntermediateDirectories: true
    )
    defer { try? FileManager.default.removeItem(at: fakeHome) }

    let scanner = CacheScanner(home: fakeHome.path, gradleOwnerProbe: { .absent })
    #expect(await scanner.clean(rootID: "partial-downloads-xdg", dryRun: true) == .refused(.missing))
    #expect(await scanner.clean(rootID: "partial-downloads-xdg", dryRun: false) == .refused(.missing))

    // A fresh (not yet abandoned) temp file and a symlinked temp file still dry-run as missing.
    let cacheDir = fakeHome.appendingPathComponent(".cache/tool", isDirectory: true)
    try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    try Data([0x01]).write(to: cacheDir.appendingPathComponent("fresh.tmp.123.abc"))
    let symlinkTarget = fakeHome.appendingPathComponent("real.bin")
    try Data([0x02]).write(to: symlinkTarget)
    try FileManager.default.setAttributes(
        [.modificationDate: Date().addingTimeInterval(-7200)], ofItemAtPath: symlinkTarget.path
    )
    try FileManager.default.createSymbolicLink(
        at: cacheDir.appendingPathComponent("link.tmp.124.def"), withDestinationURL: symlinkTarget
    )
    #expect(await scanner.clean(rootID: "partial-downloads-xdg", dryRun: true) == .refused(.missing))

    // Once an abandoned regular file exists, dry-run reports .wouldClean without moving it.
    let abandoned = cacheDir.appendingPathComponent("old.tmp.125.ghi")
    try Data([0x03]).write(to: abandoned)
    try FileManager.default.setAttributes(
        [.modificationDate: Date().addingTimeInterval(-7200)], ofItemAtPath: abandoned.path
    )
    let root = try #require(DevToolCacheCatalog.roots.first { $0.id == "partial-downloads-xdg" })
    #expect(await scanner.clean(rootID: "partial-downloads-xdg", dryRun: true) == .wouldClean(root))
    #expect(FileManager.default.fileExists(atPath: abandoned.path))
}

@Test func cacheScannerMidScanCancellationReturnsEmpty() async throws {
    let baseTemp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let fakeHome = baseTemp.appendingPathComponent("unswap-midcancel-\(UUID())", isDirectory: true)
    let uvDir = fakeHome.appendingPathComponent(".cache/uv", isDirectory: true)
    let pipDir = fakeHome.appendingPathComponent(".cache/pip", isDirectory: true)
    try FileManager.default.createDirectory(at: uvDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: pipDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: fakeHome) }
    try Data(repeating: 0x11, count: 1024).write(to: uvDir.appendingPathComponent("a.bin"))
    try Data(repeating: 0x22, count: 1024).write(to: pipDir.appendingPathComponent("b.bin"))

    let roots = DevToolCacheCatalog.roots.filter { $0.id == "uv-xdg" || $0.id == "pip-xdg" }
    let secondPath = "\(fakeHome.path)/\(roots[1].relativePath)"
    let fsGuard = CancelingGuard(triggerPath: secondPath)
    let scanner = CacheScanner(fileSystem: fsGuard, home: fakeHome.path, gradleOwnerProbe: { .absent })
    let entries = await Task { await scanner.scan(roots: roots) }.value
    #expect(fsGuard.didCancel)
    #expect(entries.isEmpty)
}
