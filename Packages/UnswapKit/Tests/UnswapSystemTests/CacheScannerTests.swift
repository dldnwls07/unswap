import Foundation
import Synchronization
import Testing
@testable import UnswapCore
@testable import UnswapSystem

private final class RecordingTrashGuard: FileSystemGuard, Sendable {
    private let delegate = DarwinFileSystemGuard()
    private let trashedStorage = Mutex<[String]>([])

    var trashedPaths: [String] {
        trashedStorage.withLock { $0 }
    }

    func exists(atPath path: String) -> Bool { delegate.exists(atPath: path) }
    func isProtectedFromDeletion(atPath path: String) -> Bool { delegate.isProtectedFromDeletion(atPath: path) }
    func hasSymlinkBelowHome(_ path: String, home: String) -> Bool {
        delegate.hasSymlinkBelowHome(path, home: home)
    }
    func resolveSymlinks(atPath path: String) -> String { delegate.resolveSymlinks(atPath: path) }

    func trashItem(atPath path: String) throws {
        trashedStorage.withLock { $0.append(path) }
    }

    func removeItem(atPath path: String) throws {
        Issue.record("Expected trashItem instead of permanent removeItem for \(path)")
    }
}

@Test func cacheScannerMeasuresExistingRootsRefusesSymlinksAndChecksGradleOwner() async throws {
    let baseTemp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let fakeHome = baseTemp.appendingPathComponent("unswap-cache-home-\(UUID())", isDirectory: true)
    let externalDir = baseTemp.appendingPathComponent("unswap-cache-ext-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: fakeHome, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: externalDir, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: fakeHome)
        try? FileManager.default.removeItem(at: externalDir)
    }

    let gradleDir = fakeHome.appendingPathComponent(".gradle/caches", isDirectory: true)
    let uvDir = fakeHome.appendingPathComponent(".cache/uv", isDirectory: true)
    let uvNestedDir = uvDir.appendingPathComponent("nested", isDirectory: true)
    let bunParent = fakeHome.appendingPathComponent(".bun/install", isDirectory: true)
    try FileManager.default.createDirectory(at: gradleDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: uvNestedDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: bunParent, withIntermediateDirectories: true)

    try Data(repeating: 0xAA, count: 4096).write(to: gradleDir.appendingPathComponent("a.bin"))
    try Data(repeating: 0xBB, count: 8192).write(to: uvDir.appendingPathComponent("b.bin"))
    try Data(repeating: 0xCD, count: 2048).write(to: uvNestedDir.appendingPathComponent("c.bin"))
    try Data(repeating: 0xCC, count: 16384).write(to: externalDir.appendingPathComponent("ext.bin"))
    try FileManager.default.createSymbolicLink(
        at: bunParent.appendingPathComponent("cache"),
        withDestinationURL: externalDir
    )

    let scanner = CacheScanner(
        home: fakeHome.path,
        gradleOwnerProbe: { .present("pid 123 (GradleDaemon)") }
    )
    let entries = await scanner.scan()

    #expect(Set(entries.map(\.id)) == ["gradle-caches", "uv-xdg", "bun"])

    let uvEntry = try #require(entries.first { $0.id == "uv-xdg" })
    #expect(uvEntry.canClean)
    #expect(uvEntry.sizeBytes > 0)
    #expect(uvEntry.fileCount == 2)
    #expect(uvEntry.lastModifiedAt != nil)

    let gradleEntry = try #require(entries.first { $0.id == "gradle-caches" })
    #expect(gradleEntry.refusalReason == .ownerActive("pid 123 (GradleDaemon)"))
    #expect(gradleEntry.fileCount == 1)
    #expect(gradleEntry.lastModifiedAt != nil)

    let bunEntry = try #require(entries.first { $0.id == "bun" })
    #expect(bunEntry.refusalReason == .symlinkInPath)
    #expect(bunEntry.sizeBytes == 0)
    #expect(bunEntry.fileCount == 0)
    #expect(bunEntry.lastModifiedAt == nil)
}

@Test func cacheScannerCleansAllowedRootIntoTrashAndRefusesUnknownID() async throws {
    let baseTemp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let fakeHome = baseTemp.appendingPathComponent("unswap-clean-home-\(UUID())", isDirectory: true)
    let uvDir = fakeHome.appendingPathComponent(".cache/uv", isDirectory: true)
    try FileManager.default.createDirectory(at: uvDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: fakeHome) }
    try Data(repeating: 0xDD, count: 4096).write(to: uvDir.appendingPathComponent("pkg.bin"))

    let fileGuard = RecordingTrashGuard()
    let scanner = CacheScanner(
        fileSystem: fileGuard,
        home: fakeHome.path,
        gradleOwnerProbe: { .absent }
    )

    let missingOutcome = await scanner.clean(rootID: "does-not-exist")
    #expect(missingOutcome == .refused(.notInAllowList))
    #expect(fileGuard.trashedPaths.isEmpty)

    let uvRoot = try #require(DevToolCacheCatalog.roots.first { $0.id == "uv-xdg" })
    let cleanOutcome = await scanner.clean(rootID: "uv-xdg")
    #expect(cleanOutcome == .cleaned(uvRoot, trashed: true))
    #expect(fileGuard.trashedPaths == ["\(fakeHome.path)/.cache/uv"])
}

@Test func cacheScannerSkipsMeasuringWhenAncestorDirectoryIsSymlink() async throws {
    let baseTemp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let fakeHome = baseTemp.appendingPathComponent("unswap-anc-home-\(UUID())", isDirectory: true)
    let externalDir = baseTemp.appendingPathComponent("unswap-anc-ext-\(UUID())", isDirectory: true)
    let externalCache = externalDir.appendingPathComponent("install/cache", isDirectory: true)
    try FileManager.default.createDirectory(at: fakeHome, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: externalCache, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: fakeHome)
        try? FileManager.default.removeItem(at: externalDir)
    }

    try Data(repeating: 0xEE, count: 8192).write(to: externalCache.appendingPathComponent("pkg.bin"))
    try FileManager.default.createSymbolicLink(
        at: fakeHome.appendingPathComponent(".bun"),
        withDestinationURL: externalDir
    )

    let scanner = CacheScanner(home: fakeHome.path, gradleOwnerProbe: { .absent })
    let entries = await scanner.scan(roots: DevToolCacheCatalog.roots.filter { $0.id == "bun" })
    let bunEntry = try #require(entries.first)
    #expect(bunEntry.refusalReason == .symlinkInPath)
    #expect(bunEntry.sizeBytes == 0)
    #expect(bunEntry.fileCount == 0)
    #expect(bunEntry.lastModifiedAt == nil)
}

@Test func cacheScannerCancellationEmitsNoPartialEntries() async throws {
    let baseTemp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let fakeHome = baseTemp.appendingPathComponent("unswap-cancel-home-\(UUID())", isDirectory: true)
    let uvDir = fakeHome.appendingPathComponent(".cache/uv", isDirectory: true)
    try FileManager.default.createDirectory(at: uvDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: fakeHome) }
    try Data(repeating: 0x11, count: 1024).write(to: uvDir.appendingPathComponent("file.bin"))

    let scanner = CacheScanner(home: fakeHome.path, gradleOwnerProbe: { .absent })
    let task = Task {
        try? await Task.sleep(for: .milliseconds(5))
        return await scanner.scan(roots: DevToolCacheCatalog.roots.filter { $0.id == "uv-xdg" })
    }
    task.cancel()
    let entries = await task.value
    #expect(entries.isEmpty)
}

@Test func danglingSymlinkToSensitivePathReportsSensitivePathProtectedFirst() async throws {
    let baseTemp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let fakeHome = baseTemp.appendingPathComponent("unswap-dangle-home-\(UUID())", isDirectory: true)
    let gradleParent = fakeHome.appendingPathComponent(".gradle", isDirectory: true)
    try FileManager.default.createDirectory(at: gradleParent, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: fakeHome) }

    let missingSensitive = fakeHome.appendingPathComponent(".aws/missing-target")
    try FileManager.default.createSymbolicLink(
        at: gradleParent.appendingPathComponent("caches"),
        withDestinationURL: missingSensitive
    )

    let scanner = CacheScanner(home: fakeHome.path, gradleOwnerProbe: { .absent })
    let entries = await scanner.scan(roots: DevToolCacheCatalog.roots.filter { $0.id == "gradle-caches" })
    let entry = try #require(entries.first)
    #expect(entry.refusalReason == .sensitivePathProtected)

    let realGuard = DarwinFileSystemGuard()
    let symlinkHome = baseTemp.appendingPathComponent("unswap-home-link-\(UUID())")
    try FileManager.default.createSymbolicLink(at: symlinkHome, withDestinationURL: fakeHome)
    defer { try? FileManager.default.removeItem(at: symlinkHome) }
    let realCache = fakeHome.appendingPathComponent(".cache/uv", isDirectory: true)
    try FileManager.default.createDirectory(at: realCache, withIntermediateDirectories: true)
    #expect(!realGuard.hasSymlinkBelowHome("\(symlinkHome.path)/.cache/uv", home: symlinkHome.path))
    let nfdHome = fakeHome.path.decomposedStringWithCanonicalMapping
    let nfcPath = "\(fakeHome.path)/.cache/uv".precomposedStringWithCanonicalMapping
    #expect(!realGuard.hasSymlinkBelowHome(nfcPath, home: nfdHome))
}
