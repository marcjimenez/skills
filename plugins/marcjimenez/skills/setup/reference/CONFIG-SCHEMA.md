# marcjimenez config — full schema

The whole config file. `setup` writes it; skills read the section they need. Same cross-platform home and
precedence as everything else (inline args → per-repo → global → built-in defaults). Nothing here is ever
written into the target repo.

```
$CONFIG_HOME/global/config.json                  # global default
$CONFIG_HOME/repos/<REPO_KEY>/config.json        # per-repo override (wins over global)
$CONFIG_HOME/repos/<REPO_KEY>/utilities.md       # this repo's reusable helpers, written by /marcjimenez:code-review
$CONFIG_HOME/repos/<REPO_KEY>/runs/<slug>/       # run artifacts (research.md, plan.md, todo.md, review.md, notes.md, integration.md)
$CONFIG_HOME/practices/<technology>.md           # technology briefs, shared across every repo
$CONFIG_HOME/secrets.env                         # API keys, chmod 600, sourced by skills (see below)
```

## `REPO_KEY`: one cache per repository

`REPO_KEY` is `owner-repo` from the origin remote (this repo is `marcjimenez-skills`), so every worktree and every Conductor workspace of a
repository shares one cache. This matters most for `integration_test`, whose recipe is expensive to derive,
and for `code_review.waivers`, where a divergence should be settled once rather than per checkout.

```bash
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

Four details in that block are load-bearing, so change them only deliberately:

- `git remote get-url`, not `git config --get remote.origin.url`. Only `get-url` expands an `insteadOf`
  rewrite, so a short-alias remote like `myorg:api` resolves to the real URL rather than becoming its own
  key.
- `tr` for lowercasing, not sed's `\L`. BSD sed does not implement `\L` and turns it into a literal `L`,
  which would corrupt every key on macOS. Lowercasing at all is because GitHub treats `O/R` and `o/r` as
  one repository while they hash as two.
- The `case` that empties a key containing `:` or starting with `-`. A local-path remote like
  `/srv/git/r.git` would otherwise produce the directory name `-srv-git-r`, which every coreutils tool
  reads as an option. Such a remote falls through to the path fallback, which is the better identity for
  a local clone anyway.
- `--path-format=absolute --git-common-dir` in the fallback. `--git-common-dir` returns the MAIN
  checkout's git directory from inside a worktree, where `--show-toplevel` returns the worktree and
  splits the cache. It is documented as relative to the current directory, so `--path-format=absolute`
  makes it both absolute and canonical, which is also what keeps `/tmp` and `/private/tmp` from hashing
  to two keys for one repo. `--path-format` needs Git 2.31, hence the bare retry after the `||`.
- The `case` on `$G`. Only a normal checkout's common directory ends in `/.git`. A submodule's is
  `.git/modules/<name>` and a bare repo's is the repository itself, so stripping a parent there would
  key every submodule of one superproject, and every bare repo in one directory, to the same cache.

One edge is documented rather than defended against: the same `owner/repo` on two different hosts collides
into one key. Cargo keeps the host in its canonical URL for exactly this reason, so the divergence is
deliberate rather than an oversight. For a personal cache the extra capture group is not worth it.

The derivation is copy-pasted into every skill that needs it, because a skill cannot import. It drifted
into two variants once, which is what produced a cache directory per workspace, so `scripts/validate.sh`
now fails the build if the copies stop matching. Existing path-keyed directories are folded into
repository-keyed ones by `scripts/migrate-repo-keys.py`, which is a dry run unless given `--apply`.

```json
{
  "defaults": { "ponytail_intensity": "full" },

  "code_review": { "max_rounds": 3, "waivers": [] },

  "resolve_code_review": { "auto_reply_bots": true, "auto_resolve": true },

  "practices": { "enabled": true, "max_age_days": 90 },

  "connections": {
    "context7":   { "enabled": true,  "auth": "api_key", "env_var": "CONTEXT7_API_KEY" },
    "web_search": { "enabled": true,  "auth": "none" },
    "web_fetch":  { "enabled": true,  "auth": "none" },
    "github_cli": { "enabled": true,  "auth": "cli" }
  },

  "vcs": {
    "base_branch": "main",
    "branch_prefixes": ["feat", "fix", "refactor", "docs"],
    "assign_reviewer": true,
    "reviewers": ["@copilot"]
  },

  "integration_test": { "default_env": "prod", "environments": { "...": "see /marcjimenez:integration-test reference/RECIPE-SCHEMA.md" } },

  "agent_handoff": { "ready_label": "ready-for-agent", "in_progress_label": "agent-in-progress", "...": "see /marcjimenez:issue reference/AGENT-READY.md" }
}
```

## `defaults` and `code_review`

`defaults.ponytail_intensity` (`lite|full|ultra`) is the shared minimalism default, honoured wherever code
gets written or cut.

`code_review` has two fields, both optional. `/marcjimenez:code-review` runs its three agents on every diff,
so there is nothing to select or tune beyond these.

`adaptive`, `reviewers`, `confidence_threshold` and `adversarial_verification` were removed in 3.0.0. An
existing config may still carry them; they are ignored rather than rejected, so nothing needs migrating.

| Field | Type | Meaning |
|-------|------|---------|
| `max_rounds` | int | round cap for the fix-and-re-review loop, the plan critics and the post-PR loop (default `3`) |
| `waivers` | array | accepted best-practices divergences `{area, divergence, reason}`; a finding matching one is not re-flagged on later reviews |

## `resolve_code_review`

Read by `/marcjimenez:resolve-code-review`. Both default true, so the skill works with no config.

| Field | Type | Meaning |
|-------|------|---------|
| `auto_reply_bots` | bool | post a clear rebuttal to a bot comment (Copilot, CodeRabbit) autonomously; those reviews are advisory and non-blocking (default true) |
| `auto_resolve` | bool | resolve a thread once its comment is addressed; reversible via `unresolveReviewThread` (default true) |

Rebuttals to human reviewers are always printed before posting, regardless of these knobs.

## `practices`

Governs the technology practice briefs `/marcjimenez:best-practices` caches under
`$CONFIG_HOME/practices/<technology>.md`. Both fields optional:

```json
"practices": { "enabled": true, "max_age_days": 90 }
```

`enabled` (default `true`): when false, the audit skips the brief step, and with it the class of finding
that comes from a technology's own conventions rather than from how other repos use it.
`max_age_days` (default `90`): a brief whose `researched` date is older is re-researched and rewritten in
place, so citations keep their paths.

The directory is global, never per-repo: the same brief serves every checkout. Delete a file to force a
re-research before its age is up.

## `connections`

Which external tools the research pipeline (`/marcjimenez:research`) may use. Each entry:

| Field | Type | Meaning |
|-------|------|---------|
| `enabled` | bool | if false, the skill skips this tool and falls back to the next enabled one |
| `auth` | `none\|cli\|api_key` | how it authenticates |
| `env_var` | string | **only for `auth: "api_key"`** — the name of the env var holding the key (value lives in `secrets.env`, never here) |

**No MCP is required anywhere in marcjimenez** — every connection is the harness's own tool or a `curl`-able API.
Built-in connections: `context7` (docs via the context7.com REST API over `curl`, needs `CONTEXT7_API_KEY`;
`https://context7.com/api/v1/search` then `/api/v1/<id>?type=txt&topic=&tokens=` with an
`Authorization: Bearer` header), `web_search` and `web_fetch` (Claude's built-in tools), `github_cli` (uses
the user's existing `gh` auth). To add another keyed integration, add an entry with `auth: "api_key"` and an
`env_var`, e.g.:

```json
"some_api": { "enabled": true, "auth": "api_key", "env_var": "SOME_API_KEY" }
```

## `vcs`

Read by `/marcjimenez:implement`.

| Field | Type | Meaning |
|-------|------|---------|
| `base_branch` | string | branch to branch from, diff against, and target the PR at (default `main`) |
| `branch_prefixes` | string[] | allowed branch-name prefixes |
| `assign_reviewer` | bool | assign a reviewer after opening the PR |
| `reviewers` | string[] | reviewers to assign (e.g. `["@copilot"]`) |

## `integration_test`

Read by `/marcjimenez:integration-test`: how to start this repo, authenticate against it, and read the rows
a run wrote. Normally per-repo, since the recipe is repo-specific. The skill derives it from the repo's own
files when absent and offers to persist it after a green run, so there is nothing to configure by hand.

| Field | Type | Meaning |
|-------|------|---------|
| `default_env` | string | the environment pre-selected when the skill asks; it never skips the question |
| `environments` | object | named environments, each with `mutating`, `services`, `ready_check`, `auth`, `endpoint`, `data_access`, `teardown` |

Full field detail: `/marcjimenez:integration-test` `reference/RECIPE-SCHEMA.md`. Credentials follow the
same rule as everything else here — `auth.env_var` names the variable, the value lives in `secrets.env`.

## `agent_handoff`

Read by `/marcjimenez:issue` (which applies the ready label) and `/marcjimenez:implement` (which claims a
ticket before working it). Task 2's poller will read the same section, which is why the names live here
rather than inside one skill.

| Field | Type | Meaning |
|-------|------|---------|
| `ready_label` | string | applied when a ticket passes the readiness gate (default `ready-for-agent`) |
| `in_progress_label` | string | applied once a worker holds the claim (default `agent-in-progress`) |
| `ai_label` | string | marks a ticket an agent drafted (default `ai-generated`) |
| `needs_info_label` | string | applied when the gate refuses (default `needs-info`) |
| `claim_ref_prefix` | string | git ref namespace for the claim lock (default `refs/claims/issue-`) |
| `claim_ttl_hours` | number | age past which a claim may be reclaimed; `0` disables reclaim (default `8`) |

`claim_ref_prefix` is the lock's identity. Two workers using different prefixes for the same issue hold two
different locks and exclude nothing, so every reader of this section must use the same value. Change it per
repo only if the default collides with something.

Which headings a ticket must carry is not configurable. The list lives in `/marcjimenez:issue`
`reference/AGENT-READY.md`, because the gate is written out rather than generated, and exposing a field
the gate never reads would let someone save a setting that does nothing.

The label defaults are not invented: `ready-for-agent`, `ai-generated` and `needs-info` already exist in
`trykudos/api` with these meanings. Where a repo lacks them, `/marcjimenez:issue` offers the
`gh label create` commands rather than failing.

## `secrets.env` (API keys)

Keys for `auth: "api_key"` connections live ONLY here — never in `config.json`, never in the repo:

```bash
# $CONFIG_HOME/secrets.env — chmod 600, never commit. Sourced by marcjimenez skills.
export SOME_API_KEY='<value>'
```

Security rules: the file is `chmod 600`; the value is **single-quoted with `'` escaped as `'\''`** (the file
is executed via `.`, so an unquoted value with shell metacharacters would run — see `/marcjimenez:setup` for the
hardened write); `config.json` stores only the `env_var` NAME, never the value; skills load it with
`[ -f "$CONFIG_HOME/secrets.env" ] && . "$CONFIG_HOME/secrets.env"` immediately before the tool call and never
echo or log the value.
