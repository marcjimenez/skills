#!/usr/bin/env bash
# PreToolUse gate: refuse `git push` / `gh pr create` until /marcjimenez:code-review has recorded a
# review of this branch's current diff. Fails open: any error other than a deliberate block exits
# non-2, which Claude Code treats as non-blocking, so a broken gate never freezes pushes everywhere.
#
#   review-gate.sh                  hook mode, reads the PreToolUse JSON on stdin
#   review-gate.sh --patch-id BASE  prints the id code-review records, so both sides share one formula
set -u

# Rebases and amends change the SHA but not the change, so the review is keyed on the patch-id of the
# whole branch diff. origin/BASE first: a worktree's local BASE is often stale, and a stale merge-base
# would pull upstream commits into the diff and change the id.
patch_id() {
  local base="$1" ref mb
  ref="origin/$base"; git rev-parse -q --verify "$ref" >/dev/null || ref="$base"
  mb="$(git merge-base "$ref" HEAD 2>/dev/null)" || return 1
  git diff "$mb" HEAD | git patch-id --stable | cut -d" " -f1
}

if [ "${1:-}" = "--patch-id" ]; then patch_id "${2:-main}"; exit; fi

command -v jq >/dev/null 2>&1 || exit 0
input="$(cat)"
cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // ""')"
cwd="$(printf '%s' "$input" | jq -r '.cwd // ""')"

# The `if` filter is best-effort, so confirm this really is a push or a PR open.
printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:]])(git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+push|gh[[:space:]]+pr[[:space:]]+create)([[:space:]]|$)' || exit 0

# Where the command runs: `cd DIR && ...` and `git -C DIR push` both move it.
dir="$cwd"
d="$(printf '%s' "$cmd" | sed -nE 's/^[[:space:]]*cd[[:space:]]+([^;&|[:space:]]+)[[:space:]]*&&.*/\1/p')"
[ -z "$d" ] && d="$(printf '%s' "$cmd" | sed -nE 's/.*git[[:space:]]+-C[[:space:]]+([^;&|[:space:]]+)[[:space:]]+push.*/\1/p')"
if [ -n "$d" ]; then
  d="${d%\"}"; d="${d#\"}"; d="${d%\'}"; d="${d#\'}"; d="${d/#\~/$HOME}"
  case "$d" in /*) dir="$d" ;; *) dir="$cwd/$d" ;; esac
fi
cd -- "$dir" 2>/dev/null || exit 0
git rev-parse --git-dir >/dev/null 2>&1 || exit 0
git remote get-url origin >/dev/null 2>&1 || exit 0

# A tag or a delete carries no branch diff to review.
if printf '%s' "$cmd" | grep -qE 'git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+push'; then
  for arg in $(printf '%s' "$cmd" | sed -nE 's/.*[[:space:]]push([[:space:]].*)?$/\1/p' | sed -E 's/[;&|].*//'); do
    case "$arg" in
      --tags|--delete|-d) exit 0 ;;
      :*|refs/tags/*) exit 0 ;;
      -*) ;;
      *) git rev-parse -q --verify "refs/tags/$arg" >/dev/null && exit 0 ;;
    esac
  done
fi

branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || exit 0
[ "$branch" = "HEAD" ] && exit 0

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}/marcjimenez"
# One cache per REPOSITORY, keyed by the origin remote so every worktree and workspace share it.
# get-url, not `config --get`: only get-url expands an insteadOf rewrite. A remote that is a local,
# relative or Windows path is not a portable identity, so it falls through to the path below.
REMOTE="$(git remote get-url origin 2>/dev/null || true)"
case "$REMOTE" in *://*|*@*:*) ;; *) REMOTE="" ;; esac
# Lowercase FIRST, so an upper-case scheme or a .GIT suffix is stripped by the patterns below rather
# than surviving into the key. tr, not sed's \L: BSD sed does not implement it and emits a literal L.
# GitHub treats Owner/Repo and owner/repo as one repository, so this also stops them hashing to two.
REPO_KEY="$(printf '%s' "$REMOTE" | tr '[:upper:]' '[:lower:]' \
  | sed -E 's#/+$##; s#^[a-z+]+://##; s#^[^/@]*@##; s#^[^/:]+(:[0-9]+)?[:/]##; s#\.git$##; s#[/ ]#-#g')"
case "$REPO_KEY" in ""|.|..|-*|*:*|*\\*) REPO_KEY="" ;; esac
if [ -z "$REPO_KEY" ]; then
  # --git-common-dir is the MAIN checkout's git dir from inside a worktree, where --show-toplevel is
  # the worktree and would split the cache. --path-format=absolute (git 2.31+) also canonicalizes.
  G="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || git rev-parse --git-common-dir 2>/dev/null || true)"
  [ -n "$G" ] && G="$(cd -- "$G" 2>/dev/null && pwd -P)"
  # Only a normal checkout's common dir ends in /.git. A submodule's is .git/modules/<name> and a bare
  # repo's is the repo itself; for those the common dir IS the identity, so do not strip a parent.
  case "$G" in */.git) R="${G%/.git}" ;; *) R="$G" ;; esac
  [ -n "$R" ] && REPO_KEY="$(basename "$R" .git)-$(printf '%s' "$R" | { command -v shasum >/dev/null 2>&1 && shasum || sha1sum; } | cut -c1-8)"
fi
unset REMOTE G R   # scratch only; do not leak generic names back to the caller
[ -n "$REPO_KEY" ] || { echo "not in a git repository" >&2; exit 1; }

for f in "$CONFIG_HOME/repos/$REPO_KEY/runs/"*/review.md; do
  [ -f "$f" ] || continue
  grep -qx "branch: $branch" "$f" || continue
  grep -q '^review: waived ' "$f" && exit 0
  base="$(sed -n 's/^base: //p' "$f" | head -1)"
  pid="$(patch_id "${base:-main}")" || continue
  [ -z "$pid" ] && exit 0   # nothing differs from the base, so there is nothing to review
  grep -qx "patch_id: $pid" "$f" && exit 0
done

cat >&2 <<MSG
Blocked: no code review is recorded for branch '$branch' at its current diff.
Run /marcjimenez:code-review on this branch now, without asking, then retry this command. It writes
branch, base and patch_id into $CONFIG_HOME/repos/$REPO_KEY/runs/<slug>/review.md.
For a push that genuinely needs no review, add a line 'review: waived <reason>' to that file.
MSG
exit 2
