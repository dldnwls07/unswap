import Testing
@testable import UnswapCore

// Orphaned MCP servers may be cleaned manually; they never become Safe to Clean, so auto-clean cannot reach them.

private func mcp(
    pid: PID = 5201, parent: PID = 1, listen: [UInt16] = [], inbound: Int = 0, socketsUnreadable: Bool = false,
    mayBeService: Bool = false
) -> ProcessSnapshot {
    ProcessSnapshot(
        id: ProcessIdentity(pid: pid, startMicros: UInt64(pid)), parentPID: parent,
        executablePath: "/opt/homebrew/bin/node",
        arguments: ["node", "/opt/homebrew/bin/npx", "-y", "@playwright/mcp@latest"],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 60_000_000, listeningPorts: listen,
        establishedConnections: 0, inboundConnections: inbound, socketsUnreadable: socketsUnreadable,
        mayBeService: mayBeService
    )
}

private func child(pid: PID, of parent: PID, listen: [UInt16] = []) -> ProcessSnapshot {
    ProcessSnapshot(
        id: ProcessIdentity(pid: pid, startMicros: UInt64(pid)), parentPID: parent,
        executablePath: "/opt/homebrew/bin/node",
        arguments: ["node", "/Users/dev/.npm/_npx/abc/node_modules/.bin/playwright-mcp"],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 40_000_000, listeningPorts: listen,
        establishedConnections: 0
    )
}

/// Quiet for 61 minutes, then the manual candidate for `target`, and every state the engine reported.
private func manualAfterQuiet(_ snapshots: [ProcessSnapshot], target: PID = 5201)
    -> (manual: SafeCandidate?, states: [ProcessState]) {
    var engine = Engine()
    var states: [ProcessState] = []
    for minute in 0...61 {
        states += engine.evaluate(snapshots, at: reading(Double(minute * 60)), settings: CoreSettings()).values
    }
    return (engine.manualCandidates.first { $0.key.pid == target }?.value, states)
}

@Test func quietOrphanedMCPWithoutPortsIsOfferedForManualCleanupOnly() throws {
    let (manual, states) = manualAfterQuiet([mcp()])
    let candidate = try #require(manual)
    #expect(candidate.tool == .mcp)
    #expect(candidate.plan == .terminate(grace: .seconds(5), order: 2))
    // Never Safe to Clean, so AutoCleanGate never batches it.
    #expect(!states.contains { $0.isSafe })
}

@Test func mcpStaysDetectOnlyUnlessOrphanedPortlessAndReadable() {
    // Its AI app still runs it.
    #expect(manualAfterQuiet([mcp(parent: 4000)]).manual == nil)
    // launchd runs it as a service: its parent was always PID 1.
    #expect(manualAfterQuiet([mcp(mayBeService: true)]).manual == nil)
    // A server with a LISTEN port may have HTTP clients.
    #expect(manualAfterQuiet([mcp(listen: [3845])]).manual == nil)
    #expect(manualAfterQuiet([mcp(inbound: 1)]).manual == nil)
    // Unreadable sockets prove nothing.
    #expect(manualAfterQuiet([mcp(socketsUnreadable: true)]).manual == nil)
    // An `npm exec` wrapper takes its launched server down with it; that server listening blocks too.
    #expect(manualAfterQuiet([mcp(), child(pid: 5202, of: 5201, listen: [3845])]).manual == nil)
    #expect(manualAfterQuiet([mcp(), child(pid: 5202, of: 5201)]).manual != nil)
}

@Test func orphanedPlainNodeIsNeverOffered() {
    let node = ProcessSnapshot(
        id: ProcessIdentity(pid: 5301, startMicros: 1), parentPID: 1, executablePath: "/opt/homebrew/bin/node",
        arguments: ["node", "/Users/dev/app/server.js"], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0, mayBeService: false
    )
    #expect(manualAfterQuiet([node], target: 5301).manual == nil)
}

@Test func orphanedMCPIsRevalidatedBeforeSIGTERM() async throws {
    let server = mcp()
    let candidate = try #require(manualAfterQuiet([server]).manual)
    let clock = FakeTimeSource(reading(3700))

    let terminator = SpyTerminator()
    let quiet = CleanupExecutor(
        source: MutableProcessSource([server]), terminator: terminator, time: clock, ownPID: 9999)
    #expect(await quiet.executeQuiet(candidate, settings: MutableSettings()) == .exited(server.id, .mcp))
    #expect(terminator.calls.first?.grace == .seconds(5))

    // It opened a port after the scan: no longer eligible, no signal.
    let spy = SpyTerminator()
    let listening = CleanupExecutor(
        source: MutableProcessSource([mcp(listen: [3845])]), terminator: spy, time: clock, ownPID: 9999)
    #expect(await listening.executeQuiet(candidate, settings: MutableSettings())
        == .skipped(server.id, .mcp, .becameActive([Evidence(.listeningServer, pointsToIdle: false, value: 1)])))
    // The wrapper's launched server started listening: also skipped.
    let wrapped = CleanupExecutor(
        source: MutableProcessSource([server, child(pid: 5202, of: 5201, listen: [3845])]),
        terminator: spy, time: clock, ownPID: 9999)
    #expect(await wrapped.executeQuiet(candidate, settings: MutableSettings())
        == .skipped(server.id, .mcp, .becameActive([Evidence(.launchedProcesses, pointsToIdle: false)])))
    #expect(spy.calls.isEmpty)
}

@Test func busyOrUncheckableLaunchedProcessesBlockTheWrapper() {
    // SIGTERM to the wrapper reaches its server, so a busy server blocks the wrapper's button.
    var engine = Engine()
    for minute in 0...61 {
        var busy = child(pid: 5202, of: 5201)
        busy = ProcessSnapshot(
            id: busy.id, parentPID: busy.parentPID, executablePath: busy.executablePath, arguments: busy.arguments,
            cpuTime: .seconds(minute * 30), diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
            establishedConnections: 0)
        _ = engine.evaluate([mcp(), busy], at: reading(Double(minute * 60)), settings: CoreSettings())
    }
    #expect(engine.manualCandidates.isEmpty)

    // A child outside every rule has no socket list: not offered, but the orphan is not shown as active.
    let shell = ProcessSnapshot(
        id: ProcessIdentity(pid: 5203, startMicros: 1), parentPID: 5201, executablePath: "/bin/sh",
        arguments: [], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
        establishedConnections: 0, socketsUnreadable: true)
    let (manual, states) = manualAfterQuiet([mcp(), shell])
    #expect(manual == nil)
    #expect(!states.contains { $0.isActive })

    // A scanned child whose socket read failed proves nothing either.
    let launched = child(pid: 5204, of: 5201)
    let unreadable = ProcessSnapshot(
        id: launched.id, parentPID: 5201, executablePath: launched.executablePath, arguments: launched.arguments,
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [], establishedConnections: 0,
        socketsUnreadable: true)
    #expect(manualAfterQuiet([mcp(), unreadable]).manual == nil)
}

@Test func descendantWalkFailsClosedPastItsLimit() {
    // A chain of 65 launched processes under one orphan.
    let chain = (Int32(0)..<65).map { index -> ProcessSnapshot in
        let parent: PID = index == 0 ? 5201 : 5999 + index
        return child(pid: 6000 + index, of: parent)
    }
    let tree = ProcessTree([mcp()] + chain)
    #expect(tree.descendants(of: 5201) == nil)
    #expect(!tree.launchedProcessesAreQuiet(5201) { _ in true })
    #expect(tree.descendants(of: 5201, limit: 65)?.count == 65)
}

@Test func protectedChildBlocksOrphanedMCPCleanup() async throws {
    let parent = mcp()
    let launched = ProcessSnapshot(
        id: ProcessIdentity(pid: 5202, startMicros: 5202), parentPID: 5201,
        executablePath: "/opt/homebrew/bin/node",
        arguments: ["node", "/Users/dev/app/helper.js"],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 40_000_000, listeningPorts: [],
        establishedConnections: 0
    )
    let byTool = CoreSettings(protectedTools: [.node])
    let byIdentity = CoreSettings(protectedIdentities: [launched.id])

    for settings in [byTool, byIdentity] {
        var engine = Engine()
        for minute in 0...61 {
            _ = engine.evaluate([parent, launched], at: reading(Double(minute * 60)), settings: settings)
        }
        #expect(engine.manualCandidates.isEmpty)
    }

    // Also blocked during pre-SIGTERM revalidation if protection is turned on after the scan.
    var engine = Engine()
    for minute in 0...61 {
        _ = engine.evaluate([parent, launched], at: reading(Double(minute * 60)), settings: CoreSettings())
    }
    let candidate = try #require(engine.manualCandidates[parent.id])
    let clock = FakeTimeSource(reading(3700))
    let observation = ScanObservation(snapshots: [parent, launched], time: reading(3660))
    for settings in [byTool, byIdentity] {
        let spy = SpyTerminator()
        let executor = CleanupExecutor(
            source: MutableProcessSource([parent, launched]), terminator: spy, time: clock, ownPID: 9999,
            sleeper: { _ in }
        )
        #expect(await executor.execute(candidate, since: observation, settings: settings)
            == .skipped(parent.id, .mcp, .protected))
        #expect(spy.calls.isEmpty)
    }
}
