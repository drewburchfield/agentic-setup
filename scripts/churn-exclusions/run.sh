#!/bin/bash
# Daily job: regenerate the folder lists, then apply the main list to Time Machine.
# The root job applies Spotlight and Backblaze (churnpaths' Spotlight target crashes mds on macOS 27).
# Run by ~/Library/LaunchAgents/com.drewburchfield.churnpaths.plist. Trigger manually with:
#   launchctl kickstart -k gui/$(id -u)/com.drewburchfield.churnpaths
set -uo pipefail
export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
STATE="$HOME/.local/state/churnpaths"
LOG="$STATE/run.log"
mkdir -p "$STATE"
{
  echo "=== $(date '+%F %T')"
  if "$HOME/.config/churnpaths/generate.sh"; then
    # Log summaries and removals; per-folder "+" lines would flood the log.
    churnpaths -t timemachine -a 2>&1 | grep -v '^  + '
    echo "churnpaths exit=${PIPESTATUS[0]}"
  else
    echo "generate failed (exit $?); apply skipped"
  fi
} >> "$LOG" 2>&1
# Keep the log short.
tail -n 2000 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
