import Testing
@testable import UnswapCore

/// `npx` and `uvx` accept URLs and paths, which can hold a token or a home folder. The name built from them is
/// shown in the app, `scan --json` and `explain`, so it must never carry either. All values are synthetic.
struct LauncherSecretTests {
    private func detail(_ argv: [String], cwd: String? = nil) throws -> String? {
        let process = ProcessSnapshot(
            id: ProcessIdentity(pid: 10, startMicros: 1), parentPID: 1, executablePath: "/bin/\(argv[0])",
            arguments: argv, cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
            establishedConnections: 0, workingDirectory: cwd)
        let tree = ProcessTree([process])
        let match = try #require(RuleRegistry.standard.match(process, in: tree)?.match, "not detected: \(argv)")
        return ProcessDescriptor.describe(process, in: tree, match: match).detail
    }

    @Test(arguments: [
        (["uvx", "--from", "git+https://ghp_SECRET@github.com/org/x-mcp.git@v1", "x-mcp"], "x-mcp"),
        (["npx", "https://user:SECRET@host.dev/org/x-mcp.git#main"], "x-mcp"),
        (["npx", "git@github.com:org/x-mcp.git"], "x-mcp"),
        (["npx", "/Users/someone/client/x-mcp"], "x-mcp"),
        (["npx", "https://mcp.host.dev/pkg?token=a/SECRET"], "mcp"),
        (["npx", "https://host.dev/mcp/SECRET"], "mcp"),
        (["npx", "https://mcpSECRET@host.dev"], "mcp")
    ])
    func urlsAndPathsShowOnlyAPackageName(argv: [String], expected: String) throws {
        #expect(try detail(argv) == expected)
    }

    @Test(arguments: [
        "@playwright/mcp@latest", "chrome-devtools-mcp@1.11.0", "mcp-server-time==1.2", "mcp[cli]", "x-mcp@^1.2"
    ])
    func plainPackageNamesStay(name: String) throws {
        #expect(try detail(["npx", "-y", name]) == name)
    }

    /// Inline code, a script read from stdin and a module's own arguments are not names either.
    @Test(arguments: [
        (["python3", "-Ic", "login('SECRET')"], "-c"),
        (["python3", "-uc", "login('SECRET')"], "-c"),
        (["python3", "-mtool", "SECRET"], "tool"),
        (["python3", "-Im", "tool", "SECRET"], "tool"),
        (["python3", "-Wignore", "-X", "dev", "/app/worker.py", "SECRET"], "worker.py"),
        (["python3", "-", "SECRET"], nil),
        (["node", "-", "SECRET"], nil),
        (["node", "/usr/local/bin/npx", "--prefix", "/Users/someone", "tool"], nil)
    ])
    func interpreterArgumentsAreNotNames(argv: [String], expected: String?) throws {
        #expect(try detail(argv) == expected)
    }

    @Test func aServerOptionNeverShowsAURL() throws {
        let argv = ["node", "/opt/mcp/index.js", "--server"]
        #expect(try detail(argv + ["data-analytics"]) == "data-analytics")
        let shown = try detail(argv + ["https://user:SECRET@host.dev"], cwd: "/work/site")
        #expect(shown?.contains("SECRET") != true)
    }
}
