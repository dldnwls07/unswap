# Contributing to Unswap

Thank you for your interest in **Unswap**!

## Contribution Policy: Open Source, Not Open Contribution

Unswap is licensed under the [MIT License](LICENSE), and all source code is public for inspection and local building. However, **we do not accept external pull requests** (external PRs are closed automatically by a scheduled workflow, following the model used by [Stats](https://github.com/exelban/stats)).

Because Unswap inspects and sends termination signals to processes on users' machines, every code change and safety rule is authored and audited internally.

### How You Can Help
We warmly welcome issue reports through our [issue templates](.github/ISSUE_TEMPLATE/config.yml):
- **Bug reports**: include macOS/Unswap version, `unswap-cli scan --json` output, and any `~/Library/Logs/DiagnosticReports/*.ips` crash reports.
- **False positives**: report any process or cache path wrongly flagged so we can tighten safety rules immediately.
- **New tool & cleanup rule proposals**: share executable/argv signals (never environment variables) and safety considerations.
- **Feature requests**: suggest workflow improvements aligned with Unswap's manual-cleanup, zero-telemetry design.

> **Security vulnerabilities**: Do **not** open a public issue. Follow [`SECURITY.md`](SECURITY.md) for private reporting.

---

## Local Development Setup

For maintainers and local source builds:

1. **Toolchain**: Ensure **Xcode `27.3`** (matching [`.xcode-version`](.xcode-version)) is active on macOS 15+ (Apple Silicon):
   ```sh
   sudo xcode-select -s /Applications/Xcode_27.3.app
   xcodebuild -version
   ```

2. **Git hooks**: Enable the repository's `pre-push` hook once per clone:
   ```sh
   git config core.hooksPath .githooks
   ```
   The hook checks the branch, the worktree and the commit, then runs every check. No hosted CI runs them again, so never push with `--no-verify`.

3. **Checks**: Run what the hook runs (package tests, SwiftLint, app build, script tests):
   ```sh
   ./scripts/check.sh
   ```

4. **Architecture & invariants**: Read [`AGENTS.md`](AGENTS.md) before modifying Swift code. Every change must respect the structural invariants enforced by `.swiftlint.yml` and code review.
