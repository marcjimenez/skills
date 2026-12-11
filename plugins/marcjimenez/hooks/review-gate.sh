#!/usr/bin/env bash
# PreToolUse gate: refuse `git push` / `gh pr create` until /marcjimenez:code-review has recorded a
# review of the pushed branch's current diff. Fails open: any error other than a deliberate block exits
# non-2, which Claude Code treats as non-blocking, so a broken gate never freezes pushes everywhere.
#
#   review-gate.sh                        hook mode, reads the PreToolUse JSON on stdin
#   review-gate.sh --patch-id BASE [REV]  prints the id code-review records, so both sides share one formula
#   review-gate.sh --is-reviewed          exit 0 when HEAD in the current directory has nothing unreviewed
set -u

# The base a branch is diffed against when no review names one: whatever origin/HEAD points at, else
# main or master. origin/HEAD is often unset (a remote added by hand, a clone of an empty repo), and an
# empty answer here would fail the gate open on every push.
default_base() {
  local b; b="$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)"
  [ -n "$b" ] && { printf '%s' "${b#origin/}"; return; }
  for b in main master; do
    git rev-parse -q --verify "origin/$b^{commit}" >/dev/null && { printf '%s' "$b"; return; }
  done
  printf main
}

# Rebases and amends change the SHA but not the change, so the review is keyed on the patch-id of the
# whole branch diff. --verbatim, not --stable: stable ignores whitespace, and a re-indented Python or
# YAML line changes behaviour. origin/BASE first: a worktree's local BASE is often stale, and a stale merge-base
# would pull upstream commits into the diff and change the id. A base that resolves nowhere returns 1.
patch_id() {
  local base="$1" rev="${2:-HEAD}" ref mb
  for ref in "origin/$base" "$base" "origin/$(default_base)"; do
    git rev-parse -q --verify "$ref^{commit}" >/dev/null && break
    ref=""
  done
  [ -n "$ref" ] || return 1
  mb="$(git merge-base "$ref" "$rev" 2>/dev/null)" || return 1
  git diff "$mb" "$rev" | git patch-id --verbatim | cut -d" " -f1
}

if [ "${1:-}" = "--patch-id" ]; then patch_id "${2:-main}" "${3:-HEAD}"; exit; fi

command -v jq >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1 || exit 0

check_only=""
if [ "${1:-}" = "--is-reviewed" ]; then
  check_only=1
  targets="$PWD	HEAD	"
else

# One line per thing being published: DIR<TAB>SOURCE<TAB>DEST, or DIR<TAB>!<TAB>REASON for a publish the
# gate cannot read with certainty. The gate allows only the forms it understands. Anything else (a push
# after a commit or checkout in the same call, a heredoc, a pattern refspec) is blocked with a request to
# push in a separate call, because the hook runs before the command does and would judge a stale HEAD.
targets="$(python3 -I -c '
import json, os, re, shlex, sys
d = json.load(sys.stdin)
cmd, here = (d.get("tool_input") or {}).get("command") or "", d.get("cwd") or os.getcwd()
if not re.search(r"\bgit\b.*\bpush\b|\bgh\b.*\bpr\s+create\b", cmd, re.S):
    sys.exit(0)
def unsure(why):
    print(f"{here}\t!\t{why}"); sys.exit(0)
found = 0
if "<<" in cmd:
    # Claude Code opens PRs with --body "$(cat <<EOF ...)" by default, so a heredoc next to gh pr create
    # alone is read as opening a PR from HEAD. Next to a git push it hides what the push would publish.
    if not re.search(r"\bgit\b[^\n]*\bpush\b", cmd):
        print(f"{here}\tHEAD\t"); sys.exit(0)
    unsure("a heredoc shares the command with the push")
segs = []
for line in cmd.split("\n"):
    lex = shlex.shlex(line, posix=True, punctuation_chars=";&|()")
    lex.whitespace_split = True
    try:
        toks = list(lex)
    except ValueError:
        unsure("the command could not be parsed")
    cur = []
    for t in toks:
        if t and set(t) <= set(";&|()"):
            segs.append(cur); cur = []
        else:
            cur.append(t)
    segs.append(cur)
takes_value = {"-C", "-c", "--git-dir", "--work-tree", "--namespace"}
push_value = {"-o", "--push-option", "--repo", "--receive-pack", "--exec"}
wrappers = {"env", "command", "sudo", "time", "nohup", "exec"}
moves_refs = {"commit", "merge", "rebase", "pull", "reset", "checkout", "switch", "cherry-pick",
              "revert", "am", "stash", "branch", "tag", "update-ref", "worktree"}
moved = None
for s in segs:
    while s and ("=" in s[0] and s[0].split("=", 1)[0].isidentifier() or os.path.basename(s[0]) in wrappers):
        s = s[1:]
    if not s:
        continue
    prog = os.path.basename(s[0])
    if prog == "cd" and len(s) > 1:
        here = os.path.join(here, os.path.expanduser(s[1]))
    elif prog == "gh":
        k = 1
        while k < len(s) and s[k].startswith("-"):
            k += 2 if s[k] in ("-R", "--repo", "--hostname") else 1
        if s[k:k + 2] == ["pr", "create"]:
            if moved:
                unsure(f"git {moved} runs before the PR is opened")
            rest = s[k + 2:]
            head = next((rest[n + 1] for n, a in enumerate(rest[:-1]) if a in ("-H", "--head")), "HEAD")
            print(f"{here}\t{head}\t"); found += 1
    elif prog == "git":
        i, where, pd = 1, here, ""
        while i < len(s) and s[i].startswith("-"):
            if s[i] == "-C" and i + 1 < len(s):
                where = os.path.join(where, os.path.expanduser(s[i + 1]))
            if s[i] == "-c" and i + 1 < len(s) and s[i + 1].startswith("push.default="):
                pd = s[i + 1].split("=", 1)[1]
            i += 2 if s[i] in takes_value else 1
        if i >= len(s):
            continue
        if s[i] in moves_refs:
            # git branch and git tag only list unless given a name or a mutating flag.
            listing = s[i] in ("branch", "tag") and all(
                a.startswith("-") and a not in ("-d", "-D", "-m", "-M", "-f", "-c", "-C", "--delete", "--force")
                for a in s[i + 1:])
            moved = moved or (None if listing else s[i])
            continue
        if s[i] != "push":
            continue
        if moved:
            unsure(f"git {moved} runs before the push")
        flags, pos, j = [], [], i + 1
        while j < len(s):
            a = s[j]
            if a.startswith("-"):
                flags.append(a.split("=", 1)[0]); j += 2 if a in push_value else 1
            else:
                pos.append(a); j += 1
        if "--delete" in flags or "-d" in flags:
            continue
        refspecs = pos if "--repo" in flags else pos[1:]
        found += 1
        if "--all" in flags or "--mirror" in flags or "--branches" in flags:
            print(f"{where}\t--all\t")
        elif not refspecs and "--tags" not in flags:
            print(f"{where}\t--implicit\t{pd}")
        for r in refspecs:
            if "*" in r or r.lstrip("+") == ":":
                unsure(f"the refspec {r} can publish branches the gate cannot list")
            src, _, dst = r.lstrip("+").partition(":")
            src = "HEAD" if src == "@" else src
            if src:
                print(f"{where}\t{src}\t{dst}")
# The text says push but no command word did: if/then, { }, bash -c, eval, timeout and backticks all hide
# the real command from a first-word reader, so a publish the loop never saw is not a pass.
pub = re.compile(r"\bgit\b.*\bpush\b|\bgh\b.*\bpr\s+create\b", re.S)
def hidden(seg):
    words = [w for w in seg if not w.startswith("-")]
    as_words = ("git" in words and "push" in words[words.index("git"):]) or \
               ("gh" in words and "create" in words[words.index("gh"):])
    as_script = seg and os.path.basename(seg[0]) in ("bash", "sh", "zsh", "eval") and pub.search(" ".join(seg[1:]))
    return as_words or as_script
subshells = [m.group(1) or m.group(2) for m in re.finditer(r"\$\(([^)]*)\)|`([^`]*)`", cmd)]
if not found and (any(hidden(x) for x in segs) or any(pub.search(x) for x in subshells)):
    unsure("the push sits inside a construct the gate does not read")
' <<<"$(cat)")" || exit 0
fi
[ -n "$targets" ] || exit 0

first_dir="$(printf '%s\n' "$targets" | head -1 | cut -f1)"
cd -- "$first_dir" 2>/dev/null || exit 0
git rev-parse --git-dir >/dev/null 2>&1 || exit 0
git remote get-url origin >/dev/null 2>&1 || exit 0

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

RUNS="$CONFIG_HOME/repos/$REPO_KEY/runs"

reviewed() { # SOURCE DEST: succeeds when the review gate has nothing against publishing SOURCE to DEST
  local src="$1" dst="${2#refs/heads/}" name="" commit pid base f
  case "$dst" in refs/*) return 0 ;; esac   # tags, notes and other non-branch refs carry no branch diff
  if [ "$src" = "HEAD" ]; then
    name="$(git symbolic-ref -q --short HEAD)"
  elif git rev-parse -q --verify "refs/heads/${src#refs/heads/}" >/dev/null; then
    name="${src#refs/heads/}"
  elif [ -z "$dst" ] && git rev-parse -q --verify "refs/tags/${src#refs/tags/}" >/dev/null; then
    return 0                                # a tag pushed as a tag
  fi
  # The review is recorded under the local branch it was run on, so the source names it; the destination
  # stands in only when there is no local branch (detached HEAD, a tag or SHA pushed to a branch).
  name="${name:-$dst}"
  commit="$(git rev-parse -q --verify "$src^{commit}")" || return 0
  pid="$(patch_id "$(default_base)" "$commit")" || return 0   # no resolvable base: fail open
  [ -n "$pid" ] || return 0                                   # identical to the base: nothing to review
  [ -n "$name" ] || return 1
  for f in "$RUNS"/*/review.md; do
    [ -f "$f" ] && grep -Fqx "branch: $name" "$f" || continue
    base="$(sed -n 's/^base: //p' "$f" | head -1)"
    pid="$(patch_id "${base:-$(default_base)}" "$commit")" || continue
    grep -Fqx "patch_id: $pid" "$f" && return 0
  done
  return 1
}

all_branches() { git for-each-ref --format='%(refname:short)' refs/heads; }

unreviewed="" unsure=""
while IFS=$'\t' read -r dir src dst; do
  [ "$dir" = "$first_dir" ] || continue
  case "$src" in
    "!") unsure="$dst"; continue ;;
    --all) for b in $(all_branches); do reviewed "$b" "" || unreviewed="$unreviewed $b"; done; continue ;;
    --implicit)
      # With no refspec, push.default decides what goes out. matching, or any configured push refspec,
      # can publish more than HEAD, so those are checked as a push of every branch.
      pd="${dst:-$(git config --get push.default || echo simple)}"
      if [ "$pd" = "matching" ] || git config --get-regexp '^remote\..*\.push$' >/dev/null; then
        for b in $(all_branches); do reviewed "$b" "" || unreviewed="$unreviewed $b"; done
        continue
      fi
      src="HEAD" dst="" ;;
  esac
  [ "$src" = "HEAD" ] && label="$(git symbolic-ref -q --short HEAD || echo 'detached HEAD')" || label="$src"
  reviewed "$src" "$dst" || unreviewed="$unreviewed ${label}"
done <<<"$targets"

if [ -n "$check_only" ]; then [ -z "$unreviewed" ]; exit; fi

if [ -n "$unsure" ]; then
  cat >&2 <<MSG
Blocked: $unsure, so this gate cannot tell what would be published. Run the other steps in their own
Bash call first, then push with a plain command on its own, such as: git push -u origin HEAD
MSG
  exit 2
fi
[ -n "$unreviewed" ] || exit 0

cat >&2 <<MSG
Blocked: no code review is recorded for the current diff of:$unreviewed
Run /marcjimenez:code-review on it now, without asking, then retry this command. It writes branch, base
and patch_id into $RUNS/<slug>/review.md. For a push that genuinely needs no review, write those three
lines yourself (patch_id from: review-gate.sh --patch-id <base>) plus 'review: waived <reason>'.
MSG
exit 2
