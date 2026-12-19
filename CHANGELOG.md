# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Native macOS menu bar & accessory window app (`Unswap.app`) with a Stats-style `DashboardView` (`HardwareInfoReader`), `BackgroundMode` (`Cmd+Q`/`Cmd+W` menu bar retention), `.inspector` process detail pane, search/filter toolbar, and Korean localization (`Localizable.xcstrings`).
- Process identification context (`ProcessDescriptor` and `PROC_PIDVNODEPATHINFO` working directories) for MCP servers, Node.js, and Python processes.
- Safe termination pipeline (`CleanupExecutor`, `SignalTerminator.swift` `SIGTERM`-only with `RevalidatedTarget`, `proc_pidpath` exec-swap check, and one-click batch group cleanup for Gradle-first → re-scan → Kotlin).
- Post-cleanup 10s measurement & respawn tracking (`CleanupRecorder`), privacy-safe `JSONLHistoryStore` (`history.jsonl`), `CleanupHistoryView`, and 90s-quiet manual cleanup (`SafetyValidator.manualCandidate`).
- Safe allow-listed developer cache cleanup: `DevToolCacheCatalog`, `CacheCleanupSink`, `DarwinFileSystemGuard`, `CacheScanner`, `CachesView`, and `unswap-cli caches [--json | clean <id> [--dry-run]]`.
- Weekly GitHub Releases update checker (`UpdateChecker`), `PSFallback` / `FallbackProcessSource` current-UID `/bin/ps` visibility adapter, `SettingsStore` shared defaults, `unswap-cli clean <pid> [--dry-run]`, `unswap-cli watch`, and `Unswap.app` ad-hoc `.zip` + `.sha256` release packaging.
- Week 2 Gate 0 shell and v0.1 real-device measurement records in `docs/gate0-results.md`, spec mirrors in `docs/`, `UnswapKit` scaffold, `.swiftlint.yml` structural invariant checks, git hooks, GitHub Actions workflows, and repository policies.

### Fixed
- `SettingsStore` now falls back to `UserDefaults.standard` when the current process bundle identifier matches the Unswap suite.
- A disabled Gradle rule no longer hides a building Gradle daemon from the Kotlin daemon's judgment and revalidation.
- Sleep no longer counts as idle time: idle time restarts when the Mac wakes, as it does after a pause.
- Revalidation measures CPU and disk rates over at least 3 seconds, so automatic cleanup no longer skips idle daemons over millisecond windows.
- Protecting a tool during a batch cleanup now spares the rest of that batch.
- Automatic cleanup only signals newly ready daemons, not earlier SIGTERM survivors.
- A running Kotlin compile daemon blocks Gradle cache cleanup.
- Inline `node -e`/`-p` source no longer appears as a process title.
- `unswap-cli watch` line-buffers stdout so a log redirected to a file keeps every event when the process is stopped with `SIGTERM`.
- Transient scan failures preserve the last valid process list and surface a delayed-scan warning after 3 consecutive failures instead of clearing the UI.
