[English](README.md) · [한국어](README.ko.md)

# Unswap

**Get your headroom back on the Mac you actually have.**

> **Status:** **v0.1.0** — Process Guardian, allow-listed developer caches, manual & opt-in automatic cleanup of idle Gradle/Kotlin daemons, unsigned ad-hoc builds

<!-- TODO: GIF -->

Unswap is a lightweight Apple Silicon macOS menu bar app (`macOS 15+`, `arm64` only) and CLI (`unswap-cli`) that detects forgotten development processes and runaway caches/temp files, and helps you clean them safely without guesswork.

---

## What Unswap Does & Does Not Do

### What it does
- Detects resident development processes consuming RAM and swap (Gradle 8/9 and Kotlin 2.x daemons for safe manual or opt-in automatic cleanup; Node, Python, and MCP processes in detect-only mode).
- Scans allow-listed developer caches and moves approved items to macOS Trash so they can be restored anytime.
- Surfaces clear process identity, memory footprint, safety verdicts, Cleanup History, and a hardware Dashboard with keyboard shortcuts (`Cmd+1`–`5`, `Cmd+R`, `Cmd+,`).
- Provides a lightweight menu bar interface and `unswap-cli` commands (`scan`, `explain`, `clean`, `caches`, `watch`, `--help`, `--version`).

### What it does NOT do
- **Never kills processes automatically unless you turn it on** — automatic cleanup is off by default. When enabled in Settings, it only stops idle Gradle/Kotlin daemons that pass the same pre-termination safety check as the manual button; protected tools are never touched. Node/Python/MCP are detect-only and disk caches always need your approval.
- **Never uses `SIGKILL` (`kill -9`)** — termination uses `SIGTERM` only.
- **Never kills unknown processes** — unrecognized or ambiguous processes are left untouched.
- **Never touches root, system, or other users' processes** — strictly scoped to your current UID.
- **Never reads environment variables of other processes** or `~/.npmrc` / credential files.
- **Never collects telemetry** or uploads crash reports.

---

## Safety Model

Every cleanup action passes through a strict five-stage pipeline:

```text
Identify ──▶ Assess ──▶ Approve ──▶ Revalidate ──▶ SIGTERM only
```

1. **Identify**: Inspect current-UID processes using `argv` only (environment variables are discarded).
2. **Assess**: Pure domain rules judge whether a process matches a known safe rule. **Unknown processes are never killed.**
3. **Approve**: You explicitly approve cleanup in the UI/CLI (no silent background killing).
4. **Revalidate**: Immediately before signaling, Unswap re-checks both `PID` and process start timestamp (`startMicros`) to guard against PID reuse.
5. **SIGTERM only**: Sends `SIGTERM` through a single isolated terminator (`SignalTerminator.swift`), never `SIGKILL`.

---

## Privacy

- **Zero telemetry**: No analytics, no usage tracking, no fingerprinting.
- **One external request**: The only network request Unswap makes is an optional/weekly check against GitHub Releases for new versions.
- **No secret exposure**: Unswap discards process environment blocks when reading arguments and never reads `~/.npmrc` or credential/token files.

---

## Supported Rules (v0.1)

| Target | Mode | Scope |
| --- | --- | --- |
| Gradle 8 / 9 daemons | Detect + manual / opt-in automatic cleanup | Safe `SIGTERM` cleanup after revalidation |
| Kotlin 2.x compiler daemons | Detect + manual / opt-in automatic cleanup | Safe `SIGTERM` cleanup after revalidation |
| Node.js dev processes | Detect-only | Visibility & memory attribution only |
| Python dev processes | Detect-only | Visibility & memory attribution only |
| MCP servers | Detect-only | Visibility & memory attribution only |

---

## Build from Source

Requirements:
- Apple Silicon Mac (`arm64`) running **macOS 15+**
- **Xcode `27.2`** (see [`.xcode-version`](.xcode-version))

```sh
git clone https://github.com/dldnwls07/unswap.git
cd unswap/Packages/UnswapKit
swift build
swift test
```

To run the repository linter from the repo root:

```sh
./scripts/install-swiftlint.sh
./.tools/bin/swiftlint lint --config .swiftlint.yml
```

---

## Installing Unsigned Builds (v0.1)

v0.1 distributes **unsigned (ad-hoc signed)** builds. Choose any of the three installation paths below:

### Option 1: Build from source
Follow [Build from Source](#build-from-source) to compile `unswap-cli` (or the app target once available) directly on your Mac.

### Option 2: `curl` + SHA-256 verification
Download the release archive and verify its checksum before running:

```sh
curl -fLO https://github.com/dldnwls07/unswap/releases/download/v0.1.0/Unswap-v0.1.0-macos-arm64.zip
curl -fLO https://github.com/dldnwls07/unswap/releases/download/v0.1.0/Unswap-v0.1.0-macos-arm64.zip.sha256
shasum -a 256 -c Unswap-v0.1.0-macos-arm64.zip.sha256
unzip Unswap-v0.1.0-macos-arm64.zip
```

For the CLI archive, replace `Unswap-v0.1.0-macos-arm64.zip` with `unswap-cli-v0.1.0-macos-arm64.zip`.

### Option 3: Browser download + "Open Anyway"
Because v0.1 builds are not Apple-notarized yet, macOS Gatekeeper will warn on first launch when downloaded via a browser:
1. Move `Unswap.app` to `/Applications` and try opening it once.
2. Open **System Settings → Privacy & Security**.
3. Scroll to the security notice for Unswap and click **Open Anyway**.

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

---

## FAQ

### Can't I just `rm -rf ~/Library/Caches`?
Deleting `~/Library/Caches` wholesale does not solve resident RAM/swap pressure—active daemons like Gradle and Kotlin stay running in memory, holding gigabytes of RAM/swap. Meanwhile, wiping caches blindly while apps or builds are running can break active sessions or force expensive cold rebuilds. Unswap focuses first on identifying resident processes and applying targeted, rule-backed cleanup safely.

### Why not just set `idletimeout`?
Per-tool idle timeouts only cover tools that honor them, and defaults are often long (for example, Gradle's default daemon idle timeout is 3 hours). Kotlin, IDE-launched workers, Node, Python, and MCP servers have inconsistent or nonexistent unified timeout controls—and memory pressure happens *right now* when you switch projects, not hours later.

---

## Open Source, Not Open Contribution

Unswap is licensed under the [MIT License](LICENSE): all source code is public so you can inspect every rule, verify privacy guarantees, and build from source.

However, **Unswap is not open to external pull requests** (external PRs are automatically closed, similar to the [Stats](https://github.com/exelban/stats) project). Because Unswap inspects and terminates processes on users' Macs, all code changes are authored and reviewed internally.

If you encounter a bug, a false positive, or want support for a new tool, please open an [Issue](https://github.com/dldnwls07/unswap/issues/new/choose).
