# claude-dispatch.zsh: reopen each Claude session on the account that started it.
#
# Source from ~/.zshrc:   source ~/.local/share/claude-multi-account/claude-dispatch.zsh
#
# `claude` stays your main account. `<name>-claude` (a claude-profile symlink)
# starts a session on an additional account. claude-profile-record writes
# session_id -> profile to ~/.claude-profiles/session-map.json, so
# `claude --resume <id>` here, or a terminal multiplexer that restores sessions
# by typing that command (the Herdr TUI does), reopens it on the right account.
# `command claude` skips the lookup.

: "${CLAUDE_PROFILES_ROOT:=$HOME/.claude-profiles}"
: "${CLAUDE_PROFILE_MAP:=$CLAUDE_PROFILES_ROOT/session-map.json}"

_claude_session_id() {
  local -a a=("$@")
  local i=1
  while (( i <= $#a )); do
    case "${a[i]}" in
      --resume|--session-id|-r)
        if (( i < $#a )) && [[ "${a[i+1]}" != -* ]]; then
          print -r -- "${a[i+1]}"
          return 0
        fi
        ;;
      --resume=*|--session-id=*)
        print -r -- "${a[i]#*=}"
        return 0
        ;;
    esac
    (( i++ ))
  done
  return 1
}

# Profile name for a session id, or nothing.
_claude_profile_from_map() {
  local sid="$1"
  [[ -n "$sid" && -f "$CLAUDE_PROFILE_MAP" ]] || return 1
  python3 - "$CLAUDE_PROFILE_MAP" "$sid" "$CLAUDE_PROFILES_ROOT" <<'PY'
import json, sys
from pathlib import Path
map_path, sid, root = Path(sys.argv[1]), sys.argv[2], sys.argv[3].rstrip("/") + "/"
try:
    entry = json.loads(map_path.read_text()).get(sid)
except Exception:
    raise SystemExit(1)
profile, cfg = "", ""
if isinstance(entry, dict):
    profile = str(entry.get("profile") or "").strip()
    cfg = entry.get("configDir") or entry.get("config_dir") or ""
elif isinstance(entry, str):
    cfg = entry
if not profile and str(cfg).startswith(root):
    profile = str(cfg)[len(root):].split("/", 1)[0]
if profile and (Path(root) / profile).is_dir():
    print(profile)
    raise SystemExit(0)
raise SystemExit(1)
PY
}

_claude_dispatch_profile() {
  if [[ -n "${CLAUDE_PROFILE:-}" && -d "$CLAUDE_PROFILES_ROOT/$CLAUDE_PROFILE" ]]; then
    print -r -- "$CLAUDE_PROFILE"; return 0
  fi
  if [[ "${CLAUDE_CONFIG_DIR:-}" == "$CLAUDE_PROFILES_ROOT"/* ]]; then
    local rest="${CLAUDE_CONFIG_DIR#$CLAUDE_PROFILES_ROOT/}"
    print -r -- "${rest%%/*}"; return 0
  fi
  local sid mapped
  if sid="$(_claude_session_id "$@")" && mapped="$(_claude_profile_from_map "$sid")"; then
    print -r -- "$mapped"; return 0
  fi
  return 1
}

claude() {
  local profile
  if profile="$(_claude_dispatch_profile "$@")"; then
    if (( $+commands[${profile}-claude] )); then
      command "${profile}-claude" "$@"
    else
      command claude-profile "$profile" "$@"
    fi
    return
  fi
  command claude "$@"
}
