#!/usr/bin/env bash
# Tests .githooks/post-merge with real pulls between throwaway repositories. graphify is a stub there.
set -euo pipefail

HOOK="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.githooks/post-merge"
# Git sets GIT_DIR and friends for hooks; without this the commands below would touch the real repository.
while read -r name; do unset "${name}"; done < <(git rev-parse --local-env-vars)

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${TMP}"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

# The stub records where it ran, with which arguments and on which commit.
mkdir "${TMP}/bin"
cat > "${TMP}/bin/graphify" <<STUB
#!/usr/bin/env bash
echo "\${PWD} \$* \$(git rev-parse HEAD)" >> "${TMP}/calls"
[[ ! -e "${TMP}/graphify-fails" ]]
STUB
chmod +x "${TMP}/bin/graphify"
export PATH="${TMP}/bin:${PATH}"

git init -q --bare -b main "${TMP}/remote.git"
git init -q -b main "${TMP}/author"
cd "${TMP}/author"
mkdir .githooks
cp "${HOOK}" .githooks/post-merge
git add . && git commit -q -m init
git remote add origin "${TMP}/remote.git"
git push -q origin main
git clone -q "${TMP}/remote.git" "${TMP}/repo"
git -C "${TMP}/repo" config core.hooksPath .githooks

# pull_in <directory>: publishes a new commit and pulls it there the way docs/github-rules.md §9 does.
pull_in() {
  git -C "${TMP}/author" commit -q --allow-empty -m change
  git -C "${TMP}/author" push -q origin main
  : > "${TMP}/calls"
  output="$(git -C "$1" pull --ff-only origin main 2>&1)" || true
}
expect() {
  if [[ "$2" != "$3" ]]; then
    printf 'FAIL: %s\nwanted: %s\ngot: %s\ngit said:\n%s\n' "$1" "$2" "$3" "${output}" >&2
    exit 1
  fi
}

pull_in "${TMP}/repo"
expect "main is refreshed on the pulled commit" \
  "${TMP}/repo update . $(git -C "${TMP}/author" rev-parse HEAD)" "$(cat "${TMP}/calls")"

git -C "${TMP}/repo" switch -q -c feat/one
pull_in "${TMP}/repo"
expect "another branch is left alone" "" "$(cat "${TMP}/calls")"

# On main, so that only the worktree check can stop it.
git -C "${TMP}/repo" worktree add -q "${TMP}/repo/.worktrees/one" main
pull_in "${TMP}/repo/.worktrees/one"
expect "a worktree is left alone" "" "$(cat "${TMP}/calls")"
git -C "${TMP}/repo" worktree remove "${TMP}/repo/.worktrees/one"

git -C "${TMP}/repo" switch -q main
touch "${TMP}/graphify-fails"
pull_in "${TMP}/repo"
expect "a failed refresh is reported" "yes" "$([[ "${output}" == *"run: graphify update ."* ]] && echo yes)"
expect "a failed refresh keeps the pull" \
  "$(git -C "${TMP}/author" rev-parse HEAD)" "$(git -C "${TMP}/repo" rev-parse HEAD)"

rm "${TMP}/bin/graphify"
PATH="/usr/bin:/bin" pull_in "${TMP}/repo"
expect "a missing graphify is reported" "yes" "$([[ "${output}" == *"graphify is not installed"* ]] && echo yes)"

echo "post-merge hook: all cases passed"
