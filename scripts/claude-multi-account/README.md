# Claude multi-account resume scripts

Portable pieces for the pattern in
[workflows/claude-multi-account-resume.md](../../workflows/claude-multi-account-resume.md).

Each account runs as its own sticky seat, side by side; nothing switches accounts. A session reopens on the login that started it (main or additional), whether you resume it by hand or a terminal multiplexer restores it.

| File | Purpose |
|------|---------|
| `claude-profile` | Generic launcher for an additional account; symlink it as `<name>-claude` |
| `claude-profile-record` | Claude SessionStart/Stop hook that records session → profile in `~/.claude-profiles/session-map.json` |
| `claude-dispatch.zsh` | zsh `claude` function: `claude --resume <id>` reopens the session on its recorded account |
| `install.sh` | Installs the above and adds the hook to `~/.claude/settings.json` |

```bash
./install.sh account-1 account-2
echo 'source ~/.local/share/claude-multi-account/claude-dispatch.zsh' >> ~/.zshrc
account-1-claude --share-history   # additional account 1
claude                             # main account (unchanged)
```
