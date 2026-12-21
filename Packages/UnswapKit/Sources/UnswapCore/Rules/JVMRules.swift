// Gradle and Kotlin daemons: the only cleanup rules so far.

public struct GradleRule: ToolRule {
    static let mainClass = "org.gradle.launcher.daemon.bootstrap.GradleDaemon"

    public init() {}
    public var id: ToolID { .gradle }
    public var support: ToolSupport { .cleanup(supportedMajors: [8, 9]) }
    public var executableNames: Set<String> { ["java"] }

    public func identify(_ process: ProcessSnapshot, in tree: ProcessTree) -> ToolMatch? {
        let argv = process.arguments
        guard let main = argv.firstIndex(of: Self.mainClass) else { return nil }
        let version = argv.indices.contains(main + 1) ? argv[main + 1] : nil
        return ToolMatch(tool: id, version: version, role: .daemon)
    }

    public func evidence(for process: ProcessSnapshot, ctx: RuleContext) -> [Evidence] {
        // Gate 0: an idle daemon holds ~18 ESTABLISHED sockets, so only inbound clients count.
        // Kotlin daemons may be Gradle's children but are not build workers.
        let workers = ctx.tree.children(of: process.id.pid)
            .filter { !($0.executableName.lowercased() == "java" && $0.arguments.contains(KotlinDaemonRule.mainClass)) }
            .count
        return [
            Evidence(.clientConnections, pointsToIdle: process.hasNoKnownClients,
                     value: Double(process.inboundConnections)),
            Evidence(.workerChildren, pointsToIdle: workers == 0, value: Double(workers)),
            // The daemon's own LISTEN port is normal, not activity.
            Evidence(.listeningServer, pointsToIdle: true, value: Double(process.listeningPorts.count))
        ]
    }

    public func cleanupPlan(for match: ToolMatch) -> CleanupPlan? {
        .terminate(grace: .seconds(10), order: 0)
    }
}

private extension ProcessSnapshot {
    /// An unreadable socket list proves nothing, so it never counts as "no clients".
    var hasNoKnownClients: Bool { !socketsUnreadable && inboundConnections == 0 }
}

public struct KotlinDaemonRule: ToolRule {
    static let mainClass = "org.jetbrains.kotlin.daemon.KotlinCompileDaemon"
    nonisolated(unsafe) static let jar =
        /^kotlin-(?:daemon(?:-embeddable)?|compiler-embeddable)-(\d[0-9A-Za-z.\-]*)\.jar$/

    public init() {}
    public var id: ToolID { .kotlinDaemon }
    public var support: ToolSupport { .cleanup(supportedMajors: [2]) }
    public var executableNames: Set<String> { ["java"] }

    public func identify(_ process: ProcessSnapshot, in tree: ProcessTree) -> ToolMatch? {
        guard process.arguments.contains(Self.mainClass) else { return nil }
        let version = process.arguments.lazy
            .flatMap { $0.split(separator: ":") }
            .compactMap { entry in
                entry.split(separator: "/").last.flatMap { try? Self.jar.wholeMatch(in: $0) }.map { String($0.1) }
            }
            .first
        return ToolMatch(tool: id, version: version, role: .daemon)
    }

    public func evidence(for process: ProcessSnapshot, ctx: RuleContext) -> [Evidence] {
        [
            // A java process with unreadable argv may be a building Gradle daemon that could not be matched.
            Evidence(.relatedToolActive, pointsToIdle: !ctx.activeTools.contains(.gradle)
                && !ctx.tree.processes.values.contains {
                    $0.argumentsUnreadable && $0.executableName.lowercased() == "java"
                }),
            Evidence(.clientConnections, pointsToIdle: process.hasNoKnownClients,
                     value: Double(process.inboundConnections))
        ]
    }

    public func cleanupPlan(for match: ToolMatch) -> CleanupPlan? {
        .terminate(grace: .seconds(5), order: 1)
    }
}
