#!/usr/bin/env bash
# Install multi-account Claude profile launchers, the session recorder, and zsh resume dispatch.
#
# Usage:
#   ./install.sh                        # install record hook, zsh dispatch, generic launcher
#   ./install.sh account-1 account-2    # also create account-1-claude, account-2-claude
#
# Idempotent. Backs up ~/.claude/settings.json before editing. Does not log you in; first profile launch still prompts OAuth.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BIN="${CLAUDE_MULTI_ACCOUNT_BIN:-$HOME/.local/bin}"
PROFILES_ROOT="${CLAUDE_PROFILES_ROOT:-$HOME/.claude-profiles}"

DISPATCH_SRC="$ROOT/claude-dispatch.zsh"
RECORD_SRC="$ROOT/claude-profile-record"
LAUNCHER_SRC="$ROOT/claude-profile"

DISPATCH_DST="${CLAUDE_DISPATCH_DIR:-$HOME/.local/share/claude-multi-account}/claude-dispatch.zsh"
RECORD_DST="$BIN/claude-profile-record"
LAUNCHER_DST="$BIN/claude-profile"

timestamp() { date +%Y%m%d%H%M%S; }

backup_file() {
  local f="$1"
  [[ -f "$f" ]] || return 0
  local bak="${f}.bak.$(timestamp)"
  cp -p "$f" "$bak"
  echo "backed up $f -> $bak"
}

install_script() {
  local src="$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  cp "$src" "$dst"
  chmod +x "$dst"
  echo "installed $dst"
}

ensure_settings_hook() {
  local settings="$HOME/.claude/settings.json"
  mkdir -p "$(dirname "$settings")"
  if [[ ! -f "$settings" ]]; then
    printf '%s\n' '{}' >"$settings"
  fi
  backup_file "$settings"
  python3 - "$settings" "$RECORD_DST" <<'PY'
import json, sys
from pathlib import Path

path, record = Path(sys.argv[1]), sys.argv[2]
data = json.loads(path.read_text() or "{}")
hooks = data.setdefault("hooks", {})

def ensure(event: str) -> None:
    entries = hooks.get(event) or []
    if not isinstance(entries, list):
        entries = []
    if "claude-profile-record" in json.dumps(entries):
        print(f"{event}: record hook already present")
        hooks[event] = entries
        return
    entries.append({
        "matcher": "",
        "hooks": [{
            "type": "command",
            "command": record,
            "timeout": 5,
            "async": True,
        }],
    })
    hooks[event] = entries
    print(f"{event}: added record hook")

ensure("SessionStart")
ensure("Stop")
data["hooks"] = hooks
path.write_text(json.dumps(data, indent=2) + "\n")
print(f"updated {path}")
PY
}


make_profile_symlink() {
  local name="$1"
  local link="$BIN/${name}-claude"
  ln -sfn "$LAUNCHER_DST" "$link"
  echo "symlink $link -> claude-profile  (profile: $name)"
  mkdir -p "$PROFILES_ROOT/$name"
}

main() {
  for f in "$DISPATCH_SRC" "$RECORD_SRC" "$LAUNCHER_SRC"; do
    [[ -f "$f" ]] || die "missing $f"
  done

  mkdir -p "$(dirname "$DISPATCH_DST")"; cp "$DISPATCH_SRC" "$DISPATCH_DST"; echo "installed $DISPATCH_DST"
  install_script "$RECORD_SRC" "$RECORD_DST"
  install_script "$LAUNCHER_SRC" "$LAUNCHER_DST"

  mkdir -p "$PROFILES_ROOT"
  chmod 700 "$PROFILES_ROOT" 2>/dev/null || true

  ensure_settings_hook

  if [[ $# -gt 0 ]]; then
    local name
    for name in "$@"; do
      make_profile_symlink "$name"
    done
  else
    echo
    echo "No profile names passed. Create launchers later with:"
    echo "  ln -s $LAUNCHER_DST $BIN/<name>-claude"
    echo "  # or re-run: $0 account-1 account-2"
  fi

  cat <<EOF

Done.

Next:
  1. Main account is unchanged:  claude
  2. Additional account:         <name>-claude --share-history
     First launch prompts OAuth for that login only.
  3. Add to ~/.zshrc so `claude --resume <id>` reopens sessions on their account:
       source $DISPATCH_DST
  4. Map file: $PROFILES_ROOT/session-map.json (written by the SessionStart/Stop hook)
  5. Optional check, after one session on an additional account:
       zsh -ic '_claude_dispatch_profile --resume <session-id>'   # prints the profile name

See workflows/claude-multi-account-resume.md
EOF
}

die() { echo "install.sh: $*" >&2; exit 1; }

main "$@"
