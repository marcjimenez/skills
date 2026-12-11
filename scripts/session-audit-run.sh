#!/usr/bin/env bash
# What launchd runs on weekdays: the audit, authenticated without a login shell, failing loudly. It judges
# the run by the result's is_error rather than trusting the exit code alone, and notifies on failure,
# because launchd records a failed run only in a log nobody reads.
set -u
CLAUDE="$1"
# launchd starts jobs with PATH=/usr/bin:/bin:/usr/sbin:/sbin, which misses a Homebrew jq.
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
SERVICE="dev.marcjimenez.session-audit"

fail() {
  printf '%s FAILED: %s\n' "$(date '+%F %T')" "$1"
  # Passed as argv: an error text with a quote in it would break an interpolated AppleScript string.
  osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title "Session audit failed"' \
    -e 'end run' "$1" 2>/dev/null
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

if [ "$rc" -ne 0 ] || ! jq -e 'type == "object" and .is_error == false' "$out" >/dev/null 2>&1; then
  fail "$(jq -r '.result // empty' "$out" 2>/dev/null | head -c 200) (exit $rc)"
fi
printf '%s ok: %s\n' "$(date '+%F %T')" "$(jq -r '.result' "$out" | head -c 300)"
