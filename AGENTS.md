# TODO-AI Development Guidelines

## Architecture

todo-ai pairs Neovim with any coding agent running beside it in herdr, herdr-app, Rex or tmux.
It has no harness-specific code: agents drive the editor through one CLI, and
the editor talks to agents through the multiplexer.

### Components

- **`bin/todo-ai`** — CLI agents run (`context`, `open`, `diff`, `reload`, `slides`, `which`). A shell wrapper around `nvim -l`
- **`lua/todo-ai/cli.lua`** — CLI logic: editor resolution, argument parsing, calls into the editor (child `nvim --remote-expr` with a deadline, so a stuck editor cannot hang an agent)
- **`lua/todo-ai/init.lua`** — Attach/spawn/send/focus + `remote_*` functions the CLI calls
- **`lua/todo-ai/slides.lua`** — Deck parsing and the slides split above the code window
- **`lua/todo-ai/herdr.lua`**, **`herdr_app.lua`**, **`rex.lua`**, **`tmux.lua`** — Multiplexer backends: `available`, `self_pane`, `list`, `spawn`, `prompt`, `focus`, `location`
- **`lua/todo-ai/backend.lua`** — Shared by the backends: `run` (argv → stdout, errors on failure) and `unique_name`
- **`lua/todo-ai/visual.lua`** — Visual selection → prompt
- **`lua/todo-ai/config.lua`** — Configuration
- **`plugin/todo-ai.vim`** — Commands + keymaps
- **`skills/neovim/`** — Tells agents when to call `todo-ai`; **`skills/scan/`** — resolves `AGENT:` comments

### Flow

1. `:TodoAI` lists agents in the editor's herdr workspace / herdr-app space / Rex session / tmux session; spawns one when there are none, otherwise always asks
2. Attaching writes `/tmp/todo-ai/agents/<agent pane id>` containing this editor's socket
3. nvim → agent: `herdr agent prompt` / `hc send` / `rex send` / `tmux send-keys`
4. agent → nvim: `todo-ai <command>` connects to the editor's socket over msgpack-rpc and calls `require('todo-ai').remote_*`
5. Buffers reload via `autoread` + a `checktime` timer while attached
6. The agent MUST NOT commit — the user reviews the diff and commits

### Editor resolution (`cli.resolve`)

First step yielding exactly one live editor wins:

1. **attached** — `/tmp/todo-ai/agents/<backend.self_pane()>` (`$HERDR_PANE_ID`, `$TMUX_PANE`, `$REX_BLOCK` or `$HC_TERMINAL_ID`) names a live socket
2. **same tab** — exactly one editor in the agent's herdr tab / herdr-app tab / Rex window / tmux window
3. **cwd** — nearest by path ancestry: exact > nearest parent > nearest child
4. otherwise error listing the candidates; never guess

- An agent inside a multiplexer only sees editors in its own workspace/space/session
- Editors are found from nvim's default sockets; one without this plugin loaded is invisible
- Pane ids, tabs and workspaces are read live on every call; nothing is cached
- Paths crossing the boundary are absolute, resolved by the sender; `remote_open` refuses relative paths
- Ancestry compares realpaths, so `/var/...` matches `/private/var/...` on darwin

### Backends

- Innermost wins: herdr, then tmux, then Rex, then herdr-app (herdr panes can run inside tmux; both inherit `$REX_BLOCK` inside a Rex block and `$HC_TERMINAL_ID` inside a herdr-app terminal)
- herdr detects agents itself; herdr-app terminals are agents when `hc ls` gives them a `status` (shells get `agent` but no status); tmux matches `pane_current_command` against `agent_commands`, Rex the block's `foreground.name`
- herdr scoping uses `herdr pane current`, not `$HERDR_WORKSPACE_ID`, which goes stale when a pane moves
- herdr-app: a terminal's space/tab are its `herdr.space`/`herdr.tab` labels; `hc ls` gives the terminal's starting cwd, the agent's is `foreground.cwd` from `hc get`
- Rex: a block id stands in for its session (`-s <block>`); the Rex CLI calls a tab a window and a pane a block
- `tmux display-message` exits 0 for dead panes — check for empty output

## Principles

- **Harness-agnostic.** No code for a particular agent. New agents need only the skill or one instruction line.
- **The agent pulls, the editor pushes.** No hooks, MCP servers or extensions.
- **Fail fast.** `error()` not `vim.notify` for failures; the CLI exits non-zero with the reason.
- **Never commit.** The agent must not run `git commit`.

## Code guidelines

- Use `vim.api.nvim_*` over `vim.fn.*`
- Side effects are injected (`run` in backends, `deps` in `cli` and `init`) so logic is testable without herdr, herdr-app, Rex, tmux or a second nvim

## Testing

```bash
make test          # plenary tests
make lint          # dead code detection
```
