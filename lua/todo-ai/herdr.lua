-- herdr backend. Every call goes through the herdr CLI, which talks to the
-- session the calling pane belongs to.
--
-- An agent is { id, kind, cwd, title, name }; id is a herdr pane id (w1:p2).

local backend = require('todo-ai.backend')

local M = {}

local function call(run, ...)
    return vim.json.decode((run or backend.run)({ 'herdr', ... })).result
end

local function to_agent(a)
    return {
        id = a.pane_id,
        kind = a.agent,
        cwd = a.cwd,
        title = a.terminal_title_stripped,
        name = a.name,
    }
end

function M.available(getenv)
    return (getenv or os.getenv)('HERDR_ENV') == '1'
end

function M.self_pane()
    return os.getenv('HERDR_PANE_ID')
end

-- run is injectable so parsing is testable without a herdr session.
-- run(argv) -> stdout string, errors on non-zero exit.
-- Agents in the editor's current workspace, read live: env ids go stale
-- when a pane moves.
function M.list(run)
    local workspace = call(run, 'pane', 'current', '--current').pane.workspace_id
    local agents = {}
    for _, a in ipairs(call(run, 'agent', 'list').agents) do
        if a.workspace_id == workspace then
            table.insert(agents, to_agent(a))
        end
    end
    return agents
end

-- Splits the editor's pane and starts an agent of `kind` in it, named so it
-- is unique among live agents (herdr requires that).
-- opts: { kind, cwd, direction, size }. Returns the new agent.
function M.spawn(opts, run)
    local taken = {}
    for _, a in ipairs(call(run, 'agent', 'list').agents) do
        if a.name then taken[a.name] = true end
    end
    local name = backend.unique_name(opts.cwd, taken)

    -- herdr's ratio is the share the split pane (the editor's) keeps
    local pane = call(run, 'pane', 'split', '--current', '--direction', opts.direction,
        '--ratio', tostring(1 - opts.size), '--cwd', opts.cwd, '--no-focus').pane.pane_id
    call(run, 'agent', 'start', name, '--kind', opts.kind, '--pane', pane)

    return { id = pane, kind = opts.kind, cwd = opts.cwd, name = name }
end

function M.prompt(id, text, run)
    call(run, 'agent', 'prompt', id, text)
end

function M.focus(id, run)
    call(run, 'agent', 'focus', id)
end

-- { tab, workspace } of a pane, read live: panes can move. nil if gone.
function M.location(pane_id, run)
    local ok, result = pcall(call, run, 'pane', 'get', pane_id)
    if not ok then return nil end
    return { tab = result.pane.tab_id, workspace = result.pane.workspace_id }
end

return M
