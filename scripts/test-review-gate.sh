#!/usr/bin/env bash
# Drives hooks/review-gate.sh through the cases it exists to decide, in throwaway repos with an isolated
# config home, so it never reads or writes the real cache. Run from the repo root.
set -euo pipefail
GATE="$PWD/plugins/marcjimenez/hooks/review-gate.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export XDG_CONFIG_HOME="$T/config"
fail=0

git init -q --bare "$T/origin.git"
git clone -q "$T/origin.git" "$T/repo" 2>/dev/null
cd "$T/repo"
git config user.email t@t; git config user.name t
echo a > a.txt; git add a.txt; git commit -qm init; git push -q origin HEAD:main 2>/dev/null
git fetch -q origin
git checkout -qb feat/x
echo b > SKILL.md; git add SKILL.md; git commit -qm "skill only"

run() { # name expected(0|2) command [cwd]
  local out rc
  out="$(jq -n --arg c "$3" --arg d "${4:-$T/repo}" '{tool_input:{command:$c},cwd:$d}')"
  set +e; printf '%s' "$out" | bash "$GATE" 2>/dev/null; rc=$?; set -e
  if [ "$rc" = "$2" ]; then echo "  ok   $1 ($rc)"; else echo "  FAIL $1: expected $2, got $rc"; fail=1; fi
}

# The run dir code-review would use; the key comes from the same block the gate carries.
KEY="$(cd "$T/repo" && sed -n '/^# One cache per REPOSITORY/,/not in a git repository/p' "$GATE" > "$T/key.sh" \
  && CONFIG_HOME=x bash -c ". '$T/key.sh'; printf %s \"\$REPO_KEY\"")"
RUN="$XDG_CONFIG_HOME/marcjimenez/repos/$KEY/runs/x"; mkdir -p "$RUN"

run "SKILL.md-only change, no review" 2 "git push -u origin HEAD"
run "cd x && git push, no review" 2 "cd $T/repo && git push" "/"
run "git -C x push, no review" 2 "git -C $T/repo push" "/"
run "gh pr create, no review" 2 "gh pr create --fill"
run "unrelated command" 0 "git status"
run "tag push" 0 "git push origin --tags"
run "delete push" 0 "git push origin :old"

printf 'branch: feat/x\nbase: main\npatch_id: %s\n' "$(bash "$GATE" --patch-id main)" > "$RUN/review.md"
run "reviewed" 0 "git push -u origin HEAD"

git -C "$T" clone -q "$T/origin.git" up 2>/dev/null
(cd "$T/up" && git config user.email t@t && git config user.name t && echo u > u.txt && git add u.txt \
  && git commit -qm upstream && git push -q origin HEAD:main 2>/dev/null)
git fetch -q origin && git rebase -q origin/main
run "rebased after review" 0 "git push -u origin HEAD"

git commit -q --amend -m "reworded"
run "amended after review" 0 "git push -u origin HEAD"

echo c > c.txt; git add c.txt; git commit -qm "fix delta"
run "fix delta, not yet reviewed" 2 "git push"
sed -i.bak "s/^patch_id: .*/patch_id: $(bash "$GATE" --patch-id main)/" "$RUN/review.md" && rm -f "$RUN/review.md.bak"
run "fix delta reviewed, then push" 0 "git push"

echo d > d.txt; git add d.txt; git commit -qm more
printf 'review: waived typo only\n' >> "$RUN/review.md"
run "waived" 0 "git push"

git -C "$T/repo" remote remove origin
run "no origin remote" 0 "git push"

[ "$fail" -eq 0 ] && echo "GATE OK" || { echo "GATE FAILED"; exit 1; }
