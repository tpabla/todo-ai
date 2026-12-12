-- Rex backend. Like tmux: an agent is a terminal block whose foreground
-- command is in config.agent_commands.
--
-- An agent is { id, kind, cwd, title }; id is a Rex block id (block:01a2...).

local backend = require('todo-ai.backend')

local M = {}

local TERMINAL = 'com.superlogical.terminal'

local function rex(run, ...)
    return vim.json.decode((run or backend.run)({ 'rex', ... }),
        { luanil = { object = true, array = true } })
end

-- Which agent command a process is. A native claude install is a symlink to
-- a file named after its version, so the process name alone is not enough.
local function agent_kind(process, commands)
    for _, candidate in ipairs({ process.name, process.argv0, process.invoked_path }) do
        local base = vim.fs.basename(candidate)
        if vim.tbl_contains(commands, base) then return base end
    end
end

function M.available(getenv)
    return (getenv or os.getenv)('REX_BLOCK') ~= nil
end

function M.self_pane()
    return os.getenv('REX_BLOCK')
end

-- run(argv) -> stdout string, errors on non-zero exit.
-- Agents in the editor's session; a block id stands in for its session.
function M.list(run)
    local commands = require('todo-ai.config').get('agent_commands')

    local agents = {}
    for _, b in ipairs(rex(run, 'block', 'ls', '--json', '-s', M.self_pane()).blocks or {}) do
        -- a block can close between ls and call
        local ok, p = pcall(rex, run, 'block', 'call', '-b', b.block_id, 'process')
        local fg = b.creator_name == TERMINAL and ok and p.foreground
        local kind = fg and agent_kind(fg, commands)
        if kind then
            local titled, t = pcall(rex, run, 'block', 'call', '-b', b.block_id, 'title')
            table.insert(agents, {
                id = b.block_id,
                kind = kind,
                cwd = fg.cwd,
                title = titled and t.title ~= '' and t.title or b.label,
            })
        end
    end
    return agents
end

-- Splits the editor's block and runs `kind` in the new one.
-- opts: { kind, cwd, direction, size }. Returns the new agent.
function M.spawn(opts, run)
    local made = rex(run, 'split', '-b', M.self_pane(),
        '--split', opts.direction == 'down' and 'below' or 'right',
        '--ratio', backend.percent(opts.size),
        '-c', opts.cwd, '--focus=false', '--json', '--', opts.kind)
    return { id = made.block_ids[1], kind = opts.kind, cwd = opts.cwd }
end

function M.prompt(id, text, run)
    run = run or backend.run
    -- send types the text as given; -- keeps a leading dash from being a flag
    run({ 'rex', 'send', '-b', id, '--', text })
    run({ 'rex', 'send-key', '-b', id, 'enter' })
end

function M.focus(id, run)
    (run or backend.run)({ 'rex', 'focus', id })
end

-- { tab = window, workspace = session } of a block. nil if gone.
function M.location(id, run)
    local ok, d = pcall(rex, run, 'block', 'inspect', id, '--json')
    if not ok or not d.block then return nil end
    return { tab = d.block.window_id, workspace = d.session_id }
end

return M
