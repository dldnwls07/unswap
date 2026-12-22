public enum OwnerPresence: Hashable, Sendable {
    case absent
    case present(String)
    case unknown(String)
}

public enum CacheRefusalReason: Error, Hashable, Sendable {
    case outsideHome
    case notInAllowList
    case sensitivePathProtected
    case containerUserFolderAlias
    case symlinkInPath
    case systemProtected
    case excludedByUser
    case ownerActive(String)
    case ownerUnknown(String)
    case missing
}

public enum CacheSafetyLevel: String, Hashable, Sendable, Codable {
    case safe
    case caution
}

public enum CacheCategory: String, Hashable, Sendable, Codable {
    case packageCache
    case buildCache
    case toolBinary
    case localRepository
    case partialDownload
}

public enum CacheRecoveryMode: String, Hashable, Sendable, Codable {
    case automatic
    case manualReinstall
    case localArtifactsPossible
}

public struct DevToolCacheRoot: Hashable, Sendable {
    public let id: String
    public let tool: ToolID?
    public let relativePath: String
    public let category: CacheCategory
    public let safetyLevel: CacheSafetyLevel
    public let recoveryMode: CacheRecoveryMode
    public let selectedByDefault: Bool
    /// Tool that must not be running while this root is cleaned (see `CacheOwner`).
    public let owner: CacheOwner?
    public var requiresGradleAbsent: Bool { owner == .gradle }
    public let trashPreferred: Bool
    /// Cleanup moves only abandoned partial downloads inside the root (see `PartialDownloadRule`), never
    /// the root itself, because the rest of the folder belongs to tools that may still need it.
    public let partialDownloadsOnly: Bool

    public init(
        id: String,
        tool: ToolID? = nil,
        relativePath: String,
        category: CacheCategory = .packageCache,
        safetyLevel: CacheSafetyLevel = .safe,
        recoveryMode: CacheRecoveryMode = .automatic,
        selectedByDefault: Bool = true,
        owner: CacheOwner? = nil,
        trashPreferred: Bool = true,
        partialDownloadsOnly: Bool = false
    ) {
        self.id = id
        self.tool = tool
        self.relativePath = relativePath
        self.category = category
        self.safetyLevel = safetyLevel
        self.recoveryMode = recoveryMode
        self.selectedByDefault = selectedByDefault
        self.owner = owner
        self.trashPreferred = trashPreferred
        self.partialDownloadsOnly = partialDownloadsOnly
    }
}

public enum DevToolCacheCatalog {
    public static let roots: [DevToolCacheRoot] = [
        DevToolCacheRoot(
            id: "bun", relativePath: ".bun/install/cache",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "uv-xdg", relativePath: ".cache/uv",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "uv-library", relativePath: "Library/Caches/uv",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "pip-library", tool: .python, relativePath: "Library/Caches/pip",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "pip-xdg", tool: .python, relativePath: ".cache/pip",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "poetry-library", tool: .python, relativePath: "Library/Caches/pypoetry/cache",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "poetry-library-artifacts", tool: .python, relativePath: "Library/Caches/pypoetry/artifacts",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "poetry-xdg", tool: .python, relativePath: ".cache/pypoetry/cache",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "poetry-xdg-artifacts", tool: .python, relativePath: ".cache/pypoetry/artifacts",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "cocoapods", relativePath: "Library/Caches/CocoaPods",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "swiftpm", relativePath: "Library/Caches/org.swift.swiftpm",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "gradle-caches",
            tool: .gradle,
            relativePath: ".gradle/caches",
            category: .buildCache,
            safetyLevel: .safe,
            recoveryMode: .automatic,
            owner: .gradle
        ),
        DevToolCacheRoot(
            id: "gradle-wrapper",
            tool: .gradle,
            relativePath: ".gradle/wrapper/dists",
            category: .toolBinary,
            safetyLevel: .safe,
            recoveryMode: .automatic,
            owner: .gradle
        ),
        DevToolCacheRoot(
            id: "cargo-registry-cache", relativePath: ".cargo/registry/cache",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "cargo-registry-index", relativePath: ".cargo/registry/index",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "cargo-git-db", relativePath: ".cargo/git/db",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "cargo-git-checkouts", relativePath: ".cargo/git/checkouts",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "go-build", relativePath: "Library/Caches/go-build",
            category: .buildCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "deno-library", relativePath: "Library/Caches/deno",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "deno-xdg", relativePath: ".cache/deno",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "pub-hosted",
            relativePath: ".pub-cache/hosted",
            category: .packageCache,
            safetyLevel: .caution,
            recoveryMode: .manualReinstall,
            selectedByDefault: false
        ),
        DevToolCacheRoot(
            id: "pub-git",
            relativePath: ".pub-cache/git",
            category: .packageCache,
            safetyLevel: .caution,
            recoveryMode: .manualReinstall,
            selectedByDefault: false
        ),
        DevToolCacheRoot(
            id: "playwright-library",
            relativePath: "Library/Caches/ms-playwright",
            category: .toolBinary,
            safetyLevel: .caution,
            recoveryMode: .manualReinstall,
            selectedByDefault: false
        ),
        DevToolCacheRoot(
            id: "playwright-xdg",
            relativePath: ".cache/ms-playwright",
            category: .toolBinary,
            safetyLevel: .caution,
            recoveryMode: .manualReinstall,
            selectedByDefault: false
        ),
        DevToolCacheRoot(
            id: "puppeteer",
            relativePath: ".cache/puppeteer",
            category: .toolBinary,
            safetyLevel: .caution,
            recoveryMode: .manualReinstall,
            selectedByDefault: false
        ),
        DevToolCacheRoot(
            id: "node-gyp-library", tool: .node, relativePath: "Library/Caches/node-gyp",
            category: .buildCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "node-gyp-xdg", tool: .node, relativePath: ".cache/node-gyp",
            category: .buildCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "electron", relativePath: "Library/Caches/electron",
            category: .toolBinary, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "electron-builder", relativePath: "Library/Caches/electron-builder",
            category: .buildCache, safetyLevel: .safe, recoveryMode: .automatic
        ),
        DevToolCacheRoot(
            id: "maven",
            relativePath: ".m2/repository",
            category: .localRepository,
            safetyLevel: .caution,
            recoveryMode: .localArtifactsPossible,
            selectedByDefault: false
        ),
        DevToolCacheRoot(
            id: "nuget-packages",
            relativePath: ".nuget/packages",
            category: .localRepository,
            safetyLevel: .caution,
            recoveryMode: .localArtifactsPossible,
            selectedByDefault: false
        ),
        DevToolCacheRoot(
            id: "nuget-http",
            relativePath: ".local/share/NuGet/http-cache",
            category: .packageCache,
            safetyLevel: .safe,
            recoveryMode: .automatic,
            selectedByDefault: false
        ),
        DevToolCacheRoot(
            id: "npm-cache", tool: .node, relativePath: ".npm/_cacache",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic, owner: .npm
        ),
        DevToolCacheRoot(
            id: "yarn-classic", relativePath: "Library/Caches/Yarn",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic, owner: .yarn
        ),
        DevToolCacheRoot(
            id: "homebrew", relativePath: "Library/Caches/Homebrew",
            category: .packageCache, safetyLevel: .safe, recoveryMode: .automatic, owner: .homebrew
        ),
        DevToolCacheRoot(
            id: "xcode-derived-data", relativePath: "Library/Developer/Xcode/DerivedData",
            category: .buildCache, safetyLevel: .safe, recoveryMode: .automatic, owner: .xcode
        ),
        // Device support files come back only when the device is connected again, which can take minutes.
        DevToolCacheRoot(
            id: "xcode-ios-device-support", relativePath: "Library/Developer/Xcode/iOS DeviceSupport",
            category: .toolBinary, safetyLevel: .caution, recoveryMode: .automatic,
            selectedByDefault: false, owner: .xcode
        ),
        DevToolCacheRoot(
            id: "xcode-watchos-device-support", relativePath: "Library/Developer/Xcode/watchOS DeviceSupport",
            category: .toolBinary, safetyLevel: .caution, recoveryMode: .automatic,
            selectedByDefault: false, owner: .xcode
        ),
        DevToolCacheRoot(
            id: "partial-downloads-xdg",
            relativePath: ".cache",
            category: .partialDownload,
            safetyLevel: .safe,
            recoveryMode: .automatic,
            partialDownloadsOnly: true
        ),
        DevToolCacheRoot(
            id: "partial-downloads-npx",
            tool: .node,
            relativePath: ".npm/_npx",
            category: .partialDownload,
            safetyLevel: .safe,
            recoveryMode: .automatic,
            partialDownloadsOnly: true
        )
    ]

    public static let protectedRelativePaths: [String] = [
        ".npmrc",
        ".netrc",
        ".pypirc",
        ".ssh",
        ".gnupg",
        ".aws",
        ".aws/cli/cache",
        ".yarn/berry/cache",
        ".jupyter/runtime",
        ".cache/huggingface",
        ".cache/torch",
        ".cache/tensorflow",
        ".cache/wandb"
    ]

    private static let containerUserFolders: [String] = [
        "Downloads",
        "Desktop",
        "Pictures",
        "Music",
        "Movies"
    ]
}

extension DevToolCacheCatalog {
    /// Normalizes lexical slashes and rejects empty paths, relative paths, NUL bytes, or `.`/`..` segments.
    public static func normalizeLexicalPath(_ path: String) -> String? {
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard !parts.contains(where: { $0 == "." || $0 == ".." }) else { return nil }
        return "/" + parts.joined(separator: "/")
    }

    public static func exactRoot(forPath path: String, home: String) -> DevToolCacheRoot? {
        guard let normalizedHome = normalizeLexicalPath(home),
              normalizedHome != "/",
              let standardized = normalizeLexicalPath(path),
              standardized == path else {
            return nil
        }
        return roots.first { "\(normalizedHome)/\($0.relativePath)" == standardized }
    }

    public static func isSensitivePath(_ path: String, home: String) -> Bool {
        guard let normalizedHome = normalizeLexicalPath(home),
              let normalizedPath = normalizeLexicalPath(path) else {
            return true
        }
        let lowerPath = normalizedPath.lowercased()
        let lowerHome = normalizedHome.lowercased()
        return protectedRelativePaths.contains { relative in
            let protectedRoot = "\(lowerHome)/\(relative.lowercased())"
            return lowerPath == protectedRoot || lowerPath.hasPrefix(protectedRoot + "/")
        }
    }

    public static func isContainerUserFolderAlias(
        lexicalPath: String,
        resolvedPath: String,
        home: String
    ) -> Bool {
        guard let normalizedHome = normalizeLexicalPath(home),
              let normalizedLexical = normalizeLexicalPath(lexicalPath) else {
            return true
        }
        let lowerHome = normalizedHome.lowercased()
        let lowerLexical = normalizedLexical.lowercased()
        let lowerResolved = (normalizeLexicalPath(resolvedPath) ?? resolvedPath).lowercased()
        let containerPrefix = "\(lowerHome)/library/containers/"
        guard lowerLexical.hasPrefix(containerPrefix) || lowerResolved.hasPrefix(containerPrefix) else {
            return false
        }

        if lowerLexical.hasSuffix("/data/documents") || lowerLexical.contains("/data/documents/")
            || lowerResolved.hasSuffix("/data/documents") || lowerResolved.contains("/data/documents/") {
            return true
        }

        return containerUserFolders.contains { folder in
            let realUserRoot = "\(lowerHome)/\(folder.lowercased())"
            return lowerResolved == realUserRoot || lowerResolved.hasPrefix(realUserRoot + "/")
        }
    }
}
