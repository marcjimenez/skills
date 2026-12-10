#!/usr/bin/env bash
# PostToolUse on `gh pr create`: once a PR really exists, hand the agent the post-PR loop, so a PR opened
# outside /marcjimenez:implement gets it too. Silent unless the output carries a pull request URL.
command -v jq >/dev/null 2>&1 || exit 0
url="$(jq -r '.tool_response | tostring' | grep -oE 'https://github\.com/[^/[:space:]"]+/[^/[:space:]"]+/pull/[0-9]+' | head -1)"
[ -n "$url" ] || exit 0
jq -n --arg u "$url" '{hookSpecificOutput:{hookEventName:"PostToolUse",additionalContext:
  ("PR opened: " + $u + ". Run the post-PR loop now without asking: invoke /marcjimenez:resolve-code-review on it in loop mode (its reference/PR-LOOP.md). Announce merges, prod deploys and prompt or dataset pushes in one line; never do them silently.")}}'
