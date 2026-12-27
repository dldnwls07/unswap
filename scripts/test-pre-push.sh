#!/usr/bin/env bash
# Tests .githooks/pre-push with real pushes between throwaway repositories. scripts/check.sh is a stub there.
set -euo pipefail

HOOK="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.githooks/pre-push"
# Git sets GIT_DIR and friends for hooks; without this the commands below would touch the real repository.
while read -r name; do unset "${name}"; done < <(git rev-parse --local-env-vars)

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${TMP}"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

git init -q --bare -b main "${TMP}/remote.git"
git init -q -b main "${TMP}/repo"
cd "${TMP}/repo"
mkdir -p .githooks scripts
cp "${HOOK}" .githooks/pre-push
printf '#!/usr/bin/env bash\necho CHECKED\n[[ ! -e broken ]]\n' > scripts/check.sh
chmod +x scripts/check.sh
echo .worktrees/ > .gitignore
git add . && git commit -q -m init
git remote add origin "${TMP}/remote.git"
git push -q origin main
git config core.hooksPath .githooks

passed=0
# expect <accepted|refused> <text the output must contain> <git push arguments...>
expect() {
  local want="$1" text="$2" got=accepted output
  shift 2
  output="$(git push origin "$@" 2>&1)" || got=refused
  if [[ "${got}" != "${want}" || "${output}" != *"${text}"* ]]; then
    printf 'FAIL: git push %s\nwanted %s with "%s", got %s:\n%s\n' "$*" "${want}" "${text}" "${got}" "${output}" >&2
    exit 1
  fi
  passed=$((passed + 1))
}
commit() { echo "$1" > "$1" && git add "$1" && git commit -q -m "$1"; }

git worktree add -q -b feat/one .worktrees/one
expect refused "work in a worktree" feat/one
cd .worktrees/one
expect refused "not <type>/<kebab-case>" HEAD:refs/heads/Feature_One
expect accepted "feat/one" feat/one
commit a
expect accepted CHECKED feat/one
echo dirty > untracked
expect refused "local changes" HEAD:refs/heads/feat/dirty
rm untracked
expect refused "not <type>/<kebab-case>" HEAD:refs/heads/main
commit b
expect refused "check out the commit" HEAD~1:refs/heads/feat/older
commit broken
expect refused CHECKED feat/one
git reset -q --hard HEAD~1
git tag v1-unmerged
expect refused "already on main" v1-unmerged

cd "${TMP}/repo"
git switch -q -c fix/outside
commit c
expect refused "work in a worktree" fix/outside
git push -q --no-verify origin fix/outside:main
git tag -a v2 -m v2
expect accepted CHECKED v2
git switch -q --detach HEAD~1
expect refused "check out the commit" v2:refs/tags/v3
cd .worktrees/one
expect refused "rebase onto" feat/one
expect accepted deleted --delete feat/one

echo "${passed} pre-push cases passed"
