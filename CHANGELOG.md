# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- `unswap-cli scan --json [--raw]` (diagnostic schema 1) and `unswap-cli explain <pid>`.
- `UnswapSystem` probes: libproc process scan (current uid only), `KERN_PROCARGS2` argv parser that discards the environment, TCP socket inspector with inbound/outbound split, Mach time conversion, memory/swap/pressure reader.
- `UnswapCore` rules (Gradle 8/9 and Kotlin 2.x cleanup-capable; MCP, Node, Python detect-only), `ActivityTracker` with sleep hold and gap handling, `SafetyValidator` issuing `SafeCandidate` only through a fileprivate initializer, and fixture-based invariant tests.
- Gate 0 measurement record and spec mirrors in `docs/`.
- `UnswapKit` Swift package scaffold (`UnswapCore`, `UnswapSystem`, `unswap-cli`) targeting macOS 15+ (`arm64`).
- Repository AI-agent and contributor architecture guides (`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `CONTRIBUTING.md`).
- Structural invariant SwiftLint configuration (`.swiftlint.yml`), pinned SwiftLint version (`.swiftlint-version` `0.65.1`), and SHA-256-verified installer (`scripts/install-swiftlint.sh`).
- Local `pre-push` git hook (`.githooks/pre-push`) running `swift test` and SwiftLint.
- GitHub Actions workflows for builds (`build.yaml`), linting (`linter.yaml`), releases (`release.yaml`), issue template enforcement (`issue-template.yaml`), and closing external PRs (`close-external-prs.yaml`).
- Issue templates (`bug`, `false-positive`, `new-tool`, `cleanup-rule`, `feature-request`), PR template, Dependabot config for `github-actions`, `SECURITY.md`, `CODE_OF_CONDUCT.md`, `THIRD_PARTY_NOTICES.md`, and bilingual documentation (`README.md`, `README.ko.md`).
