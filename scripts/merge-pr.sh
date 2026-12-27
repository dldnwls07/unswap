#!/usr/bin/env bash
# Squash-merges the pull request of the current branch, and only if main ends up as exactly what was checked here.
# GitHub no longer requires an up-to-date branch, so this compares with main right before and after the merge.
set -euo pipefail

git fetch --quiet origin main
head="$(git rev-parse HEAD)"
if ! git merge-base --is-ancestor origin/main "${head}"; then
  echo "error: main moved on; rebase onto origin/main and push again, so the checks run on the result" >&2
  exit 1
fi

gh pr merge --squash --match-head-commit "${head}"

git fetch --quiet origin main
if [[ "$(git rev-parse 'origin/main^{tree}')" != "$(git rev-parse 'HEAD^{tree}')" ]]; then
  echo "error: main differs from the tree checked here; run scripts/check.sh on main now" >&2
  exit 1
fi
echo "Merged; main is identical to the checked tree."
