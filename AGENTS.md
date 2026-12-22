# AGENTS.md — Unswap AI-Agent & Contributor Architecture Guide

**Unswap** is a lightweight Apple Silicon macOS menu bar app (macOS 15+, `arm64` only) that detects forgotten development processes (Gradle/Kotlin daemons; Node/Python/MCP detect-only, except manual cleanup of orphaned MCP servers) and runaway caches/temp files, and helps clean them safely.

- **v0.1 scope**: Process Guardian plus developer cache scan and approved cleanup (pulled in from v0.2 on 2026-11-26), manual cleanup plus opt-in (default off) automatic cleanup of idle Gradle/Kotlin daemons through the same revalidated path (added 2026-12-03; disk caches stay manual), unsigned (ad-hoc) builds.
- **Zero telemetry**: no analytics or tracking; the only external network request is a weekly GitHub Releases update check.
- **License / contribution model**: MIT License (`LICENSE`). Open source, not open contribution (external PRs are closed automatically).

## Read First

Before changing anything, read the spec documents in `docs/` (mirrored from the Notion project hub; Notion is the source of truth, update it first when a decision changes):

- [`docs/github-rules.md`](docs/github-rules.md) — branch names, Conventional Commits, PR, release, labels, security settings
- [`docs/architecture.md`](docs/architecture.md) — invariants, flow, version pins, module layout, judgment model, rules, cleanup design
- [`docs/design-system.md`](docs/design-system.md) — UI design tokens, Calm Design rules, macOS 26+ Liquid Glass policy, and accessibility identifiers
- [`docs/gate0-results.md`](docs/gate0-results.md) — real measurements that override the original plan where they differ

Work loop (mandatory, see `docs/github-rules.md` §5-1):

1. Build one feature on a `feat/…` branch.
2. Review the diff (self-review checklist; agent-written code gets a second reviewer).
3. Fix what the review found.
4. Re-test: `swift test`, SwiftLint, and a real run when it applies.
5. Repeat 2–4 until clean, then commit that one feature. Never commit with failing tests or a skipped review.
6. When the branch goal is done or the branch is 3 days old, push and open one PR for the accumulated commits; squash merge.

Commit and PR rules in short:

- Branch: `feat/`, `fix/`, `refactor/`, `test/`, `docs/`, `ci/`, `chore/` + kebab-case. Squash merge only.
- Commit / PR title: `<type>(<scope>): <subject>`, English imperative, lowercase, no period, ≤ 72 chars. Scopes: `core`, `system`, `rules`, `cleanup`, `app`, `cli`.
- If you change judgment or termination logic, say in the commit body why it is still safe, and add a fixture test.

## Module Layout

Swift package code lives in `Packages/UnswapKit/` (Swift tools `6.2`, `.macOS(.v15)`):

| Module / Target | Path | Responsibility |
| --- | --- | --- |
| `UnswapCore` | `Packages/UnswapKit/Sources/UnswapCore` | Pure domain logic: models (`ProcessIdentity`, `ProcessSnapshot`, `MemoryStats`), port protocols (`ProcessSource`, `MemorySource`), classification/scoring rules, and safety assessment. No side effects or system calls. |
| `UnswapSystem` | `Packages/UnswapKit/Sources/UnswapSystem` | Side-effecting macOS adapters implementing `UnswapCore` ports (`libproc`/Mach scanning, `PSFallback.swift`, `SignalTerminator.swift`, memory/swap stats). |
| `unswap-cli` | `Packages/UnswapKit/Sources/unswap-cli` | Command-line interface (`scan`, JSON diagnostics) depending on `UnswapCore` and `UnswapSystem`. |
| `App` | `App/` (macOS app target) | Menu bar UI layer (SwiftUI / AppKit) wiring `UnswapCore` and `UnswapSystem`. |

## Structural Invariants

Every change to Swift code must preserve these invariants:

1. **Single kill path (`SignalTerminator.swift`)**: Process termination (`kill` / `killpg`) may only occur inside `SignalTerminator.swift`, and its termination API accepts only `RevalidatedTarget` (verified immediately before signaling via `PID` + `startMicros`, using `SIGTERM` only). Enforced by SwiftLint custom rule `kill_outside_terminator`.
2. **Process spawning isolated to `PSFallback.swift`**: Spawning subprocesses (`Process(`, `posix_spawn`, `NSTask`) is forbidden everywhere except `PSFallback.swift`. Enforced by SwiftLint custom rule `process_spawn_outside_fallback`.
3. **Rules judge, never act**: Detection, classification, and safety rules evaluate `ProcessSnapshot` values and return judgments/assessments; they never execute termination, delete files, or call system APIs.
4. **Type-gated safety tokens (`fileprivate` initializers)**: `SafeCandidate` and `RevalidatedTarget` expose `fileprivate` initializers so unassessed or un-revalidated process identities cannot be constructed by callers and passed into termination paths.
5. **Pure Core with injected ports**: `UnswapCore` depends only on protocol ports (`ProcessSource`, `MemorySource`, etc.). `UnswapSystem` provides live implementations; unit tests inject deterministic fixtures and fakes.
6. **Current-UID processes only**: Process enumeration and inspection are strictly scoped to processes owned by the current user (`getuid()`). Never inspect, classify, or signal root, system, or other users' processes.

## Design Principles

How we design and review code. The Structural Invariants above always win; these principles explain how to structure code so they stay easy to keep. Notion mirror: "13. 설계 원칙".

1. **Safety invariants first.** If a convenience (reuse, brevity, consistency) conflicts with an invariant above, the invariant wins.
2. **Dependencies point one way: `App` → `UnswapSystem` → `UnswapCore`.** `UnswapCore` knows neither system APIs nor UI and imports only `Foundation`. SwiftPM enforces this (`UnswapCore` declares no dependencies); do not add `Darwin`, `AppKit`, or `SwiftUI` imports to it.
3. **Core judges, App displays.** The App never recomputes a verdict or evidence; it shows what Core returned (`ProcessState`, `Evidence`), for example through `Engine.latestEvidence`. Show the reason before offering any cleanup action.
4. **Confine dangerous operations to one file and enforce it with types and lint.** A new dangerous operation (deleting, terminating, spawning) gets one home file plus a type-gated token or a SwiftLint rule, not just a sentence in a document.
5. **Build only what v0.1 needs, and look for existing code first.** Search for an existing type or helper before writing a new one (the diagnostic report reuses `HardwareInfoReader` and the CLI's scan serialization). Out-of-scope features stay out.
6. **One source of truth.** Notion is the source for specs and `docs/` mirrors it; verdict evidence comes from Core only. Do not keep the same fact in two places.

Review questions: does the change weaken an invariant (1)? does `UnswapCore` import anything beyond `Foundation` (2)? does App code compute a verdict itself (3)? does equivalent code already exist (5)? is a value or message written in two places (6)?

## Privacy Rules

- **Never read environment variables of other processes**: When inspecting process arguments (e.g., `KERN_PROCARGS2`), discard the environment block and retain `argv` only. Environment variables frequently contain API keys, cloud credentials, and tokens.
- **Never read `~/.npmrc`** (or other user credential/auth configuration files such as `~/.netrc`, `~/.pypirc`, SSH keys, or cloud credentials).
- **Safe test fixtures only**: Test fixtures in `Packages/UnswapKit/Tests/UnswapCoreTests/Fixtures` must come from personal or synthetic sample projects only—never real user captures containing tokens, proprietary paths, or third-party data.

## Build, Test, and Lint

Run all Swift build and test commands from `Packages/UnswapKit`:

```sh
cd Packages/UnswapKit
swift build
swift test
```

Strict warnings check (matches CI):

```sh
cd Packages/UnswapKit
swift build -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors
```

Run SwiftLint from the repository root using the pinned binary:

```sh
./scripts/install-swiftlint.sh
./.tools/bin/swiftlint lint --config .swiftlint.yml
```

Install the local `pre-push` hook once per clone:

```sh
git config core.hooksPath .githooks
```

Check `.xcode-version` (`27.2`) when building with Xcode or `xcodebuild`.
