import Foundation
import UnswapCore

enum ScanOutputMode {
    case standard
    case raw
    case report
}

func isCandidate(_ executable: String) -> Bool {
    RuleRegistry.standard.argvSelector.matches(executable)
}

private func cpuNanoseconds(_ duration: Duration) -> UInt64 {
    let components = duration.components
    return UInt64(components.seconds) * 1_000_000_000 + UInt64(components.attoseconds / 1_000_000_000)
}

private func rate(_ after: UInt64, since before: UInt64?, over elapsed: Double, scale: Double) -> Any {
    guard let before, after >= before, elapsed > 0 else { return NSNull() }
    return Double(after - before) / elapsed * scale
}

/// Replaces the home directory with `~` so paths shown or exported do not carry the user name.
public func redactedHome(_ text: String) -> String {
    redactedHome(text, home: NSHomeDirectory())
}

private func isHomePrefixBoundary(_ character: Character) -> Bool {
    character.isWhitespace || "=:\"',;()[]{}".contains(character)
}

private func isHomeSuffixBoundary(_ character: Character) -> Bool {
    character.isWhitespace || "/:\"',;()[]{}".contains(character)
}

func redactedHome(_ text: String, home: String) -> String {
    guard home != "/", !home.isEmpty else { return text }
    let normalizedHome = home.hasSuffix("/") ? String(home.dropLast()) : home
    guard !normalizedHome.isEmpty else { return text }
    var result = ""
    var searchStart = text.startIndex
    while let range = text.range(of: normalizedHome, range: searchStart..<text.endIndex) {
        let validPrefixBoundary: Bool
        if range.lowerBound == text.startIndex {
            validPrefixBoundary = true
        } else {
            let prefix = text[..<range.lowerBound]
            validPrefixBoundary = isHomePrefixBoundary(text[text.index(before: range.lowerBound)])
                || prefix.hasSuffix("file://")
        }
        let validSuffixBoundary: Bool
        if range.upperBound == text.endIndex {
            validSuffixBoundary = true
        } else {
            validSuffixBoundary = isHomeSuffixBoundary(text[range.upperBound])
        }
        if validPrefixBoundary && validSuffixBoundary {
            result.append(contentsOf: text[searchStart..<range.lowerBound])
            result.append("~")
        } else {
            result.append(contentsOf: text[searchStart..<range.upperBound])
        }
        searchStart = range.upperBound
    }
    result.append(contentsOf: text[searchStart...])
    return result
}

private func reportVersion(_ version: String?) -> String? {
    guard let version, let parsed = SemanticVersion(version), parsed.prerelease == nil else { return nil }
    return version.trimmingCharacters(in: .whitespacesAndNewlines)
}

private func processRow(_ process: ProcessSnapshot, sample: ScanSample, mode: ScanOutputMode) -> [String: Any] {
    let previous = sample.baseline[process.id]
    let diagnosis = sample.diagnoses[process.id]
    let cpuNs = cpuNanoseconds(process.cpuTime)
    let previousCPU = previous.map { cpuNanoseconds($0.cpuTime) }
    let executable: String
    switch mode {
    case .raw: executable = redactedHome(process.executablePath)
    case .standard: executable = process.executableName
    case .report: executable = reportExecutableName(process.executableName)
    }
    let version = diagnosis?.match.version
    var row: [String: Any] = [
        "pid": process.id.pid,
        "ppid": process.parentPID,
        "startMicros": process.id.startMicros,
        "exe": executable,
        "tool": diagnosis.map { $0.toolName as Any } ?? NSNull(),
        "role": diagnosis?.match.role.map { $0.rawValue as Any } ?? NSNull(),
        "detail": (mode == .report ? nil : diagnosis?.match.detail).map { $0 as Any } ?? NSNull(),
        "version": (mode == .report ? reportVersion(version) : version).map { $0 as Any } ?? NSNull(),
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
    if mode == .raw {
        row["mayBeService"] = process.mayBeService
        row["argv"] = process.arguments.map(redactedHome)
        row["cwd"] = process.workingDirectory.map(redactedHome) ?? NSNull()
    }
    return row
}

func reportExecutableName(_ executable: String) -> String {
    // Executable basenames and argv-derived detail can contain arbitrary personal text.
    let lower = executable.lowercased()
    switch lower {
    case "java", "node", "npm", "npx", "uvx": return lower
    case let name where name.hasPrefix("python"): return "python"
    default: return "other"
    }
}

extension ScanSample {
    package func encodedJSON(memory: MemoryStats, raw: Bool, all: Bool) throws -> Data {
        try encodeScanJSON(jsonObject(memory: memory, mode: raw ? .raw : .standard, all: all))
    }

    func jsonObject(memory: MemoryStats, mode: ScanOutputMode, all: Bool = false) -> [String: Any] {
        let processes = tree.processes.values
            .filter { (all && mode != .report) || isCandidate($0.executableName) }
            .sorted { $0.id.pid < $1.id.pid }
            .map { processRow($0, sample: self, mode: mode) }

        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        return [
            "schema": 1,
            "capturedAt": ISO8601DateFormatter().string(from: capturedAt),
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
                "pressure": memory.pressure.rawValue,
                "pressurePercent": memory.pressurePercent.map { $0 as Any } ?? NSNull()
            ] as [String: Any],
            "processes": processes
        ]
    }
}

func encodeScanJSON(_ payload: [String: Any]) throws -> Data {
    let formatting: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try JSONSerialization.data(withJSONObject: payload, options: formatting)
}
