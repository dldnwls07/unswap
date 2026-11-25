import Foundation
import UnswapCore
import UnswapSystem

func isCandidate(_ executable: String) -> Bool {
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

private func redactedHome(_ text: String) -> String {
    let home = NSHomeDirectory()
    return home == "/" ? text : text.replacingOccurrences(of: home, with: "~")
}

private func processRow(_ process: ProcessSnapshot, sample: ScanSample, raw: Bool) -> [String: Any] {
    let previous = sample.baseline[process.id]
    let diagnosis = sample.diagnoses[process.id]
    let cpuNs = cpuNanoseconds(process.cpuTime)
    let previousCPU = previous.map { cpuNanoseconds($0.cpuTime) }
    var row: [String: Any] = [
        "pid": process.id.pid,
        "ppid": process.parentPID,
        "startMicros": process.id.startMicros,
        "exe": raw ? redactedHome(process.executablePath) : process.executableName,
        "tool": diagnosis.map { $0.toolName as Any } ?? NSNull(),
        "role": diagnosis?.match.role.map { $0.rawValue as Any } ?? NSNull(),
        "detail": diagnosis?.match.detail.map { $0 as Any } ?? NSNull(),
        "version": diagnosis?.match.version.map { $0 as Any } ?? NSNull(),
        "state": (diagnosis?.state ?? .unknown).code,
        "evidence": diagnosis?.evidence.map { item in
            ["code": item.code.rawValue, "idle": item.pointsToIdle, "value": item.value.map { $0 as Any } ?? NSNull()]
        } ?? [],
        "cpuNs": cpuNs,
        "cpuPct": rate(cpuNs, since: previousCPU, over: sample.awakeSec, scale: 100 / 1e9),
        "ioBytes": process.diskIOBytes,
        "ioBytesPerMin": rate(process.diskIOBytes, since: previous?.diskIOBytes, over: sample.awakeSec, scale: 60),
        "footprint": process.physFootprint,
        "listen": process.listeningPorts,
        "established": process.establishedConnections,
        "inbound": process.inboundConnections,
        "children": sample.tree.children(of: process.id.pid).count
    ]
    if raw {
        row["argv"] = process.arguments.map(redactedHome)
        row["cwd"] = process.workingDirectory.map(redactedHome) ?? NSNull()
    }
    return row
}

func scan(_ options: ScanOptions) async throws {
    let sample = try await ScanSample.take(interval: options.interval, raw: options.raw, all: options.all)
    let memory = try await MemoryReader().read()
    let processes = sample.tree.processes.values
        .filter { options.all || isCandidate($0.executableName) }
        .sorted { $0.id.pid < $1.id.pid }
        .map { processRow($0, sample: sample, raw: options.raw) }

    #if arch(arm64)
    let arch = "arm64"
    #else
    let arch = "x86_64"
    #endif
    let payload: [String: Any] = [
        "schema": 1,
        "capturedAt": ISO8601DateFormatter().string(from: sample.capturedAt),
        "system": [
            "os": ProcessInfo.processInfo.operatingSystemVersionString,
            "arch": arch,
            "memGB": Double(memory.totalBytes) / 1_073_741_824
        ] as [String: Any],
        "interval": ["wallSec": sample.wallSec, "awakeSec": sample.awakeSec],
        "memory": [
            "totalBytes": memory.totalBytes,
            "usedBytes": memory.usedBytes,
            "swapUsedBytes": memory.swapUsedBytes,
            "pressure": memory.pressure.rawValue,
            "pressurePercent": memory.pressurePercent.map { $0 as Any } ?? NSNull()
        ] as [String: Any],
        "processes": processes
    ]
    let formatting: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try JSONSerialization.data(withJSONObject: payload, options: formatting)
    try FileHandle.standardOutput.write(contentsOf: data)
    try FileHandle.standardOutput.write(contentsOf: Data([0x0A]))
}
