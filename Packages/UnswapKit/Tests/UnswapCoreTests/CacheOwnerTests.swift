import Foundation
import Testing
@testable import UnswapCore

private let ownerTestHome = "/Users/dev"

private func process(_ pid: Int32, _ path: String, _ arguments: [String], unreadable: Bool = false) -> ProcessSnapshot {
    ProcessSnapshot(
        id: ProcessIdentity(pid: pid, startMicros: UInt64(pid)), parentPID: 1, executablePath: path,
        arguments: arguments, cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
        establishedConnections: 0, argumentsUnreadable: unreadable
    )
}

@Test func ownerStateMatchesExecutableOrArgvMarkers() {
    let npmInstall = process(501, "/opt/homebrew/bin/node",
                             ["node", "/opt/homebrew/lib/node_modules/npm/bin/npm-cli.js", "install"])
    let mcpServer = process(502, "/opt/homebrew/bin/node", ["node", "/Users/dev/server/index.js"])
    let unreadNode = process(503, "/opt/homebrew/bin/node", [], unreadable: true)
    let xcode = process(504, "/Applications/Xcode.app/Contents/MacOS/Xcode", [], unreadable: true)
    let brew = process(505, "/opt/homebrew/Library/Homebrew/vendor/portable-ruby/current/bin/ruby",
                       ["ruby", "/opt/homebrew/Library/Homebrew/brew.rb", "upgrade"])

    #expect(CacheOwner.npm.state(from: nil) == .unknown("process list unavailable"))
    #expect(CacheOwner.npm.state(from: []) == .absent)
    #expect(CacheOwner.npm.state(from: [mcpServer]) == .absent)
    #expect(CacheOwner.npm.state(from: [mcpServer, npmInstall]) == .present("pid 501 (npm-cli.js)"))
    // A node process whose argv could not be read may be npm, so cleanup must not proceed.
    #expect(CacheOwner.npm.state(from: [unreadNode]) == .unknown("arguments unreadable for pid 503"))
    #expect(CacheOwner.npm.state(from: [unreadNode, npmInstall]) == .present("pid 501 (npm-cli.js)"))
    #expect(CacheOwner.yarn.state(from: [npmInstall]) == .absent)
    // Xcode is recognized by executable name alone, even without argv.
    #expect(CacheOwner.xcode.state(from: [xcode]) == .present("pid 504 (Xcode)"))
    #expect(CacheOwner.xcode.state(from: [npmInstall]) == .absent)
    #expect(CacheOwner.homebrew.state(from: [brew]) == .present("pid 505 (/Homebrew/brew.rb)"))
}

@Test func ownedRootsAreRefusedWhileTheOwnerRunsOrIsUnknown() async throws {
    let byID = Dictionary(uniqueKeysWithValues: DevToolCacheCatalog.roots.map { ($0.id, $0) })
    let cases: [(String, CacheOwner)] = [
        ("npm-cache", .npm), ("yarn-classic", .yarn), ("homebrew", .homebrew),
        ("xcode-derived-data", .xcode), ("xcode-ios-device-support", .xcode),
        ("xcode-watchos-device-support", .xcode)
    ]
    for (id, owner) in cases {
        let root = try #require(byID[id])
        #expect(root.owner == owner)
        let path = "\(ownerTestHome)/\(root.relativePath)"
        let fileSystem = FakeFileSystemGuard(existing: [path])

        let running = CacheCleanupSink(
            fileSystem: fileSystem, home: ownerTestHome, gradleOwnerProbe: { .absent },
            toolOwnerProbe: { $0 == owner ? .present("pid 7") : .absent }
        )
        #expect(await running.clean(path: path) == .refused(.ownerActive("pid 7")))

        let unknown = CacheCleanupSink(
            fileSystem: fileSystem, home: ownerTestHome, gradleOwnerProbe: { .absent },
            toolOwnerProbe: { _ in .unknown("list failed") }
        )
        #expect(await unknown.clean(path: path) == .refused(.ownerUnknown("list failed")))

        // A sink built without a tool probe must not assume the owner is gone.
        let unwired = CacheCleanupSink(fileSystem: fileSystem, home: ownerTestHome, gradleOwnerProbe: { .absent })
        #expect(await unwired.clean(path: path) == .refused(.ownerUnknown("\(owner.displayName) status not checked")))
        #expect(fileSystem.trashedPaths.isEmpty)

        let gone = CacheCleanupSink(
            fileSystem: fileSystem, home: ownerTestHome, gradleOwnerProbe: { .present("gradle") },
            toolOwnerProbe: { _ in .absent }
        )
        #expect(await gone.dryRun(path: path) == .wouldClean(root))
    }
}

@Test func xcodeCatalogKeepsArchivesAndSlowDeviceSupportOutOfDefaults() {
    let byID = Dictionary(uniqueKeysWithValues: DevToolCacheCatalog.roots.map { ($0.id, $0) })
    // Archives hold shipped builds and the dSYMs needed to symbolicate crashes: user data, not a cache.
    #expect(!DevToolCacheCatalog.roots.contains { $0.relativePath.hasPrefix("Library/Developer/Xcode/Archives") })
    #expect(byID["xcode-derived-data"]?.safetyLevel == .safe)
    #expect(byID["xcode-derived-data"]?.selectedByDefault == true)
    for id in ["xcode-ios-device-support", "xcode-watchos-device-support"] {
        #expect(byID[id]?.safetyLevel == .caution)
        #expect(byID[id]?.selectedByDefault == false)
    }
    // The npm cache root is the content cache only, never ~/.npm itself (which holds _npx and logs).
    #expect(byID["npm-cache"]?.relativePath == ".npm/_cacache")
    #expect(!DevToolCacheCatalog.roots.contains { $0.relativePath == ".npm" })
}

@Test func npmIsRecognizedByItsRewrittenProcessTitle() {
    func node(_ pid: Int32, _ title: String) -> ProcessSnapshot { process(pid, "/opt/homebrew/bin/node", [title]) }
    func child(_ pid: Int32, of parent: Int32, _ path: String) -> ProcessSnapshot {
        ProcessSnapshot(
            id: ProcessIdentity(pid: pid, startMicros: UInt64(pid)), parentPID: parent, executablePath: path,
            arguments: [], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
            establishedConnections: 0
        )
    }
    // npm replaces argv with its title, so npm-cli.js is not visible.
    #expect(CacheOwner.npm.state(from: [node(601, "npm install")]) == .present("pid 601 (npm install)"))
    #expect(CacheOwner.npm.state(from: [node(602, "npm ci")]) == .present("pid 602 (npm ci)"))
    // An npm exec wrapper with nothing launched yet is still installing.
    let wrapper = node(603, "npm exec @playwright/mcp@latest")
    #expect(CacheOwner.npm.state(from: [wrapper]) == .present("pid 603 (npm exec)"))
    // Install scripts run as shell children, so the wrapper still counts as npm at work.
    #expect(CacheOwner.npm.state(from: [wrapper, child(604, of: 603, "/bin/sh")])
        == .present("pid 603 (npm exec)"))
    // Once the package itself runs as a child, the wrapper only waits for it.
    #expect(CacheOwner.npm.state(from: [wrapper, child(605, of: 603, "/opt/homebrew/bin/node")]) == .absent)
    // A child of some other process does not count.
    #expect(CacheOwner.npm.state(from: [wrapper, child(606, of: 999, "/opt/homebrew/bin/node")])
        == .present("pid 603 (npm exec)"))
    // "npm install" never gets the exec exception, even with a node child.
    #expect(CacheOwner.npm.state(from: [node(607, "npm install"), child(608, of: 607, "/opt/homebrew/bin/node")])
        == .present("pid 607 (npm install)"))
    #expect(CacheOwner.yarn.state(from: [node(609, "npm install")]) == .absent)
    // npm fetches git dependencies through a direct git child; the wrapper is still installing then.
    #expect(CacheOwner.npm.state(from: [wrapper, child(610, of: 603, "/usr/bin/git")])
        == .present("pid 603 (npm exec)"))
    // Rewritten titles must never leak credentials, URLs or package specs.
    #expect(CacheOwner.npm.state(from: [node(611, "npm install https://ghp_SECRET@github.com/org/repo.git")])
        == .present("pid 611 (npm install)"))
    #expect(CacheOwner.npm.state(from: [node(612, "npm install --//registry.npmjs.org/:_authToken=npm_SECRET")])
        == .present("pid 612 (npm install)"))
    #expect(CacheOwner.npm.state(from: [node(613, "npx https://user:SECRET@host.dev/pkg")])
        == .present("pid 613 (npx)"))
    #expect(CacheOwner.npm.state(from: [node(614, "npm --token=SECRET")])
        == .present("pid 614 (npm)"))
}

@Test func scriptsLaunchedThroughBinSymlinksAreRecognized() {
    // `npm i -g yarn` and corepack shims run `node <prefix>/bin/yarn`, so yarn.js never shows in argv.
    let globalYarn = process(701, "/opt/homebrew/bin/node", ["node", "/opt/homebrew/bin/yarn", "install"])
    let corepackYarn = process(702, "/opt/homebrew/bin/node",
                               ["node", "/opt/homebrew/lib/node_modules/corepack/shims/yarnpkg", "add", "x"])
    // npm before it rewrites its title.
    let earlyNpm = process(703, "/opt/homebrew/bin/node", ["node", "/opt/homebrew/bin/npx", "cowsay"])
    let lookalike = process(704, "/opt/homebrew/bin/node", ["node", "/Users/dev/yarn-tools/index.js"])
    let yarnWithFlags = process(705, "/opt/homebrew/bin/node",
                                ["node", "--no-warnings", "/opt/homebrew/bin/yarn", "install"])
    let yarnWithPreload = process(706, "/opt/homebrew/bin/node",
                                  ["node", "-r", "preload.js", "/opt/homebrew/bin/yarn", "install"])

    #expect(CacheOwner.yarn.state(from: [globalYarn]) == .present("pid 701 (yarn)"))
    #expect(CacheOwner.yarn.state(from: [corepackYarn]) == .present("pid 702 (yarnpkg)"))
    #expect(CacheOwner.yarn.state(from: [yarnWithFlags]) == .present("pid 705 (yarn)"))
    #expect(CacheOwner.yarn.state(from: [yarnWithPreload]) == .present("pid 706 (yarn)"))
    #expect(CacheOwner.npm.state(from: [earlyNpm]) == .present("pid 703 (npx)"))
    #expect(CacheOwner.yarn.state(from: [lookalike]) == .absent)
    #expect(CacheOwner.npm.state(from: [globalYarn]) == .absent)
}

@Test func partialDownloadSourceIsTheFirstFolderBelowTheRoot() {
    let root = "/Users/dev/.cache"
    #expect(PartialDownloadRule.sourceFolder(ofFile: "\(root)/ruflo/onnx/model.onnx.tmp.1.a", inRoot: root) == "ruflo")
    #expect(PartialDownloadRule.sourceFolder(ofFile: "\(root)/model.onnx.tmp.1.a", inRoot: root) == nil)
    #expect(PartialDownloadRule.sourceFolder(ofFile: "/Users/dev/.cachex/a/b.tmp.1.a", inRoot: root) == nil)
}
