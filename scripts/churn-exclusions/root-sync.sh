#!/bin/bash
# Root job: apply the churnpaths folder list to Spotlight and Backblaze.
# Installed root-owned as /usr/local/libexec/churnpaths-root-sync and run daily at 03:30
# by /Library/LaunchDaemons/com.drewburchfield.churnpaths-root.plist, after the user
# agent regenerates the lists and applies Time Machine at 03:00.
#
# Spotlight: edits VolumeConfiguration.plist directly. The private Search Privacy API
# that churnpaths uses crashes mds on macOS 27 (SIGTRAP on every _MDSetExclusion).
# Spotlight reads the edited file without a restart. Adds only.
# Backblaze: churnpaths' marked block in the editable exclusions XML, holding the
# folders Backblaze's own pattern rules miss. Root keeps the file's owner intact.
set -u
USER_HOME="__HOME__"
STATE="$USER_HOME/.local/state/churnpaths"
LIST="$STATE/generated.txt"
PLIST="/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist"
PB=/usr/libexec/PlistBuddy
CHURNPATHS=/opt/homebrew/bin/churnpaths
BK=/var/db/churnpaths-root
LOG=/var/log/churnpaths-root.log

exec >> "$LOG" 2>&1
echo "=== $(date '+%F %T')"
[ "$(id -u)" = 0 ] || { echo "must run as root"; exit 1; }
[ -f "$LIST" ] || { echo "missing $LIST"; exit 1; }
mkdir -p "$BK"

# --- Spotlight ---------------------------------------------------------------
# Backing up first doubles as the access test: a launchd job without Full Disk
# Access cannot read the Spotlight store, and PlistBuddy would then report
# additions that never land.
if [ ! -f "$PLIST" ]; then
  echo "spotlight: missing $PLIST; skipped"
elif ! cp -p "$PLIST" "$BK/VolumeConfiguration.plist.$(date +%Y%m%d-%H%M%S)"; then
  echo "spotlight: cannot read $PLIST (no Full Disk Access); skipped"
else
  ls -1t "$BK"/VolumeConfiguration.plist.* 2>/dev/null | tail -n +15 | while IFS= read -r f; do rm -f -- "$f"; done
  $PB -c "Print :Exclusions" "$PLIST" >/dev/null 2>&1 || $PB -c "Add :Exclusions array" "$PLIST"
  existing=$($PB -c "Print :Exclusions" "$PLIST" 2>/dev/null)
  added=0; skipped=0; rejected=0
  for list in "$LIST" "$STATE/spotlight-only.generated.txt"; do
    [ -f "$list" ] || continue
    while IFS= read -r line; do
      case "$line" in "path "*) p="${line#path }" ;; *) continue ;; esac
      # Only real, non-symlinked folders inside the user's home.
      case "$p" in "$USER_HOME"/*) ;; *) rejected=$((rejected+1)); continue ;; esac
      if [ -L "$p" ] || [ ! -d "$p" ]; then rejected=$((rejected+1)); continue; fi
      if printf '%s\n' "$existing" | grep -qxF "    $p"; then skipped=$((skipped+1)); continue; fi
      $PB -c "Add :Exclusions: string $p" "$PLIST" >/dev/null 2>&1 && added=$((added+1))
    done < "$list"
  done
  total=$($PB -c "Print :Exclusions" "$PLIST" 2>/dev/null | grep -c '^    /')
  echo "spotlight: added $added, already present $skipped, rejected $rejected, total $total"
fi

# --- Backblaze ---------------------------------------------------------------
if [ -x "$CHURNPATHS" ] && [ -f /Library/Backblaze.bzpkg/bzdata/bzexcluderules_editable.xml ]; then
  "$CHURNPATHS" -t backblaze -a -s "$USER_HOME/.config/churnpaths/backblaze.txt" --state-dir "$BK" 2>&1 | grep -v '^  + '
  echo "backblaze: churnpaths exit=${PIPESTATUS[0]}"
else
  echo "backblaze: churnpaths or Backblaze not installed; skipped"
fi

tail -n 2000 "$LOG" > "$LOG.tmp" && cat "$LOG.tmp" > "$LOG" && rm -f "$LOG.tmp"
