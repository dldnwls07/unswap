import Darwin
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
    func regularFileModificationDate(atPath path: String) -> Date? {
        delegate.regularFileModificationDate(atPath: path)
    }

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

@Test func cacheScannerDeduplicatesHardlinkedFiles() async throws {
    let baseTemp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let fakeHome = baseTemp.appendingPathComponent("unswap-hardlink-home-\(UUID())", isDirectory: true)
    let uvDir = fakeHome.appendingPathComponent(".cache/uv", isDirectory: true)
    let nestedDir = uvDir.appendingPathComponent("sub", isDirectory: true)
    try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: fakeHome) }

    let originalURL = uvDir.appendingPathComponent("blob.bin")
    let sameDirLinkURL = uvDir.appendingPathComponent("blob-link.bin")
    let nestedLinkURL = nestedDir.appendingPathComponent("blob-nested-link.bin")
    try Data(repeating: 0xAB, count: 16384).write(to: originalURL)

    #expect(Darwin.link(originalURL.path, sameDirLinkURL.path) == 0)
    #expect(Darwin.link(originalURL.path, nestedLinkURL.path) == 0)

    var fileStat = stat()
    #expect(lstat(originalURL.path, &fileStat) == 0)
    let expectedBytes = fileStat.st_blocks > 0
        ? UInt64(fileStat.st_blocks) * 512
        : UInt64(max(fileStat.st_size, 0))

    let scanner = CacheScanner(home: fakeHome.path, gradleOwnerProbe: { .absent })
    let entries = await scanner.scan(roots: DevToolCacheCatalog.roots.filter { $0.id == "uv-xdg" })
    let uvEntry = try #require(entries.first)
    #expect(uvEntry.canClean)
    #expect(uvEntry.fileCount == 1)
    #expect(uvEntry.sizeBytes == expectedBytes)
}

@Test func cacheScannerDoesNotDescendIntoSymlinkedSubdirectories() async throws {
    let baseTemp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let fakeHome = baseTemp.appendingPathComponent("unswap-sublink-home-\(UUID())", isDirectory: true)
    let externalDir = baseTemp.appendingPathComponent("unswap-sublink-ext-\(UUID())", isDirectory: true)
    let uvDir = fakeHome.appendingPathComponent(".cache/uv", isDirectory: true)
    try FileManager.default.createDirectory(at: uvDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: externalDir, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: fakeHome)
        try? FileManager.default.removeItem(at: externalDir)
    }

    let realFileURL = uvDir.appendingPathComponent("real.bin")
    try Data(repeating: 0x12, count: 4096).write(to: realFileURL)
    try Data(repeating: 0x34, count: 65536).write(to: externalDir.appendingPathComponent("external-a.bin"))
    try Data(repeating: 0x56, count: 32768).write(to: externalDir.appendingPathComponent("external-b.bin"))
    try FileManager.default.createSymbolicLink(
        at: uvDir.appendingPathComponent("linked-sub"),
        withDestinationURL: externalDir
    )
    try FileManager.default.createSymbolicLink(
        at: uvDir.appendingPathComponent("dangling-link"),
        withDestinationURL: externalDir.appendingPathComponent("does-not-exist")
    )

    var fileStat = stat()
    #expect(lstat(realFileURL.path, &fileStat) == 0)
    let expectedBytes = fileStat.st_blocks > 0
        ? UInt64(fileStat.st_blocks) * 512
        : UInt64(max(fileStat.st_size, 0))

    let scanner = CacheScanner(home: fakeHome.path, gradleOwnerProbe: { .absent })
    let entries = await scanner.scan(roots: DevToolCacheCatalog.roots.filter { $0.id == "uv-xdg" })
    let uvEntry = try #require(entries.first)
    #expect(uvEntry.fileCount == 1)
    #expect(uvEntry.sizeBytes == expectedBytes)
}

@Test func cacheScannerHandlesEmptyDirectoryNestedFilesAndLatestModified() async throws {
    let baseTemp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let fakeHome = baseTemp.appendingPathComponent("unswap-meta-home-\(UUID())", isDirectory: true)
    let uvDir = fakeHome.appendingPathComponent(".cache/uv", isDirectory: true)
    try FileManager.default.createDirectory(at: uvDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: fakeHome) }

    let scanner = CacheScanner(home: fakeHome.path, gradleOwnerProbe: { .absent })
    let emptyEntries = await scanner.scan(roots: DevToolCacheCatalog.roots.filter { $0.id == "uv-xdg" })
    let emptyEntry = try #require(emptyEntries.first)
    #expect(emptyEntry.sizeBytes == 0)
    #expect(emptyEntry.fileCount == 0)
    #expect(emptyEntry.lastModifiedAt != nil)

    let nestedDir = uvDir.appendingPathComponent("a/b", isDirectory: true)
    try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
    let olderFile = uvDir.appendingPathComponent("older.bin")
    let newestFile = nestedDir.appendingPathComponent("newest.bin")
    try Data(repeating: 0x01, count: 4096).write(to: olderFile)
    try Data(repeating: 0x02, count: 8192).write(to: newestFile)

    let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
    let olderDate = Date(timeIntervalSince1970: 1_700_001_000)
    let newestDate = Date(timeIntervalSince1970: 1_700_002_000)

    try FileManager.default.setAttributes([.modificationDate: olderDate], ofItemAtPath: olderFile.path)
    try FileManager.default.setAttributes([.modificationDate: newestDate], ofItemAtPath: newestFile.path)
    try FileManager.default.setAttributes([.modificationDate: baseDate], ofItemAtPath: nestedDir.path)
    try FileManager.default.setAttributes(
        [.modificationDate: baseDate],
        ofItemAtPath: uvDir.appendingPathComponent("a").path
    )
    try FileManager.default.setAttributes([.modificationDate: baseDate], ofItemAtPath: uvDir.path)

    let populatedEntries = await scanner.scan(roots: DevToolCacheCatalog.roots.filter { $0.id == "uv-xdg" })
    let populatedEntry = try #require(populatedEntries.first)
    #expect(populatedEntry.fileCount == 2)
    #expect(populatedEntry.sizeBytes >= 12288)
    let modified = try #require(populatedEntry.lastModifiedAt)
    #expect(abs(modified.timeIntervalSince(newestDate)) < 0.001)
}

@Test func cacheScannerFindsAndTrashesOnlyAbandonedPartialDownloads() async throws {
    let baseTemp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let fakeHome = baseTemp.appendingPathComponent("unswap-partial-home-\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: fakeHome) }
    let onnxDir = fakeHome.appendingPathComponent(".cache/ruflo/models/Xenova/mini/onnx", isDirectory: true)
    let hubDir = fakeHome.appendingPathComponent(".cache/huggingface/hub", isDirectory: true)
    try FileManager.default.createDirectory(at: onnxDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: hubDir, withIntermediateDirectories: true)

    let twoHoursAgo = Date().addingTimeInterval(-2 * 3600)
    let fileGuardForDirectoryCheck = DarwinFileSystemGuard()
    func write(_ url: URL, modifiedAt: Date?) throws {
        try Data(repeating: 0xEE, count: 4096).write(to: url)
        if let modifiedAt {
            try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: url.path)
        }
    }
    let abandoned = (1...3).map { onnxDir.appendingPathComponent("model.onnx.tmp.\(100 + $0).abc\($0)") }
    for url in abandoned { try write(url, modifiedAt: twoHoursAgo) }
    try write(onnxDir.appendingPathComponent("model.onnx.tmp.200.inflight"), modifiedAt: nil)
    try write(onnxDir.deletingLastPathComponent().appendingPathComponent("tokenizer.json"), modifiedAt: twoHoursAgo)
    try write(hubDir.appendingPathComponent("blob.tmp.300.x"), modifiedAt: twoHoursAgo)
    let dirNamedLikeTemp = onnxDir.appendingPathComponent("dir.tmp.400.y", isDirectory: true)
    try FileManager.default.createDirectory(at: dirNamedLikeTemp, withIntermediateDirectories: true)
    try FileManager.default.setAttributes([.modificationDate: twoHoursAgo], ofItemAtPath: dirNamedLikeTemp.path)
    #expect(fileGuardForDirectoryCheck.regularFileModificationDate(atPath: dirNamedLikeTemp.path) == nil)

    let fileGuard = RecordingTrashGuard()
    let scanner = CacheScanner(fileSystem: fileGuard, home: fakeHome.path, gradleOwnerProbe: { .absent })
    let entries = await scanner.scan()

    #expect(entries.map(\.id) == ["partial-downloads-xdg"])
    let entry = try #require(entries.first)
    #expect(entry.canClean)
    #expect(entry.fileCount == 3)
    #expect(entry.sizeBytes >= 3 * 4096)
    #expect(entry.displayPath == "~/.cache")

    #expect(await scanner.clean(rootID: "partial-downloads-xdg", dryRun: true) == .wouldClean(entry.root))
    #expect(fileGuard.trashedPaths.isEmpty)

    #expect(await scanner.clean(rootID: "partial-downloads-xdg") == .cleaned(entry.root, trashed: true))
    #expect(Set(fileGuard.trashedPaths) == Set(abandoned.map(\.path)))
}

@Test func partialDownloadSweepDoesNotCountFilesInsideOtherCatalogRoots() async throws {
    let baseTemp = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    let fakeHome = baseTemp.appendingPathComponent("unswap-partial-overlap-\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: fakeHome) }
    // ~/.cache/uv is its own root and is measured and cleaned whole, so the sweep must skip it.
    let uvDir = fakeHome.appendingPathComponent(".cache/uv/wheels", isDirectory: true)
    let otherDir = fakeHome.appendingPathComponent(".cache/ruflo/onnx", isDirectory: true)
    try FileManager.default.createDirectory(at: uvDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: otherDir, withIntermediateDirectories: true)
    let twoHoursAgo = Date().addingTimeInterval(-2 * 3600)
    let insideUV = uvDir.appendingPathComponent("pkg.whl.tmp.11.a")
    let outside = otherDir.appendingPathComponent("model.onnx.tmp.12.b")
    for url in [insideUV, outside] {
        try Data(repeating: 0xAB, count: 4096).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: twoHoursAgo], ofItemAtPath: url.path)
    }

    let fileGuard = RecordingTrashGuard()
    let scanner = CacheScanner(fileSystem: fileGuard, home: fakeHome.path, gradleOwnerProbe: { .absent })
    let entries = await scanner.scan()
    let sweep = try #require(entries.first { $0.id == "partial-downloads-xdg" })
    #expect(sweep.fileCount == 1)
    #expect(entries.contains { $0.id == "uv-xdg" })

    #expect(await scanner.clean(rootID: "partial-downloads-xdg") == .cleaned(sweep.root, trashed: true))
    #expect(fileGuard.trashedPaths == [outside.path])
}
