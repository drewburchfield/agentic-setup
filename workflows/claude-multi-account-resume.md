# Multi-Account Claude Resume

Run several Claude Code logins at once, each as its own sticky seat, and have every session come back under the login that started it: when you resume it by hand, when the Herdr TUI restores its panes, or when a herdr-core supervisor rebuilds its agents.

Each seat stays bound to one account for its whole life. Resume reattaches that binding.

Scripts: [`scripts/claude-multi-account/`](../scripts/claude-multi-account/). Terminal side: [herdr-agent-terminal.md](herdr-agent-terminal.md).

## Vocabulary

| Term | Meaning |
|------|---------|
| **Main account** | The default install: bare `claude`, config dir `~/.claude` |
| **Additional account** | Another login under `~/.claude-profiles/<name>` |
| **Profile launcher** | The command that starts Claude on one additional account, e.g. `account-1-claude` |
| **Session map** | `~/.claude-profiles/session-map.json`: session id → profile |

## The problem

Claude Code picks credentials and transcript storage from `CLAUDE_CONFIG_DIR` (default `~/.claude`). Anything that restores a session rebuilds roughly:

```text
claude --resume <session-id> [flags]
```

That command carries no account. A session started on an additional account reopens on the main one unless something looks up where it came from.

## Architecture

```text
account-1-claude ──► claude-profile ──► exec claude  (CLAUDE_CONFIG_DIR=~/.claude-profiles/account-1)
                                            │
                     SessionStart/Stop hook ▼
                     claude-profile-record ──► ~/.claude-profiles/session-map.json
                                                           ▲
claude --resume <id> ──► zsh claude() (claude-dispatch.zsh) ┘ ──► account-1-claude --resume <id>
```

- **`claude-profile`** (symlinked as `<name>-claude`) sets `CLAUDE_CONFIG_DIR` and `CLAUDE_PROFILE`, shares skills and settings from `~/.claude` by symlink, and execs the real binary.
- **`claude-profile-record`** runs on SessionStart and Stop and writes the session's profile to the map.
- **`claude-dispatch.zsh`** defines a `claude` function. When the arguments name a session in the map, it runs that profile's launcher; otherwise it runs the main account. `command claude` skips it.

## Install

```bash
cd scripts/claude-multi-account
./install.sh account-1 account-2
echo 'source ~/.local/share/claude-multi-account/claude-dispatch.zsh' >> ~/.zshrc
```

First launch of each launcher prompts OAuth for that login only. `--share-history` symlinks `projects/` and `history.jsonl` to the main account, so every account can resume every conversation.

## Day-to-day

```bash
account-1-claude --share-history      # new session on account 1
claude                                # main account
claude --resume <id>                  # reopens on whichever account started <id>
```

## With Herdr

- **Herdr TUI.** On restore it types `claude --resume <id>` into each agent pane's shell. The zsh function routes it to the right account. Nothing else to configure.
- **herdr-core and Herdr 2 desktop.** `hc run` starts programs directly, without your shell's functions, so name the launcher explicitly: `hc run --bg --name review --cwd <repo> account-1-claude --share-history --resume <id>`. A small snapshot script that records each session's account (from its config dir) and replays the right launcher makes "restore everything" one command. See [herdr-agent-terminal.md](herdr-agent-terminal.md).

## Checks

```bash
# after one session on account-1:
zsh -ic '_claude_dispatch_profile --resume <session-id>'   # prints: account-1
zsh -ic '_claude_dispatch_profile --resume 00000000-0000-0000-0000-000000000000' || echo main
```

## Gotchas

- **Start herdr-core (or any long-lived supervisor) from a clean shell.** A core started from inside a Claude Code session inherits `CLAUDE_CODE_CHILD_SESSION`, which turns off transcript saving for every agent it launches, along with that session's other variables. Use `env -i HOME=… USER=… SHELL=… /bin/zsh -lic 'hc server restart'`.
- **A forked session (`--fork-session`) writes no transcript until its first new turn.** Resuming the fork's id fails with "No conversation found". Resume the source session instead.
- **Keep the map out of any one tool's folder.** It outlives whichever terminal you use this year.
