#!/usr/bin/env bash
# SessionStart hook: tells the user about MCP servers left behind by an app that closed.
# Reads only. Prints nothing when there are none, or when unswap-cli or jq is missing or fails.
# Core decides what is orphaned (its evidence codes); this only leaves out servers that may still be in use:
# anything in the server's process tree that listens on a port or has a client.
# A name that is not a plain package name (a URL or path can hold a token or a home folder) is never shown.

unswap-cli scan --json --all --interval 0.1 2>/dev/null | jq -c '
  .processes as $all
  | def tree: . as $p | $p, ($all[] | select(.ppid == $p.pid) | tree);
  [ $all[]
    | select(.tool == "mcp" and any(.evidence[]; .code == "orphaned"))
    | select(all(.evidence[] | select(.code == "listeningServer" or .code == "clientConnections"); .idle))
    | [tree]
    | select(all(.[]; .listen == [] and .inbound == 0))
    | { name: (.[0].detail // "" | if test("^(@[\\w.-]+/)?[\\w.-]+(@[\\w.-]+)?$") then .[:60] else "unnamed" end),
        bytes: (map(.footprint) | add) }
  ]
  | select(length > 0)
  | (map(.name) | unique) as $names
  | { systemMessage: (
      "Unswap: \(length) MCP server\(if length == 1 then " was" else "s were" end) left behind by an app that closed"
      + " (\(map(.bytes) | add / 1048576 | round) MB): \($names[:3] | join(", "))"
      + (if ($names | length) > 3 then " and \(($names | length) - 3) more" else "" end)
      + ". Ask Claude for a review, or open Unswap."
    ) }
' 2>/dev/null
exit 0
