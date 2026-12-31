[English](README.md) · [한국어](README.ko.md)

<div align="center">
  <img src="docs/images/app-icon.png" alt="Unswap" width="96" height="96" />
  <h1>Unswap</h1>
  <p><strong>Get your headroom back on the Mac you actually have.</strong></p>
  <p>
    <code>v0.7.2</code> · macOS 15+ · Apple Silicon (<code>arm64</code>) · Zero Telemetry · MIT License
  </p>
  <p>
    <a href="#features-at-a-glance">Features</a> ·
    <a href="#safety-model">Safety Model</a> ·
    <a href="#supported-process-rules">Rules</a> ·
    <a href="#supported-developer-caches">Caches</a> ·
    <a href="#cli-unswap-cli">CLI</a> ·
    <a href="#installing-unsigned-builds">Install</a> ·
    <a href="#build-from-source">Build from Source</a> ·
    <a href="#faq">FAQ</a>
  </p>
</div>

Unswap is a lightweight Apple Silicon macOS menu bar app (`macOS 15+`, `arm64` only) and CLI (`unswap-cli`) that detects forgotten development processes and runaway caches/temp files, and helps you clean them safely without guesswork.

<p align="center">
  <img src="docs/images/unswap-readme-en.gif" alt="Unswap v0.6.2 overview loop" width="820" />
</p>

<p align="center">
  <img src="docs/images/processes-en.png" alt="Unswap development processes, with servers left behind by an app and the evidence behind a verdict" width="820" />
</p>

<p align="center">
  <img src="docs/images/caches-en.png" alt="Unswap Developer Caches and Safety Inspector" width="820" />
</p>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/dashboard-en.png" alt="Unswap Hardware Dashboard" width="100%" /><br />
      <sub><strong>Dashboard</strong> — Hardware overview, active daemons, caches, and reclaimed RAM</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/memory-en.png" alt="Unswap Memory Pressure and Breakdown" width="100%" /><br />
      <sub><strong>Memory</strong> — Pressure trend, swap, which tools hold memory, and what apps left behind</sub>
    </td>
  </tr>
</table>

<p align="center"><sub>Unswap natively supports both English and Korean.</sub></p>

---

## Features at a Glance

- **Menu Bar & Quick Popover**: Live memory pressure indicator with quick access to detected processes, one-click cleanup (with the RAM it frees), an optional quiet icon that only shows pressure when memory is tight (for Stats or iStat Menus users), and configurable Background Mode (keep running on `Cmd+Q` / `Cmd+W`, keep running on window close only, or quit immediately).
- **Process Guardian**: Inspects resident development processes with an `.inspector` evidence pane, says which app left one behind (for apps Unswap saw running), finds them by name or listening port (`:5173`), warns when a daemon keeps coming back after cleanup, offers one-click batch cleanup (Gradle first → re-scan → Kotlin), and supports opt-in (off by default) automatic cleanup of idle Gradle and Kotlin daemons.
- **Allow-Listed Developer Caches**: Scans 40 strictly allow-listed developer cache paths, explains what stays intact and how caches rebuild, blocks cleanup while the owning tool (Gradle/Kotlin, Xcode, Homebrew, npm, Yarn) is running, and moves approved items to macOS Trash instead of deleting permanently.
- **Low-Memory Alerts (opt-in)**: A quiet banner when memory pressure rises or swap passes a quarter of RAM, at most once an hour, naming the idle development processes you could clean. Clicking it opens the evidence; an alert never cleans anything.
- **Cache Growth Trend**: Remembers cache sizes across scans and flags a cache growing 2 GB a day or more, so a runaway cache shows up before it fills the disk.
- **Cleanup History**: Logs cleanups locally in `history.jsonl`, measures reclaimed RAM 10 seconds after termination, and tracks daemon respawns. Filter by outcome and export the shown entries as JSON.
- **Dashboard & Memory View**: Displays Apple Silicon hardware details, disk availability, swap usage, a 15-minute memory pressure chart, App / Wired / Compressed / Free breakdowns, which development tools hold memory (and how much is ready to clean), and which apps left processes behind.
- **Calm Native Design**: Built in SwiftUI and AppKit for macOS 15+ with restrained macOS 26+ Liquid Glass controls, Reduce Motion support, and full English and Korean localization.

---

## What Unswap Does & Does Not Do

### What it does
- Detects resident development processes consuming RAM and swap (Gradle 8/9 and Kotlin 2.x daemons for safe manual or opt-in automatic cleanup; Node.js, Python, and MCP servers in detect-only mode, except orphaned MCP servers and orphaned dev servers, which you can clean manually).
- Scans allow-listed developer caches and moves approved items to macOS Trash so they can be restored anytime.
- Surfaces clear process identity, memory footprint, safety verdicts, Cleanup History, and a hardware Dashboard with keyboard shortcuts (`Cmd+1`–`5`, `Cmd+R`, `Cmd+,`).
- Provides a lightweight menu bar interface and `unswap-cli` commands (`scan`, `explain`, `clean`, `caches`, `watch`, `help`, `--help`, `--version`).

### What it does NOT do
- **Never kills processes automatically unless you turn it on** — automatic cleanup is off by default. When enabled in Settings, it only stops idle Gradle/Kotlin daemons that pass the exact same pre-termination safety check as the manual button; protected tools are never touched, and a tool that keeps restarting after cleanup is skipped. Node/Python/MCP are never cleaned automatically, and disk caches always require your approval.
- **Never uses `SIGKILL` (`kill -9`)** — termination uses `SIGTERM` only.
- **Never kills unknown processes** — unrecognized or ambiguous processes are left untouched.
- **Never touches root, system, or other users' processes** — strictly scoped to your current UID.
- **Never reads environment variables of other processes** or `~/.npmrc` / credential files.
- **Never collects telemetry** or uploads crash reports.

---

## Safety Model

Every process cleanup action passes through a strict five-stage pipeline:

```text
Identify ──▶ Assess ──▶ Approve ──▶ Revalidate ──▶ SIGTERM only
```

1. **Identify**: Inspect current-UID processes using `argv` only (environment variables are discarded).
2. **Assess**: Pure domain rules judge whether a process matches a known safe rule. **Unknown processes are never killed.**
3. **Approve**: Either explicit manual approval in the UI/CLI (90s-quiet window) or opt-in automatic cleanup (off by default, idle Gradle/Kotlin daemons only). Both routes enter the exact same revalidation pipeline.
4. **Revalidate**: Immediately before signaling, Unswap re-checks `PID`, process start timestamp (`startMicros`), executable path (`proc_pidpath` exec-swap check), protection state, and live CPU/disk activity rate over at least 3 seconds.
5. **SIGTERM only**: Sends `SIGTERM` through a single isolated terminator (`SignalTerminator.swift`) that accepts only a type-gated `RevalidatedTarget` (`fileprivate` initializer), enforced by SwiftLint.

### Cache Safety Guards
- **Strict allow-list (40 roots)**: Only exact paths defined in `DevToolCacheCatalog` are ever eligible for cleanup.
- **Symlink & container alias checks**: Symlinks anywhere in the target path and sandbox container aliases pointing to user folders (`Documents`, `Downloads`, `Desktop`, `Pictures`, `Music`, `Movies`) are refused.
- **Active owner checks**: Gradle, Xcode, npm, Yarn and Homebrew caches are blocked while their tool is running (npm only while it installs; Gradle also while a Kotlin daemon runs), or when the process list cannot be verified.
- **Protected path blocklist**: `.npmrc`, `.netrc`, `.pypirc`, `.ssh`, `.gnupg`, `.aws`, `.aws/cli/cache`, `.yarn/berry/cache`, `.jupyter/runtime`, `.cache/huggingface`, `.cache/torch`, `.cache/tensorflow`, and `.cache/wandb` are never touched.
- **Trash-first recovery**: Approved caches are moved to macOS Trash so they can be restored anytime.

---

## Supported Process Rules

| Target | Mode | Scope |
| --- | --- | --- |
| Gradle 8 / 9 daemons | Detect + manual / opt-in automatic cleanup | Safe `SIGTERM` cleanup after revalidation (10s grace, stopped before Kotlin) |
| Kotlin 2.x compiler daemons | Detect + manual / opt-in automatic cleanup | Safe `SIGTERM` cleanup after revalidation (5s grace) |
| Node.js dev processes | Detect-only; manual cleanup for orphaned Vite and Next.js dev servers | Orphaned = the terminal, editor or agent that launched it exited; blocked while a client is connected |
| Python dev processes | Detect-only; manual cleanup for orphaned uvicorn and `http.server` servers | Same as Node.js; services run by launchd are left alone |
| MCP servers (`npx`, `npm exec`, `uvx`, Node entrypoints) | Detect-only; manual cleanup when orphaned | Orphaned = launching app exited, no listening port or inbound connection |

---

## Supported Developer Caches

Unswap scans only these 40 allow-listed roots under your home directory (`~/`):

| Ecosystem | Tool | Paths | Safety | Recovery |
| --- | --- | --- | --- | --- |
| Python | `uv` | `~/.cache/uv`, `~/Library/Caches/uv` | Safe | Auto-rebuilds |
| Python | `pip` | `~/Library/Caches/pip`, `~/.cache/pip` | Safe | Auto-rebuilds |
| Python | `Poetry` | `~/Library/Caches/pypoetry/{cache,artifacts}`, `~/.cache/pypoetry/{cache,artifacts}` | Safe | Auto-rebuilds |
| JVM / Android | `Gradle` | `~/.gradle/caches`, `~/.gradle/wrapper/dists` *(blocked while Gradle/Kotlin runs)* | Safe | Auto-rebuilds |
| JVM / Android | `Maven` | `~/.m2/repository` *(unchecked by default)* | Caution | May contain local artifacts |
| Swift / Apple | `Xcode` | `~/Library/Developer/Xcode/DerivedData` *(blocked while Xcode or xcodebuild runs)* | Safe | Auto-rebuilds |
| Swift / Apple | `Xcode` | `~/Library/Developer/Xcode/{iOS,watchOS} DeviceSupport` *(unchecked by default; blocked while Xcode runs)* | Caution | Copied again when the device reconnects |
| Swift / Apple | `SwiftPM` | `~/Library/Caches/org.swift.swiftpm` | Safe | Auto-rebuilds |
| Swift / Apple | `CocoaPods` | `~/Library/Caches/CocoaPods` | Safe | Auto-rebuilds |
| JS / TS | `npm` | `~/.npm/_cacache` *(blocked while npm or npx installs)* | Safe | Auto-rebuilds |
| JS / TS | `Yarn 1` | `~/Library/Caches/Yarn` *(blocked while Yarn runs)* | Safe | Auto-rebuilds |
| JS / TS | `Bun` | `~/.bun/install/cache` | Safe | Auto-rebuilds |
| JS / TS | `Deno` | `~/Library/Caches/deno`, `~/.cache/deno` | Safe | Auto-rebuilds |
| JS / TS | `node-gyp` | `~/Library/Caches/node-gyp`, `~/.cache/node-gyp` | Safe | Auto-rebuilds |
| JS / TS | `Electron` | `~/Library/Caches/electron`, `~/Library/Caches/electron-builder` | Safe | Auto-rebuilds |
| JS / TS | `Playwright` | `~/Library/Caches/ms-playwright`, `~/.cache/ms-playwright` *(unchecked by default)* | Caution | Manual reinstall |
| JS / TS | `Puppeteer` | `~/.cache/puppeteer` *(unchecked by default)* | Caution | Manual reinstall |
| Rust | `Cargo` | `~/.cargo/registry/{cache,index}`, `~/.cargo/git/{db,checkouts}` | Safe | Auto-rebuilds |
| macOS | `Homebrew` | `~/Library/Caches/Homebrew` *(blocked while brew runs)* | Safe | Re-downloaded when needed |
| Go | `Go build` | `~/Library/Caches/go-build` | Safe | Auto-rebuilds |
| Dart / Flutter | `Pub` | `~/.pub-cache/{hosted,git}` *(unchecked by default)* | Caution | Manual reinstall |
| .NET | `NuGet` | `~/.local/share/NuGet/http-cache` *(unchecked by default)* | Safe | Auto-rebuilds |
| .NET | `NuGet` | `~/.nuget/packages` *(unchecked by default)* | Caution | May contain local artifacts |
| Any | Abandoned partial downloads | `~/.cache`, `~/.npm/_npx` *(only `*.tmp.<pid>.<id>` files untouched for 1 hour; the folders themselves are never moved)* | Safe | Re-downloaded when needed |

Protected credential, auth, and ML model cache paths (`.npmrc`, `.netrc`, `.pypirc`, `.ssh`, `.gnupg`, `.aws`, `.aws/cli/cache`, `.yarn/berry/cache`, `.jupyter/runtime`, `.cache/huggingface`, `.cache/torch`, `.cache/tensorflow`, `.cache/wandb`) are explicitly excluded and never scanned or modified.

---

## CLI (`unswap-cli`)

```sh
unswap-cli scan [--json [--raw] [--all]] [--interval <sec>]
unswap-cli explain <pid> [--interval <sec>]
unswap-cli clean <pid> [--dry-run] [--interval <sec>]
unswap-cli caches [--json]
unswap-cli caches clean <id> [--dry-run]
unswap-cli watch [--interval <sec>] [--count <n>] [--json]
unswap-cli --help | -h | help | --version | -v
```

| Command | Description |
| --- | --- |
| `scan` | List detected development processes with tool, memory, and state. `--json` emits the full diagnostics instead (`--raw`, `--all`). |
| `explain <pid>` | Print rule match, identity, and safety evidence for a single PID. |
| `clean <pid>` | Run the full revalidated `SIGTERM` pipeline for a safe candidate (`--dry-run` previews without signaling). |
| `caches` | List discovered allow-listed developer caches (`--json` for structured output), or move one to Trash with `caches clean <id> [--dry-run]`. |
| `watch` | Stream periodic process scans (line-buffered stdout for reliable redirection; `--interval`, `--count`, `--json`). |

### Coding agent skill

[`skills/unswap/SKILL.md`](skills/unswap/SKILL.md) teaches a coding agent (Claude Code, Codex and others that read `SKILL.md`) to answer "why is my Mac swapping?" with `unswap-cli`. It reads first, dry-runs before any cleanup, cleans only what you approve, and never falls back to `kill` or `rm`. It needs `unswap-cli` on your `PATH`.

For Claude Code, install it as a plugin:

```sh
claude plugin marketplace add dldnwls07/unswap
claude plugin install unswap@unswap
```

The plugin also adds a session start check. When MCP servers are still running after the app or session that launched them ended, Claude Code shows you one line with how many, how much memory they hold and their names. It only reads, never cleans, and stays silent when there is nothing to report or `unswap-cli` is missing. For the skill alone, copy `skills/unswap/` to `~/.claude/skills/unswap/` instead.

---

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `Cmd+1` | Dashboard |
| `Cmd+2` | Development processes |
| `Cmd+3` | Caches |
| `Cmd+4` | History |
| `Cmd+5` | Memory |
| `Cmd+,` | Settings |
| `Cmd+R` | Refresh caches |
| `Cmd+O` | Open main window (from menu bar popover) |
| `Cmd+W` | Close main window (keeps running in menu bar unless Background Mode is Off) |
| `Cmd+Q` | Close windows and stay in menu bar when Background Mode is On; otherwise quit Unswap |
| `Cmd+Opt+Q` | Quit Unswap (only when Background Mode is On) |

---

## Installing Unsigned Builds

Unswap is distributed as **unsigned (ad-hoc signed)** builds. Choose any of the three installation paths below:

### Option 1: Build from source
Follow [Build from Source](#build-from-source) to compile both `Unswap.app` and `unswap-cli` directly on your Mac.

### Option 2: `curl` + SHA-256 verification
Download the release archive and verify its checksum before running:

```sh
curl -fLO https://github.com/dldnwls07/unswap/releases/download/v0.7.2/Unswap-v0.7.2-macos-arm64.zip
curl -fLO https://github.com/dldnwls07/unswap/releases/download/v0.7.2/Unswap-v0.7.2-macos-arm64.zip.sha256
shasum -a 256 -c Unswap-v0.7.2-macos-arm64.zip.sha256
unzip Unswap-v0.7.2-macos-arm64.zip
```

For the CLI archive, replace `Unswap-v0.7.2-macos-arm64.zip` with `unswap-cli-v0.7.2-macos-arm64.zip`, then move `unswap-cli` to a folder on your `PATH`.

### Option 3: Browser download + "Open Anyway"
Because Unswap is not notarized by Apple, macOS Gatekeeper will warn on first launch when downloaded via a browser:
1. Move `Unswap.app` to `/Applications` and try opening it once.
2. Open **System Settings → Privacy & Security**.
3. Scroll to the security notice for Unswap and click **Open Anyway**.

---

## Build from Source

Requirements:
- Apple Silicon Mac (`arm64`) running **macOS 15+**
- **Xcode `27.3`** (pinned in [`.xcode-version`](.xcode-version))

```sh
git clone https://github.com/dldnwls07/unswap.git
cd unswap

# 1. Build and test UnswapKit + unswap-cli
cd Packages/UnswapKit
swift build -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors
cd ../..

# 2. Build Unswap.app (ad-hoc signed Release)
xcodebuild -project Unswap.xcodeproj -scheme Unswap -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/release-derived \
  ARCHS=arm64 CODE_SIGN_IDENTITY="-" ENABLE_HARDENED_RUNTIME=YES \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES build

# 3. Run SwiftLint
./scripts/install-swiftlint.sh
./.tools/bin/swiftlint lint --config .swiftlint.yml
```

---

## Privacy

- **Zero telemetry**: No analytics, no usage tracking, no fingerprinting.
- **One external request**: The only network request Unswap makes is an optional weekly check against GitHub Releases for new versions.
- **No secret exposure**: Unswap discards process environment blocks when reading arguments and never reads `~/.npmrc` or credential/token files.

---

## Uninstall

To remove Unswap completely from your Mac:

1. Quit Unswap if it is running.
2. Remove the Login Item (if enabled) under **System Settings → General → Login Items**.
3. Delete `/Applications/Unswap.app` (and any `unswap-cli` binary you placed on your `PATH`).
4. Delete application support data:
   ```sh
   rm -rf ~/Library/Application\ Support/Unswap/
   ```
5. Delete preferences plist files (if present):
   ```sh
   rm -f ~/Library/Preferences/*unswap*.plist
   ```
6. If you added the Claude Code plugin:
   ```sh
   claude plugin uninstall unswap@unswap
   claude plugin marketplace remove unswap
   ```

---

## FAQ

### Can't I just `rm -rf ~/Library/Caches`?
Deleting `~/Library/Caches` wholesale does not solve resident RAM/swap pressure—active daemons like Gradle and Kotlin stay running in memory, holding gigabytes of RAM/swap. Meanwhile, wiping caches blindly while apps or builds are running can break active sessions or force expensive cold rebuilds. Unswap focuses first on identifying resident processes and applying targeted, rule-backed cleanup safely.

### Why not just set `idletimeout`?
Per-tool idle timeouts only cover tools that honor them, and defaults are often long (for example, Gradle's default daemon idle timeout is 3 hours). Kotlin, IDE-launched workers, Node, Python, and MCP servers have inconsistent or nonexistent unified timeout controls—and memory pressure happens *right now* when you switch projects, not hours later.

---

## Documentation

- [Changelog](CHANGELOG.md) — Release history and notable changes
- [Architecture](docs/architecture.md) — Invariants, module boundaries, judgment model, and cleanup design
- [Design System](docs/design-system.md) — Calm Design tokens, Liquid Glass policy, and accessibility identifiers
- [Gate 0 Measurements](docs/gate0-results.md) — Real-device measurements that shaped v0.1 rules
- [Security Policy](SECURITY.md) — Vulnerability reporting process

---

## Open Source, Not Open Contribution

Unswap is licensed under the [MIT License](LICENSE): all source code is public so you can inspect every rule, verify privacy guarantees, and build from source.

However, **Unswap is not open to external pull requests** (external PRs are automatically closed, similar to the [Stats](https://github.com/exelban/stats) project). Because Unswap inspects and terminates processes on users' Macs, all code changes are authored and reviewed internally.

If you encounter a bug, a false positive, or want support for a new tool, please open an [Issue](https://github.com/dldnwls07/unswap/issues/new/choose).
