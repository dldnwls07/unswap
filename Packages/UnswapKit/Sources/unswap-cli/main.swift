import Darwin
import Foundation
import UnswapCore
import UnswapSystem

private struct ScanOptions {
    var raw = false
    var all = false
    var interval = 3.0

    init?(_ arguments: ArraySlice<String>) {
        var arguments = arguments.makeIterator()
        var json = false
        while let option = arguments.next() {
            switch option {
            case "--json": json = true
            case "--raw": raw = true
            case "--all": all = true
            case "--interval":
                guard let value = arguments.next().flatMap(Double.init),
                      value.isFinite, value > 0, value < Double(Int64.max) else { return nil }
                interval = value
            default: return nil
            }
        }
        guard json else { return nil }
    }
}

private func isCandidate(_ executable: String) -> Bool {
    switch executable {
    case "java", "node", "npm", "npx", "uvx": true
    default: executable.lowercased().hasPrefix("python")
    }
}

private func cpuNanoseconds(_ duration: Duration) -> UInt64 {
    let components = duration.components
    return UInt64(components.seconds) * 1_000_000_000 + UInt64(components.attoseconds / 1_000_000_000)
}

private func rate(_ after: UInt64, since before: UInt64?, over elapsed: Double, scale: Double) -> Any {
    guard let before, after >= before, elapsed > 0 else { return NSNull() }
    return Double(after - before) / elapsed * scale
}

private func scan(_ options: ScanOptions) async throws {
    let source = LibprocSource()
    let wallStart = mach_continuous_time()
    let awakeStart = mach_absolute_time()
    let first = try await source.snapshot(argvFor: [])
    try await Task.sleep(for: .seconds(options.interval), tolerance: .zero)

    let wallSec = Double(MachTime.nanoseconds(forTicks: mach_continuous_time() - wallStart)) / 1e9
    let awakeSec = Double(MachTime.nanoseconds(forTicks: mach_absolute_time() - awakeStart)) / 1e9
    let capturedAt = ISO8601DateFormatter().string(from: Date())
    let second = try await source.snapshot { options.raw && (options.all || isCandidate($0)) }
    let memory = try await MemoryReader().read()

    let baseline = Dictionary(uniqueKeysWithValues: first.map { ($0.id, $0) })
    let children = Dictionary(grouping: second, by: \.parentPID)
    let home = NSHomeDirectory()
    func redactHome(_ text: String) -> String {
        home == "/" ? text : text.replacingOccurrences(of: home, with: "~")
    }

    let processes = second.sorted { $0.id.pid < $1.id.pid }.compactMap { process -> [String: Any]? in
        guard options.all || isCandidate(process.executableName) else { return nil }
        let previous = baseline[process.id]
        let cpuNs = cpuNanoseconds(process.cpuTime)
        var row: [String: Any] = [
            "pid": process.id.pid,
            "ppid": process.parentPID,
            "startMicros": process.id.startMicros,
            "exe": options.raw ? redactHome(process.executablePath) : process.executableName,
            "tool": NSNull(),
            "role": NSNull(),
            "version": NSNull(),
            "state": NSNull(),
            "cpuNs": cpuNs,
            "cpuPct": rate(cpuNs, since: previous.map { cpuNanoseconds($0.cpuTime) }, over: awakeSec, scale: 100 / 1e9),
            "ioBytes": process.diskIOBytes,
            "ioBytesPerMin": rate(process.diskIOBytes, since: previous?.diskIOBytes, over: awakeSec, scale: 60),
            "footprint": process.physFootprint,
            "listen": process.listeningPorts,
            "established": process.establishedConnections,
            "inbound": process.inboundConnections,
            "children": children[process.id.pid]?.count ?? 0
        ]
        if options.raw {
            row["argv"] = process.arguments.map(redactHome)
        }
        return row
    }

    #if arch(arm64)
    let arch = "arm64"
    #else
    let arch = "x86_64"
    #endif
    let payload: [String: Any] = [
        "schema": 1,
        "capturedAt": capturedAt,
        "system": [
            "os": ProcessInfo.processInfo.operatingSystemVersionString,
            "arch": arch,
            "memGB": Double(memory.totalBytes) / 1_073_741_824
        ] as [String: Any],
        "interval": ["wallSec": wallSec, "awakeSec": awakeSec],
        "memory": [
            "totalBytes": memory.totalBytes,
            "usedBytes": memory.usedBytes,
            "swapUsedBytes": memory.swapUsedBytes,
            "pressure": memory.pressure.rawValue
        ] as [String: Any],
        "processes": processes
    ]
    let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    try FileHandle.standardOutput.write(contentsOf: data)
    try FileHandle.standardOutput.write(contentsOf: Data([0x0A]))
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.first == "scan" else {
    print("not implemented yet")
    exit(2)
}
guard let options = ScanOptions(arguments.dropFirst()) else {
    try? FileHandle.standardError.write(contentsOf: Data("Usage: unswap-cli scan --json [--raw] [--all] [--interval <sec>]\n".utf8))
    exit(2)
}
do {
    try await scan(options)
} catch {
    try? FileHandle.standardError.write(contentsOf: Data("scan failed: \(error)\n".utf8))
    exit(1)
}
