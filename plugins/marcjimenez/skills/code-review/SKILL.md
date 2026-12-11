---
name: code-review
description: >-
  Reviews a LOCAL diff for what a PR bot reads past, whether each piece reinvents something a library, the
  framework, the stdlib or this repo already provides and whether it is written and commented to be
  maintained, plus the correctness bugs Copilot most often catches after the push. Three agents: a
  unit-by-unit reuse and maintainability audit, a best-practices audit against the tech stack's own docs,
  and a correctness critic. Security, tests and performance are left to the PR reviewer. MUST run after implementation
  and BEFORE git push / gh pr create whenever a code diff exists. Use PROACTIVELY at the pre-PR gate.
  Triggers on: "review this", "before the PR", "ready to push", a finished feature, pre-merge. Does NOT push.
---

# Code review — reuse, maintainability, and what the docs say

Three agents, on the LOCAL diff. This does not push and does not open a PR; that is the caller's job once
it returns clean. Copilot still reviews the PR for security, test gaps, performance and style. What it does
not do is search the repo and the dependency tree for the thing you just rewrote, or read a technology's
own documentation to see how it expects to be used. Its correctness comments are the exception worth
pulling forward: about 70% of what it raised led to a fix commit and a whole extra review round, so the
classes it catches most are checked here, before anything leaves the machine.

A plugin hook refuses `git push` and `gh pr create` until §5 has recorded this branch's `patch_id`, so
skipping this skill does not skip the review. Earlier than that, a Stop hook has the agent ask the user
once whether to run this skill when a turn ends with changes no review covers.

## 0. Load config

```bash
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}/marcjimenez"   # Windows: %APPDATA%\marcjimenez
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
```

Read `$CONFIG_HOME/repos/$REPO_KEY/config.json`, then `$CONFIG_HOME/global/config.json`, taking the first
that defines each field; a missing file contributes nothing and is not an error. Fields used:
`vcs.base_branch` (default `main`) → `$BASE`, `code_review.max_rounds` (default 3), and
`code_review.waivers`. Full schema: `/marcjimenez:setup` `reference/CONFIG-SCHEMA.md`.

**Commit before delegating.** An agent that edits source to prove a finding restores with
`git checkout -- <file>`, which silently discards uncommitted work in that file; a clean tree makes that
harmless. After any agent that touched source, re-run typecheck, lint and tests rather than trusting a
"restored" claim.

```bash
# A control byte makes a file binary to git, hiding its whole content from every diff, now and later.
git diff "$BASE"...HEAD --stat | grep -i " Bin " && echo "^ binary to git: unreviewable"
```

## 1. Size the review

Review `git diff "$BASE"...HEAD` when the work is committed (the `/marcjimenez:implement` case), or
`git diff $(git merge-base "$BASE" HEAD)` for a standalone review with a dirty tree.

Count the changed units: new or changed functions, helpers, classes, types, modules, and public config
surfaces. One file and a handful of units is a **small** diff: agent 1 makes one pass over the whole change
and returns one verdict. Anything larger is **deep**: enumerate the units as a checklist, batching trivial
ones (renames, constants, pure config) onto one line and giving each of the rest its own box.

Either way the run keeps one file, `$CONFIG_HOME/repos/$REPO_KEY/runs/<slug>/review.md`. It opens with
`branch: <current branch>` and `base: $BASE` on their own lines, then a `## Checklist` section that a small
diff leaves out and a `## Verdicts` section that starts empty and is filled in §2.
Print which mode ran in one line, so a skipped deep pass is visible rather than silent.

## 2. Agent 1 — reuse, maintainability, comments

Launch it with the prompt, the cache rules, and the output format in `reference/UNIT-AUDIT.md`. A subagent
resolves none of §0 for itself, so hand over the expanded absolute paths rather than the variable names:

- the diff, the `review.md` checklist on a deep diff, and any CLAUDE.md or CONTRIBUTING for the touched area
- `$CONFIG_HOME/practices/` and `$CONFIG_HOME/repos/$REPO_KEY/utilities.md`, the two caches it reads
- `defaults.ponytail_intensity` (default `full`), which decides how hard it cuts
- the four files the prompt defers to, by absolute path, so nothing sits two hops from here and risks a
  partial read: `reuse/reference/CLIMB-THE-LADDER.md`, `reuse/reference/REINVENTION-CATALOG.md`,
  `coding-style/reference/COMMENTS.md`, and `coding-style/reference/TYPING.md`

It returns its verdicts rather than writing them. You replace the `## Verdicts` section of `review.md` with
its `VERDICTS` block, and fold its `UTILITIES` block into `utilities.md`, dropping any entry it reported as
no longer resolving. Agent 2 writes its own brief under `practices/`, which no other agent touches.

## 3. Agent 2 — best practices

In parallel, invoke `/marcjimenez:best-practices` in `review` mode on the same diff. It reads or writes a
brief per technology under `$CONFIG_HOME/practices/`, so the documentation research is paid for once and
reused by every later run and every other repo.

Its findings are **blocking as a class**: each must be resolved (the code changed to match the prior art)
or explicitly waived with a stated reason. Waivers persist in `code_review.waivers` so an accepted
divergence is not re-litigated on the next PR.

## 3.5. Agent 3 — correctness

In parallel, launch the `correctness-critic` agent on the same diff, by absolute path. It returns findings as text. Wait for it: the `patch_id` in §5 certifies all three agents, so
writing it before this one reports would let an unread finding through the gate.

When `runs/<slug>/pr-body.md` exists, hand it over too. The critic checks every claim in it (a number, a
before-and-after, a "tested against") against the diff and the evidence files, because a PR body that
compares the wrong two screens is a correctness bug in the one place every reviewer reads first.

## 4. Verify, fix, then re-review

Check every finding yourself before acting on it. Re-read the cited `file:line`, run the command, or fetch
the doc. An agent's citation is a lead, not proof. Advice to lowercase with sed's `\L` once looked
authoritative, and following it would have corrupted every key on macOS, where BSD sed prints a literal `L`. Fix what
your own check confirms. Where it refutes a finding, record the rebuttal and your evidence under
`## Verdicts`, and the re-run agent sees it rather than raising the same point again.

Fix the findings and re-run only the affected agent, up to `max_rounds`. After that, surface anything left
as known limitations for the caller's PR description. Best-practices findings are the exception and cannot
be deferred.

## 5. Return clean

- [ ] Every checklist box carries a verdict, or the small-diff pass returned one for the whole change.
- [ ] Every best-practices finding is resolved or waived with a reason.
- [ ] Docs flagged by a finding are updated in this pass, or deferred with a reason.
- [ ] `utilities.md` and any brief written this run are on disk, so the next run is cheaper.
- [ ] Last, once all three agents have reported and every fix is committed, `review.md` carries the id the
      push gate checks:

```bash
REVIEW="$CONFIG_HOME/repos/$REPO_KEY/runs/<slug>/review.md"
PID="$("${CLAUDE_PLUGIN_ROOT}"/hooks/review-gate.sh --patch-id "$BASE")"
sed -i.bak '/^patch_id: /d' "$REVIEW" && rm -f "$REVIEW.bak"
printf 'patch_id: %s\n' "$PID" >> "$REVIEW"
```

The id covers the whole branch against `$BASE` even when this round only reviewed a fix delta, because
that is what the gate compares. It hashes committed history only, so on a standalone review of a dirty
tree, commit first and record second. A push that genuinely needs no review gets the same three lines
plus `review: waived <reason>`, written without running the agents.

Then the caller (`/marcjimenez:implement`) proceeds to push and open the PR.

> Standalone repo-wide sweep, not tied to a diff: `reference/AUDIT-MODE.md`.
