import Foundation
import UnswapCore
import UnswapSystem

struct WatchOptions: Equatable {
    var interval = 30.0
    var count: Int?
    var json = false

    init(_ arguments: ArraySlice<String>) throws(ArgumentError) {
        var iterator = arguments.makeIterator()
        while let option = iterator.next() {
            switch option {
            case "--json":
                json = true
            case "--interval":
                interval = try parseInterval(iterator.next())
            case "--count":
                guard let value = iterator.next().flatMap(Int.init), value > 0 else {
                    throw ArgumentError(reason: "--count must be a whole number greater than 0.")
                }
                count = value
            default:
                throw .unexpected(option)
            }
        }
    }
}

private struct TrackedProcess: Equatable {
    let tool: String
    let version: String?
    let state: String
    let memoryBytes: UInt64
}

struct WatchEvent: Encodable {
    let epochSeconds: Int64
    let event: String
    let pid: PID
    let startMicros: UInt64
    let tool: String
    let version: String?
    let state: String
    let previousState: String?
    let memoryBytes: UInt64
}

func runWatch(_ options: WatchOptions) async throws {
    // Redirected stdout is fully buffered; flush each event so a SIGTERM'd watch keeps its log.
    setvbuf(stdout, nil, _IOLBF, 0)
    let source = LibprocSource()
    let time = SystemTimeSource()
    let settings = SettingsStore().current()
    var engine = Engine()
    var previous: [ProcessIdentity: TrackedProcess] = [:]
    var cycle = 0
    var consecutiveFailures = 0

    while !Task.isCancelled {
        if let maxCycles = options.count, cycle >= maxCycles { break }
        cycle += 1

        do {
            let now = time.now()
            let snapshots = try await source.snapshot(argvFor: engine.registry.argvExecutableNames)
            let states = engine.evaluate(snapshots, at: now, settings: settings)
            consecutiveFailures = 0

            let current = trackedProcesses(
                snapshots: snapshots,
                states: states,
                registry: engine.registry,
                settings: settings
            )
            emitTransitions(
                previous: previous,
                current: current,
                epochSeconds: Int64(now.wall / .seconds(1)),
                json: options.json
            )
            previous = current
        } catch {
            consecutiveFailures += 1
            if consecutiveFailures >= 3 {
                writeWatchStderr("Warning: scan delayed (\(consecutiveFailures) consecutive failures).\n")
            }
        }

        if let maxCycles = options.count, cycle >= maxCycles { break }
        try await Task.sleep(for: .seconds(options.interval), tolerance: .zero)
    }
}

private func trackedProcesses(
    snapshots: [ProcessSnapshot],
    states: [ProcessIdentity: ProcessState],
    registry: RuleRegistry,
    settings: CoreSettings
) -> [ProcessIdentity: TrackedProcess] {
    let tree = ProcessTree(snapshots)
    var result: [ProcessIdentity: TrackedProcess] = [:]
    for snapshot in snapshots {
        guard let state = states[snapshot.id], state != .unknown,
              let (_, match) = registry.match(snapshot, in: tree, disabled: settings.disabledRules) else {
            continue
        }
        let toolName = match.tool == .kotlinDaemon ? "kotlin" : match.tool.rawValue
        result[snapshot.id] = TrackedProcess(
            tool: toolName,
            version: match.version,
            state: state.code,
            memoryBytes: snapshot.physFootprint
        )
    }
    return result
}

private func emitTransitions(
    previous: [ProcessIdentity: TrackedProcess],
    current: [ProcessIdentity: TrackedProcess],
    epochSeconds: Int64,
    json: Bool
) {
    let currentSorted = current.keys.sorted { $0.pid < $1.pid }
    for id in currentSorted {
        guard let item = current[id] else { continue }
        if let old = previous[id] {
            if old.state != item.state {
                emitEvent(WatchEvent(
                    epochSeconds: epochSeconds, event: "changed", pid: id.pid, startMicros: id.startMicros,
                    tool: item.tool, version: item.version, state: item.state,
                    previousState: old.state, memoryBytes: item.memoryBytes
                ), json: json)
            }
        } else {
            emitEvent(WatchEvent(
                epochSeconds: epochSeconds, event: "appeared", pid: id.pid, startMicros: id.startMicros,
                tool: item.tool, version: item.version, state: item.state,
                previousState: nil, memoryBytes: item.memoryBytes
            ), json: json)
        }
    }

    let vanishedSorted = previous.keys.filter { current[$0] == nil }.sorted { $0.pid < $1.pid }
    for id in vanishedSorted {
        guard let old = previous[id] else { continue }
        emitEvent(WatchEvent(
            epochSeconds: epochSeconds, event: "exited", pid: id.pid, startMicros: id.startMicros,
            tool: old.tool, version: old.version, state: "exited",
            previousState: old.state, memoryBytes: old.memoryBytes
        ), json: json)
    }
}

private func emitEvent(_ event: WatchEvent, json: Bool) {
    if json {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(event),
           let line = String(bytes: data, encoding: .utf8) {
            print(line)
        }
        return
    }
    print(watchTextLine(event))
}

/// JSON keeps `epochSeconds`; the text line shows local ISO 8601 time so people can read it.
func watchTextLine(_ event: WatchEvent, timeZone: TimeZone = .current) -> String {
    let time = Date(timeIntervalSince1970: TimeInterval(event.epochSeconds))
        .formatted(Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: timeZone))
    let version = event.version.map { " \($0)" } ?? ""
    let state = event.previousState.map { "\($0) -> \(event.state)" } ?? event.state
    return "[\(time)] \(event.event) PID \(event.pid) (\(event.tool)\(version)): \(state)"
}

private func writeWatchStderr(_ message: String) {
    try? FileHandle.standardError.write(contentsOf: Data(message.utf8))
}
