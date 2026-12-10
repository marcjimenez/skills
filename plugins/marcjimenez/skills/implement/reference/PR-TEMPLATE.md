# PR body template

```markdown
## Summary
- {what changed and why — bullet 1}
- {bullet 2}

## Tasks
{the completed task file, copied from runs/<slug>/todo.md with its `[x]` marks intact}
- [x] {task} — {exact check that passed}
- [x] {task} — {exact check that passed}

## End-to-end verification
Environment: {prod | dev}   ·   Verdict: {the `Result:` line from runs/<slug>/integration.md}
- [x] {scenario} — {what the response and the database rows showed}
- [x] Every mutation undone, proven by re-query

{or, when there is no runtime surface to exercise:}
No end-to-end surface: {reason}

{UI change: before and after screenshots of the same screen in the same state, one pair per changed view}
{repo with a regression or eval suite: the run's score, cost and latency against the base, with the sample size}

## Ponytail debt ledger
- {any `ponytail:` shortcuts, each with its ceiling + upgrade trigger — or "none"}

## Known limitations
- {anything the review surfaced but deferred, with reason — or "none"}
```

Every claim in the body comes from a file on disk under `runs/<slug>/`: the task file, `integration.md`,
a screenshot, a regression report. A sentence with no file behind it is cut, because the review checks
each claim against that evidence before the push.

The Tasks section is the task file, not a retelling of it. Copy the boxes across rather than writing a
fresh summary, so the PR shows exactly what was verified and how.

Write it to `runs/<slug>/pr-body.md` and create with `gh pr create --base "$BASE" --body-file` on that
file (`$BASE` = `vcs.base_branch`, default `main`). If `vcs.assign_reviewer`, assign each of
`vcs.reviewers` (default `@copilot`) with `gh pr edit --add-reviewer`.
