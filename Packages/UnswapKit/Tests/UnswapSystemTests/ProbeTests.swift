import Darwin
import Testing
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

@Test func libprocFindsCurrentProcess() async throws {
    let source = LibprocSource()
    let currentPID = getpid()
    let snapshot = try await source.snapshot(argvFor: [])
    #expect(!snapshot.contains { $0.id.pid == 1 })
    let current = try #require(snapshot.first { $0.id.pid == currentPID })
    #expect(current.id.startMicros > 0)
    #expect(current.physFootprint > 0)
    #expect(current.arguments.isEmpty)

    let withArgs = try await source.snapshot(argvFor: [current.executableName])
    let currentWithArgs = try #require(withArgs.first { $0.id == current.id })
    #expect(currentWithArgs.arguments.first == CommandLine.arguments.first)
}

@Test func memoryReaderReturnsValidStatsAndCachesHandles() async throws {
    let reader = MemoryReader()
    let first = try await reader.read()
    let second = try await reader.read()

    for stats in [first, second] {
        #expect(stats.totalBytes > 0)
        #expect(stats.usedBytes <= stats.totalBytes)
        let percent = try #require(stats.pressurePercent)
        #expect((0...100).contains(percent))
    }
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
