#!/usr/bin/env bash
# Drives hooks/review-gate.sh through the cases it exists to decide, in throwaway repos with an isolated
# config home, so it never reads or writes the real cache. Run from the repo root.
set -euo pipefail
GATE="$PWD/plugins/marcjimenez/hooks/review-gate.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export XDG_CONFIG_HOME="$T/config"
fail=0

git init -q --bare --initial-branch=main "$T/origin.git"
git clone -q "$T/origin.git" "$T/sp ace" 2>/dev/null
R="$T/sp ace"
cd "$R"
git config user.email t@t; git config user.name t
echo a > a.txt; git add a.txt; git commit -qm init; git push -q origin HEAD:main 2>/dev/null
git fetch -q origin
git checkout -qb feat/x
printf 'if x:\n    b()\n' > SKILL.md; git add SKILL.md; git commit -qm "skill only"

run() { # name expected(0|2) command [cwd]
  local out rc
  out="$(jq -n --arg c "$3" --arg d "${4:-$R}" '{tool_input:{command:$c},cwd:$d}')"
  set +e; printf '%s' "$out" | bash "$GATE" 2>/dev/null; rc=$?; set -e
  if [ "$rc" = "$2" ]; then echo "  ok   $1 ($rc)"; else echo "  FAIL $1: expected $2, got $rc"; fail=1; fi
}
record() { # branch base  -> writes a review of the current HEAD under runs/<branch>
  local d="$RUNS/${1//\//-}"; mkdir -p "$d"
  printf 'branch: %s\nbase: %s\npatch_id: %s\n' "$1" "$2" "$(bash "$GATE" --patch-id main)" > "$d/review.md"
}

KEY="$(sed -n '/^# One cache per REPOSITORY/,/not in a git repository/p' "$GATE" > "$T/key.sh" \
  && bash -c ". '$T/key.sh'; printf %s \"\$REPO_KEY\"")"
RUNS="$XDG_CONFIG_HOME/marcjimenez/repos/$KEY/runs"; mkdir -p "$RUNS"

run "no origin/HEAD set, no review" 2 "git push -u origin HEAD"
git remote set-head origin main >/dev/null
run "SKILL.md-only change, no review" 2 "git push -u origin HEAD"
run "cd \"path with space\" && git push" 2 "cd \"$R\" && git push" "/"
run "git -C \"path with space\" push" 2 "git -C \"$R\" push" "/"
run "git -c k=v push" 2 "git -c push.default=current push"
run "git --no-pager push" 2 "git --no-pager push"
run "gh pr create, no review" 2 "gh pr create --fill"
run "tags push chained to gh pr create" 2 "git push origin --tags && gh pr create --fill"
run "unrelated command" 0 "git status"
run "tags-only push" 0 "git push origin --tags"
run "delete push" 0 "git push origin :old"
run "unparseable push is still checked" 2 "git push 'unterminated"

record feat/x main
run "reviewed" 0 "git push -u origin HEAD"
run "reviewed, explicit refspec" 0 "git push origin feat/x:feat/x"

run "@ as the source of a reviewed branch" 0 "git push origin @"
run "reviewed branch pushed under another name" 0 "git push origin feat/x:release"
run "commit then push in one call, HEAD reviewed" 2 "git commit -am wip && git push origin HEAD"
run "checkout then push in one call" 2 "git checkout feat/x && git push"
run "read-only git branch before push" 0 "git branch --show-current && git push"
run "PR body from a heredoc, branch reviewed" 0 "$(printf 'gh pr create --title t --body "$(cat <<%sEOF%s\nbody\nEOF\n)"' "'" "'")"
run "push inside if/then" 2 "if true; then git push origin HEAD; fi"
run "push inside bash -c" 2 "bash -c 'git push origin HEAD'"
run "push behind timeout" 2 "timeout 60 git push origin HEAD"
run "push in backticks" 2 "echo \`git push origin HEAD\`"
run "grep for the words git push" 0 "grep -rn 'git push' docs/ && echo \"\$(date)\""
run "push sharing a command with a heredoc" 2 "$(printf 'git commit --allow-empty -F - <<%sEOF%s\nit%ss done\nEOF\ngit push' "'" "'" "'")"

git checkout -qb feat/y; echo y > y.txt; git add y.txt; git commit -qm y; git checkout -q feat/x
run "other unreviewed branch pushed from a reviewed one" 2 "git push origin feat/y"
run "--all with one unreviewed branch" 2 "git push --all origin"
run "push on its own line after another command" 2 "$(printf 'git add b\ngit push origin feat/y')"
run "env git push, unreviewed branch" 2 "env git push origin feat/y"
run "comment line, then push" 2 "$(printf '# publish branch\ngit push origin feat/y')"
run "trailing comment, then push" 2 "$(printf 'git status # inspect\ngit push origin feat/y')"
run "--repo puts the refspec first" 2 "git push --repo origin feat/y"
run "--repo= puts the refspec first" 2 "git push --repo=origin feat/y"
run "push.default=matching, another branch unreviewed" 2 "git -c push.default=matching push origin"
run "pattern refspec" 2 "git push origin 'refs/heads/*:refs/heads/*'"
run "matching refspec" 2 "git push origin :"
git tag v1 feat/y
run "tag pushed to a branch" 2 "git push origin v1:refs/heads/release"
git checkout -q feat/y
run "heredoc commit then push, no review" 2 "$(printf 'git commit --allow-empty -F - <<%sEOF%s\nit%ss done\nEOF\ngit push' "'" "'" "'")"
run "gh -R o/r pr create, no review" 2 "gh -R o/r pr create --fill"
git checkout -q feat/x
git checkout -q --detach feat/y
run "detached HEAD pushed to a branch, no review" 2 "git push origin HEAD:refs/heads/feat/y"
git checkout -q feat/x

git -C "$T" clone -q -b main "$T/origin.git" up 2>/dev/null
(cd "$T/up" && git config user.email t@t && git config user.name t && echo u > u.txt && git add u.txt \
  && git commit -qm upstream && git push -q origin HEAD:main 2>/dev/null)
git fetch -q origin && git rebase -q origin/main
run "rebased after review" 0 "git push -u origin HEAD"
git commit -q --amend -m "reworded"
run "amended after review" 0 "git push -u origin HEAD"

printf 'if x:\nb()\n' > SKILL.md; git commit -qam "re-indent changes behaviour"
run "whitespace-only change after review" 2 "git push"
record feat/x main
run "fix delta reviewed, then push" 0 "git push"

sed -i.bak 's/^base: main$/base: master/' "$RUNS/feat-x/review.md" && rm -f "$RUNS/feat-x/review.md.bak"
run "review names a base that does not exist" 0 "git push"

git checkout -qb empty origin/main
run "branch with no diff, no review" 0 "git push -u origin empty"

git checkout -qb fix/typo origin/main; echo t > t.txt; git add t.txt; git commit -qm t
mkdir -p "$RUNS/old"; printf 'branch: fix/typo\nbase: main\nreview: waived months ago\npatch_id: 0000\n' > "$RUNS/old/review.md"
run "stale waiver on a reused branch name" 2 "git push -u origin fix/typo"
record fix/typo main; printf 'review: waived typo only\n' >> "$RUNS/fix-typo/review.md"
run "waiver carrying the current patch_id" 0 "git push -u origin fix/typo"

# The Stop hook: asks once per state of unreviewed changes, never when nothing is unreviewed.
REMIND="$(dirname "$GATE")/review-reminder.sh"
export TMPDIR="$T/tmp"; mkdir -p "$TMPDIR"
stop() { # name expect(ask|quiet) [stop_hook_active]
  local out got
  out="$(jq -n --arg d "$R" --argjson a "${3:-false}" '{session_id:"s1",cwd:$d,stop_hook_active:$a}' | bash "$REMIND")"
  printf '%s' "$out" | grep -q '"decision": "block"' && got=ask || got=quiet
  if [ "$got" = "$2" ]; then echo "  ok   stop: $1 ($got)"; else echo "  FAIL stop: $1: expected $2, got $got"; fail=1; fi
}
stop "reviewed branch, clean tree" quiet
echo notes > notes.txt
stop "untracked file only" quiet
rm -f notes.txt
echo edit >> t.txt
stop "uncommitted edit after review" ask
stop "same commit again" quiet
echo more >> t.txt
stop "another edit, same commit" quiet
git checkout -q -- t.txt; git checkout -qb feat/z; echo z > z.txt; git add z.txt; git commit -qm z
stop "already continuing from a stop hook" quiet true
stop "new unreviewed commit" ask

git remote remove origin
run "no origin remote" 0 "git push"

[ "$fail" -eq 0 ] && echo "GATE OK" || { echo "GATE FAILED"; exit 1; }
