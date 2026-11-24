# Contributing to Unswap

Thank you for your interest in **Unswap**!

## Contribution Policy: Open Source, Not Open Contribution

Unswap is licensed under the [MIT License](LICENSE), and all source code is public for inspection and local building. However, **we do not accept external pull requests** (external PRs are closed automatically by CI, following the model used by [Stats](https://github.com/exelban/stats)).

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

1. **Toolchain**: Ensure **Xcode `27.2`** (matching [`.xcode-version`](.xcode-version)) is active on macOS 15+ (Apple Silicon):
   ```sh
   sudo xcode-select -s /Applications/Xcode_27.2.app
   xcodebuild -version
   ```

2. **Git hooks**: Enable the repository's `pre-push` hook once per clone:
   ```sh
   git config core.hooksPath .githooks
   ```
   The `pre-push` hook runs `swift test` in `Packages/UnswapKit` and runs SwiftLint via `./scripts/install-swiftlint.sh`.

3. **SwiftLint**: Install the pinned SwiftLint binary into `./.tools/bin` and lint:
   ```sh
   ./scripts/install-swiftlint.sh
   ./.tools/bin/swiftlint lint --config .swiftlint.yml
   ```

4. **Tests & strict warnings**:
   ```sh
   cd Packages/UnswapKit
   swift build -Xswiftc -warnings-as-errors
   swift test -Xswiftc -warnings-as-errors
   ```

5. **Architecture & invariants**: Read [`AGENTS.md`](AGENTS.md) before modifying Swift code. Every change must respect the structural invariants enforced by `.swiftlint.yml` and code review.
