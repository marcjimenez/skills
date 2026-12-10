# Plan critics: the loop that runs before the user sees a plan

A plan reaches the user only after critics have reviewed it and every blocker or should-fix finding is
closed. The loop exists because a plan is cheapest to fix before anyone reads it: on the run this was built
from, round 1 found 26 problems (6 of them blockers, among them a gate keyed on the wrong file and a test
that could not fail), round 2 found 4 and round 3 found 1.

## The critics

Launch them in parallel on `plan.md`. Each is a subagent that returns text and writes nothing: a subagent
inherits the session's mode, and one launched from plan mode cannot write at all. You do every write.

**The codebase critic always runs.** Its brief:

> Read-only. Critique this plan against the repository as it actually is. Confirm every file, line,
> function, config field and command the plan names exists and says what the plan assumes. Grep for an
> existing utility behind every "build new" decision, using the repo's CLAUDE.md, its conventions and
> `<absolute path to utilities.md>`. Apply the design gate (does the next case mean editing this code; is
> it one PR), and ask of each piece whether it needs to exist at all. Check that the items do not
> contradict each other, that each verification could actually fail, and what the plan will cost to run.

**The online critic runs when the plan leans on something step 4 did not cover:** a library, API,
platform behaviour or tool that `/marcjimenez:best-practices` left out. Its brief:

> Read-only. Read `<absolute path to practices/>` first and reuse any brief there. Then verify the plan's
> technical assumptions against the official documentation (Context7 or WebFetch) and production code on
> GitHub. Cite a URL for every finding. Name any assumption the docs contradict and what they say instead.

Both end with: return a numbered list, each finding with an id, a severity (blocker, should-fix or nit),
the plan item it concerns, its evidence (a `file:line`, command output or URL) and a concrete fix. A
finding with no evidence is dropped, because critique with nothing outside the model behind it tends to
make a plan worse rather than better.

## Your own check comes before every fix

A critic is a second opinion, not an authority. For each finding, check it yourself: re-read the cited
line, run the command, fetch the page. Then do one of two things:

- **Your check confirms it:** fix the plan and log what changed.
- **Your check refutes it:** keep the plan, and log a rebuttal with your evidence.

Precedent for why this matters: advice to lowercase with sed's `\L` once looked authoritative, and
following it would have corrupted every cache key on macOS, where BSD sed prints a literal `L`.

## Rounds

Round 1 reviews the whole plan. From round 2, continue the same critics (SendMessage to their ids) rather
than launching fresh ones, and send them the findings by id with your fix or rebuttal for each. Ask them to
mark each one closed or still open, with evidence, and to review only the sections that changed for
anything new. A fresh critic has seen none of the rebuttals and will raise them all again.

A rebuttal stands unless the critic shows why your evidence is wrong.

## When to stop

Stop when no blocker or should-fix finding is open. Nits go in the log and do not hold the loop, because
a critic asked to find problems always finds another nit, and "zero findings" never arrives.

The cap is `code_review.max_rounds` (default 3). Most of the value lands in round 1. If anything is still
open at the cap, the End message opens with those items as blockers, and the plan is not presented as
ready.

Record every finding and each round's token count in the plan's `## Critique log`, so the user can see
what was caught without reading the transcript.
