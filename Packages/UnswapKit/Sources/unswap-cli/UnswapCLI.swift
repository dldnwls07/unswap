import Darwin
import Foundation
import UnswapCore
import UnswapSystem

struct ScanOptions: Equatable {
    var json = false
    var raw = false
    var all = false
    var interval = 3.0

    init?(_ arguments: ArraySlice<String>) {
        var arguments = arguments.makeIterator()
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
        // --raw and --all only shape the JSON output.
        guard json || !(raw || all) else { return nil }
    }
}

struct ExplainOptions: Equatable {
    let pid: PID
    let interval: Double

    init?(_ arguments: ArraySlice<String>) {
        var iterator = arguments.makeIterator()
        var parsedPID: PID?
        var sampleInterval = 3.0

        while let option = iterator.next() {
            switch option {
            case "--interval":
                guard let value = iterator.next().flatMap(Double.init),
                      value.isFinite, value > 0, value < Double(Int64.max) else { return nil }
                sampleInterval = value
            default:
                guard parsedPID == nil, !option.hasPrefix("-"),
                      let value = PID(option), value > 0 else { return nil }
                parsedPID = value
            }
        }

        guard let pid = parsedPID else { return nil }
        self.pid = pid
        self.interval = sampleInterval
    }
}

enum CommandError: Error, Equatable, CustomStringConvertible {
    case usage(String)
    case unknownCommand(String?)
    case unavailable(PID)

    var description: String {
        switch self {
        case .usage(let syntax):
            "Usage: unswap-cli \(syntax)"
        case .unknownCommand(let command):
            if let command {
                "Unknown command: \(command)\n\n\(UnswapCLI.usageText)"
            } else {
                UnswapCLI.usageText
            }
        case .unavailable(let pid):
            "PID \(pid) is unavailable to the current user."
        }
    }
}

enum CLICommand: Equatable {
    case help
    case version
    case scan(ScanOptions)
    case explain(ExplainOptions)
    case clean(CleanOptions)
    case caches(CachesCommand)
    case watch(WatchOptions)

    static func parse(_ arguments: ArraySlice<String>) throws -> CLICommand {
        guard let first = arguments.first else {
            throw CommandError.unknownCommand(nil)
        }
        let rest = arguments.dropFirst()
        if ["--help", "-h", "help"].contains(first) || rest.contains("--help") || rest.contains("-h") {
            return .help
        }
        if ["--version", "-v"].contains(first) { return .version }
        switch first {
        case "scan":
            return .scan(try unwrap(ScanOptions(rest), usage: "scan [--json [--raw] [--all]] [--interval <sec>]"))
        case "explain":
            return .explain(try unwrap(ExplainOptions(rest), usage: "explain <pid> [--interval <sec>]"))
        case "clean":
            return .clean(try unwrap(CleanOptions(rest), usage: "clean <pid> [--dry-run] [--interval <sec>]"))
        case "caches":
            return .caches(try unwrap(
                CachesCommand.parse(rest), usage: "caches [--json] | caches clean <id> [--dry-run]"
            ))
        case "watch":
            return .watch(try unwrap(WatchOptions(rest), usage: "watch [--interval <sec>] [--count <n>] [--json]"))
        default:
            throw CommandError.unknownCommand(first)
        }
    }

    private static func unwrap<T>(_ value: T?, usage: String) throws -> T {
        guard let value else { throw CommandError.usage(usage) }
        return value
    }
}

func writeCLIStderr(_ message: String) {
    try? FileHandle.standardError.write(contentsOf: Data("\(message)\n".utf8))
}

@main
enum UnswapCLI {
    static let version = "0.1.0"
    static let usageText = """
    Usage:
      unswap-cli scan [--json [--raw] [--all]] [--interval <sec>]
      unswap-cli explain <pid> [--interval <sec>]
      unswap-cli clean <pid> [--dry-run] [--interval <sec>]
      unswap-cli caches [--json]
      unswap-cli caches clean <id> [--dry-run]
      unswap-cli watch [--interval <sec>] [--count <n>] [--json]
      unswap-cli --help | -h | --version | -v
    """

    static func main() async {
        do {
            let exitCode = try await dispatch(CLICommand.parse(CommandLine.arguments.dropFirst()))
            if exitCode != 0 { exit(exitCode) }
        } catch {
            writeCLIStderr("\(error)")
            switch error {
            case CommandError.usage, CommandError.unknownCommand:
                exit(2)
            default:
                exit(1)
            }
        }
    }

    private static func dispatch(_ command: CLICommand) async throws -> Int32 {
        switch command {
        case .help:
            print(usageText)
            return 0
        case .version:
            print("unswap-cli \(version)")
            return 0
        case .scan(let options):
            try await scan(options)
            return 0
        case .explain(let options):
            let sample = try await ScanSample.take(interval: options.interval)
            guard let process = sample.tree.processes[options.pid] else {
                throw CommandError.unavailable(options.pid)
            }
            explain(process, diagnosis: sample.diagnoses[process.id])
            return 0
        case .clean(let options):
            return try await runClean(options)
        case .caches(let command):
            return try await runCaches(command)
        case .watch(let options):
            try await runWatch(options)
            return 0
        }
    }
}
