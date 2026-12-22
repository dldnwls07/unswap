#!/usr/bin/env bash
# Runs hooks/leftovers.sh against a stand-in unswap-cli.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# Answers only with --all: without it, children of other tools are missing and a server in use looks quiet.
printf '#!/bin/sh\ncase "$*" in *--all*) cat "$SCAN";; esac\n' > "$tmp/unswap-cli"
chmod +x "$tmp/unswap-cli"
export SCAN="$tmp/scan.json"

# check <name> <expected message, empty for silence> <processes>
check() {
  echo "{\"processes\":[$3]}" > "$SCAN"
  local output actual=""
  output="$(PATH="$tmp:$PATH" bash hooks/leftovers.sh)"
  [ -z "$output" ] || actual="$(jq -r .systemMessage <<< "$output")"
  if [ "$actual" != "$2" ]; then
    printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$actual"
    exit 1
  fi
  echo "ok   $1"
}

# proc <pid> <ppid> <tool> <detail> <MB> [listening ports] ; a ppid of 1 on an MCP server makes it orphaned.
proc() {
  local evidence='{"code":"cpuRate","idle":true}' ports="${6:-}" quiet=true
  [ -z "$ports" ] || quiet=false
  if [ "$3" = mcp ] && [ "$2" = 1 ]; then
    evidence+=",{\"code\":\"orphaned\",\"idle\":true},{\"code\":\"listeningServer\",\"idle\":$quiet}"
    evidence+=",{\"code\":\"clientConnections\",\"idle\":true}"
  fi
  printf '{"pid":%s,"ppid":%s,"tool":"%s","detail":"%s","exe":"node","footprint":%s,' "$1" "$2" "$3" "$4" "$(($5 * 1048576))"
  printf '"listen":[%s],"inbound":0,"evidence":[%s]}' "$ports" "$evidence"
}

tail=". Ask Claude for a review, or open Unswap."
check "nothing running" "" ""
check "server in use" "" "$(proc 10 9 mcp a-mcp 50)"
check "orphan of another tool" "" "$(proc 10 1 node dev-server 50)"
check "one orphan with its children" \
  "Unswap: 1 MCP server is still running after the app or session that launched it ended (80 MB): a-mcp$tail" \
  "$(proc 10 1 mcp a-mcp 50),$(proc 11 10 mcp a-mcp 20),$(proc 12 11 chrome x 10)"
check "names are cut at three" \
  "Unswap: 4 MCP servers are still running after the apps or sessions that launched them ended (100 MB): a, b, c and 1 more$tail" \
  "$(proc 10 1 mcp a 25),$(proc 11 1 mcp b 25),$(proc 12 1 mcp c 25),$(proc 13 1 mcp d 25)"
check "listening server may have clients" "" "$(proc 10 1 mcp a-mcp 50 3000)"
check "listening child may have clients" "" "$(proc 10 1 mcp a-mcp 50),$(proc 11 10 mcp a-mcp 20 3000)"
check "unreadable sockets may hide clients" "" \
  "$(proc 10 1 mcp a-mcp 50 | sed 's/"clientConnections","idle":true/"clientConnections","idle":false/')"
unnamed="Unswap: 1 MCP server is still running after the app or session that launched it ended (50 MB): unnamed$tail"
check "a token in a URL is not shown" "$unnamed" "$(proc 10 1 mcp git+https://ghp_secret@github.com/org/x-mcp 50)"
check "a path is not shown" "$unnamed" "$(proc 10 1 mcp /Users/someone/client/mcp-server 50)"
check "a scoped package is shown" "${unnamed/unnamed/@playwright/mcp@latest}" "$(proc 10 1 mcp @playwright/mcp@latest 50)"
check "a protected tool stays quiet" "" "$(proc 10 1 mcp a-mcp 50 | sed 's/^{/{"state":"protected",/')"
check "broken output" "" "{"

# Without unswap-cli: only what the script itself needs is on PATH.
mkdir "$tmp/bare"
ln -s "$(command -v jq)" "$tmp/bare/jq"
[ -z "$(PATH="$tmp/bare" "$BASH" hooks/leftovers.sh 2>&1)" ] || { echo "FAIL missing unswap-cli"; exit 1; }
echo "ok   missing unswap-cli"
