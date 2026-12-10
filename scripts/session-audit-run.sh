#!/usr/bin/env bash
# What launchd runs on weekdays: the audit, authenticated without a login shell, failing loudly. It judges
# the run by the result's is_error rather than trusting the exit code alone, and notifies on failure,
# because launchd records a failed run only in a log nobody reads.
set -u
CLAUDE="$1"
SERVICE="dev.marcjimenez.session-audit"

fail() {
  printf '%s FAILED: %s\n' "$(date '+%F %T')" "$1"
  osascript -e "display notification \"$1\" with title \"Session audit failed\"" 2>/dev/null
  exit 1
}

# A long-lived subscription token from `claude setup-token`. The interactive login lives in the keychain
# and expires, and a -p run cannot refresh it.
token="${CLAUDE_CODE_OAUTH_TOKEN:-$(security find-generic-password -s "$SERVICE" -a "$USER" -w 2>/dev/null)}"
[ -n "$token" ] || fail "no token in the keychain; run scripts/install-session-audit.sh set-token"
export CLAUDE_CODE_OAUTH_TOKEN="$token"
# Bedrock would take precedence over the token, and its SSO session expires within hours.
unset CLAUDE_CODE_USE_BEDROCK

out="$(mktemp)"; trap 'rm -f "$out"' EXIT
# settings.json names a Bedrock model id, which the first-party API this token talks to rejects.
"$CLAUDE" -p /marcjimenez:session-audit --model claude-opus-5-5 \
  --permission-mode acceptEdits --output-format json < /dev/null > "$out"
rc=$?

jq -e 'type == "object" and .is_error == false' "$out" >/dev/null 2>&1 \
  || fail "$(jq -r '.result // empty' "$out" 2>/dev/null | head -c 200) (exit $rc)"
printf '%s ok: %s\n' "$(date '+%F %T')" "$(jq -r '.result' "$out" | head -c 300)"
