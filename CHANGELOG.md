# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.7.2] - 2026-12-31

### Fixed
- A protected process or tool launched under an orphaned MCP server or dev server now blocks manual cleanup of its parent, both when listed and right before `SIGTERM`.
- `unswap-cli clean` now re-reads live settings during its 90-second wait, rejects unmatched or active launched children before waiting or on `--dry-run`, and reports unsupported Gradle/Kotlin versions accurately instead of calling them detect-only.
- `SignalTerminator` no longer reports a process exit seen before preflight or `SIGTERM` as `.exited`, and reports non-`ESRCH` `proc_pidinfo` errors (such as `EPERM` on PID reuse) as failures instead of `.alreadyExited`.
- `ProcessTree` now guards against PPID cycles without duplicating launch groups or looping during descendant walks, `SafetyValidator.judge` / `judgment` honor `disabledRules` directly, and cleanup history detects cross-tool dev server respawns on the same port.
- `CacheOwner` now detects Yarn launched through Node flags (`node --no-warnings …/yarn`), and `MCPRule` / `DevServer` skip value-taking Node and launcher flags and check `mcp` only on delimited path segments outside the home directory.
- `SemanticVersion` now compares prerelease identifiers per SemVer 2.0.0 §11.4, rejects empty or leading-zero numeric prerelease identifiers, and accepts `+build` metadata.
- `unswap-cli caches clean partial-downloads-xdg --dry-run` (and `partial-downloads-npx`) now inspects actual abandoned files instead of reporting `.wouldClean` on an empty root, and `CacheScanner.scan` returns an empty list if cancelled mid-scan.
- Cleaning caches now cancels and awaits any in-flight scan (and blocks `Refresh` / `Cmd+R` while cleaning) so stale sizes cannot overwrite `cache-sizes.json`.
- `Clean safe` now respects `DevToolCacheRoot.selectedByDefault`, keeping NuGet HTTP cache out of batch cleanup by default as documented.
- Resuming from Pause now resets activity inside the polling task instead of an untracked `Task`, preventing a scan from racing ahead of the reset.
- Process list selection now tracks the filtered rows, the inspector hides "Updating verdict…" while paused, and enabling memory alerts requires macOS banner permission.
- watchOS device support now shows an Apple Watch icon and watchOS description, partial-download confirmation inflects for 1 file, and "Show All", "압박" and "릴리스" wording is consistent across English and Korean.
- `scripts/check.sh` clears reaped check PIDs before its `EXIT` trap runs, avoiding signaling reused process group IDs.

### Security
- `CacheOwner` no longer echoes rewritten `npm`/`npx` process titles (which can contain URLs, tokens or package specs) in `.ownerActive` messages in the app or `unswap-cli caches`.
- Structural launcher parsing and stricter `safeProcessTitle` checks keep inline `node -e` code, URLs (`https://token@host`), `@`-containing titles, and `npx`/`uvx` flag values out of process names and prevent them from triggering false MCP classification.

## [0.7.1] - 2026-12-29

### Fixed
- The filter and sort menus in the toolbar are as wide as the current choice. A short one such as "All" sat at the left of an empty capsule, and a long one touched its edge.

## [0.7.0] - 2026-12-29

### Added
- Forgotten dev servers can now be cleaned manually. A Vite, Next.js, uvicorn or `http.server` dev server whose terminal, editor or agent session exited gets the same confirm-then-`SIGTERM` button and pre-signal recheck as an orphaned MCP server, in the app and in `unswap-cli clean`. A connected browser tab, another server under the same `npm run` command, or anything Unswap cannot check blocks it. It is never Safe to Clean, so automatic cleanup never touches it. Other Node and Python processes stay detect-only.

### Changed
- A Node or Python server with a connected client now shows as active.
- Cleaning an orphaned process records the memory of everything it had launched, not only the wrapper's: an `npm run dev` counted 27 MB while the server under it held over 300 MB.

### Fixed
- The Clean button for orphaned MCP servers was missing in the app: the inspector said "You can clean it manually from this panel" without showing it. Only `unswap-cli clean` worked.
- An MCP server that launchd runs as a service (a LaunchAgent, `brew services`) was taken for an orphan and offered for cleanup, because its parent is PID 1 too. Services are now left alone, and so are servers detached into their own session, which look the same.

## [0.6.2] - 2026-12-23

### Fixed
- Text in the menu bar popover is easier to read. Gray text, and in light mode the green "safe" size and the "View all" link, had about 3:1 contrast; they now measure above 4.5:1. Less of the desktop shows through the panel. The process list and memory views in the main window use the same higher-contrast gray.
- Korean: "pause" is spelled the same way in buttons, tooltips and the menu bar label.

## [0.6.1] - 2026-12-23

### Changed
- Easier to read: cache paths, PIDs and chart captions have more contrast, and the reasons in the inspectors are larger and no longer gray.
- Memory pressure has a shape per level (circle, triangle, diamond) as well as a color, and the menu bar tooltip names the level.
- Badges and icons stay readable on a selected row.
- Icon buttons and Dismiss have a larger clickable area.

## [0.6.0] - 2026-12-23

### Added
- Processes whose launching app, window or session has ended now say which app left them behind, and since when ("Left by Cursor"), in the process list, the inspector and search. The Memory page sums them up per app. Unswap remembers the launcher while it runs, in memory only, so it stays silent about apps that quit before Unswap started. Display only: no verdict or cleanup rule changed.
- A tool that keeps coming back after cleanup (it restarted within 10 seconds after at least 80% of its last 3 to 5 cleanups in two weeks) says so above the Clean button, and automatic cleanup skips it until the pattern ends. Manual cleanup is unchanged.
- A Claude Code plugin (`claude plugin marketplace add dldnwls07/unswap`, then `claude plugin install unswap@unswap`) that installs the skill and, when a session starts, says in one line which MCP servers are still running after the app or session that launched them ended. It reads only and stays silent when there is nothing to report.

### Changed
- Launching app names drop helper and version-folder names (`Cursor Helper (Plugin)` → `Cursor`, `…/claude/versions/2.1.0` → `claude`), and `uv` counts as a wrapper, so a server started through it shows the app behind it.

### Security
- A server started from a URL or a path (`uvx --from git+https://<token>@…`, `npx /Users/…`) was named after that whole value in the app, `unswap-cli scan --json` and `explain`, which could show a token or a home folder. Only the package name is shown now. The same goes for `--server`, `--mode` and `--name` values that are URLs or look like secrets, and for Python or Node code and arguments passed inline (`python3 -Ic …`, `node - …`). If you shared such output from v0.5.0 or earlier, check it and replace any token in it.

## [0.5.0] - 2026-12-22

### Added
- The Memory page shows which development tools hold memory now, largest first, with the process count and how much of it is ready to clean, plus their share of the memory in use. It explains only; cleaning stays on the Processes page.
- History has a filter (All, Stopped, Skipped, Needs a look for timeouts, failures and respawns) and an Export button that saves the shown entries as JSON (tool, PID, outcome and memory numbers only, no paths).
- A coding agent skill (`skills/unswap/SKILL.md`) that diagnoses memory, swap and cache use with `unswap-cli`, reads first, dry-runs before any cleanup and cleans only what the user approves.

## [0.4.0] - 2026-12-22

### Added
- Cache growth over time. Each scan keeps at most one size sample per cache every 12 hours for 30 days, in `cache-sizes.json` (cache IDs and sizes only, no paths). After a day of history the cache inspector shows the change over the last 7 days, and a cache growing 2 GB a day or more gets a "Growing fast" badge in the list.
- Settings → General → Menu bar: "Only when memory is tight" shows a plain memory chip icon while pressure is normal and switches to the colored dot only under pressure, so Unswap sits quietly next to Stats or iStat Menus. The default is unchanged.
- The popover's "ready to clean" line now shows the RAM those processes hold.
- The process search also matches listening ports: type `5173` or `:5173` to find the dev server holding it.
- Opt-in low-memory notifications (Settings → Notifications, off by default). Unswap posts one quiet banner when memory pressure rises from normal or swap passes a quarter of RAM (at least 2 GiB), then stays quiet until that clears, and never more than once an hour. The banner names the idle development processes ready to clean and opens them, or the Memory page, when clicked. A notification never cleans anything.

## [0.3.1] - 2026-12-22

### Fixed
- Closing the dashboard window now stops it from rendering. macOS kept the closed window offscreen and redrew it on every background scan, which held idle memory near 80 MB with spikes to about 160 MB every 30 seconds. Idle memory with the window closed is now a steady 50–65 MB.

## [0.3.0] - 2026-12-22

### Added
- Added Xcode DerivedData, iOS and watchOS DeviceSupport (caution, unchecked by default), npm (`~/.npm/_cacache`), Yarn 1 and Homebrew download caches (34 → 40 roots). Each is blocked while its tool runs and when Unswap cannot tell: Xcode, `xcodebuild` or its build service; npm or npx installing (recognized by npm's rewritten process title; an `npm exec` that already launched its package does not block); Yarn; or `brew`. Xcode Archives stay out because they hold shipped builds and dSYMs.
- Orphaned MCP servers can now be cleaned manually. An MCP server whose launching AI app exited (reparented to launchd), with no listening port or inbound connection, and with everything it launched also quiet and checkable, gets the same confirm-then-`SIGTERM` button and pre-signal recheck as Gradle. It is never Safe to Clean, so automatic cleanup never touches it. Other MCP servers and Node/Python stay detect-only.
- The abandoned partial download sweep now names what left the files behind, largest first: the tool folder under `~/.cache` (for example `ruflo`), or the package an npx run installed, from that run's own `package.json`. The Caches inspector shows it as "Mostly left by", `unswap-cli caches` as "mostly from", and `--json` as `partialDownloadSources`.

### Fixed
- The abandoned partial download sweep no longer counts files inside other cache roots under `~/.cache` (such as `~/.cache/uv`), which added them to the reclaimable total twice.
- The workflow that closes external pull requests runs hourly instead of on `pull_request_target`, which GitHub blocks on public repositories by default.

## [0.2.0] - 2026-12-22

### Added
- Added an abandoned partial download sweep for `~/.cache` and `~/.npm/_npx`: files named like `*.tmp.<pid>.<id>` that nobody wrote to for an hour are measured and moved to Trash one by one, each rechecked first, while the folders and protected caches such as `~/.cache/huggingface` stay untouched. This catches downloaders killed by a timeout that retry on every run and pile up partial files.
- Added a calm `Memory headroom` row at the top of Dashboard `Unswap status` with pressure badge, used/total and swap readout, compact `MemoryBreakdownBar`, and `View` link (keeping `This Mac` `Memory` focused on installed physical RAM).
- Added a `Developer caches` glance row to the menu bar popover footer showing safe reclaimable size (or total / scanning state) and opening the Caches page.
- Added `Sort` menu pickers to `Development processes` (`Ready first`, `Highest memory`, `Name`) and `Caches` (`Largest`, `Safety`, `Name`), plus `Reveal Working Folder in Finder`, `Copy Command`, and an inspector reveal icon button for existing working folders.
- Added safe-only batch cache cleanup (`Clean safe (N)`) with a snapshotted 2-step inline confirmation banner (excluding caution/blocked caches), per-root revalidation through `CacheScanner.clean(rootID:)`, and semantic outcome reporting with `Open Trash`.
- Added a calm 2-step confirmation strip for batch `Clean ready (N)` in both the menu bar popover and `Development processes`, listing target names, PIDs, and combined memory before revalidating and sending `SIGTERM`.
- Added `Shift+Cmd+P` (`Pause Scanning` / `Resume Scanning`), `Option+Cmd+I` (`Toggle Inspector`), Help-menu `Report a Bug`, `Esc` cancel shortcuts for confirmation strips and onboarding skip, and `UnswapAccessibilityID` coverage across interactive controls.
- `unswap-cli scan` prints a readable summary of detected development processes without `--json` (`--raw` and `--all` still require `--json`) (#25).
- `unswap-cli watch --json` includes additive schema-1 fields (`schema: 1` and UTC ISO-8601 `timestamp`) alongside `epochSeconds`.
- Expanded `UnswapCLITests` coverage for strict `--version`/`--help` parsing, `caches` JSON and refusal/error formatting, `watch` NDJSON and delayed-warning deduplication, `explain` formatting, and `clean` outcome/step-failure formatting.
- Release workflow injects the git tag version into `UnswapCLIVersion.current`, verifies the built CLI `--version` output, and fails if the Release app contains `com.apple.security.get-task-allow`.

### Changed
- Replaced Swift Charts with an interactive SwiftUI `Canvas` `MemorySparklineView` featuring subtle gridlines, gradient fill, endpoint halo, and hover crosshair inspection, removing `Charts.framework` from `Unswap.app`.
- Cached `@MainActor` `ByteCountFormatter` instances for `guardianBytes` and `cacheBytes`, and throttled background disk-capacity polling to once every 30 s with immediate refreshes after cache cleanups.
- Drove both process list rows and inspector verdicts directly from Core's `ProcessJudgment`, pinned `GuardianInspector` actions in a bottom safe-area inset, made the menu bar popover body scrollable within screen height, and displayed lifetime history totals from `recentWithSummary(limit: 50)` on the Dashboard.
- Cached menu bar pressure dot images, isolated `MenuBarExtra` and sidebar views from 3 s polling, reserved stable chart height in `MemoryStatusView`, computed filtered lists once per render, moved breakdown palette colors into `UnswapTokens.MemoryPalette`, and raised Light `availableMemory` contrast to `white: 0.50`.
- Polished EN pluralization, KO translations (including fixing the unsupported-version notice), VoiceOver labels/help text, post-cleanup measurement feedback, stale-settings hints, semantic banner tones with icons, `Open Trash`, and Onboarding/Settings guidance.
- Centralized `SignalTerminator` preflight checks behind a pure tested decision function, unified cleanup wiring with `ScanObservation` / `CleanupExecutor.signaling` / `AutoCleanGate.batch`, moved cache state into `CacheMonitor`, and removed duplicated CLI/app helpers (#27).
- `unswap-cli` argument errors print the rejection reason above the usage line, cap `--interval` at 60 s (half of `IdlePolicy.maxGap`), name both possible causes for unavailable PIDs, and display local ISO-8601 timestamps in `watch` text output (#25).
- `unswap-cli watch` reloads `SettingsStore` on every scan cycle, emits `Warning: scan delayed` once when entering the delayed state (plus a recovery notice), and writes JSON encoding failures to stderr instead of discarding them.
- `unswap-cli caches --json` uses `.withoutEscapingSlashes` (matching `scan --json`) and reports encoding errors on stderr with exit code 1.
- Documented `unswap-cli help`, aligned `docs/architecture.md` two-line `caches` usage, and clarified `Cmd+W` / `Cmd+Q` / `Cmd+Opt+Q` keyboard shortcut behavior in `README.md` and `README.ko.md`.

### Fixed
- Fixed popover row navigation under active filters/search, preserved a user-closed Inspector across 3 s refreshes, prevented launch focus theft on Login Item launches, and stopped `Cmd+Q` from closing `NSSavePanel` dialogs or windows with attached sheets.
- Preserved Settings `Idle threshold` drafts on tab switches, reset app defaults before attempting Login Items unregister, preserved non-standard `idleMinutes` in Onboarding, cancelled background tasks in `deinit`, halted pulsing skeletons when paused or under Reduce Motion, and removed force-unwraps from bug report URL construction.
- Disabled injected base entitlements in ad-hoc Hardened Runtime Release builds (`CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO`) so `com.apple.security.get-task-allow` is not shipped.
- Dropped `.contentTransition(.numericText)` rolling number animations that caused CoreGraphics glyph caches to grow memory without bound (#28).
- Failed closed when socket or `argv` reads fail, required revalidation baselines, used `ArgvSelector` consistently with `RuleRegistry.match`, exposed ordered cache safety check statuses from Core, reported history read/write failures instead of swallowing them, and kept Core judgments as the single source of truth (#26).
- Honored external quit Apple Events (`osascript`, Activity Monitor, Homebrew Cask) when Background Mode is set to keep running (#24).
- Rejected trailing arguments after `--version`/`-v`, `--help`/`-h`/`help`, and unknown flags placed before `--help`/`-h` in `unswap-cli`.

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
