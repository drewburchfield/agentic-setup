#!/bin/bash
# Root job, Backblaze half: hand churnpaths the folders Backblaze's own pattern
# rules miss. It writes them into its marked block in the editable exclusions XML.
# Installed root-owned as /usr/local/libexec/churnpaths-root-sync. The Spotlight
# helper (churnpaths-spotlight-sync) runs it after updating the Privacy list.
set -u
USER_HOME="__HOME__"
CHURNPATHS=/opt/homebrew/bin/churnpaths
BK=/var/db/churnpaths-root
LOG=/var/log/churnpaths-root.log

exec >> "$LOG" 2>&1
[ "$(id -u)" = 0 ] || { echo "must run as root"; exit 1; }
mkdir -p "$BK"

# --- Backblaze ---------------------------------------------------------------
if [ -x "$CHURNPATHS" ] && [ -f /Library/Backblaze.bzpkg/bzdata/bzexcluderules_editable.xml ]; then
  "$CHURNPATHS" -t backblaze -a -s "$USER_HOME/.config/churnpaths/backblaze.txt" --state-dir "$BK" 2>&1 | grep -v '^  + '
  echo "backblaze: churnpaths exit=${PIPESTATUS[0]}"
else
  echo "backblaze: churnpaths or Backblaze not installed; skipped"
fi

tail -n 2000 "$LOG" > "$LOG.tmp" && cat "$LOG.tmp" > "$LOG" && rm -f "$LOG.tmp"
