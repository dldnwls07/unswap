import Testing
@testable import UnswapCore

// Orphaned, measured dev servers may be cleaned manually. Any other Node or Python process stays detect-only.

private let vite = ["node", "/opt/projects/web/node_modules/.bin/vite", "--port", "5173"]
private let npm = ["npm run dev"]

private func proc(
    _ pid: PID, parent: PID = 1, _ argv: [String], exe: String = "/opt/homebrew/bin/node", listen: [UInt16] = [],
    inbound: Int = 0, unreadable: Bool = false, leads: Bool = false, footprint: UInt64 = 0
) -> ProcessSnapshot {
    ProcessSnapshot(
        id: ProcessIdentity(pid: pid, startMicros: UInt64(pid)), parentPID: parent, executablePath: exe,
        arguments: argv, cpuTime: .zero, diskIOBytes: 0, physFootprint: footprint, listeningPorts: listen,
        establishedConnections: inbound, inboundConnections: inbound, socketsUnreadable: unreadable,
        mayBeService: leads)
}

private func esbuild(_ pid: PID, parent: PID) -> ProcessSnapshot {
    proc(pid, parent: parent, [], exe: "/opt/projects/web/node_modules/@esbuild/darwin-arm64/bin/esbuild",
         unreadable: true)
}

/// PIDs offered after two quiet minutes.
private func offered(_ snapshots: [ProcessSnapshot]) -> [PID] {
    var engine = Engine()
    for step in 0...4 {
        _ = engine.evaluate(snapshots, at: reading(Double(step * 30)), settings: CoreSettings())
    }
    return engine.manualCandidates.keys.map(\.pid).sorted()
}

@Test func measuredDevServerFixtureOffersOnlyTheOrphanedRoots() async throws {
    let source = try fixture("dev-server-orphan")
    let clock = FakeTimeSource()
    var engine = Engine()
    for step in source.steps {
        clock.set(reading(step.seconds))
        let states = try await engine.scan(source, time: clock, settings: CoreSettings())
        #expect(!states.values.contains { $0.isSafe })
    }
    // Not 6420: the same http.server run by launchd as a service.
    #expect(engine.manualCandidates.keys.map(\.pid).sorted() == [6401, 6410])
}

@Test func recognizesOnlyMeasuredServersThatListen() {
    #expect(offered([proc(1001, vite, listen: [5173])]) == [1001])
    #expect(offered([proc(1001, ["node", "-r", "dotenv/config", "/p/node_modules/.bin/vite", "--port", "5173"],
                          listen: [5173])]) == [1001])
    let nextServer = proc(1002, parent: 1001, ["next-server (v16.5.3)", ""], listen: [3000])
    #expect(offered([proc(1001, ["node", "/p/node_modules/.bin/next", "dev"]), nextServer]) == [1001])
    let python = "/usr/bin/python3"
    #expect(offered([proc(1001, ["python3", "-m", "http.server"], exe: python, listen: [8000])]) == [1001])
    #expect(offered([proc(1001, ["python3", "/v/bin/uvicorn", "main:app"], exe: python, listen: [8000])]) == [1001])

    #expect(offered([proc(1001, vite)]).isEmpty)
    // Left running on purpose more often than forgotten.
    #expect(offered([proc(1001, ["node", "/p/node_modules/.bin/next", "start"]), nextServer]).isEmpty)
    #expect(offered([proc(1001, ["node", "/p/node_modules/.bin/next", "start", "dev"]), nextServer]).isEmpty)
    #expect(offered([proc(1001, vite + ["preview"], listen: [4173])]).isEmpty)
    #expect(offered([proc(1001, ["node", "/opt/projects/vite/server.js"], listen: [5173])]).isEmpty)
    #expect(offered([proc(1001, ["node", "/p/node_modules/.bin/vitest"], listen: [5173])]).isEmpty)
    #expect(offered([proc(1001, ["python3", "app.py"], exe: python, listen: [8000])]).isEmpty)
    #expect(offered([proc(1001, ["python3", "-m", "jupyter"], exe: python, listen: [8888])]).isEmpty)
}

@Test func devServerInUseOrRunByAServiceIsNotOffered() {
    // Its terminal or agent still runs it.
    #expect(offered([proc(1001, parent: 900, vite, listen: [5173])]).isEmpty)
    // launchd started it itself.
    #expect(offered([proc(1001, vite, listen: [5173], leads: true)]).isEmpty)
    #expect(offered([proc(1001, vite, listen: [5173], inbound: 1)]).isEmpty)
    #expect(offered([proc(1001, vite, listen: [5173], unreadable: true)]).isEmpty)
}

@Test func whatAnOrphanLaunchedCanBlockIt() {
    let root = proc(1001, npm)
    let server = proc(1002, parent: 1001, vite, listen: [5173])
    #expect(offered([root, server, esbuild(1003, parent: 1002)]) == [1001])
    // A browser tab on the server under the wrapper.
    #expect(offered([root, proc(1002, parent: 1001, vite, listen: [5173], inbound: 1)]).isEmpty)
    // `concurrently` also started an API server that is not a measured one.
    #expect(offered([root, server, proc(1004, parent: 1001, ["node", "api.js"], listen: [4000])]).isEmpty)
    #expect(offered([proc(1001, ["node", "api.js"], listen: [4000]), server]).isEmpty)
    // The same port number on another address is still another server.
    #expect(offered([root, server, proc(1004, parent: 1001, ["node", "api.js"], listen: [5173])]).isEmpty)
    // A script of the user's that also started a dev server has work of its own.
    #expect(offered([proc(1001, ["node", "worker.js"]), server]).isEmpty)
    #expect(offered([proc(1001, ["python3", "train.py"], exe: "/usr/bin/python3"), server]).isEmpty)
    // Unknown children, and esbuild that is not Vite's.
    #expect(offered([root, server, proc(1005, parent: 1002, [], exe: "/bin/sh", unreadable: true)]).isEmpty)
    #expect(offered([root, server, esbuild(1006, parent: 1001)]).isEmpty)
    // An MCP server may not take a dev server down with it.
    #expect(offered([proc(1001, ["node", "/x/npx", "@acme/mcp-server"]), server]).isEmpty)
}

@Test func quietTimeRestartsWhenAClientLeaves() {
    var engine = Engine()
    func scan(_ second: Double, inbound: Int) {
        _ = engine.evaluate(
            [proc(1001, npm), proc(1002, parent: 1001, vite, listen: [5173], inbound: inbound)],
            at: reading(second), settings: CoreSettings())
    }
    for step in 0...4 { scan(Double(step * 30), inbound: 1) }
    for step in 5...6 { scan(Double(step * 30), inbound: 0) }
    #expect(engine.manualCandidates.isEmpty)
    // 90 seconds after the client was last seen.
    scan(210, inbound: 0)
    #expect(engine.manualCandidates.keys.map(\.pid) == [1001])
}

@Test func devServerIsRevalidatedBeforeSIGTERM() async throws {
    let root = proc(1001, npm)
    let server = proc(1002, parent: 1001, vite, listen: [5173])
    var engine = Engine()
    for step in 0...4 {
        _ = engine.evaluate([root, server], at: reading(Double(step * 30)), settings: CoreSettings())
    }
    let candidate = try #require(engine.manualCandidates[root.id])
    let clock = FakeTimeSource(reading(130))
    let observation = ScanObservation(snapshots: [root, server], time: reading(120))
    func clean(_ live: [ProcessSnapshot], _ spy: SpyTerminator) async -> CleanupResult {
        await CleanupExecutor(
            source: MutableProcessSource(live), terminator: spy, time: clock, ownPID: 9999, sleeper: { _ in }
        ).execute(candidate, since: observation, settings: MutableSettings())
    }

    let spy = SpyTerminator()
    #expect(await clean([root, server], spy) == .exited(root.id, .node))
    #expect(spy.calls.count == 1)

    // A browser connected after the scan.
    let refused = SpyTerminator()
    #expect(await clean([root, proc(1002, parent: 1001, vite, listen: [5173], inbound: 1)], refused)
        == .skipped(root.id, .node, .becameActive([Evidence(.launchedProcesses, pointsToIdle: false)])))
    // The server under the wrapper is gone, so nothing says this is a dev server anymore.
    #expect(await clean([root], refused) == .skipped(root.id, .node, .identityChanged))
    #expect(refused.calls.isEmpty)
}

@Test func historyCountsTheServerUnderTheWrapper() async throws {
    let root = proc(1001, npm, footprint: 27)
    let server = proc(1002, parent: 1001, vite, listen: [5173], footprint: 300)
    let helper = proc(1003, parent: 1002, ["node", "worker.js"], footprint: 50)
    func reclaimed(after: [ProcessSnapshot]) async -> CleanupHistoryEntry {
        await CleanupRecorder(
            source: MutableProcessSource(after), time: FakeTimeSource(), history: StubHistoryStore(),
            sleeper: { _ in }
        ).measureAndRecord(
            result: .exited(root.id, .node), beforeSnapshots: [root, server, helper], settings: CoreSettings())
    }
    let all = await reclaimed(after: [])
    #expect(all.beforeMemoryBytes == 377)
    #expect(all.reclaimedMemoryBytes == 377)
    // One that outlived the signal gave nothing back, and is not a respawn.
    let partial = await reclaimed(after: [helper])
    #expect(partial.reclaimedMemoryBytes == 327)
    #expect(!partial.respawned)
    // An editor's language server started meanwhile; a server on the same port is the one that came back.
    let unrelated = proc(1010, parent: 900, ["node", "tsserver.js"], footprint: 400)
    #expect(await !reclaimed(after: [unrelated]).respawned)
    #expect(await reclaimed(after: [unrelated]).reclaimedMemoryBytes == 377)
    // Its new launcher and helper hold memory again too.
    let back = await reclaimed(after: [
        proc(1011, parent: 900, npm, footprint: 27), proc(1012, parent: 1011, vite, listen: [5173], footprint: 200),
        proc(1013, parent: 1012, ["node", "worker.js"], footprint: 50)
    ])
    #expect(back.respawned)
    #expect(back.reclaimedMemoryBytes == 100)
}

@Test func aReloaderAndItsWorkerAreChargedToTheServerThatCameBack() async {
    let python = "/usr/bin/python3"
    let uvicorn = ["python3", "-m", "uvicorn", "main:app", "--reload"]
    let first = proc(1001, uvicorn, exe: python, listen: [8000], footprint: 100)
    let last = proc(1002, ["python3", "-m", "http.server"], exe: python, listen: [9000], footprint: 40)
    let entries = await CleanupRecorder(
        source: MutableProcessSource([
            proc(1101, parent: 900, uvicorn, exe: python, listen: [8000], footprint: 30),
            proc(1102, parent: 1101, ["python3", "-c", "x"], exe: python, listen: [8000], footprint: 20)
        ]), time: FakeTimeSource(), history: StubHistoryStore(), sleeper: { _ in }
    ).measureAndRecordBatch(
        results: [.exited(first.id, .python), .exited(last.id, .python)],
        beforeSnapshots: [first, last], settings: CoreSettings())
    #expect(entries.map(\.respawned) == [true, false])
    #expect(entries.map(\.reclaimedMemoryBytes) == [50, 40])
}

@Test func protectedChildBlocksDevServerWrapperAndRevalidation() async throws {
    let root = proc(1001, npm)
    let server = proc(1002, parent: 1001, vite, listen: [5173])
    for settings in [CoreSettings(protectedIdentities: [server.id]), CoreSettings(protectedTools: [.node])] {
        var engine = Engine()
        for step in 0...4 {
            _ = engine.evaluate([root, server], at: reading(Double(step * 30)), settings: settings)
        }
        #expect(engine.manualCandidates.isEmpty)
    }

    var engine = Engine()
    for step in 0...4 {
        _ = engine.evaluate([root, server], at: reading(Double(step * 30)), settings: CoreSettings())
    }
    let candidate = try #require(engine.manualCandidates[root.id])
    let observation = ScanObservation(snapshots: [root, server], time: reading(120))
    let spy = SpyTerminator()
    let executor = CleanupExecutor(
        source: MutableProcessSource([root, server]), terminator: spy, time: FakeTimeSource(reading(130)),
        ownPID: 9999, sleeper: { _ in }
    )
    #expect(await executor.execute(
        candidate, since: observation, settings: CoreSettings(protectedIdentities: [server.id])
    ) == .skipped(root.id, .node, .protected))
    #expect(spy.calls.isEmpty)
}

@Test func historyDetectsCrossToolDevServerRespawnOnSamePort() async {
    let root = proc(1001, npm, footprint: 20)
    let uvicorn = proc(
        1002, parent: 1001, ["python3", "-m", "uvicorn", "main:app"], exe: "/usr/bin/python3",
        listen: [8000], footprint: 180
    )
    let respawned = proc(
        1102, parent: 900, ["python3", "-m", "uvicorn", "main:app"], exe: "/usr/bin/python3",
        listen: [8000], footprint: 120
    )
    let entries = await CleanupRecorder(
        source: MutableProcessSource([respawned]), time: FakeTimeSource(), history: StubHistoryStore(),
        sleeper: { _ in }
    ).measureAndRecordBatch(
        results: [.exited(root.id, .node)], beforeSnapshots: [root, uvicorn], settings: CoreSettings())
    #expect(entries.count == 1)
    #expect(entries[0].respawned)
    #expect(entries[0].reclaimedMemoryBytes == 80)
}
