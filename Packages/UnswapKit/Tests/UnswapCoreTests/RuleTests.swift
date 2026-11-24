import Testing
@testable import UnswapCore

private func snap(_ exe: String, _ argv: [String], ppid: PID = 100, listen: [UInt16] = []) -> ProcessSnapshot {
    ProcessSnapshot(id: ProcessIdentity(pid: 200, startMicros: 1), parentPID: ppid, executablePath: exe,
                    arguments: argv, cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
                    listeningPorts: listen, establishedConnections: 0)
}

private func match(_ process: ProcessSnapshot) -> ToolMatch? {
    RuleRegistry.standard.match(process, in: ProcessTree([process]))?.match
}

@Test func gradleVersionIsNextToken() {
    #expect(match(gradleDaemon(version: "9.1.0"))?.version == "9.1.0")
    #expect(!GradleRule().support.allowsCleanup(version: "10.0"))
    #expect(!GradleRule().support.allowsCleanup(version: nil))
    #expect(!GradleRule().support.allowsCleanup(version: "abc"))
}

@Test func kotlinVersionFromClasspath() {
    let argv = ["java", "-cp", "/c/kotlin-daemon-client-1.9.0.jar:/c/kotlin-daemon-2.1.0.jar",
                "org.jetbrains.kotlin.daemon.KotlinCompileDaemon"]
    #expect(match(snap("/usr/bin/java", argv))?.version == "2.1.0")
    let noJar = ["java", "-cp", "/c/other.jar", "org.jetbrains.kotlin.daemon.KotlinCompileDaemon"]
    let kotlin = match(snap("/usr/bin/java", noJar))
    #expect(kotlin?.tool == .kotlinDaemon && kotlin?.version == nil)
}

@Test func mcpLaunchers() {
    let npx = snap("/usr/local/bin/node", ["node", "/usr/local/bin/npx", "-y", "@acme/mcp-server"], ppid: 1)
    #expect(match(npx) == ToolMatch(tool: .mcp, role: .server, detail: "@acme/mcp-server"))
    #expect(MCPRule().evidence(for: npx, ctx: RuleContext(tree: ProcessTree([npx]))) == [
        Evidence(.orphaned, pointsToIdle: true)
    ])
    #expect(match(snap("/usr/local/bin/npm", ["npm exec @acme/mcp-github"]))?.tool == .mcp)
    #expect(match(snap("/bin/uvx", ["uvx", "--quiet", "mcp-server-time"]))?.detail == "mcp-server-time")
    // Not an MCP package: falls through to the plain Node rule.
    #expect(match(snap("/usr/local/bin/node", ["node", "/usr/local/bin/npx", "eslint"]))?.tool == .node)
}

@Test func nodeAndPythonRoles() {
    #expect(match(snap("/usr/local/bin/node", ["node", "server.js"], listen: [3000]))?.role == .server)
    #expect(match(snap("/usr/local/bin/node", ["node", "script.js"]))?.role == nil)
    #expect(match(snap("/usr/bin/Python3.12", []))?.tool == .python)
    #expect(match(snap("/usr/bin/pip", [])) == nil)
}

@Test func disabledRuleMeansUnknown() {
    var engine = Engine()
    let process = gradleDaemon()
    let states = engine.evaluate([process], at: reading(0), settings: CoreSettings(disabledRules: [.gradle]))
    #expect(states[process.id] == .unknown)
}

@Test func disabledMCPDoesNotBecomePlainNode() {
    let process = snap("/usr/local/bin/node", ["node", "/usr/local/bin/npx", "@acme/mcp-server"])
    let tree = ProcessTree([process])
    #expect(RuleRegistry.standard.match(process, in: tree)?.match.tool == .mcp)
    #expect(RuleRegistry.standard.match(process, in: tree, disabled: [.mcp]) == nil)
}

@Test func gradleCountsInboundNotEstablished() {
    let idle = gradleDaemon() // 18 ESTABLISHED, 0 inbound: the Gate 0 idle shape
    let ctx = RuleContext(tree: ProcessTree([idle]))
    #expect(GradleRule().evidence(for: idle, ctx: ctx).allSatisfy { $0.pointsToIdle })
    let client = gradleDaemon(inbound: 1)
    #expect(GradleRule().evidence(for: client, ctx: ctx).contains { $0.code == .clientConnections && !$0.pointsToIdle })
}
