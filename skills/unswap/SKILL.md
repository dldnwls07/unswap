---
name: unswap
description: Diagnose why a Mac feels slow, low on memory, swapping, or out of disk during development, using the local unswap-cli. Use when the user asks what is eating RAM or swap, which Gradle/Kotlin/Node/Python/MCP processes are left over, which developer caches are large, or asks to clean them up. Reads first; cleans only with the user's approval and always dry-runs first.
---

# Unswap

`unswap-cli` (from [Unswap](https://github.com/dldnwls07/unswap)) finds forgotten development processes and large developer caches on Apple Silicon Macs and explains each verdict. It only sees processes owned by the current user.

Check that it is installed with `unswap-cli --version`. If it is missing, point the user to the README install steps; do not install it yourself.

## Read (always safe)

| Question | Command |
| --- | --- |
| How tight is memory, and which dev processes hold it? | `unswap-cli scan --json` |
| Why is this process judged that way? (readable reasons) | `unswap-cli explain <pid>` |
| Which developer caches take disk space? | `unswap-cli caches --json` |

Processes (`scan --json`):

- `memory` gives `pressure`, `usedBytes`, `totalBytes` and `swapUsedBytes`. Start here: with normal pressure and no swap, memory is not why the Mac is slow, so say so.
- Each process has `tool`, `pid`, `ppid`, `detail`, `footprint` (bytes), `state` and `evidence`. `evidence` holds codes only; run `explain <pid>` for the reasons you report.
- `state` is `active`, `observing`, `idle`, `safeToClean`, `protected` or `unknown`. One `scan` samples only 3 seconds, so most quiet processes show `observing`: Unswap has not watched them long enough to call them idle. That is normal, not a sign they are about to be cleaned. The menu bar app tracks idle time over hours.
- `orphaned` in the `evidence` of an `mcp` process means the process that launched it has ended (an app that closed, a reloaded window or a finished session), so it is a leftover even while its `state` is `observing`. If its `listeningServer` or `clientConnections` has `idle: false`, or any process whose `ppid` chain leads to it has a non-empty `listen` or an `inbound` above 0, something may still use it: say so and do not offer to clean it.
- `orphaned` in the `evidence` of a `node` or `python` process marks a dev server (Vite, Next.js, uvicorn, `http.server`) whose terminal, editor or agent session has ended. Listening is normal for it. Do not offer to clean it if any process in its tree has an `inbound` above 0, and ask whether the user still needs the server.
- `scan --json --all` adds every other process with `tool: null` and `state: "unknown"`; leave those out of the summary.
- Processes whose `ppid` chain leads to your own agent session (your MCP servers and tools) are in use by you right now. Do not report them as leftovers or offer to clean them.

Caches (`caches --json`):

- Each cache has `id`, `path`, `sizeBytes`, `safety`, `eligible` and, when not eligible, `refusalReason`.
- `safe` caches rebuild themselves. `caution` caches cost something to get back (a re-download, re-copying device files when a phone reconnects, or local artifacts you may still want); say what for each one.
- Caches are disk space. Cleaning them frees no RAM and does not fix a slow, swapping Mac.

## Clean (only after the user says yes)

1. List the candidates with their size: memory from `footprint`, disk from `sizeBytes`.
2. Dry-run each: `unswap-cli clean <pid> --dry-run` or `unswap-cli caches clean <id> --dry-run`. A process dry-run is a pre-check only.
3. Ask the user to approve items by name. Approve `caution` caches one by one, never in a batch.
4. Right before cleaning an approved process, run `unswap-cli explain <pid>` again. If the tool or `detail` no longer matches what the user approved, the PID now belongs to something else: stop and say so.
5. Run the approved command without `--dry-run`. `clean <pid>` first watches the process for 90 seconds and refuses if it wakes up, so it takes about two minutes; give the command a timeout of at least 3 minutes.

Rules:

- Never stop a process with `kill`, `pkill` or `killall`, and never delete a cache with `rm`. `unswap-cli` re-checks the exact process (PID and start time) right before sending `SIGTERM`, and moves caches to the Trash; going around it drops those checks.
- A cache moved to the Trash frees space only once the Trash is emptied. Tell the user that; do not empty the Trash for them.
- If `unswap-cli` refuses, report its reason. Do not retry with other flags or work around it.
- One approval covers the items the user named, not later scans.
