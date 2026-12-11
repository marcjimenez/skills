# Plan template

Write to `$CONFIG_HOME/repos/$REPO_KEY/runs/<slug>/plan.md`:

````markdown
# Plan — <slug>
Status: draft | approved   ·   Ponytail: <level>   ·   Research: runs/<slug>/research.md

## Context & problem
The understood problem (from the confirmed requirements): why this change, what it must achieve.

## Constraints & non-goals
What's explicitly out of scope; hard constraints (perf, compat, deadlines).

## Approach
The single chosen design in prose. A mermaid diagram if it clarifies flow.
Delivery: one PR, or each PR and the reason it ships alone.

## Reuse decisions (from the Ladder)
For each new piece: highest rung reached, what we reuse (import path), what we deliberately DON'T build.
| Need | Rung | Reuse this | Import / source | Not building |
|------|------|-----------|-----------------|--------------|

## Code examples
Concrete snippets adapted to this repo's conventions. Each cites its source.
```lang
// example, adapted from <source>
```

## Risks & open questions
Incl. anything unverified from the research brief §7.

## Verification plan
Observable checks that prove it works — these become `implement`'s `verify:` fields.

## Integration scenarios
What proves the feature works against a real running system. `/marcjimenez:integration-test` executes these,
so each needs all four parts; anything vaguer is not runnable. Write "none: <reason>" only when the change
has no runtime surface at all.

### <scenario name>
- **Given:** <starting state, and any fixture that must exist first>
- **Action:** <the exact call — the full query, mutation, request, or command>
- **Expected:** <the response shape AND the database rows it should produce>
- **Undo:** <the exact reversal, scoped to the rows this scenario creates>

## Task seed
- [ ] <atomic task> — verify: <exact check>
      files: <paths this task will touch>
      blocked-by: <task numbers, omit when nothing blocks it>
- [ ] <atomic task> — verify: <exact check>
      files: <paths>

Carry `files:` wherever the research already names the paths. `/marcjimenez:implement` partitions work by
comparing them, so this is where parallelism is decided, and planning is where they are cheapest to write
down. Omit both lines when the work is plainly serial.

Add these two when the plan hands off to `/marcjimenez:implement`, which has
no phase that can check them, and it may not stop with an unchecked box:

- [ ] End-to-end run — verify: /marcjimenez:integration-test green on every scenario above
- [ ] Cleanup — verify: re-query shows every mutated row gone

## Critique log
One line per plan-critic finding: `<id> <severity> — <finding> → fixed: <what changed> | rebutted: <evidence>`.
Close each round with `round <n>: <findings> findings, <open> open, ~<tokens> tokens`.

## Sources
Citations copied from the research brief (URLs pinned to commit SHAs).
````

The **Task seed** is the clean handoff: `/marcjimenez:implement` consumes it to build the durable task file.
