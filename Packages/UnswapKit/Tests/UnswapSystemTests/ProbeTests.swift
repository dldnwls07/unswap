import Darwin
import Foundation
import Synchronization
import Testing
@testable import UnswapCore
@testable import UnswapSystem

private func procArgsBuffer(argc: Int32, path: String = "/bin/tool", payload: String) -> [UInt8] {
    var bytes = withUnsafeBytes(of: argc) { Array($0) }
    guard argc != 0 else { return bytes }
    let pathBytes = Array(path.utf8) + [0]
    let padding = (8 - pathBytes.count % 8) % 8
    bytes += pathBytes + [UInt8](repeating: 0, count: padding) + Array(payload.utf8)
    return bytes
}

@Test func parsesArgumentsAfterExecutableAndPadding() {
    #expect(ProcArgs.parse(procArgsBuffer(argc: 3, path: "/opt/java", payload: "java\0-Dflag=true\0Main\0"))
        == ["java", "-Dflag=true", "Main"])
}

@Test func preservesEmptyArguments() {
    #expect(ProcArgs.parse(procArgsBuffer(argc: 4, payload: "\0value\0\0last\0TOKEN=secret\0"))
        == ["", "value", "", "last"])
}

@Test func parsesZeroArguments() {
    #expect(ProcArgs.parse(procArgsBuffer(argc: 0, payload: "")) == [])
}

@Test func rejectsTruncatedBuffers() {
    #expect(ProcArgs.parse([0, 0, 0]) == nil)
    let headerAndPath = procArgsBuffer(argc: 1, payload: "").prefix(10)
    #expect(ProcArgs.parse(Array(headerAndPath)) == nil)
    #expect(ProcArgs.parse(procArgsBuffer(argc: 2, payload: "tool\0partial")) == nil)
}

@Test func ignoresEnvironmentAfterArgc() {
    #expect(ProcArgs.parse(procArgsBuffer(argc: 1, payload: "tool\0TOKEN=secret\0HOME=/sample\0"))
        == ["tool"])
}

@Test func classifiesEstablishedSocketsByLocalListenerPort() {
    let counts = SocketInspector.classify([
        (TSI_S_ESTABLISHED, 4040),
        (TSI_S_ESTABLISHED, 4040),
        (TSI_S_ESTABLISHED, 50000),
        (TSI_S_FIN_WAIT_1, 4040),
        (TSI_S_LISTEN, 4041),
        (TSI_S_LISTEN, 4040),
        (TSI_S_LISTEN, 4040)
    ])
    #expect(counts.listeningPorts == [4040, 4041])
    #expect(counts.establishedConnections == 3)
    #expect(counts.inboundConnections == 2)
}

@Test func classifiesNoInboundSocketsWithoutALocalListener() {
    let counts = SocketInspector.classify([(TSI_S_ESTABLISHED, 50000)])
    #expect(counts.listeningPorts.isEmpty)
    #expect(counts.establishedConnections == 1)
    #expect(counts.inboundConnections == 0)
}

@Test func convertsMachTicksWithTimebase() throws {
    #expect(MachTime.nanoseconds(forTicks: 24_000_000, numerator: 125, denominator: 3) == 1_000_000_000)
    #expect(MachTime.nanoseconds(forTicks: 1, numerator: 125, denominator: 3) == 41)
    #expect(MachTime.nanoseconds(forTicks: UInt64.max, numerator: 125, denominator: 125) == UInt64.max)

    var timebase = mach_timebase_info_data_t()
    try #require(mach_timebase_info(&timebase) == KERN_SUCCESS)
    #expect(MachTime.nanoseconds(forTicks: UInt64(timebase.denom)) == UInt64(timebase.numer))
}

@Test func onlyWhatLaunchdMayHaveStartedLooksLikeAService() {
    #expect(LibprocSource.mayBeService(pid: 500, group: 500, session: 1)) // LaunchAgent
    #expect(LibprocSource.mayBeService(pid: 500, group: 500, session: 500)) // XPC service, or detached with setsid
    #expect(LibprocSource.mayBeService(pid: 500, group: 500, session: -1)) // unreadable
    #expect(!LibprocSource.mayBeService(pid: 500, group: 500, session: 400)) // terminal job
    #expect(!LibprocSource.mayBeService(pid: 500, group: 490, session: 400)) // plain child of a shell or app
    #expect(!LibprocSource.mayBeService(pid: 500, group: 490, session: 1)) // child of an app launchd started
}

@Test func libprocFindsCurrentProcess() async throws {
    let source = LibprocSource()
    let currentPID = getpid()
    let snapshot = try await source.snapshot(argvFor: [])
    #expect(!snapshot.contains { $0.id.pid == 1 })
    let current = try #require(snapshot.first { $0.id.pid == currentPID })
    #expect(current.id.startMicros > 0)
    #expect(current.physFootprint > 0)
    #expect(current.arguments.isEmpty)
    // argv not requested is empty, not unreadable; sockets were skipped, so mark them unreadable.
    #expect(!current.argumentsUnreadable && current.socketsUnreadable)

    let withSocketsOnly = try await source.snapshot(
        collectArguments: { _ in false },
        collectSockets: { $0 == current.executableName }
    )
    let currentSocketsOnly = try #require(withSocketsOnly.first { $0.id == current.id })
    #expect(currentSocketsOnly.arguments.isEmpty)
    #expect(!currentSocketsOnly.argumentsUnreadable && !currentSocketsOnly.socketsUnreadable)

    let withArgs = try await source.snapshot(argvFor: [current.executableName])
    let currentWithArgs = try #require(withArgs.first { $0.id == current.id })
    #expect(currentWithArgs.arguments.first == CommandLine.arguments.first)
    #expect(!currentWithArgs.argumentsUnreadable && !currentWithArgs.socketsUnreadable)
}

@Test func socketReadFailureIsNilNotEmpty() {
    #expect(SocketInspector.read(Int32.max) == nil)
    #expect(SocketInspector.read(getpid()) != nil)
}

@Test func memoryReaderReturnsValidStatsAndCachesHandles() async throws {
    let reader = MemoryReader()
    let first = try await reader.read()
    let second = try await reader.read()

    for stats in [first, second] {
        #expect(stats.totalBytes > 0)
        #expect(stats.usedBytes <= stats.totalBytes)
        let breakdown = try #require(stats.breakdown)
        #expect(breakdown.appBytes + breakdown.wiredBytes + breakdown.compressedBytes == stats.usedBytes)
        #expect(breakdown.availableBytes == stats.totalBytes - stats.usedBytes)
        let percent = try #require(stats.pressurePercent)
        #expect((0...100).contains(percent))
    }
}

@Test func memoryBreakdownCountsPhysicalPagesAndBoundsInconsistentSamples() {
    let pageSize: UInt64 = 16_384
    var statistics = vm_statistics64_data_t()
    statistics.internal_page_count = 80
    statistics.external_page_count = 10
    statistics.purgeable_count = 20
    statistics.wire_count = 15
    statistics.compressor_page_count = 5
    statistics.total_uncompressed_pages_in_compressor = 30

    let normal = MemoryReader.memoryBreakdown(statistics, pageSize: pageSize, totalBytes: 100 * pageSize)
    #expect(normal == .init(
        appBytes: 60 * pageSize, wiredBytes: 15 * pageSize, compressedBytes: 5 * pageSize,
        availableBytes: 20 * pageSize
    ))

    statistics.purgeable_count = 90
    let bounded = MemoryReader.memoryBreakdown(statistics, pageSize: pageSize, totalBytes: 18 * pageSize)
    #expect(bounded == .init(
        appBytes: 0, wiredBytes: 15 * pageSize, compressedBytes: 3 * pageSize, availableBytes: 0
    ))
}

@Test func memoryBreakdownHandlesZeroTotalAndPageSizeOverflow() {
    var statistics = vm_statistics64_data_t()
    statistics.wire_count = 4
    statistics.compressor_page_count = 4
    statistics.internal_page_count = 10
    statistics.purgeable_count = 2

    let zeroTotal = MemoryReader.memoryBreakdown(statistics, pageSize: 16_384, totalBytes: 0)
    #expect(zeroTotal == .init(appBytes: 0, wiredBytes: 0, compressedBytes: 0, availableBytes: 0))

    let overflowLimit: UInt64 = 1_024
    let overflowed = MemoryReader.memoryBreakdown(statistics, pageSize: UInt64.max / 2, totalBytes: overflowLimit)
    #expect(overflowed == .init(appBytes: 0, wiredBytes: overflowLimit, compressedBytes: 0, availableBytes: 0))

    statistics.wire_count = 0
    let appOverflow = MemoryReader.memoryBreakdown(statistics, pageSize: UInt64.max / 4, totalBytes: overflowLimit)
    #expect(appOverflow == .init(appBytes: 0, wiredBytes: 0, compressedBytes: overflowLimit, availableBytes: 0))

    statistics.compressor_page_count = 0
    let internalOverflow = MemoryReader.memoryBreakdown(statistics, pageSize: UInt64.max / 4, totalBytes: overflowLimit)
    #expect(internalOverflow == .init(appBytes: overflowLimit, wiredBytes: 0, compressedBytes: 0, availableBytes: 0))
}

@Test func hardwareInfoReaderReturnsMacSummary() {
    let summary = HardwareInfoReader.read()
    #expect(!summary.modelName.isEmpty)
    #expect(!summary.chipName.isEmpty)
    #expect(summary.physicalCores > 0)
    #expect(summary.logicalCores >= summary.physicalCores)
    #expect(summary.totalMemoryBytes > 0)
    #expect(!summary.osVersion.isEmpty)
    #expect(!summary.diskName.isEmpty)
    #expect(summary.diskTotalBytes > 0)
    #expect(summary.diskAvailableBytes <= summary.diskTotalBytes)
}

@Test func hardwareInfoReaderParsesModelIdentifierAndBootTime() throws {
    let rawModel = Array(" Mac17,9 \0trailing".utf8)
    #expect(HardwareInfoReader.parseModelIdentifier(rawModel) == "Mac17,9")
    #expect(HardwareInfoReader.parseModelIdentifier(Array("\0\0".utf8)) == nil)
    #expect(HardwareInfoReader.parseModelIdentifier(Array("   \n\0".utf8)) == nil)

    let validTV = timeval(tv_sec: 1_700_000_000, tv_usec: 250_000)
    let bootDate = try #require(HardwareInfoReader.parseBootTime(validTV))
    #expect(bootDate == Date(timeIntervalSince1970: 1_700_000_000.25))
    #expect(HardwareInfoReader.parseBootTime(timeval(tv_sec: 0, tv_usec: 0)) == nil)
    #expect(HardwareInfoReader.parseBootTime(timeval(tv_sec: -5, tv_usec: 0)) == nil)
    #expect(HardwareInfoReader.parseBootTime(timeval(tv_sec: 100, tv_usec: 1_000_000)) == nil)

    let elapsed: TimeInterval = Double(((13 * 24) + 23) * 3_600 + 42 * 60)
    let duration = HardwareInfoReader.uptime(since: bootDate, now: bootDate.addingTimeInterval(elapsed))
    #expect(duration == HardwareSummary.UptimeDuration(days: 13, hours: 23, minutes: 42))
    #expect(HardwareInfoReader.uptime(since: bootDate, now: bootDate.addingTimeInterval(-60))
        == HardwareSummary.UptimeDuration(days: 0, hours: 0, minutes: 0))

    let live = HardwareInfoReader.read()
    let modelID = try #require(live.modelIdentifier)
    #expect(!modelID.isEmpty)
    let liveBoot = try #require(live.bootTime)
    #expect(liveBoot <= Date())
}

@Test func psFallbackParsesOutputWithSpacesAndLeavesArgsEmpty() throws {
    let sample = """
       42    1  10240 /Applications/My App.app/Contents/MacOS/My App
        0    0    100 /sbin/ignored
      -5     1    100 /usr/bin/negative
      not_a_pid 1 100 /usr/bin/bad
      99   42  invalid /usr/bin/bad-rss
      123  42   2048
      777  42   4096 /usr/bin/python3
    """
    let parsed = PSFallback.parse(sample)
    #expect(parsed.count == 2)

    let first = parsed[0]
    #expect(first.id.pid == 42)
    #expect(first.id.startMicros == 0)
    #expect(first.parentPID == 1)
    #expect(first.executablePath == "/Applications/My App.app/Contents/MacOS/My App")
    #expect(first.physFootprint == 10240 * 1024)
    #expect(first.arguments.isEmpty)
    #expect(first.argumentsUnreadable)
    #expect(first.socketsUnreadable)
    // The parent is PID 1, but nothing says it was adopted.
    #expect(!first.isOrphan)

    let second = parsed[1]
    #expect(second.id.pid == 777)
    #expect(second.executableName == "python3")
    #expect(second.physFootprint == 4096 * 1024)
    #expect(second.argumentsUnreadable)
    #expect(second.socketsUnreadable)
}

private struct FailingPrimarySource: ProcessSource {
    let error: any Error

    func snapshot(argvFor selector: ArgvSelector) async throws -> [ProcessSnapshot] {
        throw error
    }
}

private final class SpyFallbackSource: ProcessSource, Sendable {
    let called = Mutex(false)
    let result: [ProcessSnapshot]

    init(result: [ProcessSnapshot]) {
        self.result = result
    }

    func snapshot(argvFor selector: ArgvSelector) async throws -> [ProcessSnapshot] {
        called.withLock { $0 = true }
        return result
    }
}

@Test func psFallbackLiveReadsCurrentUIDOnlyAndFallbackWrapperRecovers() async throws {
    let live = try await PSFallback().snapshot(argvFor: ["swift"])
    let currentPID = getpid()
    let current = try #require(live.first { $0.id.pid == currentPID })
    #expect(current.id.startMicros == 0)
    #expect(current.arguments.isEmpty)
    #expect(!live.contains { $0.id.pid == 1 })

    let marker = ProcessSnapshot(
        id: ProcessIdentity(pid: 888, startMicros: 0),
        parentPID: 1,
        executablePath: "/usr/bin/true",
        arguments: [],
        cpuTime: .zero,
        diskIOBytes: 0,
        physFootprint: 1024,
        listeningPorts: [],
        establishedConnections: 0,
        inboundConnections: 0
    )

    let recoverySpy = SpyFallbackSource(result: [marker])
    let wrapped = FallbackProcessSource(
        primary: FailingPrimarySource(error: POSIXError(.EIO)),
        fallback: recoverySpy
    )
    let recovered = try await wrapped.snapshot(argvFor: [])
    #expect(recovered == [marker])
    #expect(recoverySpy.called.withLock { $0 })

    let cancelSpy = SpyFallbackSource(result: [marker])
    let cancelled = FallbackProcessSource(
        primary: FailingPrimarySource(error: CancellationError()),
        fallback: cancelSpy
    )
    await #expect(throws: CancellationError.self) {
        _ = try await cancelled.snapshot(argvFor: [])
    }
    #expect(cancelSpy.called.withLock { !$0 })
}

@Test func procArgsParsesNonZeroBasedArraySlice() {
    let raw = [0xAA, 0xBB, 0xCC] + procArgsBuffer(argc: 2, path: "/bin/java", payload: "java\0Main\0")
    let slice = raw[3...]
    #expect(ProcArgs.parse(slice) == ["java", "Main"])
}

@Test func redactedHomeRespectsPathBoundariesAndReportUsesOtherFallback() throws {
    #expect(redactedHome("/Users/alice/project", home: "/Users/al") == "/Users/alice/project")
    #expect(redactedHome("/Users/al/project", home: "/Users/al") == "~/project")
    #expect(redactedHome("/Users/al", home: "/Users/al") == "~")
    #expect(redactedHome("--dir=/Users/al/src:/Users/al2", home: "/Users/al") == "--dir=~/src:/Users/al2")
    #expect(redactedHome("/Users/al-backup/file", home: "/Users/al") == "/Users/al-backup/file")
    #expect(redactedHome("-Durl=file:///Users/alice/repo", home: "/Users/alice") == "-Durl=file://~/repo")
    #expect(redactedHome("file:///Users/alice2/repo", home: "/Users/alice") == "file:///Users/alice2/repo")
    #expect(redactedHome("--roots=/Users/alice/a,/Users/alice/b", home: "/Users/alice") == "--roots=~/a,~/b")
    #expect(redactedHome("/Users/alice/a;/Users/alice/b", home: "/Users/alice") == "~/a;~/b")
    #expect(redactedHome("[/Users/alice/a](/Users/alice){/Users/alice}", home: "/Users/alice") == "[~/a](~){~}")

    #expect(reportExecutableName("java") == "java")
    #expect(reportExecutableName("python3.12") == "python")
    #expect(reportExecutableName("custom-tool") == "other")
    let firstSnap = ProcessSnapshot(
        id: ProcessIdentity(pid: 55, startMicros: 1), parentPID: 1,
        executablePath: "/usr/local/bin/custom-tool", arguments: [],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 10, listeningPorts: [], establishedConnections: 0
    )
    let customNode = ProcessSnapshot(
        id: ProcessIdentity(pid: 56, startMicros: 1), parentPID: 1,
        executablePath: "/usr/local/bin/mystery-runtime", arguments: [],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 10, listeningPorts: [], establishedConnections: 0
    )
    let indexed = ScanSample.indexByIdentity([firstSnap, firstSnap, customNode])
    #expect(indexed.count == 2)
    #expect(indexed[firstSnap.id]?.executablePath == firstSnap.executablePath)
}
