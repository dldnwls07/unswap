import SwiftUI
import UnswapCore
import UnswapSystem

/// Shows allow-listed developer caches present on this Mac with 2-step Trash-first cleanup.
struct CachesView: View {
    let monitor: UnswapMonitor
    @State private var armedCacheID: String?

    private static let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private static let displayTitles: [String: String] = [
        "bun": "Bun cache",
        "uv-xdg": "uv cache (~/.cache)",
        "uv-library": "uv cache (Library)",
        "pip-library": "pip cache (Library)",
        "pip-xdg": "pip cache (~/.cache)",
        "poetry-library": "Poetry cache (Library)",
        "poetry-xdg": "Poetry cache (~/.cache)",
        "cocoapods": "CocoaPods cache",
        "swiftpm": "SwiftPM cache",
        "gradle-caches": "Gradle caches",
        "gradle-wrapper": "Gradle wrapper dists",
        "cargo-registry-cache": "Cargo registry cache",
        "cargo-registry-index": "Cargo registry index",
        "cargo-git-db": "Cargo git database",
        "cargo-git-checkouts": "Cargo git checkouts",
        "go-build": "Go build cache",
        "deno-library": "Deno cache (Library)",
        "deno-xdg": "Deno cache (~/.cache)",
        "pub-hosted": "Pub hosted cache",
        "pub-git": "Pub git cache",
        "playwright-library": "Playwright browsers (Library)",
        "playwright-xdg": "Playwright browsers (~/.cache)",
        "puppeteer": "Puppeteer browsers",
        "node-gyp-library": "node-gyp cache (Library)",
        "node-gyp-xdg": "node-gyp cache (~/.cache)",
        "electron": "Electron cache",
        "electron-builder": "electron-builder cache",
        "maven": "Maven repository",
        "nuget-packages": "NuGet packages",
        "nuget-http": "NuGet HTTP cache"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let outcome = monitor.lastCacheOutcome {
                outcomeBanner(outcome)
                Divider()
            }
            contentView
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    armedCacheID = nil
                    monitor.refreshCaches()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Refresh")
            }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        if let entries = monitor.caches {
            if entries.isEmpty {
                ContentUnavailableView(
                    "No developer caches found",
                    systemImage: "internaldrive",
                    description: Text("Allow-listed developer caches present on this Mac will appear here.")
                )
            } else {
                List(entries) { entry in
                    cacheRow(for: entry)
                }
            }
        } else {
            ProgressView("Scanning developer caches…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func cacheRow(for entry: CacheEntryStatus) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: displayTitle(for: entry.root))
                    .fontWeight(.semibold)
                Text(verbatim: entry.displayPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let reason = entry.refusalReason {
                    Text(refusalMessage(for: reason))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 8)
            Text(verbatim: Self.sizeFormatter.string(fromByteCount: Int64(clamping: entry.sizeBytes)))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            if entry.canClean {
                actionControls(for: entry)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func actionControls(for entry: CacheEntryStatus) -> some View {
        if armedCacheID == entry.id {
            HStack(spacing: 6) {
                Button("Confirm Trash", role: .destructive) {
                    armedCacheID = nil
                    Task { await monitor.cleanCache(rootID: entry.id) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(monitor.cleaningCacheID != nil)

                Button("Cancel") { armedCacheID = nil }
            }
        } else {
            Button("Move to Trash") {
                armedCacheID = entry.id
            }
            .disabled(monitor.cleaningCacheID != nil)
        }
    }

    private func outcomeBanner(_ outcome: CacheCleanupOutcome) -> some View {
        HStack(spacing: 8) {
            Text(outcomeMessage(for: outcome))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Dismiss") {
                monitor.dismissCacheOutcome()
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func displayTitle(for root: DevToolCacheRoot) -> String {
        Self.displayTitles[root.id] ?? root.id
    }

    private func outcomeMessage(for outcome: CacheCleanupOutcome) -> LocalizedStringKey {
        switch outcome {
        case .cleaned(let root, let trashed):
            let title = displayTitle(for: root)
            return trashed ? "Moved \(title) to Trash." : "Removed \(title)."
        case .refused(let reason):
            return refusalMessage(for: reason)
        case .failed:
            return "Failed to clean cache."
        case .wouldClean:
            return "Eligible for cleanup"
        }
    }

    private func refusalMessage(for reason: CacheRefusalReason) -> LocalizedStringKey {
        switch reason {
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
