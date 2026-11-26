import Darwin
import Foundation
import UnswapCore
import UnswapSystem

struct ScanOptions {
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

enum CommandError: Error, CustomStringConvertible {
    case usage(String)
    case unavailable(PID)

    var description: String {
        switch self {
        case .usage(let syntax): "Usage: unswap-cli \(syntax)"
        case .unavailable(let pid): "PID \(pid) is unavailable to the current user."
        }
    }
}

private func runScanCommand(_ arguments: ArraySlice<String>) async throws {
    guard let options = ScanOptions(arguments) else {
        throw CommandError.usage("scan --json [--raw] [--all] [--interval <sec>]")
    }
    try await scan(options)
}

private func runExplain(_ arguments: ArraySlice<String>) async throws {
    guard arguments.count == 1, let pid = arguments.first.flatMap(PID.init), pid > 0 else {
        throw CommandError.usage("explain <pid>")
    }
    let sample = try await ScanSample.take(interval: 3)
    guard let process = sample.tree.processes[pid] else { throw CommandError.unavailable(pid) }
    explain(process, diagnosis: sample.diagnoses[process.id])
}

private func runCleanCommand(_ arguments: ArraySlice<String>) async throws {
    guard let options = CleanOptions(arguments) else {
        throw CommandError.usage("clean <pid> [--dry-run] [--interval <sec>]")
    }
    let exitCode = try await runClean(options)
    if exitCode != 0 { exit(exitCode) }
}

private func runCachesCommand(_ arguments: ArraySlice<String>) async throws {
    guard let command = CachesCommand.parse(arguments) else {
        throw CommandError.usage("caches [--json] | caches clean <id> [--dry-run]")
    }
    let exitCode = try await runCaches(command)
    if exitCode != 0 { exit(exitCode) }
}

private func runWatchCommand(_ arguments: ArraySlice<String>) async throws {
    guard let options = WatchOptions(arguments) else {
        throw CommandError.usage("watch [--interval <sec>] [--count <n>] [--json]")
    }
    try await runWatch(options)
}

private func run(_ arguments: ArraySlice<String>) async throws {
    switch arguments.first {
    case "scan":
        try await runScanCommand(arguments.dropFirst())
    case "explain":
        try await runExplain(arguments.dropFirst())
    case "clean":
        try await runCleanCommand(arguments.dropFirst())
    case "caches":
        try await runCachesCommand(arguments.dropFirst())
    case "watch":
        try await runWatchCommand(arguments.dropFirst())
    default:
        print("not implemented yet")
        exit(2)
    }
}

do {
    try await run(CommandLine.arguments.dropFirst())
} catch {
    try? FileHandle.standardError.write(contentsOf: Data("\(error)\n".utf8))
    if case CommandError.usage = error { exit(2) }
    exit(1)
}
