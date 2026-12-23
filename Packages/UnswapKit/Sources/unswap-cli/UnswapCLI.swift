import Darwin
import Foundation
import UnswapCore
import UnswapSystem

/// Why an argument list was rejected. `CLICommand.parse` adds the command's usage line.
struct ArgumentError: Error, Equatable {
    let reason: String

    static func unexpected(_ argument: String) -> ArgumentError {
        ArgumentError(reason: argument.hasPrefix("-") && Int(argument) == nil
            ? "Unknown option: \(argument)"
            : "Unexpected argument: \(argument)")
    }
}

/// Half of IdlePolicy.maxGap. A sample gap is the interval plus scan time, and a gap over maxGap never
/// counts as quiet, so `watch` could never show idle; the cap also stops one-shot commands from waiting hours.
let maxIntervalSeconds = IdlePolicy().maxGap / .seconds(1) / 2

func parseInterval(_ value: String?) throws(ArgumentError) -> Double {
    guard let value, let seconds = Double(value), seconds.isFinite, seconds > 0, seconds <= maxIntervalSeconds else {
        throw ArgumentError(reason: "--interval must be more than 0 and at most \(Int(maxIntervalSeconds)) seconds.")
    }
    return seconds
}

/// Accepts the one positional PID; anything else in that position is rejected with a reason.
func parsePID(_ argument: String, current: PID?) throws(ArgumentError) -> PID {
    guard current == nil, !argument.hasPrefix("-") || Int(argument) != nil else {
        throw .unexpected(argument)
    }
    guard let pid = PID(argument), pid > 0 else { throw ArgumentError(reason: "Invalid PID: \(argument)") }
    return pid
}

struct ScanOptions: Equatable {
    var json = false
    var raw = false
    var all = false
    var interval = 3.0

    init(_ arguments: ArraySlice<String>) throws(ArgumentError) {
        var arguments = arguments.makeIterator()
        while let option = arguments.next() {
            switch option {
            case "--json": json = true
            case "--raw": raw = true
            case "--all": all = true
            case "--interval": interval = try parseInterval(arguments.next())
            default: throw .unexpected(option)
            }
        }
        guard json || !(raw || all) else { throw ArgumentError(reason: "--raw and --all need --json.") }
    }
}

struct PIDCommand {
    let pid: PID
    let interval: Double
    /// The boolean flags that were given.
    let flags: Set<String>
}

/// `<pid> [--interval <sec>]` plus the boolean `flags` a command accepts.
func parsePIDCommand(_ arguments: ArraySlice<String>, flags: Set<String> = []) throws(ArgumentError) -> PIDCommand {
    var iterator = arguments.makeIterator()
    var parsedPID: PID?
    var interval = 3.0
    var given: Set<String> = []
    while let option = iterator.next() {
        if option == "--interval" {
            interval = try parseInterval(iterator.next())
        } else if flags.contains(option) {
            given.insert(option)
        } else {
            parsedPID = try parsePID(option, current: parsedPID)
        }
    }
    guard let pid = parsedPID else { throw ArgumentError(reason: "Missing <pid>.") }
    return PIDCommand(pid: pid, interval: interval, flags: given)
}

struct ExplainOptions: Equatable {
    let pid: PID
    let interval: Double

    init(_ arguments: ArraySlice<String>) throws(ArgumentError) {
        let parsed = try parsePIDCommand(arguments)
        pid = parsed.pid
        interval = parsed.interval
    }
}

enum CommandError: Error, Equatable, CustomStringConvertible {
    case usage(String, reason: String? = nil)
    case unknownCommand(String?)
    case unavailable(PID)

    var description: String {
        switch self {
        case .usage(let syntax, let reason):
            (reason.map { "\($0)\n" } ?? "") + "Usage: unswap-cli \(syntax)"
        case .unknownCommand(let command):
            if let command {
                "Unknown command: \(command)\n\n\(UnswapCLI.usageText)"
            } else {
                UnswapCLI.usageText
            }
        case .unavailable(let pid):
            // Unswap only reads the current user's processes, so it cannot tell which of the two applies.
            "PID \(pid) is not running or belongs to another user."
        }
    }
}

enum UnswapCLIVersion {
    // Release builds inject the git tag version (without leading "v") into this constant.
    static let current = "0.6.1"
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
        if let topLevel = try parseTopLevelFlag(first, rest: rest) {
            return topLevel
        }
        return try parseSubcommand(first, rest: rest)
    }

    private static func parseTopLevelFlag(_ first: String, rest: ArraySlice<String>) throws -> CLICommand? {
        if ["--help", "-h", "help"].contains(first) {
            try rejectExtraArgument(in: rest, usage: "--help | -h | help")
            return .help
        }
        if ["--version", "-v"].contains(first) {
            try rejectExtraArgument(in: rest, usage: "--version | -v")
            return .version
        }
        return nil
    }

    private static func rejectExtraArgument(in rest: ArraySlice<String>, usage: String) throws {
        if let extra = rest.first {
            throw CommandError.usage(usage, reason: ArgumentError.unexpected(extra).reason)
        }
    }

    private static func parseSubcommand(_ first: String, rest: ArraySlice<String>) throws -> CLICommand {
        let requestsSubcommandHelp = isHelpFlagOnly(rest)
            || (first == "caches" && rest.first == "clean" && isHelpFlagOnly(rest.dropFirst()))
        switch first {
        case "scan":
            return requestsSubcommandHelp ? .help : .scan(
                try parse(usage: "scan [--json [--raw] [--all]] [--interval <sec>]") { try ScanOptions(rest) }
            )
        case "explain":
            return requestsSubcommandHelp ? .help : .explain(
                try parse(usage: "explain <pid> [--interval <sec>]") { try ExplainOptions(rest) }
            )
        case "clean":
            return requestsSubcommandHelp ? .help : .clean(
                try parse(usage: "clean <pid> [--dry-run] [--interval <sec>]") { try CleanOptions(rest) }
            )
        case "caches":
            return requestsSubcommandHelp ? .help : .caches(
                try parse(usage: "caches [--json] | caches clean <id> [--dry-run]") { try CachesCommand.parse(rest) }
            )
        case "watch":
            return requestsSubcommandHelp ? .help : .watch(
                try parse(usage: "watch [--interval <sec>] [--count <n>] [--json]") { try WatchOptions(rest) }
            )
        default:
            throw CommandError.unknownCommand(first)
        }
    }

    private static func isHelpFlagOnly(_ arguments: ArraySlice<String>) -> Bool {
        arguments.count == 1 && (arguments.first == "--help" || arguments.first == "-h")
    }

    private static func parse<T>(usage: String, _ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as ArgumentError {
            throw CommandError.usage(usage, reason: error.reason)
        }
    }
}

func writeCLIStderr(_ message: String) {
    try? FileHandle.standardError.write(contentsOf: Data("\(message)\n".utf8))
}

@main
enum UnswapCLI {
    static let usageText = """
    Usage:
      unswap-cli scan [--json [--raw] [--all]] [--interval <sec>]
      unswap-cli explain <pid> [--interval <sec>]
      unswap-cli clean <pid> [--dry-run] [--interval <sec>]
      unswap-cli caches [--json]
      unswap-cli caches clean <id> [--dry-run]
      unswap-cli watch [--interval <sec>] [--count <n>] [--json]
      unswap-cli --help | -h | help | --version | -v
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
            print("unswap-cli \(UnswapCLIVersion.current)")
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
