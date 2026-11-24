#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="${ROOT_DIR}/.swiftlint-version"
INSTALL_DIR="${ROOT_DIR}/.tools/bin"
BIN_PATH="${INSTALL_DIR}/swiftlint"

if [[ ! -f "${VERSION_FILE}" ]]; then
  echo "error: missing ${VERSION_FILE}" >&2
  exit 1
fi

VERSION="$(tr -d '[:space:]' < "${VERSION_FILE}")"
if [[ "${VERSION}" != "0.65.1" ]]; then
  echo "error: unsupported .swiftlint-version '${VERSION}'; update pinned SHA-256 sums in scripts/install-swiftlint.sh" >&2
  exit 1
fi

if [[ -x "${BIN_PATH}" ]]; then
  INSTALLED_VERSION="$("${BIN_PATH}" version 2>/dev/null || true)"
  if [[ "${INSTALLED_VERSION}" == "${VERSION}" ]]; then
    exit 0
  fi
fi

OS="$(uname -s)"
ARCH="$(uname -m)"

case "${OS}:${ARCH}" in
  Darwin:*)
    ASSET="portable_swiftlint.zip"
    EXPECTED_SHA256="c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0"
    ;;
  Linux:x86_64|Linux:amd64)
    ASSET="swiftlint_linux_amd64.zip"
    EXPECTED_SHA256="caeed6f4a679c35539ffaf124f6c4ab4a8416917f7d8796279dc52b74026059d"
    ;;
  Linux:aarch64|Linux:arm64)
    ASSET="swiftlint_linux_arm64.zip"
    EXPECTED_SHA256="9ffa52f478e6d8eb485d37d14715ffac90abc81c58f3370d598bf75be05605f8"
    ;;
  *)
    echo "error: unsupported platform ${OS}/${ARCH}" >&2
    exit 1
    ;;
esac

URL="https://github.com/realm/SwiftLint/releases/download/${VERSION}/${ASSET}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

ARCHIVE_PATH="${TMP_DIR}/${ASSET}"
echo "Downloading SwiftLint ${VERSION} (${ASSET})..."
curl -fsSL --retry 3 --retry-delay 2 -o "${ARCHIVE_PATH}" "${URL}"

if command -v shasum >/dev/null 2>&1; then
  ACTUAL_SHA256="$(shasum -a 256 "${ARCHIVE_PATH}" | awk '{print $1}')"
elif command -v sha256sum >/dev/null 2>&1; then
  ACTUAL_SHA256="$(sha256sum "${ARCHIVE_PATH}" | awk '{print $1}')"
else
  echo "error: neither shasum nor sha256sum is available" >&2
  exit 1
fi

if [[ "${ACTUAL_SHA256}" != "${EXPECTED_SHA256}" ]]; then
  echo "error: SHA-256 mismatch for ${ASSET}" >&2
  echo "  expected: ${EXPECTED_SHA256}" >&2
  echo "  actual:   ${ACTUAL_SHA256}" >&2
  exit 1
fi

mkdir -p "${INSTALL_DIR}"
unzip -q -o "${ARCHIVE_PATH}" -d "${TMP_DIR}/unpack"

if [[ "${OS}" == "Linux" && -f "${TMP_DIR}/unpack/swiftlint-static" ]]; then
  # Prefer standalone static binary on Linux CI runners without a full Swift runtime.
  cp "${TMP_DIR}/unpack/swiftlint" "${BIN_PATH}"
  chmod +x "${BIN_PATH}"
  if ! "${BIN_PATH}" version >/dev/null 2>&1; then
    cp "${TMP_DIR}/unpack/swiftlint-static" "${BIN_PATH}"
    chmod +x "${BIN_PATH}"
  fi
else
  cp "${TMP_DIR}/unpack/swiftlint" "${BIN_PATH}"
  chmod +x "${BIN_PATH}"
fi

echo "Installed SwiftLint $("${BIN_PATH}" version) to ${BIN_PATH}"
