#!/usr/bin/env bash
# SessionStart hook: tells the user about MCP servers still running after what launched them ended.
# Reads only. Prints nothing when there are none, or when unswap-cli or jq is missing or fails.
# Core decides what is orphaned (its evidence codes). Left out: tools the user protected, and servers that may still
# be in use, because something in their process tree is seen listening on a port or serving a client. Unswap does not
# read the sockets of children outside its rules (a browser, say); Core checks again before any cleanup.
# A name that is not a plain package name (a URL or path can hold a token or a home folder) is never shown.

unswap-cli scan --json --all --interval 0.1 2>/dev/null | jq -c '
  .processes as $all
  | def tree: . as $p | $p, ($all[] | select(.ppid == $p.pid) | tree);
  [ $all[]
    | select(.tool == "mcp" and .state != "protected" and any(.evidence[]; .code == "orphaned"))
    | select(all(.evidence[] | select(.code == "listeningServer" or .code == "clientConnections"); .idle))
    | [tree]
    | select(all(.[]; .listen == [] and .inbound == 0))
    | { name: (.[0].detail // "" | if test("^(@[\\w.-]+/)?[\\w.-]+(@[\\w.-]+)?$") then .[:60] else "unnamed" end),
        bytes: (map(.footprint) | add) }
  ]
  | select(length > 0)
  | (map(.name) | unique) as $names
  | { systemMessage: (
      "Unswap: \(length) MCP server"
      + (if length == 1 then " is still running after the app or session that launched it ended"
         else "s are still running after the apps or sessions that launched them ended" end)
      + " (\(map(.bytes) | add / 1048576 | round) MB): \($names[:3] | join(", "))"
      + (if ($names | length) > 3 then " and \(($names | length) - 3) more" else "" end)
      + ". Ask Claude for a review, or open Unswap."
    ) }
' 2>/dev/null
exit 0
