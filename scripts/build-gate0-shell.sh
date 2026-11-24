#!/bin/bash
set -euo pipefail

if [[ $# -ne 1 || ! "$1" =~ ^[1-9][0-9]{0,3}$ ]]; then
    echo "Usage: $0 <build number from 1 to 9999>" >&2
    exit 64
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
expected="$(tr -d '[:space:]' < "$root/.xcode-version")"
actual="$(xcodebuild -version | awk '/^Xcode / {print $2}')"
if [[ "$expected" != "$actual" ]]; then
    echo "Expected Xcode $expected, found $actual" >&2
    exit 1
fi

source_dir="$root/App/Gate0Shell"
out="$(mktemp -d "${TMPDIR:-/tmp}/unswap-gate0.XXXXXXXX")"
app="$out/Unswap Gate 0.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "$source_dir/Info.plist" "$contents/Info.plist"
plutil -replace CFBundleVersion -string "$1" "$contents/Info.plist"

cd "$root/Packages/UnswapKit"
xcrun swiftc -parse-as-library -swift-version 6 -default-isolation MainActor \
    -warnings-as-errors -target arm64-apple-macos15.0 \
    -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
    "$source_dir/Gate0ShellApp.swift" -o "$contents/MacOS/UnswapGate0"
xcrun xcstringstool compile "$source_dir/Localizable.xcstrings" --output-directory "$contents/Resources"

codesign --sign - --options runtime --timestamp=none "$app"
codesign --verify --strict "$app"
"$contents/MacOS/UnswapGate0" --check-probe

archive="Unswap-Gate0-$1-arm64.zip"
ditto -c -k --keepParent "$app" "$out/$archive"
cd "$out"
shasum -a 256 "$archive" > "$archive.sha256"
echo "$out"
