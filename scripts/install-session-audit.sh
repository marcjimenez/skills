#!/usr/bin/env bash
# Install (or remove) the weekday session audit as a launchd agent.
#
# launchd rather than a cloud routine: the audit reads ~/.claude/projects, which only exists on this
# machine. launchd rather than CronCreate: that is session-only and dies with the session.
set -euo pipefail
cd "$(dirname "$0")/.."

LABEL="dev.marcjimenez.session-audit"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOGDIR="${XDG_CONFIG_HOME:-$HOME/.config}/marcjimenez/audits"

SERVICE="$LABEL"
MIN_VERSION="2.1.341"   # the oldest CLI this job has been verified on

if [ "${1:-install}" = "set-token" ]; then
  # -T lets the security CLI read the item from launchd without an access prompt nobody is there to click.
  # A bare trailing -w makes security prompt, so the token never appears in argv where ps can see it.
  echo "Paste the token printed by \`claude setup-token\` when prompted."
  security add-generic-password -U -s "$SERVICE" -a "$USER" -T /usr/bin/security -w
  echo "stored in the login keychain as $SERVICE"
  exit 0
fi

if [ "${1:-install}" = "uninstall" ]; then
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  echo "removed $LABEL"
  exit 0
fi

# Resolve the binary now and bake it in. launchd gets no interactive shell, so relying on PATH means
# the job runs whatever ~/.profile happens to resolve, which is not the build you just validated.
# The native installer's binary first: a Homebrew cask left behind on PATH stays years old, and an old
# CLI fails with "Unknown skill" on a plugin it cannot load.
CLAUDE=""
for c in "$HOME/.local/bin/claude" "$(command -v claude || true)"; do [ -x "$c" ] && { CLAUDE="$c"; break; }; done
[ -n "$CLAUDE" ] || { echo "claude CLI not found" >&2; exit 1; }
VERSION="$("$CLAUDE" --version 2>/dev/null | awk '{print $1}')"
if [ "$(printf '%s\n%s\n' "$MIN_VERSION" "$VERSION" | sort -V | head -1)" != "$MIN_VERSION" ]; then
  echo "$CLAUDE is $VERSION; the audit needs $MIN_VERSION or later. Update it, then re-run." >&2
  exit 1
fi
echo "using $CLAUDE ($VERSION)"
security find-generic-password -s "$SERVICE" -a "$USER" >/dev/null 2>&1 \
  || echo "NOTE: no token stored yet. Run \`claude setup-token\`, then: $0 set-token"
mkdir -p "$LOGDIR" "$(dirname "$PLIST")"
sed -e "s|__REPO__|$PWD|g" -e "s|__LOGDIR__|$LOGDIR|g" -e "s|__CLAUDE__|$CLAUDE|g" \
  scripts/session-audit.launchd.plist > "$PLIST"
plutil -lint "$PLIST" >/dev/null

# bootout first so a re-install replaces rather than stacks
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

# A Conductor workspace is disposable; a job pointing at one breaks the day it is deleted, and
# launchd reports that only in the error log nobody reads.
MAIN="$(cd "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")" && pwd -P)"
if [ "$MAIN" != "$PWD" ]; then
  echo
  echo "WARNING: installed from a worktree, not the main checkout."
  echo "  running from : $PWD"
  echo "  main checkout: $MAIN"
  echo "  Re-run this from the main checkout once the change is merged, or the job dies with the worktree."
fi

echo "installed $LABEL — weekdays 10:07, logs in $LOGDIR"
echo "run now:  launchctl kickstart -p gui/$(id -u)/$LABEL"
echo "remove:   ./scripts/install-session-audit.sh uninstall"
