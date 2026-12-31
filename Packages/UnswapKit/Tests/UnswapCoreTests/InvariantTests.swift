import Testing
@testable import UnswapCore

private let cleanupTools: Set<ToolID> = [.gradle, .kotlinDaemon]

@Test(arguments: fixtureNames)
func onlySupportedQuietCleanupToolsBecomeSafe(_ name: String) async throws {
    for states in try await replay(name) {
        for state in states.values {
            guard case .safeToClean(let candidate) = state else { continue }
            #expect(cleanupTools.contains(candidate.tool), "\(name): detect-only tool \(candidate.tool) became safe")
            let rule = try #require(RuleRegistry.standard.rules.first { $0.id == candidate.tool })
            #expect(rule.support.allowsCleanup(version: candidate.version))
            #expect(candidate.evidence.allSatisfy { $0.pointsToIdle }, "\(name): safe with activity evidence")
            #expect(candidate.idleFor >= CoreSettings().idleThreshold)
        }
    }
}

@Test(arguments: fixtureNames)
func protectionAlwaysWins(_ name: String) async throws {
    let all = CoreSettings(protectedTools: [.gradle, .kotlinDaemon, .mcp, .node, .python])
    for states in try await replay(name, settings: all) {
        for state in states.values {
            #expect(state == .protected || state == .unknown, "\(name): \(state)")
        }
    }
}

@Test func idleGradleBecomesSafe() async throws {
    let steps = try await replay("gradle-idle")
    #expect(steps[0][4101] == .observing)
    #expect(steps[3][4101] == .idle(idleFor: .seconds(90), candidate: true))
    #expect(try #require(steps.last?[4101]).isSafe)
}

@Test func buildingGradleIsNeverIdle() async throws {
    for states in try await replay("gradle-building") {
        #expect(try #require(states[4101]).isActive)
        #expect(states[4188] == .unknown) // the worker is not itself a rule match
    }
}

@Test func kotlinFollowsActiveGradle() async throws {
    for states in try await replay("kotlin-with-active-gradle") {
        guard case .active(let evidence) = states[4150] else {
            Issue.record("kotlin not active: \(String(describing: states[4150]))"); continue
        }
        #expect(evidence.contains { $0.code == .relatedToolActive })
    }
}

@Test func unsupportedGradleStaysIdle() async throws {
    let steps = try await replay("gradle-10")
    #expect(steps.allSatisfy { $0[4101]?.isSafe != true })
    #expect(steps.last?[4101] == .idle(idleFor: .seconds(3700), candidate: false))
}

@Test func detectOnlyFixturesNeverOfferCleanup() async throws {
    for name in ["mcp-orphan", "node-server"] {
        let last = try #require(try await replay(name).last)
        for state in last.values {
            guard case .idle(_, let candidate) = state else { Issue.record("\(name): \(state)"); continue }
            #expect(!candidate)
        }
    }
}

@Test func unknownJavaIsUnknown() async throws {
    #expect(try await replay("unknown-java").allSatisfy { $0[7401] == .unknown })
}

@Test(arguments: [("dev-server-orphan", ToolID.python), ("mcp-orphan", ToolID.node)])
func protectedDescendantsNeverAllowParentManualCleanup(_ name: String, protectedTool: ToolID) async throws {
    let source = try fixture(name)
    let settings = CoreSettings(protectedTools: [protectedTool])
    var engine = Engine()
    for step in source.steps {
        let snapshots = await source.snapshot(argvFor: engine.registry.argvSelector)
        _ = engine.evaluate(snapshots, at: reading(step.seconds), settings: settings)
        let tree = ProcessTree(snapshots)
        for candidate in engine.manualCandidates.values {
            #expect(candidate.tool != protectedTool)
            let launched = tree.descendants(of: candidate.identity.pid) ?? []
            for child in launched {
                #expect(engine.registry.match(child, in: tree)?.rule.id != protectedTool)
            }
        }
    }
}
