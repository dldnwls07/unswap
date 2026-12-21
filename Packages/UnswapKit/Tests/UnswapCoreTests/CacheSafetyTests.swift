import Foundation
import Synchronization
import Testing
@testable import UnswapCore

private final class FakeFileSystemGuard: FileSystemGuard, Sendable {
    struct State: Sendable {
        var existingPaths: Set<String> = []
        var protectedPaths: Set<String> = []
        var symlinkPaths: Set<String> = []
        var resolvedPaths: [String: String] = [:]
        var trashedPaths: [String] = []
        var removedPaths: [String] = []
        var trashFails = false
    }

    private let state: Mutex<State>

    init(
        existing: Set<String> = [],
        protected: Set<String> = [],
        symlinks: Set<String> = [],
        resolved: [String: String] = [:]
    ) {
        self.state = Mutex(State(
            existingPaths: existing,
            protectedPaths: protected,
            symlinkPaths: symlinks,
            resolvedPaths: resolved
        ))
    }

    var trashedPaths: [String] { state.withLock { $0.trashedPaths } }
    var removedPaths: [String] { state.withLock { $0.removedPaths } }

    func failTrash() {
        state.withLock { $0.trashFails = true }
    }

    func addSymlink(_ path: String) {
        state.withLock { _ = $0.symlinkPaths.insert(path) }
    }

    func exists(atPath path: String) -> Bool {
        state.withLock { $0.existingPaths.contains(path) }
    }

    func isProtectedFromDeletion(atPath path: String) -> Bool {
        state.withLock { $0.protectedPaths.contains(path) }
    }

    func hasSymlinkBelowHome(_ path: String, home: String) -> Bool {
        let containsSymlink = state.withLock { $0.symlinkPaths.contains(path) }
        guard path.hasPrefix(home + "/") else { return true }
        return containsSymlink
    }

    func resolveSymlinks(atPath path: String) -> String {
        state.withLock { $0.resolvedPaths[path] ?? path }
    }

    func trashItem(atPath path: String) throws {
        struct TrashFailed: Error {}
        if state.withLock({ $0.trashFails }) { throw TrashFailed() }
        state.withLock { $0.trashedPaths.append(path) }
    }

    func removeItem(atPath path: String) throws {
        state.withLock { $0.removedPaths.append(path) }
    }
}

private let testHome = "/Users/dev"

@Test func allowListMatchesExactCacheRootsOnly() async {
    let caches = "\(testHome)/.gradle/caches"
    let fileSystem = FakeFileSystemGuard(existing: [
        caches,
        "\(testHome)/.gradle",
        "\(caches)/sub"
    ])
    let sink = CacheCleanupSink(fileSystem: fileSystem, home: testHome, gradleOwnerProbe: { .absent })

    #expect(await sink.dryRun(path: "\(testHome)/.gradle") == .refused(.notInAllowList))
    #expect(await sink.dryRun(path: "\(caches)/sub") == .refused(.notInAllowList))
    #expect(await sink.dryRun(path: ".gradle/caches") == .refused(.notInAllowList))
    #expect(await sink.dryRun(path: "\(testHome)/.gradle/../.gradle/caches") == .refused(.notInAllowList))
    #expect(await sink.dryRun(path: "\(caches)\0") == .refused(.notInAllowList))
    #expect(await sink.dryRun(path: "/tmp/.gradle/caches") == .refused(.outsideHome))

    if case .wouldClean(let root) = await sink.dryRun(path: caches) {
        #expect(root.id == "gradle-caches")
    } else {
        Issue.record("expected exact gradle cache root to pass dryRun")
    }
}

@Test func refusesSensitivePathsDirectOrResolved() async {
    let caches = "\(testHome)/.gradle/caches"
    let fileSystem = FakeFileSystemGuard(
        existing: [
            "\(testHome)/.npmrc",
            "\(testHome)/.aws/cli/cache",
            "\(testHome)/.yarn/berry/cache",
            "\(testHome)/.jupyter/runtime",
            "\(testHome)/.cache/huggingface",
            caches
        ],
        resolved: [caches: "\(testHome)/.aws/cli/cache"]
    )
    let sink = CacheCleanupSink(fileSystem: fileSystem, home: testHome, gradleOwnerProbe: { .absent })

    #expect(await sink.dryRun(path: "\(testHome)/.npmrc") == .refused(.sensitivePathProtected))
    #expect(await sink.dryRun(path: "\(testHome)/.aws/cli/cache") == .refused(.sensitivePathProtected))
    #expect(await sink.dryRun(path: "\(testHome)/.yarn/berry/cache") == .refused(.sensitivePathProtected))
    #expect(await sink.dryRun(path: "\(testHome)/.jupyter/runtime") == .refused(.sensitivePathProtected))
    #expect(await sink.dryRun(path: "\(testHome)/.cache/huggingface") == .refused(.sensitivePathProtected))
    #expect(await sink.clean(path: caches) == .refused(.sensitivePathProtected))
    #expect(fileSystem.trashedPaths.isEmpty && fileSystem.removedPaths.isEmpty)
}

@Test func refusesContainerUserFolderAliasesAndContainerDocuments() async {
    let containerDownloads = "\(testHome)/Library/Containers/com.example/Data/Downloads"
    let containerDocuments = "\(testHome)/Library/Containers/com.example/Data/Documents"
    let fileSystem = FakeFileSystemGuard(
        existing: [containerDownloads, containerDocuments],
        resolved: [containerDownloads: "\(testHome)/Downloads"]
    )
    let sink = CacheCleanupSink(fileSystem: fileSystem, home: testHome, gradleOwnerProbe: { .absent })

    #expect(await sink.dryRun(path: containerDownloads) == .refused(.containerUserFolderAlias))
    #expect(await sink.dryRun(path: containerDocuments) == .refused(.containerUserFolderAlias))
}

@Test func detectsSymlinkIntroducedDuringTOCTOUWindow() async {
    let swiftCache = "\(testHome)/Library/Caches/org.swift.swiftpm"
    let fileSystem = FakeFileSystemGuard(existing: [swiftCache])
    let sink = CacheCleanupSink(
        fileSystem: fileSystem,
        home: testHome,
        gradleOwnerProbe: { .absent },
        beforeMutationRecheck: { path in
            fileSystem.addSymlink(path)
        }
    )

    let outcome = await sink.clean(path: swiftCache)
    #expect(outcome == .refused(.symlinkInPath))
    #expect(fileSystem.trashedPaths.isEmpty)
    #expect(fileSystem.removedPaths.isEmpty)
}

@Test func enforcesTriStateGradleOwnerProbeAndTrashPreference() async {
    let caches = "\(testHome)/.gradle/caches"
    let fileSystem = FakeFileSystemGuard(existing: [caches])

    let activeSink = CacheCleanupSink(
        fileSystem: fileSystem, home: testHome, gradleOwnerProbe: { .present("pid 123 (GradleDaemon)") }
    )
    #expect(await activeSink.clean(path: caches) == .refused(.ownerActive("pid 123 (GradleDaemon)")))

    let unknownSink = CacheCleanupSink(
        fileSystem: fileSystem, home: testHome, gradleOwnerProbe: { .unknown("probe failed") }
    )
    #expect(await unknownSink.clean(path: caches) == .refused(.ownerUnknown("probe failed")))

    let absentSink = CacheCleanupSink(
        fileSystem: fileSystem, home: testHome, gradleOwnerProbe: { .absent }
    )
    let outcome = await absentSink.clean(path: caches)
    if case .cleaned(let root, let trashed) = outcome {
        #expect(root.id == "gradle-caches")
        #expect(trashed)
    } else {
        Issue.record("expected cleaned via Trash, got \(outcome)")
    }
    #expect(fileSystem.trashedPaths == [caches])
    #expect(fileSystem.removedPaths.isEmpty)
}

@Test func dryRunAndCleanComputeSameEligibilityPlan() async {
    let excluded = "\(testHome)/Library/Caches/CocoaPods"
    let protected = "\(testHome)/Library/Caches/pip"
    let symlink = "\(testHome)/.bun/install/cache"
    let fileSystem = FakeFileSystemGuard(
        existing: [excluded, protected, symlink],
        protected: [protected],
        symlinks: [symlink]
    )
    let sink = CacheCleanupSink(
        fileSystem: fileSystem,
        home: testHome,
        excludedPaths: [excluded],
        gradleOwnerProbe: { .absent }
    )

    for target in [excluded, protected, symlink] {
        let dry = await sink.dryRun(path: target)
        let actual = await sink.clean(path: target)
        #expect(dry == actual)
    }
    #expect(fileSystem.trashedPaths.isEmpty && fileSystem.removedPaths.isEmpty)
}

@Test func rejectsCaseInsensitiveBypassAndChecksGradleOwnerHelper() async {
    let upperContainer = "\(testHome)/Library/Containers/com.app/DATA/DOWNLOADS"
    let caches = "\(testHome)/.gradle/caches"
    let fileSystem = FakeFileSystemGuard(
        existing: ["\(testHome)/.NPMRC", upperContainer, caches],
        resolved: [upperContainer: "\(testHome)/downloads"]
    )
    let sink = CacheCleanupSink(
        fileSystem: fileSystem,
        home: testHome,
        excludedPaths: ["\(testHome)/.GRADLE/CACHES"],
        gradleOwnerProbe: { .absent }
    )

    #expect(await sink.dryRun(path: "\(testHome)/.NPMRC") == .refused(.sensitivePathProtected))
    #expect(await sink.dryRun(path: upperContainer) == .refused(.containerUserFolderAlias))
    #expect(await sink.dryRun(path: caches) == .refused(.excludedByUser))

    #expect(DevToolCacheCatalog.gradleOwnerState(from: nil) == .unknown("process list unavailable"))
    #expect(DevToolCacheCatalog.gradleOwnerState(from: [gradleDaemon()]) == .present("pid 4101 (GradleDaemon)"))
    #expect(DevToolCacheCatalog.gradleOwnerState(from: []) == .absent)
    // A java process whose argv could not be read may be a Gradle daemon, so cleanup must not proceed.
    let unreadJava = ProcessSnapshot(
        id: ProcessIdentity(pid: 4160, startMicros: 3), parentPID: 1, executablePath: "/usr/bin/java",
        arguments: [], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
        establishedConnections: 0, argumentsUnreadable: true)
    #expect(DevToolCacheCatalog.gradleOwnerState(from: [unreadJava]) == .unknown("arguments unreadable for pid 4160"))
    #expect(DevToolCacheCatalog.gradleOwnerState(from: [unreadJava, gradleDaemon()])
        == .present("pid 4101 (GradleDaemon)"))
    let kotlinOnly = ProcessSnapshot(
        id: ProcessIdentity(pid: 4150, startMicros: 2), parentPID: 1, executablePath: "/usr/bin/java",
        arguments: ["java", "-cp", "/c/kotlin-daemon-embeddable-2.1.0.jar",
                    "org.jetbrains.kotlin.daemon.KotlinCompileDaemon"],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
        establishedConnections: 0, inboundConnections: 0)
    #expect(DevToolCacheCatalog.gradleOwnerState(from: [kotlinOnly]) == .present("pid 4150 (KotlinCompileDaemon)"))
}

@Test func catalogClassifiesSafetyAndRecoveryMetadata() {
    let byID = Dictionary(uniqueKeysWithValues: DevToolCacheCatalog.roots.map { ($0.id, $0) })
    #expect(byID.count == DevToolCacheCatalog.roots.count)

    for id in ["maven", "nuget-packages"] {
        let root = byID[id]
        #expect(root?.category == .localRepository)
        #expect(root?.safetyLevel == .caution)
        #expect(root?.recoveryMode == .localArtifactsPossible)
        #expect(root?.selectedByDefault == false)
    }

    for id in ["playwright-library", "playwright-xdg", "puppeteer"] {
        let root = byID[id]
        #expect(root?.category == .toolBinary)
        #expect(root?.safetyLevel == .caution)
        #expect(root?.recoveryMode == .manualReinstall)
        #expect(root?.selectedByDefault == false)
    }

    for id in ["pub-hosted", "pub-git"] {
        let root = byID[id]
        #expect(root?.category == .packageCache)
        #expect(root?.safetyLevel == .caution)
        #expect(root?.recoveryMode == .manualReinstall)
        #expect(root?.selectedByDefault == false)
    }

    let gradleCaches = byID["gradle-caches"]
    #expect(gradleCaches?.category == .buildCache)
    #expect(gradleCaches?.safetyLevel == .safe)
    #expect(gradleCaches?.recoveryMode == .automatic)
    #expect(gradleCaches?.requiresGradleAbsent == true)

    let gradleWrapper = byID["gradle-wrapper"]
    #expect(gradleWrapper?.category == .toolBinary)
    #expect(gradleWrapper?.safetyLevel == .safe)
    #expect(gradleWrapper?.recoveryMode == .automatic)
    #expect(gradleWrapper?.requiresGradleAbsent == true)

    for id in ["bun", "uv-xdg", "pip-library", "poetry-library", "poetry-xdg", "swiftpm"] {
        let root = byID[id]
        #expect(root?.category == .packageCache)
        #expect(root?.safetyLevel == .safe)
        #expect(root?.recoveryMode == .automatic)
    }
}

@Test func poetryRootsExcludeParentAndVirtualenvs() async {
    let paths = [
        "\(testHome)/Library/Caches/pypoetry",
        "\(testHome)/Library/Caches/pypoetry/virtualenvs",
        "\(testHome)/.cache/pypoetry",
        "\(testHome)/.cache/pypoetry/virtualenvs",
        "\(testHome)/Library/Caches/pypoetry/cache",
        "\(testHome)/Library/Caches/pypoetry/artifacts",
        "\(testHome)/.cache/pypoetry/cache",
        "\(testHome)/.cache/pypoetry/artifacts"
    ]
    let fileSystem = FakeFileSystemGuard(existing: Set(paths))
    let sink = CacheCleanupSink(fileSystem: fileSystem, home: testHome, gradleOwnerProbe: { .absent })

    for protected in paths.prefix(4) {
        #expect(await sink.dryRun(path: protected) == .refused(.notInAllowList))
    }
    for allowed in paths.dropFirst(4) {
        if case .wouldClean = await sink.dryRun(path: allowed) {
            continue
        }
        Issue.record("expected Poetry cache/artifacts path \(allowed) to be cleanable")
    }
}

@Test func failedMoveToTrashNeverFallsBackToDeleting() async {
    let swiftCache = "\(testHome)/Library/Caches/org.swift.swiftpm"
    let fileSystem = FakeFileSystemGuard(existing: [swiftCache])
    fileSystem.failTrash()
    let sink = CacheCleanupSink(fileSystem: fileSystem, home: testHome, gradleOwnerProbe: { .absent })

    guard case .failed = await sink.clean(path: swiftCache) else {
        Issue.record("expected .failed")
        return
    }
    #expect(fileSystem.trashedPaths.isEmpty)
    #expect(fileSystem.removedPaths.isEmpty)
}

@Test func checkOutcomesFollowTheSinkOrder() {
    let order = CacheSafetyCheck.allCases
    #expect(order.map { $0.outcome(for: nil) } == [.passed, .passed, .passed, .passed])
    // Excluded by the user fails the allow-list step; the folder and Gradle checks never ran.
    #expect(order.map { $0.outcome(for: .excludedByUser) } == [.passed, .failed, .notChecked, .notChecked])
    #expect(order.map { $0.outcome(for: .symlinkInPath) } == [.passed, .passed, .failed, .notChecked])
    #expect(order.map { $0.outcome(for: .ownerActive("pid 1")) } == [.passed, .passed, .passed, .failed])
    #expect(order.map { $0.outcome(for: .sensitivePathProtected) } == [.failed, .notChecked, .notChecked, .notChecked])
}

@Test func cacheUsageRecencyBoundaries() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let ago = { (seconds: TimeInterval) in CacheUsageRecency(lastModifiedAt: now - seconds, now: now) }
    #expect(CacheUsageRecency(lastModifiedAt: nil, now: now) == .normal)
    #expect(ago(60) == .recent)
    #expect(ago(24 * 60 * 60) == .normal)
    #expect(ago(14 * 24 * 60 * 60 - 1) == .normal)
    #expect(ago(14 * 24 * 60 * 60) == .stale)
}

@Test func gradleOwnerStateDetectsCaseVariantUnreadableJava() {
    for exe in ["/usr/bin/Java", "/usr/bin/JAVA"] {
        let unreadJava = ProcessSnapshot(
            id: ProcessIdentity(pid: 4160, startMicros: 3), parentPID: 1, executablePath: exe,
            arguments: [], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [],
            establishedConnections: 0, argumentsUnreadable: true
        )
        #expect(DevToolCacheCatalog.gradleOwnerState(from: [unreadJava])
            == .unknown("arguments unreadable for pid 4160"))
    }
}

@Test func symlinkedHomeStillRefusesSensitivePathsAndContainerAliases() async {
    let symlinkHome = "/var/fakehome"
    let realHome = "/private/var/fakehome"
    let caches = "\(symlinkHome)/.gradle/caches"
    let containerAlias = "\(symlinkHome)/Library/Containers/com.example/Data/Downloads"
    let fileSystem = FakeFileSystemGuard(
        existing: [caches, containerAlias],
        resolved: [
            symlinkHome: realHome,
            caches: "\(realHome)/.aws/cli/cache",
            containerAlias: "\(realHome)/Library/Containers/com.example/Data/Documents"
        ]
    )
    let sink = CacheCleanupSink(fileSystem: fileSystem, home: symlinkHome, gradleOwnerProbe: { .absent })
    #expect(await sink.dryRun(path: caches) == .refused(.sensitivePathProtected))
    #expect(await sink.dryRun(path: containerAlias) == .refused(.containerUserFolderAlias))
    #expect(DevToolCacheCatalog.isContainerUserFolderAlias(
        lexicalPath: "\(realHome)/.gradle/caches",
        resolvedPath: "\(realHome)/Library/Containers/com.example/Data/Documents",
        home: realHome
    ))
}
