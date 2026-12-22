import Foundation
import Testing
@testable import UnswapSystem
import UnswapCore

@Test func partialDownloadSweepNamesWhatLeftTheFilesBehind() async throws {
    let baseTemp = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    let fakeHome = baseTemp.appendingPathComponent("unswap-partial-source-\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: fakeHome) }
    let fileManager = FileManager.default
    let twoHoursAgo = Date().addingTimeInterval(-2 * 3600)
    func leave(_ relativePath: String, bytes: Int) throws {
        let url = fakeHome.appendingPathComponent(relativePath)
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0xAB, count: bytes).write(to: url)
        try fileManager.setAttributes([.modificationDate: twoHoursAgo], ofItemAtPath: url.path)
    }
    // ~/.cache: the tool folder is the source. The bigger source comes first.
    try leave(".cache/ruflo/models/onnx/model.onnx.tmp.11.a", bytes: 64 * 1024)
    try leave(".cache/ruflo/models/onnx/model.onnx.tmp.12.b", bytes: 64 * 1024)
    try leave(".cache/zztool/blob.bin.tmp.13.c", bytes: 8192)
    try leave(".cache/aatool/blob.bin.tmp.15.e", bytes: 4096)
    // ~/.npm/_npx/<hash>: the package that npx ran, from that run's package.json.
    try leave(".npm/_npx/9833c18b/node_modules/@huggingface/transformers/.cache/model.onnx.tmp.14.d", bytes: 8192)
    try leave(".npm/_npx/1a2b3c4d/node_modules/@huggingface/transformers/.cache/model.onnx.tmp.16.f", bytes: 8192)
    // Two runs of the same package (`ruflo@latest`, `ruflo@3`) are one source.
    for run in ["9833c18b", "1a2b3c4d"] {
        try Data(#"{"dependencies":{"ruflo":"^3.0.0"}}"#.utf8)
            .write(to: fakeHome.appendingPathComponent(".npm/_npx/\(run)/package.json"))
    }

    // A symlinked or oversized package.json is not read; the run keeps its folder name.
    try leave(".npm/_npx/linkedrun/node_modules/x/blob.tmp.17.g", bytes: 1024)
    try leave(".npm/_npx/bigrun/node_modules/x/blob.tmp.18.h", bytes: 1024)
    try fileManager.createSymbolicLink(
        atPath: fakeHome.appendingPathComponent(".npm/_npx/linkedrun/package.json").path,
        withDestinationPath: fakeHome.appendingPathComponent(".npm/_npx/9833c18b/package.json").path)
    try Data(#"{"dependencies":{"big":"1"},"pad":""#.utf8 + Data(repeating: 0x61, count: 70_000) + Data(#""}"#.utf8))
        .write(to: fakeHome.appendingPathComponent(".npm/_npx/bigrun/package.json"))

    let scanner = CacheScanner(fileSystem: RecordingTrashGuard(), home: fakeHome.path, gradleOwnerProbe: { .absent })
    let entries = await scanner.scan()
    let xdg = try #require(entries.first { $0.id == "partial-downloads-xdg" })
    // Ordered by size, not by name either way.
    #expect(xdg.partialDownloadSources.map(\.name) == ["ruflo", "zztool", "aatool"])
    #expect(xdg.partialDownloadSources.map(\.fileCount) == [2, 1, 1])
    let npx = try #require(entries.first { $0.id == "partial-downloads-npx" })
    #expect(npx.partialDownloadSources.map(\.name) == ["ruflo", "bigrun", "linkedrun"])
    #expect(npx.partialDownloadSources.first?.fileCount == 2)
    // Whole roots never carry sources.
    #expect(entries.filter { !$0.root.partialDownloadsOnly }.allSatisfy { $0.partialDownloadSources.isEmpty })
}
