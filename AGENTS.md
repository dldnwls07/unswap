# AGENTS.md — Unswap AI-Agent & Contributor Architecture Guide

**Unswap** is a lightweight Apple Silicon macOS menu bar app (macOS 15+, `arm64` only) that detects forgotten development processes (Gradle/Kotlin daemons; Node/Python/MCP detect-only, except manual cleanup of orphaned MCP servers and measured dev servers) and runaway caches/temp files, and helps clean them safely.

- **v0.1 scope**: Process Guardian plus developer cache scan and approved cleanup (pulled in from v0.2 on 2026-11-26), manual cleanup plus opt-in (default off) automatic cleanup of idle Gradle/Kotlin daemons through the same revalidated path (added 2026-12-03; disk caches stay manual), unsigned (ad-hoc) builds.
- **Zero telemetry**: no analytics or tracking; the only external network request is a weekly GitHub Releases update check.
- **License / contribution model**: MIT License (`LICENSE`). Open source, not open contribution (external PRs are closed automatically).

## Read First

Before changing anything, read the spec documents in `docs/` (mirrored from the Notion project hub; Notion is the source of truth, update it first when a decision changes):

- [`docs/github-rules.md`](docs/github-rules.md) — branch names, Conventional Commits, PR, release, labels, security settings
- [`docs/architecture.md`](docs/architecture.md) — invariants, flow, version pins, module layout, judgment model, rules, cleanup design
- [`docs/design-system.md`](docs/design-system.md) — UI design tokens, Calm Design rules, macOS 26+ Liquid Glass policy, and accessibility identifiers
- [`docs/gate0-results.md`](docs/gate0-results.md) — real measurements that override the original plan where they differ

## Working Rules

Mandatory for every implementation, improvement or fix. Commands and details: `docs/github-rules.md` §3, §5-1 and §9.

1. **Branch and worktree first.** Create the branch locally and on the remote, and work only in a worktree under `.worktrees/`.
2. **Clean Architecture and SOLID.** They are not optional; the Structural Invariants and Design Principles below say what they mean here.
3. **No duplicate implementations** unless the design needs one; say why in the commit body.
4. **Review the whole change at once** with a second reviewer, fix every finding, then re-check only the fixes. A file that outgrows the lint limit is a sign that rule 2 is broken: split it by responsibility, do not raise the limit.
5. **Do not shrink or postpone the scope.** Fix every defect you find at its root cause. Do not add features nobody asked for; report the idea instead.
6. **Enforce rules with structure** (types, tests, lint, hooks), not with memory or a sentence in a document.
7. **Commit each step and push it right away.** Never commit with failing tests or a skipped review.
8. **Finish the job.** `scripts/check.sh` passes → one PR → squash merge with `scripts/merge-pr.sh` → release and verify when app or CLI behavior changed (§6). A test may not pass because of timing, speed or a re-run.
9. **Clean up.** Remove the branch (local and remote) and its worktree, then run `git pull --ff-only` on `main` in the root checkout: the `post-merge` hook refreshes the knowledge graph (`graphify update .`, output in the ignored `graphify-out/`).
10. **Plan by dependency.** Run independent work in parallel (agents, workflows) and avoid idle waiting.
11. **No GitHub Actions for builds, tests or lint.** Only `release.yaml` and issue/PR housekeeping may run there.

What enforces them:

| Rule | Enforced by |
| --- | --- |
| 1, 7, 8 | `.githooks/pre-push`: branch name, `.worktrees/`, clean tree at the pushed commit, on top of the latest `main`, all checks pass; `scripts/merge-pr.sh`: `main` ends up identical to the checked tree |
| 2, 4 | `.swiftlint.yml`: `core_imports_only_foundation`, `ui_import_outside_app`, `file_length` (a file over 400 lines fails, because the check treats warnings as errors), and the rules named in the invariants |
| 8 (timing) | `.swiftlint.yml`: `test_depends_on_clock` |
| 11 | `scripts/check.sh`: workflow allow list |
| 9 (graph) | `.githooks/post-merge`: refreshes the graph when the root checkout pulls `main` |
| 3, 5, 10, the rest of 2 and 9 | Review only |

Commit and PR rules in short:

- Branch: `feat/`, `fix/`, `refactor/`, `test/`, `docs/`, `ci/`, `chore/` + kebab-case. Squash merge only.
- Commit / PR title: `<type>(<scope>): <subject>`, English imperative, lowercase, no period, ≤ 72 chars. Scopes: `core`, `system`, `rules`, `cleanup`, `app`, `cli`.
- If you change judgment or termination logic, say in the commit body why it is still safe, and add a fixture test.

## Finding Code

Pick the tool by what you know, so you read less:

- **You know the name**: `grep`, then read only the lines you need.
- **You do not know where it lives, or need the links between files**: `graphify` (global CLI, optional). It returns names, files and line numbers, not code.

```sh
# From a worktree; the graph exists only in the root checkout
graphify query "<question>" --budget 600 --graph ../../graphify-out/graph.json
graphify affected "<symbol>" --graph ../../graphify-out/graph.json   # what a change to it can reach
```

The graph shows `main` as last pulled, not your uncommitted changes. If it misses, go to `grep` instead of rephrasing. Use only its local commands: no LLM extraction or labeling, uploads or global hooks.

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
2. **Dependencies point one way: `App` → `UnswapSystem` → `UnswapCore`.** `UnswapCore` knows neither system APIs nor UI and imports only `Foundation`. SwiftPM enforces the direction (`UnswapCore` declares no dependencies) and SwiftLint the imports.
3. **Core judges, App displays.** The App never recomputes a verdict or evidence; it shows what Core returned (`ProcessState`, `Evidence`), for example through `Engine.latestEvidence`. Show the reason before offering any cleanup action.
4. **Confine dangerous operations to one file and enforce it with types and lint.** A new dangerous operation (deleting, terminating, spawning) gets one home file plus a type-gated token or a SwiftLint rule, not just a sentence in a document.
5. **Build only what v0.1 needs, and look for existing code first.** Search for an existing type or helper before writing a new one (the diagnostic report reuses `HardwareInfoReader` and the CLI's scan serialization). Out-of-scope features stay out.
6. **One source of truth.** Notion is the source for specs and `docs/` mirrors it; verdict evidence comes from Core only. Do not keep the same fact in two places.

Review questions: does the change weaken an invariant (1)? does `UnswapCore` import anything beyond `Foundation` (2)? does App code compute a verdict itself (3)? does equivalent code already exist (5)? does a type have more than one reason to change? is a value or message written in two places (6)?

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

Run everything a push must pass, from the repository root (package build and tests with warnings as errors, SwiftLint, app build, script tests):

```sh
./scripts/check.sh
```

Install the hooks once per clone. `pre-push` runs the same script and is the only automatic gate, so never push with `--no-verify`:

```sh
git config core.hooksPath .githooks
```

`.xcode-version` pins Xcode; `scripts/check-xcode.sh` verifies it.
