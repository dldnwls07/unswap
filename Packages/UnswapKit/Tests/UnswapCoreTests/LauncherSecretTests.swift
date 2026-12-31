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
        (["node", "/usr/local/bin/npx", "--prefix", "/Users/someone", "tool"], "tool"),
        (["node", "/usr/local/bin/npx", "/Users/someone"], nil)
    ])
    func interpreterArgumentsAreNotNames(argv: [String], expected: String?) throws {
        #expect(try detail(argv) == expected)
    }

    @Test func inlineCodeAndLauncherFlagsStayClean() throws {
        let cases: [([String], String?)] = [
            (["node", "-e", "/* npm exec SECRET_TOKEN */"], nil),
            (["node", "-e", "/* npx mcp_secret_token */"], nil),
            (["node", "--title", "TOKEN=mysecret", "/app/server.js"], "server.js"),
            (["uvx", "--index-url", "https://pypi.example.com/simple", "mcp-server-time"], "mcp-server-time"),
            (["uvx", "--python", "3.12", "mcp-server-time"], "mcp-server-time"),
            (["npx", "--prefix", "/tmp/dir", "@playwright/mcp"], "@playwright/mcp"),
            (["node", "/bin/npx", "--cache", "/Users/alice/mcp-cache", "eslint"], "eslint"),
            (["npx", "--loglevel", "info", "mcp-server"], "mcp-server"),
            (["node", "/bin/npx", "--otp", "123456", "my-tool"], "my-tool")
        ]
        for (argv, expected) in cases {
            #expect(try detail(argv) == expected, "\(argv)")
        }
    }

    @Test func quotedTitlesDoubleDashAndHostLikeAtValuesStaySafe() throws {
        func match(_ argv: [String], exe: String) -> ToolMatch? {
            let process = ProcessSnapshot(
                id: ProcessIdentity(pid: 12, startMicros: 1), parentPID: 1, executablePath: exe,
                arguments: argv, cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
                establishedConnections: 0)
            return RuleRegistry.standard.match(process, in: ProcessTree([process]))?.match
        }
        #expect(match(["npm exec -c 'echo mcp'"], exe: "/bin/node")?.tool == .node)
        #expect(match(["npm", "--", "exec", "mcp-server"], exe: "/bin/npm") == nil)
        #expect(match(["uvx", "--upgrade-package", "mcp-lib", "ruff"], exe: "/bin/uvx") == nil)
        let tokenMatch = match(["npx", "oauth_token_123@mcp.internal"], exe: "/bin/npx")
        #expect(tokenMatch?.detail?.contains("oauth_token_123") != true)
    }

    @Test func inlineCodeAndLauncherFlagsClassifyCorrectly() throws {
        func tool(_ argv: [String], exe: String = "/bin/node") -> ToolID? {
            let process = ProcessSnapshot(
                id: ProcessIdentity(pid: 10, startMicros: 1), parentPID: 1, executablePath: exe,
                arguments: argv, cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
                establishedConnections: 0)
            return RuleRegistry.standard.match(process, in: ProcessTree([process]))?.match.tool
        }
        #expect(tool(["node", "-e", "/* npm exec SECRET_TOKEN */"]) == .node)
        #expect(tool(["node", "-e", "/* npx mcp_secret_token */"]) == .node)
        #expect(tool(["uvx", "--index-url", "https://pypi.example.com/simple", "mcp-server-time"], exe: "/bin/uvx")
            == .mcp)
        #expect(tool(["uvx", "--python", "3.12", "mcp-server-time"], exe: "/bin/uvx") == .mcp)
        #expect(tool(["npx", "--prefix", "/tmp/dir", "@playwright/mcp"], exe: "/bin/npx") == .mcp)
        #expect(tool(["npx", "--cache", "/Users/alice/mcp-cache", "eslint"], exe: "/bin/npx") == nil)
        #expect(tool(["node", "/bin/npx", "--cache", "/Users/alice/mcp-cache", "eslint"]) == .node)

        for title in ["https://oauth_token_123@mcp.internal", "oauth_token_123@mcp.internal"] {
            let process = ProcessSnapshot(
                id: ProcessIdentity(pid: 11, startMicros: 1), parentPID: 1, executablePath: "/bin/node",
                arguments: [title, "/app/index.js"], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
                listeningPorts: [], establishedConnections: 0)
            let matched = try #require(RuleRegistry.standard.match(process, in: ProcessTree([process]))?.match)
            #expect(matched.tool == .node)
            let shown = ProcessDescriptor.describe(process, in: ProcessTree([process]), match: matched).detail
            #expect(shown?.contains("oauth_token_123") != true)
        }
    }

    @Test func aServerOptionNeverShowsAURL() throws {
        let argv = ["node", "/opt/mcp/index.js", "--server"]
        #expect(try detail(argv + ["data-analytics"]) == "data-analytics")
        let shown = try detail(argv + ["https://user:SECRET@host.dev"], cwd: "/work/site")
        #expect(shown?.contains("SECRET") != true)
    }
}
