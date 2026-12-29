/// Dev servers whose idle CPU, child processes and SIGTERM behavior were measured (docs/gate0-results.md).
/// Add one only after measuring it: anything else that listens keeps Node and Python detect-only.
enum DevServer {
    private static let pythonModules: Set<String> = ["http.server", "uvicorn"]
    private static let packageManagers: Set<String> = [
        "npm-cli.js", "npx-cli.js", "pnpm", "pnpm.cjs", "yarn", "yarn.js"
    ]

    /// A measured dev server that is listening. Read from the script or module it runs, never from its folder name.
    static func isServer(_ process: ProcessSnapshot, in tree: ProcessTree) -> Bool {
        guard !process.listeningPorts.isEmpty else { return false }
        if process.executableName.lowercased().hasPrefix("python") {
            return ProcessDescriptor.extractPythonDetail(arguments: process.arguments)
                .map(pythonModules.contains) ?? false
        }
        // Next.js rewrites its server's argv to "next-server (v16.5.3)" for `next start` too; only the parent tells.
        if process.arguments.first?.hasPrefix("next-server ") == true {
            return tree.processes[process.parentPID].map(isNextDev) ?? false
        }
        return nodePackage(process) == "vite" && !process.arguments.contains("preview")
    }

    /// Ports of the measured dev servers that end when `process` does. Empty unless `process` is one itself or only
    /// launches one (`npm run dev`, `next dev`): a script that also started a dev server has work of its own.
    static func ports(startedBy process: ProcessSnapshot, in tree: ProcessTree) -> Set<UInt16> {
        guard isServer(process, in: tree) || isLauncher(process),
              let launched = tree.descendants(of: process.id.pid) else { return [] }
        return Set(([process] + launched).filter { isServer($0, in: tree) }.flatMap(\.listeningPorts))
    }

    /// Listens on nothing, or only as a measured server or with the socket its measured parent handed down
    /// (`uvicorn --reload`). A matching port number is not enough: another server may hold it on another address.
    static func listensOnlyAsServer(_ process: ProcessSnapshot, in tree: ProcessTree) -> Bool {
        if process.listeningPorts.isEmpty || isServer(process, in: tree) { return true }
        guard let parent = tree.processes[process.parentPID], isServer(parent, in: tree) else { return false }
        return Set(parent.listeningPorts).isSuperset(of: process.listeningPorts)
    }

    /// Vite's esbuild service only answers its parent over stdio and ends with it. It has no rule, so no sockets are
    /// read for it.
    static func isHelper(_ process: ProcessSnapshot, in tree: ProcessTree) -> Bool {
        process.executableName == "esbuild" && tree.processes[process.parentPID].map { isServer($0, in: tree) } == true
    }

    /// `process`, the launchers above it and everything they launched: what one `npm run dev` brings up.
    static func launchTree(of process: ProcessSnapshot, in tree: ProcessTree) -> [ProcessSnapshot] {
        var root = process
        for _ in 0..<8 { // The bound only guards a corrupt snapshot.
            guard let parent = tree.processes[root.parentPID], isLauncher(parent) else { break }
            root = parent
        }
        return [root] + (tree.descendants(of: root.id.pid) ?? [])
    }

    private static func isLauncher(_ process: ProcessSnapshot) -> Bool {
        guard process.listeningPorts.isEmpty else { return false }
        // npm rewrites its argv to one "npm run dev" title.
        if process.arguments.first?.hasPrefix("npm ") == true || isNextDev(process) { return true }
        return ProcessDescriptor.firstScriptToken(in: process.arguments)?.split(separator: "/").last
            .map { packageManagers.contains(String($0)) } ?? false
    }

    private static func isNextDev(_ process: ProcessSnapshot) -> Bool {
        guard nodePackage(process) == "next", let script = ProcessDescriptor.firstScriptToken(in: process.arguments),
              let index = process.arguments.firstIndex(of: script) else { return false }
        // The subcommand, not a folder or option value: `next start dev` serves a folder named dev.
        return process.arguments[(index + 1)...].first { !$0.hasPrefix("-") } == "dev"
    }

    private static func nodePackage(_ process: ProcessSnapshot) -> String? {
        ProcessDescriptor.firstScriptToken(in: process.arguments).flatMap(ProcessDescriptor.extractNodePackage)
    }
}
