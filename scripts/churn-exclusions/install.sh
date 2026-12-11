#!/usr/bin/env bash
# Install the churn-exclusion jobs from this folder.
#
#   ./install.sh          user files and the 03:00 user agent
#   ./install.sh --root   also the 03:30 root job (uses sudo)
#
# Idempotent. Copies files, so later edits here take effect only after a rerun.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
CONF="$HOME/.config/churnpaths"
AGENT="$HOME/Library/LaunchAgents/com.drewburchfield.churnpaths.plist"
LABEL=com.drewburchfield.churnpaths
fill() { sed "s|__HOME__|$HOME|g" "$1"; }

mkdir -p "$CONF" "$HOME/.local/state/churnpaths"
install -m 755 "$ROOT/generate.sh" "$ROOT/run.sh" "$CONF/"
install -m 644 "$ROOT/churn-paths.txt" "$ROOT/spotlight-only.txt" "$CONF/"
fill "$ROOT/backblaze.txt" > "$CONF/backblaze.txt"
fill "$ROOT/$LABEL.plist" > "$AGENT"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$AGENT"
echo "installed user agent $LABEL (daily 03:00)"

if [ "${1:-}" = "--root" ]; then
  TMP="$(mktemp)"; fill "$ROOT/root-sync.sh" > "$TMP"
  sudo install -d -o root -g wheel -m 755 /usr/local/libexec
  sudo install -o root -g wheel -m 755 "$TMP" /usr/local/libexec/churnpaths-root-sync
  sudo install -o root -g wheel -m 644 "$ROOT/$LABEL-root.plist" "/Library/LaunchDaemons/$LABEL-root.plist"
  rm -f "$TMP"
  sudo launchctl bootout "system/$LABEL-root" 2>/dev/null || true
  sudo launchctl bootstrap system "/Library/LaunchDaemons/$LABEL-root.plist"
  echo "installed root job $LABEL-root (daily 03:30)"
fi
