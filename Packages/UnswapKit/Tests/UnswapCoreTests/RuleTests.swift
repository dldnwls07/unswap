import Testing
@testable import UnswapCore

private func snap(_ exe: String, _ argv: [String], ppid: PID = 100, listen: [UInt16] = []) -> ProcessSnapshot {
    ProcessSnapshot(id: ProcessIdentity(pid: 200, startMicros: 1), parentPID: ppid, executablePath: exe,
                    arguments: argv, cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
                    listeningPorts: listen, establishedConnections: 0, mayBeService: false)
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
        Evidence(.orphaned, pointsToIdle: true),
        Evidence(.listeningServer, pointsToIdle: true, value: 0),
        Evidence(.clientConnections, pointsToIdle: true, value: 0)
    ])
    // A non-orphan gets no evidence and stays detect-only.
    let launched = snap("/usr/local/bin/node", npx.arguments)
    #expect(MCPRule().evidence(for: launched, ctx: RuleContext(tree: ProcessTree([launched]))) == [])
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

@Test func unreadableSocketsNeverCountAsNoClients() {
    let daemon = gradleDaemon()
    let unread = ProcessSnapshot(
        id: daemon.id, parentPID: daemon.parentPID, executablePath: daemon.executablePath,
        arguments: daemon.arguments, cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0, socketsUnreadable: true)
    let ctx = RuleContext(tree: ProcessTree([unread]))
    for evidence in [GradleRule().evidence(for: unread, ctx: ctx), KotlinDaemonRule().evidence(for: unread, ctx: ctx)] {
        #expect(evidence.contains { $0.code == .clientConnections && !$0.pointsToIdle })
    }
    // A java process whose argv could not be read may be the Gradle daemon a Kotlin daemon serves.
    let kotlin = ProcessSnapshot(
        id: ProcessIdentity(pid: 4150, startMicros: 2), parentPID: 1, executablePath: "/usr/bin/java",
        arguments: ["java", KotlinDaemonRule.mainClass], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0)
    let unreadJava = ProcessSnapshot(
        id: ProcessIdentity(pid: 4160, startMicros: 3), parentPID: 1, executablePath: "/usr/bin/java",
        arguments: [], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
        establishedConnections: 0, argumentsUnreadable: true)
    let related = { (tree: [ProcessSnapshot]) in
        KotlinDaemonRule().evidence(for: kotlin, ctx: RuleContext(tree: ProcessTree(tree)))
            .first { $0.code == .relatedToolActive }?.pointsToIdle
    }
    #expect(related([kotlin]) == true)
    #expect(related([kotlin, unreadJava]) == false)
}

@Test func extractsDirectMCPDetails() {
    let dataAgent = ProcessSnapshot(
        id: ProcessIdentity(pid: 1017, startMicros: 1),
        parentPID: 1010,
        executablePath: "/opt/homebrew/bin/node",
        arguments: ["node", "mcp/dist/index.js", "--mode=data-agent-kit"],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0,
        workingDirectory: "/Users/alice/plugins/data-agent-kit-plugin"
    )
    let notebook = snap("/opt/homebrew/bin/node", ["node", "mcp/dist/notebook-mcp.js"], ppid: 1010)
    let playwright = snap(
        "/opt/homebrew/bin/node",
        ["node", "/Users/alice/.npm/_npx/9833c18b/node_modules/.bin/playwright-mcp"],
        ppid: 2856
    )
    let pluginMCP = ProcessSnapshot(
        id: ProcessIdentity(pid: 58624, startMicros: 1),
        parentPID: 1010,
        executablePath: "/opt/homebrew/bin/node",
        arguments: ["node", "./mcp/launch.mjs"],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0,
        workingDirectory: "/Users/alice/.codex/plugins/cache/openai/data-analytics/1.2.2"
    )

    #expect(match(dataAgent)?.tool == .mcp)
    #expect(match(dataAgent)?.detail == "data-agent-kit")
    #expect(match(notebook)?.detail == "notebook-mcp")
    #expect(match(playwright)?.detail == "playwright-mcp")
    #expect(match(pluginMCP)?.detail == "data-analytics")
}

@Test func disambiguatesGenericMCPEntryScriptsByParentFolder() throws {
    let citationsMCP = ProcessSnapshot(
        id: ProcessIdentity(pid: 31399, startMicros: 1),
        parentPID: 1010,
        executablePath: "/opt/homebrew/bin/node",
        arguments: ["node", "sidecars/citations_viewer/dist/mcp_entry"],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0,
        workingDirectory: "/Users/alice/.gemini/config/plugins/scientific-literature"
    )
    let datasetMCP = ProcessSnapshot(
        id: ProcessIdentity(pid: 31400, startMicros: 1),
        parentPID: 1010,
        executablePath: "/opt/homebrew/bin/node",
        arguments: ["node", "sidecars/dataset_viewer/dist/mcp_entry.mjs"],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0,
        workingDirectory: "/Users/alice/.gemini/config/plugins/scientific-literature"
    )
    let citationsMatch = try #require(match(citationsMCP))
    #expect(citationsMatch.detail == "citations_viewer")
    #expect(match(datasetMCP)?.detail == "dataset_viewer")
    let citationsDesc = ProcessDescriptor.describe(citationsMCP, in: ProcessTree([citationsMCP]), match: citationsMatch)
    #expect(citationsDesc.commandSummary == "node …")
}

@Test func extractsNodePythonAndParentContext() throws {
    let parentApp = ProcessSnapshot(
        id: ProcessIdentity(pid: 1010, startMicros: 1), parentPID: 1,
        executablePath: "/Applications/Orb.app/Contents/MacOS/agy",
        arguments: [], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0
    )
    let npmWrapper = ProcessSnapshot(
        id: ProcessIdentity(pid: 2856, startMicros: 1), parentPID: 2778,
        executablePath: "/opt/homebrew/bin/node",
        arguments: ["npm exec @playwright/mcp@latest"],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0
    )
    let claudeApp = ProcessSnapshot(
        id: ProcessIdentity(pid: 2778, startMicros: 1), parentPID: 1,
        executablePath: "/Users/alice/.local/bin/claude",
        arguments: [], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0
    )
    let playwright = snap(
        "/opt/homebrew/bin/node",
        ["node", "/Users/alice/.npm/_npx/9833c18b/node_modules/.bin/playwright-mcp"],
        ppid: 2856
    )
    let flowCLI = snap("/opt/homebrew/bin/node", ["npm exec @claude-flow/cli@latest"], ppid: 2778)
    let uvicorn = snap("/opt/homebrew/bin/python3.14", ["python3", "-m", "uvicorn", "main:app"], ppid: 1010)

    let tree = ProcessTree([parentApp, npmWrapper, claudeApp, playwright, flowCLI, uvicorn])
    let flowMatch = RuleRegistry.standard.match(flowCLI, in: tree)?.match
    #expect(flowMatch?.tool == .node)
    #expect(flowMatch?.detail == "@claude-flow/cli@latest")
    #expect(match(uvicorn)?.detail == "uvicorn")

    let playwrightDesc = ProcessDescriptor.describe(
        playwright, in: tree, match: try #require(match(playwright))
    )
    #expect(playwrightDesc.parentName == "claude")
    #expect(playwrightDesc.commandSummary == "node …")

    let flowDesc = ProcessDescriptor.describe(flowCLI, in: tree, match: try #require(flowMatch))
    #expect(flowDesc.parentName == "claude")
    #expect(flowDesc.commandSummary == "node …")
}

@Test func processCommandSummariesHideCommandTitlesAndArguments() throws {
    let process = snap("/opt/homebrew/bin/node", [
        "TOKEN=synthetic-title-secret", "/Users/sample/private.js", "--token=synthetic-argument-secret"
    ])
    let tool = try #require(match(process))
    let descriptor = ProcessDescriptor.describe(process, in: ProcessTree([process]), match: tool)
    #expect(descriptor.commandSummary == "node …")
    #expect(descriptor.detail?.contains("TOKEN=") != true)
    #expect(descriptor.detail?.contains("synthetic-title-secret") != true)
    #expect(descriptor.detail?.contains("synthetic-argument-secret") != true)

    let badTitles = [
        "TOKEN=mcp-synthetic-secret",
        "Bearer mcp-synthetic-secret",
        "https://user:pass@example.com/mcp",
        "sk-synthetic123456mcp",
        "--mcp-secret"
    ]
    for title in badTitles {
        let mcp = snap("/opt/homebrew/bin/node", [title, "mcp/index.js"])
        let mcpMatch = try #require(match(mcp))
        let mcpDesc = ProcessDescriptor.describe(mcp, in: ProcessTree([mcp]), match: mcpMatch)
        #expect(mcpDesc.detail != title, "leaked title: \(title)")
    }
    let cleanTitle = snap("/opt/homebrew/bin/node", ["playwright-mcp", "index.js"])
    let cleanMatch = try #require(match(cleanTitle))
    #expect(ProcessDescriptor.describe(cleanTitle, in: ProcessTree([cleanTitle]), match: cleanMatch).detail
        == "playwright-mcp")
}

@Test func pythonDetailSkipsValueTakingFlags() throws {
    let python = snap("/opt/homebrew/bin/python3", ["python3", "--check-hash-based-pycs", "always", "/app/worker.py"])
    #expect(try #require(match(python)).detail == "worker.py")
}

@Test func caseVariantJavaIsHandledByJVMRules() throws {
    let gradle = gradleDaemon(pid: 4101, start: 1)
    let kotlinChild = ProcessSnapshot(
        id: ProcessIdentity(pid: 4150, startMicros: 2), parentPID: 4101, executablePath: "/usr/bin/Java",
        arguments: ["Java", KotlinDaemonRule.mainClass], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0
    )
    let gradleEvidence = GradleRule().evidence(for: gradle, ctx: RuleContext(tree: ProcessTree([gradle, kotlinChild])))
    #expect(gradleEvidence.first { $0.code == .workerChildren }?.pointsToIdle == true)

    let unreadUpperJava = ProcessSnapshot(
        id: ProcessIdentity(pid: 4160, startMicros: 3), parentPID: 1, executablePath: "/usr/bin/JAVA",
        arguments: [], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
        establishedConnections: 0, argumentsUnreadable: true
    )
    let kotlinEvidence = KotlinDaemonRule().evidence(
        for: kotlinChild, ctx: RuleContext(tree: ProcessTree([kotlinChild, unreadUpperJava]))
    )
    #expect(kotlinEvidence.first { $0.code == .relatedToolActive }?.pointsToIdle == false)
}

@Test func kotlinUnsupportedMajorVersionsNeverAllowCleanup() throws {
    for version in ["1.9.0", "3.0.0"] {
        let kotlin = ProcessSnapshot(
            id: ProcessIdentity(pid: 4150, startMicros: 2), parentPID: 1, executablePath: "/usr/bin/java",
            arguments: ["java", "-cp", "/opt/kotlin/kotlin-daemon-\(version).jar", KotlinDaemonRule.mainClass],
            cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [55001], establishedConnections: 0
        )
        #expect(!KotlinDaemonRule().support.allowsCleanup(version: version))
        var engine = Engine()
        var state = ProcessState.unknown
        for minute in 0...60 {
            state = engine.evaluate([kotlin], at: reading(Double(minute * 60)), settings: CoreSettings())[kotlin.id]
                ?? .unknown
        }
        #expect(state == .idle(idleFor: .seconds(3600), candidate: false))
        #expect(engine.latestJudgments[kotlin.id] == ProcessJudgment(verdict: .unsupportedVersion))
    }
}

@Test func inlineNodeSourceNeverBecomesTheProcessTitle() throws {
    let inline = "process.argv=[];require(process.env.SYNTHETIC_SECRET)"
    let invocations = [
        ["node", "-e", inline], ["node", "--eval", inline], ["node", "-p", inline], ["node", "--eval=" + inline],
        ["node", "-pe", inline], ["node", "--print", inline]
    ]
    for argv in invocations {
        let process = snap("/opt/homebrew/bin/node", argv)
        let tool = try #require(match(process))
        let descriptor = ProcessDescriptor.describe(process, in: ProcessTree([process]), match: tool)
        #expect(descriptor.detail?.contains("SYNTHETIC_SECRET") != true, "\(argv[1]): \(descriptor.detail ?? "nil")")
    }
}

@Test func launchGroupShowsTheBusyServerInsteadOfItsIdleWrapper() {
    func process(_ pid: PID, parent: PID) -> ProcessSnapshot {
        ProcessSnapshot(id: ProcessIdentity(pid: pid, startMicros: 1), parentPID: parent,
                        executablePath: "/opt/homebrew/bin/node", arguments: [], cpuTime: .zero, diskIOBytes: 0,
                        physFootprint: 0, listeningPorts: [], establishedConnections: 0)
    }
    // npm run dev (10) → next-server (11) → helper (12); 20 is unrelated, 30 has an unlisted parent (1).
    let tree = ProcessTree([process(10, parent: 1), process(11, parent: 10), process(12, parent: 11),
                            process(20, parent: 1), process(30, parent: 1)])
    let groups = tree.launchGroups([
        10: .idle(idleFor: .seconds(300), candidate: false), 11: .active([]), 12: .observing,
        20: .idle(idleFor: .seconds(300), candidate: false), 30: .observing
    ])
    #expect(groups == [
        LaunchGroup(root: 10, representative: 11, members: [10, 11, 12]),
        LaunchGroup(root: 20, representative: 20, members: [20]),
        LaunchGroup(root: 30, representative: 30, members: [30])
    ])
    // On a tie the root stays the representative.
    #expect(tree.launchGroups([10: .observing, 11: .observing]).first?.representative == 10)
    // A protected root keeps showing Protected, matching its "Remove tool protection" button.
    #expect(tree.launchGroups([10: .protected, 11: .active([])]).first?.representative == 10)
}

@Test func argvSelectorCoversPrefixRulesAndCase() {
    let selects = RuleRegistry.standard.argvSelector.matches
    // Python is matched by prefix, so an exact-name set never read argv for `python3.12`.
    for name in ["java", "node", "npx", "uvx", "python3", "python3.12", "Python", "Node"] {
        #expect(selects(name), "\(name)")
    }
    for name in ["zsh", "Finder", "ruby"] {
        #expect(!selects(name), "\(name)")
    }
    let literal: ArgvSelector = ["java"]
    #expect(literal.matches("java") && !literal.matches("node"))
}

@Test func kotlinDaemonNamesGradleAsItsLauncherInsteadOfJava() throws {
    // Synthetic: a Kotlin daemon whose parent is a Gradle daemon (both run as `java`).
    let gradle = ProcessSnapshot(
        id: ProcessIdentity(pid: 300, startMicros: 1), parentPID: 1,
        executablePath: "/opt/jdk/bin/java", arguments: ["java", GradleRule.mainClass, "9.9.0"],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [], establishedConnections: 0
    )
    let kotlin = snap("/opt/jdk/bin/java", ["java", KotlinDaemonRule.mainClass], ppid: 300)
    let tree = ProcessTree([gradle, kotlin])
    let kotlinMatch = try #require(RuleRegistry.standard.match(kotlin, in: tree)?.match)
    #expect(ProcessDescriptor.describe(kotlin, in: tree, match: kotlinMatch).parentName == "Gradle")
}

@Test func launchGroupsAndDescendantsHandleCyclesWithoutDuplicates() {
    func node(_ pid: PID, parent: PID) -> ProcessSnapshot {
        ProcessSnapshot(
            id: ProcessIdentity(pid: pid, startMicros: 1), parentPID: parent,
            executablePath: "/opt/homebrew/bin/node", arguments: [], cpuTime: .zero, diskIOBytes: 0,
            physFootprint: 0, listeningPorts: [], establishedConnections: 0
        )
    }
    let tree = ProcessTree([node(10, parent: 20), node(20, parent: 30), node(30, parent: 10), node(40, parent: 10)])
    let idle = ProcessState.idle(idleFor: .seconds(300), candidate: false)
    let groups = tree.launchGroups([10: idle, 20: idle, 30: idle, 40: idle])
    #expect(groups == [LaunchGroup(root: 10, representative: 10, members: [10, 20, 30, 40])])
    #expect(tree.descendants(of: 10) == nil)
}

@Test func safetyValidatorHonorsDisabledRulesDirectly() {
    let validator = SafetyValidator()
    let daemon = gradleDaemon()
    let rule = GradleRule()
    let match = ToolMatch(tool: .gradle, version: "8.10.2", role: .daemon)
    let settings = CoreSettings(disabledRules: [.gradle])
    let activity = Activity.quiet(idleFor: .seconds(4000), wakeHold: false)
    #expect(validator.judge(daemon, matched: (rule, match), evidence: [], activity: activity, settings: settings)
        == .unknown)
    #expect(validator.judgment(daemon, matched: (rule, match), evidence: [], activity: activity, settings: settings)
        == nil)
}

@Test func mcpDetectionChecksPathSegmentsAndIgnoresLaterArgsOrPreloads() {
    let cases: [[String]] = [
        ["node", "/Users/mcpherson/work/api/index.js"],
        ["node", "/Users/alice/work/ramcpu.js"],
        ["node", "/app/docs-server.js", "--hint", "Run npx @acme/mcp-server"],
        ["node", "-r", "./mcp-preload.js", "/app/server.js"]
    ]
    for argv in cases {
        #expect(match(snap("/opt/homebrew/bin/node", argv))?.tool == .node, "\(argv)")
    }
}
