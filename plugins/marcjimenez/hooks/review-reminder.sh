#!/usr/bin/env bash
# Stop hook: when a turn is about to end with code changes on the branch that no review covers, have the
# agent ask whether to run /marcjimenez:code-review, once per commit. The push gate would
# force the review anyway, but only at push time; this asks while the work is still in front of the user.
set -u
command -v jq >/dev/null 2>&1 || exit 0
input="$(cat)"
[ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false')" = "true" ] && exit 0
cd -- "$(printf '%s' "$input" | jq -r '.cwd // empty')" 2>/dev/null || exit 0
git rev-parse --git-dir >/dev/null 2>&1 || exit 0
git remote get-url origin >/dev/null 2>&1 || exit 0

# Committed work is the gate's question. Uncommitted edits to tracked files count too, because a review is
# recorded against commits; untracked files do not, since scratch notes and plans sit in many trees.
gate="$(dirname "$0")/review-gate.sh"
if git diff --quiet HEAD 2>/dev/null && bash "$gate" --is-reviewed </dev/null; then exit 0; fi

# Ask once per commit in this checkout, across sessions. Keying on the edits themselves would ask again at
# the end of every turn that touched a file; a "no" now holds until the next commit lands.
state="$(printf '%s\n%s' "$(git rev-parse --absolute-git-dir)" "$(git rev-parse HEAD 2>/dev/null)" | { shasum 2>/dev/null || sha1sum; } | cut -c1-16)"
mark="${TMPDIR:-/tmp}/marcjimenez-review-asked/$state"
[ -e "$mark" ] && exit 0
mkdir -p "$(dirname "$mark")" && : > "$mark"

jq -n '{decision: "block", reason: "This branch has code changes that no code review covers yet. Before ending the turn, ask the user in one short line whether to run /marcjimenez:code-review on them now. Do not run it unasked, and if they say no, leave it."}'
