# Agent Terminal: Herdr

[Herdr](https://herdr.dev) is the terminal layer for running many coding agents in parallel. Three pieces, one family:

| Piece | What it is | Use it for |
|---|---|---|
| **Herdr TUI** (`herdr`) | A terminal multiplexer for agents with its own server. Workspaces, tabs and panes, agent status per pane, tmux-style keys and mouse | Long-running agent panes in any terminal (Ghostty here), restore after reboot, a phone relay plugin |
| **herdr-core** (`hc`) | A headless runtime: terminals that stay alive, agents that start agents (parent and child), status reported by the program itself (OSC 7501) | Orchestration: a lead agent delegates scoped work to children and hears back |
| **Herdr 2** (desktop app) | The official window onto herdr-core: spaces, tabs, an agents sidebar that nests children under their parent, peek | Watching and steering a herdr-core tree |

The TUI and herdr-core run separate servers and don't share agents. Use whichever fits the job, or both.

## Pattern: one lead per project

In herdr-core, a **lead** is a long-lived agent per project or client area. Its **children** are the working sessions. They run without tabs and show nested under the lead in Herdr 2's sidebar; click one to peek.

```bash
# lead (no parent, survives crashes as a shell in its folder)
hc run --bg --keep --no-parent --name acme --cwd ~/work/acme claude
# a child, reporting back when done or stuck
hc run --bg --parent acme --name fix-login --cwd ~/work/acme/app claude \
  "Fix the login redirect bug. Report with hc send acme when done or stuck."
hc wait --children any        # inside the lead: the next child's news
```

- Children end when their lead ends unless started with `--outlive-parent`. herdr-core can't move a child to a new parent yet, so restarting a lead restarts its family.
- A child's report arrives in the lead as `<hc from="tN name">…</hc>`. Reply with `hc send tN "…"`.
- Lead templates (`~/.config/herdr-core/templates/*.md`) hold the rules: scope children tightly, read before summarizing, ask the person before answering a permission prompt.
- Give each child a short display name with `hc label <child> title="…"` if your sidebar mod shows labels.

## Restore

herdr-core keeps terminals through a core restart. After a reboot, kept terminals come back as shells and agent conversations need resuming. A snapshot job (launchd, every 5 minutes) that records each lead and child (session id, folder, account, model, flags, labels) makes recovery one command: start each missing lead, then its children, each with `--resume <id>` and the right account launcher. Never replay a prompt; reopen idle.

The Herdr TUI restores its own agent panes by typing `claude --resume <id>`; pair it with [claude-multi-account-resume.md](claude-multi-account-resume.md) so each comes back on its account.

## Remote machines

- **herdr-core / Herdr 2:** `hc machine add <ssh-host> --name box`, then `hc run --on box …` or add the machine in Herdr 2's sidebar. Programs and files stay on that machine.
- **Herdr TUI:** saved SSH machines in one combined agent list; `herdr --machine <label> …` from the CLI.
- A private overlay network (Tailscale) keeps these reachable from anywhere without opening ports.

## Gotchas

- Start the core from a clean shell (see the multi-account doc): a core started inside an agent session passes that session's environment to every terminal.
- `hc run` from inside an hc terminal makes the new terminal its child. Pass `--no-parent` for leads.
- Don't run agents inside tmux within Herdr; tmux drops the status escape sequence and the sidebar goes blank.
- Restart an agent only when it's idle: no turn in progress, no background shells or sub-agents, no open prompt, nothing typed in its input box.
