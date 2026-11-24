# Security Policy

## Supported Versions

Unswap is currently in pre-release (**Gate 0** / v0.1 development). Security fixes are applied directly on `main` and shipped in upcoming releases.

| Version | Supported |
| --- | --- |
| `main` / v0.1 pre-release | Yes |

## Reporting a Vulnerability

Please **do not** report security vulnerabilities through public GitHub issues.

Report vulnerabilities privately using GitHub Security Advisories:
- **Private advisory form**: https://github.com/dldnwls07/unswap/security/advisories/new

When reporting, please include:
- A clear description of the issue and potential impact (e.g., unintended process termination, privilege/UID boundary bypass, symlink/TOCTOU path traversal, or secret leakage).
- Steps to reproduce or a minimal proof of concept.
- Your macOS version, Apple Silicon model, and Unswap commit/tag.

We will acknowledge receipt promptly and coordinate remediation before any public disclosure.

## Security & Privacy Guarantees

Unswap enforces the following invariants by design and CI lint rules:
- **Current-UID boundary**: Only processes owned by `getuid()` are scanned or targeted.
- **No environment variable inspection**: `argv` only; other processes' environment variables are never retained or logged.
- **No credential file access**: Files such as `~/.npmrc`, `~/.netrc`, or SSH/cloud credentials are never read.
- **PID-reuse protection**: `SignalTerminator.swift` revalidates `(PID, startMicros)` immediately before sending `SIGTERM` (never `SIGKILL`).
- **Minimal network surface**: No telemetry; only a weekly GitHub Releases update check.
