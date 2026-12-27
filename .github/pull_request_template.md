<!-- PR title: Conventional Commits, e.g. `feat(rules): detect Kotlin daemon owned by Gradle daemon`. It becomes the squash commit on main. External PRs are closed automatically; open an issue instead. -->

## What / Why

## Safety impact
- [ ] Does not change judgment, termination, or deletion logic
- [ ] If it does: added fixture tests that pass, and the commit body says why it is still safe

## Test
- [ ] `./scripts/check.sh` passes (the pre-push hook runs it)
- [ ] Ran it for real (screenshot or CLI output if relevant)

## Self-review
- [ ] Read the whole diff once
- [ ] No path lets an Unknown process become a cleanup target
- [ ] No new SIGKILL or tool-CLI termination; `kill()` only in `SignalTerminator.swift`, process spawn only in `PSFallback.swift`
- [ ] User-facing strings are in the String Catalog
- [ ] README / Rules docs updated if needed

Closes #
