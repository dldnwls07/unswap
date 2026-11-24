## Summary

<!-- Describe what this PR changes and why. Note: external pull requests are closed automatically; please open an issue for bugs or suggestions. -->

## Structural Invariants Checklist

- [ ] No `kill()` / `killpg()` outside `SignalTerminator.swift`
- [ ] No `Process(` / `posix_spawn` / `NSTask` outside `PSFallback.swift`
- [ ] `UnswapCore` remains pure with injected ports; rules judge and never act
- [ ] Process scanning remains scoped to current UID and never reads env vars of other processes
- [ ] `swift test -Xswiftc -warnings-as-errors` passes in `Packages/UnswapKit`
- [ ] `./.tools/bin/swiftlint lint --config .swiftlint.yml` passes
