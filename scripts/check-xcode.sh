#!/usr/bin/env bash
# Fails unless the active Xcode is the pinned one. Used by scripts/check.sh and release.yaml.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
expected="$(tr -d '[:space:]' < "${ROOT_DIR}/.xcode-version")"
actual="$(xcodebuild -version | awk '/^Xcode / {print $2}')"
if [[ "${actual}" != "${expected}" ]]; then
  echo "error: expected Xcode ${expected}, got ${actual}" >&2
  exit 1
fi
