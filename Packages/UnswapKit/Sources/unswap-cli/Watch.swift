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

struct TrackedProcess: Equatable {
    let tool: String
    let version: String?
    let state: String
    let memoryBytes: UInt64
}

struct WatchEvent: Encodable, Equatable {
    let schema: Int
    let timestamp: String
    let epochSeconds: Int64
    let event: String
    let pid: PID
    let startMicros: UInt64
    let tool: String
    let version: String?
    let state: String
    let previousState: String?
    let memoryBytes: UInt64

    init(
        schema: Int = 1,
        epochSeconds: Int64,
        timestamp: String? = nil,
        event: String,
        pid: PID,
        startMicros: UInt64,
        tool: String,
        version: String?,
        state: String,
        previousState: String?,
        memoryBytes: UInt64
    ) {
        self.schema = schema
        self.timestamp = timestamp ?? Self.iso8601Timestamp(epochSeconds: epochSeconds)
        self.epochSeconds = epochSeconds
        self.event = event
        self.pid = pid
        self.startMicros = startMicros
        self.tool = tool
        self.version = version
        self.state = state
        self.previousState = previousState
        self.memoryBytes = memoryBytes
    }

    static func iso8601Timestamp(epochSeconds: Int64) -> String {
        ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(epochSeconds)))
    }
}

/// Emits one delayed-scan warning when entering the delayed state and one notice upon recovery.
struct ScanDelayTracker: Equatable {
    static let warningThreshold = 3
    private(set) var consecutiveFailures = 0
    private(set) var isWarningActive = false

    mutating func recordFailure() -> String? {
        consecutiveFailures += 1
        guard consecutiveFailures >= Self.warningThreshold, !isWarningActive else {
            return nil
        }
        isWarningActive = true
        return "Warning: scan delayed (\(consecutiveFailures) consecutive failures)."
    }

    mutating func recordSuccess() -> String? {
        let wasWarningActive = isWarningActive
        consecutiveFailures = 0
        isWarningActive = false
        return wasWarningActive ? "Scan recovered." : nil
    }
}

func runWatch(_ options: WatchOptions) async throws {
    // Redirected stdout is fully buffered; flush each event so a SIGTERM'd watch keeps its log.
    setvbuf(stdout, nil, _IOLBF, 0)
    let source = LibprocSource()
    let time = SystemTimeSource()
    let settingsStore = SettingsStore()
    var engine = Engine()
    var previous: [ProcessIdentity: TrackedProcess] = [:]
    var cycle = 0
    var delayTracker = ScanDelayTracker()

    while !Task.isCancelled {
        if let maxCycles = options.count, cycle >= maxCycles { break }
        cycle += 1

        do {
            let now = time.now()
            let settings = settingsStore.current()
            let snapshots = try await source.snapshot(argvFor: engine.registry.argvSelector)
            let states = engine.evaluate(snapshots, at: now, settings: settings)
            if let recovery = delayTracker.recordSuccess() {
                writeCLIStderr(recovery)
            }

            let current = trackedProcesses(snapshots: snapshots, states: states, engine: engine)
            let events = buildWatchTransitions(
                previous: previous,
                current: current,
                epochSeconds: Int64(now.wall / .seconds(1))
            )
            for event in events {
                emitEvent(event, json: options.json)
            }
            previous = current
        } catch {
            if let warning = delayTracker.recordFailure() {
                writeCLIStderr(warning)
            }
        }

        if let maxCycles = options.count, cycle >= maxCycles { break }
        try await Task.sleep(for: .seconds(options.interval), tolerance: .zero)
    }
}

private func trackedProcesses(
    snapshots: [ProcessSnapshot], states: [ProcessIdentity: ProcessState], engine: Engine
) -> [ProcessIdentity: TrackedProcess] {
    var result: [ProcessIdentity: TrackedProcess] = [:]
    for snapshot in snapshots {
        guard let state = states[snapshot.id], state != .unknown,
              let match = engine.latestMatches[snapshot.id]?.match else { continue }
        result[snapshot.id] = TrackedProcess(
            tool: match.tool.cliName,
            version: match.version,
            state: state.code,
            memoryBytes: snapshot.physFootprint
        )
    }
    return result
}

func buildWatchTransitions(
    previous: [ProcessIdentity: TrackedProcess],
    current: [ProcessIdentity: TrackedProcess],
    epochSeconds: Int64
) -> [WatchEvent] {
    var events: [WatchEvent] = []
    let currentSorted = current.keys.sorted { $0.pid < $1.pid }
    for id in currentSorted {
        guard let item = current[id] else { continue }
        if let old = previous[id] {
            if old.state != item.state {
                events.append(WatchEvent(
                    epochSeconds: epochSeconds, event: "changed", pid: id.pid, startMicros: id.startMicros,
                    tool: item.tool, version: item.version, state: item.state,
                    previousState: old.state, memoryBytes: item.memoryBytes
                ))
            }
        } else {
            events.append(WatchEvent(
                epochSeconds: epochSeconds, event: "appeared", pid: id.pid, startMicros: id.startMicros,
                tool: item.tool, version: item.version, state: item.state,
                previousState: nil, memoryBytes: item.memoryBytes
            ))
        }
    }

    let vanishedSorted = previous.keys.filter { current[$0] == nil }.sorted { $0.pid < $1.pid }
    for id in vanishedSorted {
        guard let old = previous[id] else { continue }
        events.append(WatchEvent(
            epochSeconds: epochSeconds, event: "exited", pid: id.pid, startMicros: id.startMicros,
            tool: old.tool, version: old.version, state: "exited",
            previousState: old.state, memoryBytes: old.memoryBytes
        ))
    }
    return events
}

func encodeWatchEvent(_ event: WatchEvent) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(event)
    guard let line = String(bytes: data, encoding: .utf8) else {
        throw EncodingError.invalidValue(
            event,
            .init(codingPath: [], debugDescription: "Watch event JSON was not valid UTF-8.")
        )
    }
    return line
}

private func emitEvent(_ event: WatchEvent, json: Bool) {
    if json {
        do {
            print(try encodeWatchEvent(event))
        } catch {
            writeCLIStderr("Warning: failed to encode watch event as JSON: \(error.localizedDescription)")
        }
        return
    }
    print(watchTextLine(event))
}

/// JSON keeps both UTC ISO-8601 `timestamp` and `epochSeconds`; text lines use local ISO-8601 time.
func watchTextLine(_ event: WatchEvent, timeZone: TimeZone = .current) -> String {
    let time = Date(timeIntervalSince1970: TimeInterval(event.epochSeconds))
        .formatted(Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: timeZone))
    let version = event.version.map { " \($0)" } ?? ""
    let state = event.previousState.map { "\($0) -> \(event.state)" } ?? event.state
    return "[\(time)] \(event.event) PID \(event.pid) (\(event.tool)\(version)): \(state)"
}
