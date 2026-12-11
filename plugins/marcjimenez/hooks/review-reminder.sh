#!/usr/bin/env bash
# Stop hook: when a turn is about to end with code changes on the branch that no review covers, have the
# agent ask whether to run /marcjimenez:code-review, once per state of the changes. The push gate would
# force the review anyway, but only at push time; this asks while the work is still in front of the user.
set -u
command -v jq >/dev/null 2>&1 || exit 0
input="$(cat)"
[ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false')" = "true" ] && exit 0
session="$(printf '%s' "$input" | jq -r '.session_id // "none"')"
cd -- "$(printf '%s' "$input" | jq -r '.cwd // empty')" 2>/dev/null || exit 0
git rev-parse --git-dir >/dev/null 2>&1 || exit 0
git remote get-url origin >/dev/null 2>&1 || exit 0

# Committed work is the gate's question; uncommitted edits and new files are always unreviewed, because
# a review is recorded against commits.
dirty="$(git diff HEAD 2>/dev/null; git ls-files --others --exclude-standard 2>/dev/null | grep -v '^\.')"
gate="$(dirname "$0")/review-gate.sh"
if [ -z "$dirty" ] && bash "$gate" --is-reviewed </dev/null; then exit 0; fi

# Ask once per session for each state of the changes; a "no" holds until the code changes again.
state="$(printf '%s\n%s' "$(git rev-parse HEAD 2>/dev/null)" "$dirty" | { shasum 2>/dev/null || sha1sum; } | cut -c1-16)"
mark="${TMPDIR:-/tmp}/marcjimenez-review-asked/$session-$state"
[ -e "$mark" ] && exit 0
mkdir -p "$(dirname "$mark")" && : > "$mark"

jq -n '{decision: "block", reason: "This branch has code changes that no code review covers yet. Before ending the turn, ask the user in one short line whether to run /marcjimenez:code-review on them now. Do not run it unasked, and if they say no, leave it."}'
