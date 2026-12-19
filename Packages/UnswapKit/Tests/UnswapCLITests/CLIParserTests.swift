import Testing
@testable import unswap_cli

@Suite struct CLIParserTests {
    private static let intervalReason = "--interval must be more than 0 and at most 60 seconds."

    /// Each case must fail with exactly this usage line and reason.
    private func expectRejected(_ cases: [([String], String)], usage: String) {
        for (args, reason) in cases {
            #expect(throws: CommandError.usage(usage, reason: reason), "\(args)") {
                _ = try CLICommand.parse(args[...])
            }
        }
    }

    @Test(arguments: ["--help", "-h", "help"])
    func helpFlagsParseToHelpCommand(flag: String) throws {
        #expect(try CLICommand.parse([flag]) == .help)
    }

    @Test(arguments: ["--version", "-v"])
    func versionFlagsParseToVersionCommand(flag: String) throws {
        #expect(try CLICommand.parse([flag]) == .version)
    }

    @Test func emptyAndUnknownCommandsThrowUnknownCommand() {
        #expect(throws: CommandError.unknownCommand(nil)) {
            _ = try CLICommand.parse([])
        }
        #expect(throws: CommandError.unknownCommand("bogus")) {
            _ = try CLICommand.parse(["bogus"])
        }
    }

    @Test(arguments: [["scan", "--help"], ["explain", "42", "-h"], ["caches", "clean", "--help"]])
    func subcommandHelpParsesToHelpCommand(args: [String]) throws {
        #expect(try CLICommand.parse(args[...]) == .help)
    }

    @Test func usageErrorPrintsReasonAboveUsageLine() {
        let error = CommandError.usage("explain <pid> [--interval <sec>]", reason: "Missing <pid>.")
        #expect(error.description == "Missing <pid>.\nUsage: unswap-cli explain <pid> [--interval <sec>]")
        #expect(CommandError.usage("scan").description == "Usage: unswap-cli scan")
    }

    @Test func unavailablePIDNamesBothPossibleCauses() {
        #expect(CommandError.unavailable(999_999).description
            == "PID 999999 is not running or belongs to another user.")
    }

    @Test func intervalAcceptsUpToHalfTheQuietGapAndRejectsLonger() throws {
        #expect(try ScanOptions(["--interval", "60"]).interval == 60)
        for value in ["60.5", "120", "99999", "inf"] {
            #expect(throws: ArgumentError(reason: Self.intervalReason)) {
                _ = try ScanOptions(["--interval", value])
            }
        }
    }

    @Test func scanOptionsParseValidFlagsAndRejectInvalidOnes() throws {
        let parsed = try CLICommand.parse(["scan", "--json", "--raw", "--all", "--interval", "0.5"])
        #expect(parsed == .scan(try ScanOptions(["--json", "--raw", "--all", "--interval", "0.5"])))
        guard case .scan(let plain) = try CLICommand.parse(["scan"]) else {
            Issue.record("expected .scan")
            return
        }
        #expect(!plain.json)

        expectRejected([
            (["scan", "--raw"], "--raw and --all need --json."),
            (["scan", "--all", "--interval", "1"], "--raw and --all need --json."),
            (["scan", "--json", "--interval", "0"], Self.intervalReason),
            (["scan", "--json", "--interval", "-1"], Self.intervalReason),
            (["scan", "--json", "--interval", "nan"], Self.intervalReason),
            (["scan", "--json", "--interval", "abc"], Self.intervalReason),
            (["scan", "--json", "--interval"], Self.intervalReason),
            (["scan", "--json", "--unknown"], "Unknown option: --unknown"),
            (["scan", "extra"], "Unexpected argument: extra")
        ], usage: "scan [--json [--raw] [--all]] [--interval <sec>]")
    }

    @Test func explainOptionsParseValidAndRejectInvalid() throws {
        let parsed = try CLICommand.parse(["explain", "1234", "--interval", "0.5"])
        guard case .explain(let options) = parsed else {
            Issue.record("expected .explain, got \(parsed)")
            return
        }
        #expect(options.pid == 1234)
        #expect(options.interval == 0.5)

        expectRejected([
            (["explain"], "Missing <pid>."),
            (["explain", "0"], "Invalid PID: 0"),
            (["explain", "-5"], "Invalid PID: -5"),
            (["explain", "abc"], "Invalid PID: abc"),
            (["explain", "1", "2"], "Unexpected argument: 2"),
            (["explain", "1", "--bogus"], "Unknown option: --bogus")
        ], usage: "explain <pid> [--interval <sec>]")
    }

    @Test func cleanOptionsParseValidAndRejectInvalid() throws {
        let parsed = try CLICommand.parse(["clean", "42", "--dry-run", "--interval", "1.5"])
        guard case .clean(let options) = parsed else {
            Issue.record("expected .clean, got \(parsed)")
            return
        }
        #expect(options.pid == 42)
        #expect(options.dryRun)
        #expect(options.interval == 1.5)

        expectRejected([
            (["clean"], "Missing <pid>."),
            (["clean", "0", "--dry-run"], "Invalid PID: 0"),
            (["clean", "12", "--interval", "0"], Self.intervalReason),
            (["clean", "--dry-run"], "Missing <pid>.")
        ], usage: "clean <pid> [--dry-run] [--interval <sec>]")
    }

    @Test func cachesCommandParsesValidAndRejectsInvalid() throws {
        #expect(try CLICommand.parse(["caches"]) == .caches(.list(json: false)))
        #expect(try CLICommand.parse(["caches", "--json"]) == .caches(.list(json: true)))
        #expect(try CLICommand.parse(["caches", "clean", "swiftpm", "--dry-run"])
            == .caches(.clean(rootID: "swiftpm", dryRun: true)))

        expectRejected([
            (["caches", "--invalid"], "Unknown option: --invalid"),
            (["caches", "clean"], "Missing <id>."),
            (["caches", "--json", "extra"], "Unexpected argument: extra"),
            (["caches", "clean", "a", "b"], "Unexpected argument: b")
        ], usage: "caches [--json] | caches clean <id> [--dry-run]")
    }

    @Test func watchOptionsParseValidAndRejectInvalid() throws {
        let parsed = try CLICommand.parse(["watch", "--interval", "0.5", "--count", "2", "--json"])
        guard case .watch(let options) = parsed else {
            Issue.record("expected .watch, got \(parsed)")
            return
        }
        #expect(options.interval == 0.5)
        #expect(options.count == 2)
        #expect(options.json)

        expectRejected([
            (["watch", "--interval", "0"], Self.intervalReason),
            (["watch", "--interval", "300"], Self.intervalReason),
            (["watch", "--count", "0"], "--count must be a whole number greater than 0."),
            (["watch", "--unknown"], "Unknown option: --unknown")
        ], usage: "watch [--interval <sec>] [--count <n>] [--json]")
    }
}
