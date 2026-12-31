#!/usr/bin/env bash
# Every check a change must pass. The pre-push hook runs it; there is no hosted CI for builds, tests or lint.
# Independent checks run side by side; full logs stay in .build/check-logs/ until the next run.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
LOG_DIR=.build/check-logs
rm -rf "${LOG_DIR}"
mkdir -p "${LOG_DIR}"

# Job control gives each check its own process group, so an interrupted run takes its builds down with it.
set -m
pids=()
stop_checks() {
  for pid in ${pids[@]+"${pids[@]}"}; do
    [[ -n "${pid}" ]] && kill -TERM -- "-${pid}" 2>/dev/null || true
  done
}
trap stop_checks EXIT
trap 'exit 130' INT TERM HUP

# Hosted workflows are for releasing and issue/PR housekeeping only.
check_workflows() {
  local file status=0
  for file in .github/workflows/*; do
    case "${file##*/}" in
      release.yaml | close-external-prs.yaml | issue-template.yaml) ;;
      *) echo "error: ${file} is not an allowed workflow; add checks to scripts/check.sh instead" >&2; status=1 ;;
    esac
  done
  return "${status}"
}

check_lint() {
  ./scripts/install-swiftlint.sh && ./.tools/bin/swiftlint lint --strict --quiet --config .swiftlint.yml
}

check_package() {
  swift build --package-path Packages/UnswapKit -Xswiftc -warnings-as-errors &&
    swift test --package-path Packages/UnswapKit -Xswiftc -warnings-as-errors
}

check_app() {
  ./scripts/check-xcode.sh &&
    xcodebuild -project Unswap.xcodeproj -scheme Unswap -configuration Debug \
      -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/check-derived \
      CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES build
}

CHECKS=(check_workflows check_lint check_package check_app ./scripts/test-leftovers-hook.sh ./scripts/test-pre-push.sh
  ./scripts/test-post-merge.sh)
for i in "${!CHECKS[@]}"; do
  "${CHECKS[$i]}" < /dev/null > "${LOG_DIR}/${CHECKS[$i]##*/}.log" 2>&1 &
  pids+=("$!")
done

failed=0
for i in "${!CHECKS[@]}"; do
  rc=0
  wait "${pids[$i]}" || rc=$?
  pids[$i]=""
  if [[ "${rc}" -eq 0 ]]; then
    echo "ok    ${CHECKS[$i]}"
  else
    failed=1
    echo "FAIL  ${CHECKS[$i]}"
    tail -n 60 "${LOG_DIR}/${CHECKS[$i]##*/}.log"
    echo "      full log: ${LOG_DIR}/${CHECKS[$i]##*/}.log"
  fi
done
exit "${failed}"
