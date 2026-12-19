import Testing
@testable import unswap_cli

@Suite struct CLIParserTests {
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

    @Test func scanOptionsParseValidFlagsAndRejectInvalidOnes() throws {
        let parsed = try CLICommand.parse(["scan", "--json", "--raw", "--all", "--interval", "0.5"])
        #expect(parsed == .scan(ScanOptions(["--json", "--raw", "--all", "--interval", "0.5"])!))
        guard case .scan(let plain) = try CLICommand.parse(["scan"]) else {
            Issue.record("expected .scan")
            return
        }
        #expect(!plain.json)

        let invalid: [[String]] = [
            ["scan", "--raw"],
            ["scan", "--all", "--interval", "1"],
            ["scan", "--json", "--interval", "0"],
            ["scan", "--json", "--interval", "-1"],
            ["scan", "--json", "--interval", "nan"],
            ["scan", "--json", "--interval", "abc"],
            ["scan", "--json", "--unknown"]
        ]
        for args in invalid {
            #expect(throws: CommandError.usage("scan [--json [--raw] [--all]] [--interval <sec>]")) {
                _ = try CLICommand.parse(args[...])
            }
        }
    }

    @Test func explainOptionsParseValidAndRejectInvalid() throws {
        let parsed = try CLICommand.parse(["explain", "1234", "--interval", "0.5"])
        guard case .explain(let options) = parsed else {
            Issue.record("expected .explain, got \(parsed)")
            return
        }
        #expect(options.pid == 1234)
        #expect(options.interval == 0.5)

        for args in [["explain"], ["explain", "0"], ["explain", "-5"], ["explain", "abc"], ["explain", "1", "2"]] {
            #expect(throws: CommandError.usage("explain <pid> [--interval <sec>]")) {
                _ = try CLICommand.parse(args[...])
            }
        }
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

        let invalid: [[String]] = [
            ["clean"],
            ["clean", "0", "--dry-run"],
            ["clean", "12", "--interval", "0"],
            ["clean", "--dry-run"]
        ]
        for args in invalid {
            #expect(throws: CommandError.usage("clean <pid> [--dry-run] [--interval <sec>]")) {
                _ = try CLICommand.parse(args[...])
            }
        }
    }

    @Test func cachesCommandParsesValidAndRejectsInvalid() throws {
        #expect(try CLICommand.parse(["caches"]) == .caches(.list(json: false)))
        #expect(try CLICommand.parse(["caches", "--json"]) == .caches(.list(json: true)))
        #expect(try CLICommand.parse(["caches", "clean", "swiftpm", "--dry-run"])
            == .caches(.clean(rootID: "swiftpm", dryRun: true)))

        for args in [["caches", "--invalid"], ["caches", "clean"], ["caches", "--json", "extra"]] {
            #expect(throws: CommandError.usage("caches [--json] | caches clean <id> [--dry-run]")) {
                _ = try CLICommand.parse(args[...])
            }
        }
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

        for args in [["watch", "--interval", "0"], ["watch", "--count", "0"], ["watch", "--unknown"]] {
            #expect(throws: CommandError.usage("watch [--interval <sec>] [--count <n>] [--json]")) {
                _ = try CLICommand.parse(args[...])
            }
        }
    }
}
