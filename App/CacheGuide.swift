import Foundation
import SwiftUI
import UnswapCore
import UnswapSystem

enum CacheVerdict: Hashable {
    case safe
    case caution
    case blocked

    var badgeTitle: LocalizedStringKey {
        switch self {
        case .safe: "Safe to delete"
        case .caution: "Check before deleting"
        case .blocked: "Blocked"
        }
    }

    var headline: LocalizedStringKey {
        switch self {
        case .safe: "Yes — you can delete this safely."
        case .caution: "Use caution — check before deleting."
        case .blocked: "Not right now — cleanup is blocked."
        }
    }

    var symbolName: String {
        switch self {
        case .safe: "checkmark.shield"
        case .caution: "exclamationmark.triangle"
        case .blocked: "nosign"
        }
    }

    var tint: Color {
        switch self {
        case .safe: .green
        case .caution: .orange
        case .blocked: .red
        }
    }
}

enum CacheFilter: String, CaseIterable, Identifiable {
    case all
    case safe
    case caution
    case blocked

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .safe: "Safe to delete"
        case .caution: "Check first"
        case .blocked: "Blocked"
        }
    }

    func includes(_ entry: CacheEntryStatus) -> Bool {
        switch self {
        case .all: true
        case .safe: entry.verdict == .safe
        case .caution: entry.verdict == .caution
        case .blocked: entry.verdict == .blocked
        }
    }
}

enum CacheUsageRecency: Equatable {
    case recent
    case stale
    case normal
}

struct CacheGuide: Sendable {
    let title: LocalizedStringResource
    let summary: LocalizedStringResource
    let whatStaysSafe: LocalizedStringResource
    let afterDeleting: LocalizedStringResource
    let symbolName: String
}

enum CacheGuideCatalog {
    static func guide(for root: DevToolCacheRoot) -> CacheGuide {
        guidesByID[root.id] ?? CacheGuide(
            title: LocalizedStringResource(stringLiteral: root.id),
            summary: "Allow-listed developer tool cache directory.",
            whatStaysSafe: "Your source code, project files, and credentials stay untouched.",
            afterDeleting: "The tool recreates these files automatically when needed.",
            symbolName: "internaldrive"
        )
    }

    private static let guidesByID: [String: CacheGuide] = {
        var entries: [String: CacheGuide] = [:]
        registerPackageManagers(into: &entries)
        registerBuildAndMobileTools(into: &entries)
        registerNodeAndElectron(into: &entries)
        registerCargo(into: &entries)
        registerCautionCaches(into: &entries)
        return entries
    }()

    private static func registerPackageManagers(into map: inout [String: CacheGuide]) {
        map["bun"] = CacheGuide(
            title: "Bun package cache",
            summary: "Downloaded npm package tarballs shared across Bun projects.",
            whatStaysSafe: "Project node_modules, bun.lock, source code, and global CLI tools stay untouched.",
            afterDeleting: "Only packages missing from node_modules are re-downloaded on the next bun install.",
            symbolName: "shippingbox"
        )
        let uvGuide = CacheGuide(
            title: "uv package cache",
            summary: "Downloaded Python wheels, source archives, and built package cache.",
            whatStaysSafe: "Existing .venv environments, uv.lock files, Python installs, and code stay untouched.",
            afterDeleting: "Running environments keep working; future uv installs re-download needed packages.",
            symbolName: "shippingbox"
        )
        map["uv-xdg"] = uvGuide
        map["uv-library"] = uvGuide

        let pipGuide = CacheGuide(
            title: "pip package cache",
            summary: "Previously downloaded Python wheels and HTTP response cache.",
            whatStaysSafe: "Existing virtualenvs, site-packages, and Python projects stay untouched.",
            afterDeleting: "Already installed packages keep working; future pip installs re-fetch packages.",
            symbolName: "shippingbox"
        )
        map["pip-library"] = pipGuide
        map["pip-xdg"] = pipGuide

        let poetryGuide = CacheGuide(
            title: "Poetry package cache",
            summary: "Downloaded Python package archives and Poetry dependency metadata.",
            whatStaysSafe: "Existing Poetry virtualenvs, poetry.lock files, and project code stay untouched.",
            afterDeleting: "Poetry automatically re-downloads packages during future installs.",
            symbolName: "shippingbox"
        )
        map["poetry-library"] = poetryGuide
        map["poetry-xdg"] = poetryGuide

        let denoGuide = CacheGuide(
            title: "Deno cache",
            summary: "Cached remote TypeScript/JavaScript modules and compiled V8 bytecode.",
            whatStaysSafe: "Project source code, deno.json, lockfiles, and the Deno binary stay untouched.",
            afterDeleting: "Deno re-fetches remote modules automatically the next time a script runs.",
            symbolName: "shippingbox"
        )
        map["deno-library"] = denoGuide
        map["deno-xdg"] = denoGuide

        map["nuget-http"] = CacheGuide(
            title: "NuGet HTTP cache",
            summary: "Short-lived HTTP index responses and package download cache.",
            whatStaysSafe: "Installed NuGet packages, project files, and .NET SDKs stay untouched.",
            afterDeleting: "dotnet restore automatically fetches fresh package metadata when online.",
            symbolName: "network"
        )
    }

    private static func registerBuildAndMobileTools(into map: inout [String: CacheGuide]) {
        map["gradle-caches"] = CacheGuide(
            title: "Gradle build & dependency cache",
            summary: "Downloaded Maven/Gradle dependencies, transformed JARs, and reusable task outputs.",
            whatStaysSafe: "Project source code, Gradle scripts, gradle.properties, and JDKs stay untouched.",
            afterDeleting: "First ./gradlew build takes longer while dependencies re-download and cache warms.",
            symbolName: "hammer"
        )
        map["gradle-wrapper"] = CacheGuide(
            title: "Gradle wrapper distributions",
            summary: "Downloaded Gradle runtime archives matched to project gradle-wrapper.properties.",
            whatStaysSafe: "Project source code, gradlew scripts, and local configuration stay untouched.",
            afterDeleting: "Running ./gradlew automatically re-downloads the project's Gradle version once.",
            symbolName: "wrench.and.screwdriver"
        )
        map["swiftpm"] = CacheGuide(
            title: "SwiftPM dependency cache",
            summary: "Shared Git repository clones and source archives cached by Swift Package Manager.",
            whatStaysSafe: "Xcode, project .build folders, Package.resolved, and source code stay untouched.",
            afterDeleting: "Next Xcode or swift build re-clones packages pinned in Package.resolved.",
            symbolName: "swift"
        )
        map["cocoapods"] = CacheGuide(
            title: "CocoaPods cache",
            summary: "Downloaded iOS/macOS Pod archives and podspec index cache.",
            whatStaysSafe: "Project Pods directories, Podfile.lock, Xcode workspaces, and code stay untouched.",
            afterDeleting: "Existing workspaces keep building; pod install re-downloads Pods when needed.",
            symbolName: "shippingbox"
        )
        map["go-build"] = CacheGuide(
            title: "Go build cache",
            summary: "Compiled intermediate object files that speed up incremental Go builds.",
            whatStaysSafe: "Go source code, go.mod, installed binaries, and module downloads stay untouched.",
            afterDeleting: "First go build or go test recompiles packages and rebuilds the cache automatically.",
            symbolName: "hammer"
        )
    }

    private static func registerNodeAndElectron(into map: inout [String: CacheGuide]) {
        let nodeGypGuide = CacheGuide(
            title: "node-gyp header cache",
            summary: "Downloaded Node.js C/C++ header tarballs for compiling native npm addons.",
            whatStaysSafe: "Already built native modules in node_modules, Node.js, and code stay untouched.",
            afterDeleting: "Re-downloads headers only if you compile a native npm addon later.",
            symbolName: "wrench.and.screwdriver"
        )
        map["node-gyp-library"] = nodeGypGuide
        map["node-gyp-xdg"] = nodeGypGuide

        map["electron"] = CacheGuide(
            title: "Electron binary cache",
            summary: "Cached Electron framework binaries downloaded when packaging Electron apps.",
            whatStaysSafe: "Installed macOS apps, project node_modules, and source code stay untouched.",
            afterDeleting: "Re-downloads automatically only when building or running an Electron dev project.",
            symbolName: "app.dashed"
        )
        map["electron-builder"] = CacheGuide(
            title: "electron-builder cache",
            summary: "Cached code-signing tools, Wine/NSIS helpers, and packaging intermediates.",
            whatStaysSafe: "Project source code, signing certificates in Keychain, and built apps stay untouched.",
            afterDeleting: "Next electron-builder release packaging re-downloads required helper tools.",
            symbolName: "hammer"
        )
    }

    private static func registerCargo(into map: inout [String: CacheGuide]) {
        map["cargo-registry-cache"] = CacheGuide(
            title: "Cargo crate archive cache",
            summary: "Compressed Rust crate (.crate) tarballs downloaded from crates.io.",
            whatStaysSafe: "Project target directories, Cargo.lock, ~/.cargo/bin tools, and code stay untouched.",
            afterDeleting: "Next cargo build re-downloads only the crates missing from existing target folders.",
            symbolName: "shippingbox"
        )
        map["cargo-registry-index"] = CacheGuide(
            title: "Cargo registry index",
            summary: "Local mirror of the crates.io package version index used by Cargo.",
            whatStaysSafe: "Project target directories, Cargo.lock, and installed Rust toolchains stay untouched.",
            afterDeleting: "Cargo refreshes the registry index automatically on the next build or update.",
            symbolName: "shippingbox"
        )
        map["cargo-git-db"] = CacheGuide(
            title: "Cargo Git dependency cache",
            summary: "Bare Git clones for Rust dependencies fetched directly from Git repositories.",
            whatStaysSafe: "Project target directories, Cargo.lock, and local Git repositories stay untouched.",
            afterDeleting: "Cargo re-clones Git dependencies specified in Cargo.lock on the next build.",
            symbolName: "shippingbox"
        )
        map["cargo-git-checkouts"] = CacheGuide(
            title: "Cargo Git source checkouts",
            summary: "Unpacked source working trees extracted from Cargo Git dependencies.",
            whatStaysSafe: "Project target directories, Cargo.lock, and your own repositories stay untouched.",
            afterDeleting: "Cargo re-extracts checked-out sources automatically on the next build.",
            symbolName: "shippingbox"
        )
    }

    private static func registerCautionCaches(into map: inout [String: CacheGuide]) {
        let pubGuide = CacheGuide(
            title: "Dart & Flutter Pub cache",
            summary: "Shared Dart/Flutter packages referenced directly by project package_config files.",
            whatStaysSafe: "Flutter SDK, pubspec.lock, and your Dart/Flutter source code stay untouched.",
            afterDeleting: "You must run dart pub get or flutter pub get before existing projects build again.",
            symbolName: "shippingbox"
        )
        map["pub-hosted"] = pubGuide
        map["pub-git"] = pubGuide

        let playwrightGuide = CacheGuide(
            title: "Playwright browser binaries",
            summary: "Large Chromium, Firefox, and WebKit test browsers managed by Playwright.",
            whatStaysSafe: "Your normal Safari/Chrome browsers, bookmarks, profiles, and test code stay untouched.",
            afterDeleting: "Browser tests will fail until you manually run npx playwright install.",
            symbolName: "globe"
        )
        map["playwright-library"] = playwrightGuide
        map["playwright-xdg"] = playwrightGuide

        map["puppeteer"] = CacheGuide(
            title: "Puppeteer browser binaries",
            summary: "Headless Chrome/Chromium binaries downloaded for Puppeteer automation.",
            whatStaysSafe: "Your regular Chrome app, profiles, and project source code stay untouched.",
            afterDeleting: "Automation fails until Puppeteer browsers are reinstalled manually.",
            symbolName: "globe"
        )
        map["maven"] = CacheGuide(
            title: "Maven local repository",
            summary: "Downloaded Maven artifacts plus any JARs installed locally via mvn install.",
            whatStaysSafe: "Project pom.xml files, ~/.m2/settings.xml, and source code stay untouched.",
            afterDeleting: "Remote artifacts re-download, but local-only mvn install artifacts will be missing.",
            symbolName: "archivebox"
        )
        map["nuget-packages"] = CacheGuide(
            title: "NuGet local packages",
            summary: "Extracted .NET NuGet package folders shared by local builds.",
            whatStaysSafe: "Project .csproj files, NuGet.Config, .NET SDKs, and source code stay untouched.",
            afterDeleting: "Run dotnet restore to recover remote packages; custom local packages must exist cleanly.",
            symbolName: "archivebox"
        )
    }
}

extension DevToolCacheRoot {
    var guide: CacheGuide { CacheGuideCatalog.guide(for: self) }
}

extension CacheEntryStatus {
    var verdict: CacheVerdict {
        if !canClean { return .blocked }
        return root.safetyLevel == .caution ? .caution : .safe
    }

    var guide: CacheGuide { root.guide }

    func usageRecency(relativeTo now: Date = Date()) -> CacheUsageRecency {
        guard let lastModifiedAt else { return .normal }
        let age = now.timeIntervalSince(lastModifiedAt)
        if age < 24 * 60 * 60 { return .recent }
        if age >= 14 * 24 * 60 * 60 { return .stale }
        return .normal
    }

    func matches(query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return true }
        let fields = [
            String(localized: guide.title),
            String(localized: guide.summary),
            id,
            displayPath
        ]
        return fields.contains { $0.lowercased().contains(trimmed) }
    }
}

extension CacheCategory {
    var displayName: LocalizedStringKey {
        switch self {
        case .packageCache: "Package download cache"
        case .buildCache: "Build artifact cache"
        case .toolBinary: "Tool & runtime binaries"
        case .localRepository: "Local package repository"
        }
    }
}

extension CacheRecoveryMode {
    var shortLabel: LocalizedStringKey {
        switch self {
        case .automatic: "Auto-restored on next run"
        case .manualReinstall: "Needs command to restore"
        case .localArtifactsPossible: "May hold local artifacts"
        }
    }
}

extension CacheRefusalReason {
    var displayMessage: LocalizedStringKey {
        switch self {
        case .ownerActive: "Blocked: Gradle process is active"
        case .ownerUnknown: "Blocked: cannot verify Gradle status"
        case .symlinkInPath: "Blocked: symlink in path"
        case .systemProtected: "Blocked: protected by macOS"
        case .outsideHome, .notInAllowList, .sensitivePathProtected,
             .containerUserFolderAlias, .excludedByUser, .missing:
            "Blocked: path is outside allowed caches"
        }
    }
}
