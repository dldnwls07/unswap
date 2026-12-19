# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2026-12-19

### Added
- Native macOS menu bar & accessory window app (`Unswap.app`) with a Stats-style `DashboardView` (`HardwareInfoReader`), `BackgroundMode` (`Cmd+Q`/`Cmd+W` menu bar retention), `.inspector` process and cache detail panes, search/filter toolbars, keyboard shortcuts (`Cmd+1`–`5`, `Cmd+R`, `Cmd+,`), shared `Unswap.xcscheme`, and Korean localization (`Localizable.xcstrings`).
- Calm Design system (`App/DesignTokens.swift`, `App/DesignComponents.swift`, `docs/design-system.md`), restrained macOS 26+ Liquid Glass controls, Headroom `AppIcon.icon`, unified `UnswapAccessibilityID` identifiers, and seven-principle calm motion with `accessibilityReduceMotion` support and loading skeletons (`App/UnswapMotion.swift`, `App/MotionSkeletons.swift`).
- Process identification context (`ProcessDescriptor` and `PROC_PIDVNODEPATHINFO` working directories) for MCP servers, Node.js, and Python processes.
- Safe termination pipeline (`CleanupExecutor`, `SignalTerminator.swift` `SIGTERM`-only with `RevalidatedTarget`, `proc_pidpath` exec-swap check, opt-in automatic cleanup of idle Gradle/Kotlin daemons, and one-click batch group cleanup for Gradle-first → re-scan → Kotlin).
- Post-cleanup 10s measurement & respawn tracking (`CleanupRecorder`), privacy-safe `JSONLHistoryStore` (`history.jsonl`), `CleanupHistoryView`, and 90s-quiet manual cleanup (`SafetyValidator.manualCandidate`).
- Safe allow-listed developer cache cleanup: `DevToolCacheCatalog`, `CacheCleanupSink`, `DarwinFileSystemGuard`, `CacheScanner`, `CachesView`, and `unswap-cli caches [--json | clean <id> [--dry-run]]`.
- Weekly GitHub Releases update checker (`UpdateChecker`), `PSFallback` / `FallbackProcessSource` current-UID `/bin/ps` visibility adapter, `SettingsStore` shared defaults, diagnostic report export (`autoCleanEnabled` included), `unswap-cli` (`scan`, `explain`, `clean <pid> [--dry-run]`, `watch`, `caches`, `--help`, `--version`, parser tests), and `Unswap.app` ad-hoc `.zip` + `.sha256` release packaging.
- Week 2 Gate 0 shell and v0.1 real-device measurement records in `docs/gate0-results.md`, spec mirrors in `docs/`, `UnswapKit` scaffold, `.swiftlint.yml` structural invariant checks, git hooks, GitHub Actions workflows, and repository policies.

### Changed
- Unified UI status vocabulary (`Ready to clean` / `Clean`), byte units, labeled memory pressure percentage in the menu bar panel, and folded detect-only server child processes into single rows.
- Refreshed live data at 3 s while the main window is active, kept disk free space current, and cached dynamic appearance colors and breakdown segment IDs to avoid unnecessary view allocations.

### Fixed
- `SettingsStore` now falls back to `UserDefaults.standard` when the current process bundle identifier matches the Unswap suite.
- A disabled Gradle rule no longer hides a building Gradle daemon from the Kotlin daemon's judgment and revalidation.
- Sleep no longer counts as idle time: idle time restarts when the Mac wakes, as it does after a pause.
- Revalidation measures CPU and disk rates over at least 3 seconds, so automatic cleanup no longer skips idle daemons over millisecond windows.
- Protecting a tool during a batch cleanup now spares the rest of that batch.
- Automatic cleanup only signals newly ready daemons, not earlier SIGTERM survivors.
- Each respawned daemon is charged to a single history entry.
- A running Kotlin compile daemon blocks Gradle cache cleanup.
- Inline `node -e`/`-p` source no longer appears as a process title, and generic MCP entry scripts are disambiguated by parent folder.
- `unswap-cli watch` line-buffers stdout so a log redirected to a file keeps every event when stopped with `SIGTERM`, and CLI errors write to stderr.
- Kept cache confirmation visible in an `.inspector` bottom inset, refreshed stale caches on appear, reloaded cleanup history on appear with stable row IDs, and avoided grouping digits in PID labels.
- Preserved the process list while settings change and on transient scan failures, showing a delayed-scan warning after 3 consecutive failures.
- Included `autoCleanEnabled` in `DiagnosticReport` settings output.
