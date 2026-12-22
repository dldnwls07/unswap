import Foundation
import Testing
@testable import UnswapCore

private let partialTestHome = "/Users/dev"

@Test func partialDownloadRuleMatchesKilledDownloadNamesOnly() {
    for name in ["model.onnx.tmp.40350.1q06aof", "MODEL.ONNX.TMP.7.X"] {
        #expect(PartialDownloadRule.hasPartialName(name), "\(name)")
    }
    for name in ["model.onnx", "tokenizer.json", "data.tmp", "a.tmp.abc.def", "tmp.1.x", "a.tmp.12.", ".tmp.1.x",
                 "model.safetensors.incomplete", "weights.bin.part", "a.partial", "x.tmp.1２.y"] {
        #expect(!PartialDownloadRule.hasPartialName(name), "\(name)")
    }

    let now = Date(timeIntervalSince1970: 1_000_000)
    let name = "model.onnx.tmp.1.x"
    #expect(!PartialDownloadRule.isAbandoned(fileName: name, modifiedAt: now.addingTimeInterval(-3599), now: now))
    #expect(PartialDownloadRule.isAbandoned(fileName: name, modifiedAt: now.addingTimeInterval(-3600), now: now))
    #expect(!PartialDownloadRule.isAbandoned(fileName: "model.onnx", modifiedAt: .distantPast, now: now))
}

@Test func partialDownloadRootIsNeverCleanedWhole() async throws {
    let cacheRoot = "\(partialTestHome)/.cache"
    let fileSystem = FakeFileSystemGuard(existing: [cacheRoot])
    let sink = CacheCleanupSink(fileSystem: fileSystem, home: partialTestHome, gradleOwnerProbe: { .absent })
    let root = try #require(DevToolCacheCatalog.roots.first { $0.id == "partial-downloads-xdg" })
    #expect(root.partialDownloadsOnly)

    #expect(await sink.dryRun(path: cacheRoot) == .wouldClean(root))
    #expect(await sink.clean(path: cacheRoot) == .refused(.notInAllowList))
    #expect(fileSystem.trashedPaths.isEmpty)
    #expect(fileSystem.removedPaths.isEmpty)
}

@Test func partialDownloadCleanupRechecksEachFile() async throws {
    let cacheRoot = "\(partialTestHome)/.cache"
    let now = Date(timeIntervalSince1970: 2_000_000)
    let old = now.addingTimeInterval(-2 * 3600)
    let abandoned = "\(cacheRoot)/ruflo/models/onnx/model.onnx.tmp.40350.1q06aof"
    let fresh = "\(cacheRoot)/ruflo/models/onnx/model.onnx.tmp.40351.zz"
    let finished = "\(cacheRoot)/ruflo/models/onnx/model.onnx"
    let protectedModel = "\(cacheRoot)/huggingface/hub/blobs/abc.tmp.3.c"
    let outsideRoot = "\(partialTestHome)/.cachex/model.onnx.tmp.1.a"
    let linked = "\(cacheRoot)/linked/model.onnx.tmp.2.b"
    let fileSystem = FakeFileSystemGuard(
        existing: [cacheRoot, abandoned, fresh, finished, protectedModel, outsideRoot, linked],
        symlinks: [linked],
        modified: [abandoned: old, fresh: now.addingTimeInterval(-60), finished: old,
                   protectedModel: old, outsideRoot: old, linked: old]
    )
    let sink = CacheCleanupSink(fileSystem: fileSystem, home: partialTestHome, gradleOwnerProbe: { .absent })
    let root = try #require(DevToolCacheCatalog.roots.first { $0.id == "partial-downloads-xdg" })
    let uvRoot = try #require(DevToolCacheCatalog.roots.first { $0.id == "uv-xdg" })

    #expect(await sink.cleanPartialDownload(path: fresh, in: root, now: now) == .refused(.notInAllowList))
    #expect(await sink.cleanPartialDownload(path: finished, in: root, now: now) == .refused(.notInAllowList))
    #expect(await sink.cleanPartialDownload(path: protectedModel, in: root, now: now)
        == .refused(.sensitivePathProtected))
    #expect(await sink.cleanPartialDownload(path: outsideRoot, in: root, now: now) == .refused(.notInAllowList))
    #expect(await sink.cleanPartialDownload(path: linked, in: root, now: now) == .refused(.symlinkInPath))
    #expect(await sink.cleanPartialDownload(path: abandoned, in: uvRoot, now: now) == .refused(.notInAllowList))
    let forgedRoot = DevToolCacheRoot(id: "uv-xdg", relativePath: ".cache", partialDownloadsOnly: true)
    #expect(await sink.cleanPartialDownload(path: abandoned, in: forgedRoot, now: now) == .refused(.notInAllowList))
    #expect(await sink.cleanPartialDownload(path: "\(cacheRoot)/a/../b.tmp.1.x", in: root, now: now)
        == .refused(.notInAllowList))
    #expect(fileSystem.trashedPaths.isEmpty)

    #expect(await sink.cleanPartialDownload(path: abandoned, in: root, now: now) == .cleaned(root, trashed: true))
    #expect(fileSystem.trashedPaths == [abandoned])
    #expect(fileSystem.removedPaths.isEmpty)

    let excludingSink = CacheCleanupSink(
        fileSystem: fileSystem, home: partialTestHome, excludedPaths: ["\(cacheRoot)/ruflo"],
        gradleOwnerProbe: { .absent }
    )
    #expect(await excludingSink.cleanPartialDownload(path: abandoned, in: root, now: now)
        == .refused(.excludedByUser))
}

@Test func partialDownloadCleanupRefusesFileTouchedDuringTOCTOUWindow() async throws {
    let cacheRoot = "\(partialTestHome)/.cache"
    let now = Date(timeIntervalSince1970: 2_000_000)
    let file = "\(cacheRoot)/ruflo/model.onnx.tmp.9.a"
    let fileSystem = FakeFileSystemGuard(
        existing: [cacheRoot, file], modified: [file: now.addingTimeInterval(-7200)]
    )
    let sink = CacheCleanupSink(
        fileSystem: fileSystem, home: partialTestHome, gradleOwnerProbe: { .absent },
        beforeMutationRecheck: { fileSystem.setModified($0, now) }
    )
    let root = try #require(DevToolCacheCatalog.roots.first { $0.id == "partial-downloads-xdg" })

    #expect(await sink.cleanPartialDownload(path: file, in: root, now: now) == .refused(.notInAllowList))
    #expect(fileSystem.trashedPaths.isEmpty)
}

@Test func partialDownloadCleanupChecksSensitivePathsUnderResolvedHome() async throws {
    let cacheRoot = "\(partialTestHome)/.cache"
    let now = Date(timeIntervalSince1970: 2_000_000)
    let file = "\(cacheRoot)/ruflo/model.onnx.tmp.9.a"
    // `~` is a symlink and the file resolves into a protected folder under the real home. The symlink guard
    // is left unaware on purpose: the sensitive-path check has to hold on its own, as it does for whole roots.
    let fileSystem = FakeFileSystemGuard(
        existing: [cacheRoot, file],
        resolved: [partialTestHome: "/Volumes/Data/dev",
                   file: "/Volumes/Data/dev/.cache/huggingface/hub/model.onnx.tmp.9.a"],
        modified: [file: now.addingTimeInterval(-7200)]
    )
    let sink = CacheCleanupSink(fileSystem: fileSystem, home: partialTestHome, gradleOwnerProbe: { .absent })
    let root = try #require(DevToolCacheCatalog.roots.first { $0.id == "partial-downloads-xdg" })

    #expect(await sink.cleanPartialDownload(path: file, in: root, now: now) == .refused(.sensitivePathProtected))
    #expect(fileSystem.trashedPaths.isEmpty)
}
