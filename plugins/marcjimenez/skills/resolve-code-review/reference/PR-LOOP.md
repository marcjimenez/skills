# Loop mode: from PR opened to nothing left to act on

Loop mode runs unattended after `gh pr create`, either chained by `/marcjimenez:implement` or prompted by
the plugin's PostToolUse hook. It repeats wait, triage, fix and re-request until no actionable thread is
left or `code_review.max_rounds` rounds have run (default 3). Then it reports.

## 1. Wait for the review of the commit you pushed

If no review bot has been requested and none has reviewed this PR yet, request each one in
`vcs.reviewers` first (step 4's command). A PR opened with a plain `gh pr create` has nobody asked, and
waiting on a review nobody requested only burns both watches.

Paginate: the endpoint returns 30 reviews a page, and on a long PR the new one lands on page two. A review of an older commit says nothing about the fix you just pushed, so wait for one whose `commit_id`
is the SHA on the remote:

```bash
SHA="$(git rev-parse HEAD)"
BOT="copilot-pull-request-reviewer[bot]"   # the review login behind the @copilot handle
gh api --paginate "repos/$OWNER/$REPO/pulls/$PR/reviews?per_page=100" \
  --jq ".[] | select(.user.login == \"$BOT\" and .commit_id == \"$SHA\") | .id" | wc -l
```

Wait for each requested bot by its login, not for any bot: where Copilot and CodeRabbit both run, a clean
review from one can land first and end the wait before the other reports. Run that as a Monitor until-loop polling every minute or two, and keep the session free while it waits.
A watch expires (30 minutes at most, 10 under `claude -p`); when its deadline notice arrives, arm one more.
If the second watch also expires with no review, stop and report that the bot never reviewed this commit.

Then read every surface, because a bot can leave its findings on any of them: the `reviewThreads`
GraphQL query, `pulls/$PR/comments`, and the review bodies. Mechanics: `GH-MECHANICS.md`.

## 2. Triage, with your own check behind every take

Apply SKILL.md §2 and `VALIDITY-RUBRIC.md` to each unresolved thread, and check each one yourself before
acting, the way `/marcjimenez:code-review` §4 describes: accept what your check confirms, rebut with your
evidence what it refutes.

A comment that repeats a thread already resolved on this PR (same file, same concern) is often not new
work, because bots re-raise dismissed comments on every re-review. Re-check that the earlier fix or
rebuttal still holds against the current code before treating it as addressed: a fix can be incomplete
and a later commit can undo it. If it holds, reply with where it was addressed, resolve it, and do not
count it toward another round. If it does not, it is a new finding.

## 3. Act on the bot threads without asking

For threads whose author has `user.type == "Bot"`:

- **Accepted, and the fix stays inside this PR's scope:** make it, commit it, run
  `/marcjimenez:code-review` on the fix so `review.md` records the new `patch_id` and the push gate lets
  it through, then reply with the commit and resolve. No plan handoff and no pause.
- **Rebutted:** post the evidence-based reply and resolve.
- **Accepted, but it needs a product call or widens the PR:** hold it for the report with a drafted
  follow-up issue. Filing it is public, so it waits for the user's word like a human rebuttal does.

Human threads keep every gate in SKILL.md: rebuttals printed first, assumptions to the batched Q&A.

## 4. Push and re-request once per round

```bash
git push
gh pr edit "$PR" --add-reviewer @copilot
```

`@copilot` is the reviewer handle; the bare `copilot` login fails with "Could not resolve user". Skip the
request when the repository already reviews every new push, which shows as a bot review arriving without
one. Then go back to step 1 with the new SHA.

## 5. Stop, then report

Stop when a round ends with no actionable thread, or at `max_rounds`. Report in a few lines: rounds run,
threads fixed (with commits), threads rebutted, anything held for a human and why. Merging, deploying and
pushing prompts or datasets to production stay with the user; name them as the next step in one line, and
do not take them.
