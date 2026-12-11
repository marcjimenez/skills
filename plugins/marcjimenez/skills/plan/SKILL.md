---
name: plan
description: >-
  Produce a research-backed implementation plan with concrete code examples before any code is written.
  Use PROACTIVELY after a brainstorm concludes or when the user says "plan this", "let's plan", or selects
  an approach to expand.
---

# marcjimenez plan

Turn an understood problem into an implementable plan grounded in real evidence, with code examples and
explicit reuse decisions. Writes a plan artifact; does NOT write product code.

## Steps

1. **Pin the requirements.** Invoke `/marcjimenez:requirements` until the spec is unambiguous and confirmed. Skip
   only if the user already handed you a confirmed spec.

2. **Research (depth).** Invoke `/marcjimenez:research` in `depth` mode on the confirmed problem: reuse hunt
   first, then GitHub examples, official docs (Context7/WebFetch), best practices, and adversarial
   verification of load-bearing claims. It writes a research brief to
   `$CONFIG_HOME/repos/$REPO_KEY/runs/<slug>/research.md`.

3. **Decide build-vs-reuse.** Invoke `/marcjimenez:reuse` and record, for each new piece, the highest ladder rung
   that holds — what you will reuse (with import paths) and what you will therefore NOT build.

4. **Check prior art.** Invoke `/marcjimenez:best-practices` in `advisory` mode on the chosen approach so the plan
   reflects proven design patterns and idiomatic dependency use, not just a workable sketch. It builds on the
   research brief from step 2; fold its guidance into the code examples in step 6.

5. **Pass the design gate.** Test the approach against both rules and change the approach when one fails;
   a failure recorded as a risk is still a failure.
   - **The next case is data, not code.** If supporting one more variant (a category, an intent, a
     mutation, a phrase) would mean editing this code, the design is wrong. Reject per-case maps, phrase
     lists and guards keyed on specific values in favour of the extension point the system already has: a
     registry, a schema, config, or the prompt when a model makes the call. A closed domain the type system
     enumerates, such as an enum or HTTP status codes, is not a case map.
   - **One PR.** Plan the whole requirement as one PR. Split only when a part ships and can be demoed alone
     and keeping it together would bury the change for a reviewer, and give that reason under Approach.
     In-scope work is never parked as a follow-up.

6. **Write the plan** to `$CONFIG_HOME/repos/$REPO_KEY/runs/<slug>/plan.md` using
   `reference/PLAN-TEMPLATE.md`. The plan MUST contain concrete **code examples** adapted to the repo's
   conventions, each with a source citation, plus a **Task seed** of atomic checkboxes with `verify:`
   fields.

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

7. **Run the plan critics** until no blocker or should-fix finding is open. The full loop, the critic
   briefs and the stopping rule are in `reference/PLAN-CRITICS.md`. In short: a codebase critic always,
   an online critic for any technology step 4 did not cover, the same critics continued each round with
   the findings and your rebuttals, and every finding checked by you before you act on it. The plan is
   presented only once the loop has closed.

Then render it for reading, beside the markdown:

```bash
"${CLAUDE_PLUGIN_ROOT}"/skills/plan/assets/render.py \
  --title "Plan — <slug>" --body /tmp/body.html --out "$RUN_DIR/plan.html" --open
```

The markdown stays the source of record, because `/marcjimenez:implement` reads it and you can grep it. The
HTML is what gets read. Body format, the shared classes and the questions page: `reference/HTML-ARTIFACT.md`.
Never hand-assemble the page; the script owns the mermaid loader for a reason that file explains.

The plan artifact lives under `$CONFIG_HOME` — never inside the target repo.

## End

If the critics hit the round cap with anything still open, open the message with those items as blockers
and say the plan is not ready. Otherwise present the plan summary (1-2 sentences of what will be built and
what will be reused, plus one line on what the critics caught), then ask for approval:

> Plan ready at `$CONFIG_HOME/repos/$REPO_KEY/runs/<slug>/plan.md`
>
> [1-2 sentence summary]
>
> Proceed with implementation?

If the user confirms (yes / y / go / proceed / build / build it / approved):
  Invoke `/marcjimenez:implement` — it auto-detects this plan's artifacts (research.md, plan.md) by slug.
  If the plan carries Integration scenarios and the user wants them run as part of the build, offer
  `/marcjimenez:implement` — it claims the issue, builds, proves the feature against a real environment,
  reviews the diff, and opens the PR.

If the user wants to review first (show / review / details):
  Display the full plan.md contents, then re-ask.

If the user declines (no / not yet / later):
  > Plan saved. Run `/marcjimenez:implement` when ready.

Either way, if no issue tracks this work yet, offer one before you finish:

> No ticket tracks this. Draft one from the plan?

On yes, invoke `/marcjimenez:issue`. The plan already carries what an agent-ready ticket needs, so this is
a handoff rather than fresh drafting: Approach becomes What to build, the Task seed's verifies become
Acceptance criteria, the files named in Reuse decisions and Code examples become Files, and Constraints
and non-goals become the scope boundary. A ticket that passes `/marcjimenez:issue`'s readiness gate can be
picked up later without this session's context.
