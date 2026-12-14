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
  # The helper is signed with a stable identity so its Full Disk Access grant
  # survives rebuilds. Override with CHURNPATHS_SIGN_ID.
  SIGN_ID="${CHURNPATHS_SIGN_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development[^"]*\)".*/\1/p' | head -1)}"
  [ -n "$SIGN_ID" ] || { echo "no code-signing identity found; set CHURNPATHS_SIGN_ID" >&2; exit 1; }
  BUILD="$(mktemp -d)"
  swiftc -O -o "$BUILD/churnpaths-spotlight-sync" "$ROOT/spotlight-sync/main.swift"
  codesign --force --options runtime -i com.drewburchfield.churnpaths-spotlight-sync -s "$SIGN_ID" "$BUILD/churnpaths-spotlight-sync"
  fill "$ROOT/root-sync.sh" > "$BUILD/root-sync"
  fill "$ROOT/$LABEL-root.plist" > "$BUILD/root.plist"
  sudo install -d -o root -g wheel -m 755 /usr/local/libexec
  sudo install -o root -g wheel -m 755 "$BUILD/churnpaths-spotlight-sync" /usr/local/libexec/churnpaths-spotlight-sync
  sudo install -o root -g wheel -m 755 "$BUILD/root-sync" /usr/local/libexec/churnpaths-root-sync
  sudo install -o root -g wheel -m 644 "$BUILD/root.plist" "/Library/LaunchDaemons/$LABEL-root.plist"
  sudo launchctl bootout "system/$LABEL-root" 2>/dev/null || true
  sudo launchctl bootstrap system "/Library/LaunchDaemons/$LABEL-root.plist"
  echo "installed root job $LABEL-root (daily 03:30)"
  echo "grant Full Disk Access to /usr/local/libexec/churnpaths-spotlight-sync in System Settings"
fi
