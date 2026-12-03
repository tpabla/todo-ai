-- herdr-app backend. Agents are hc terminals; a terminal's space and tab are
-- its herdr.space / herdr.tab labels.
--
-- An agent is { id, kind, cwd, title, name }; id is an hc terminal address (t6c).

local backend = require('todo-ai.backend')

local M = {}

local function hc(run, ...)
    return vim.json.decode((run or backend.run)({ 'hc', ... }))
end

function M.available(getenv)
    return (getenv or os.getenv)('HC_TERMINAL_ID') ~= nil
end

function M.self_pane()
    return os.getenv('HC_TERMINAL_ID')
end

-- run is injectable so parsing is testable without herdr-app.
-- run(argv) -> stdout string, errors on non-zero exit.
-- Agents in the editor's space, read live: terminals move between tabs.
-- hc names a shell's program too; only agents report a status. ls gives the
-- terminal's starting cwd, so the agent's own comes from get, as does its
-- title: `where` names only the tab, the same for every agent in it.
function M.list(run)
    local here = M.location(M.self_pane(), run)
    if not here then error('todo-ai: this terminal is not in a herdr-app space', 0) end

    local agents = {}
    for _, t in ipairs(hc(run, 'ls', '--json', '--label', 'herdr.space=' .. here.workspace).terminals) do
        if t.agent and t.status then
            local ok, d = pcall(hc, run, 'get', t.address, '--json')
            if not ok then d = {} end
            table.insert(agents, {
                id = t.address,
                kind = t.agent,
                cwd = d.foreground and d.foreground.cwd or t.cwd,
                title = d.title ~= '' and d.title or t.where,
                name = t.name,
            })
        end
    end
    return agents
end

-- Starts `kind` in a terminal without a pane, then places it beside the
-- focused pane (the editor's). No parent, so it outlives the editor.
-- opts: { kind, cwd, direction }. Returns the new agent.
function M.spawn(opts, run)
    run = run or backend.run
    local taken = {}
    for _, t in ipairs(hc(run, 'ls', '--json').terminals) do
        if t.name then taken[t.name] = true end
    end
    local name = backend.unique_name(opts.cwd, taken)

    local id = hc(run, 'run', '--bg', '--json', '--keep', '--no-parent',
        '--name', name, '--cwd', opts.cwd, '--', opts.kind).address
    run({ 'herdr-app', 'do', 'terminal.keep', '--terminal', id, '--place', opts.direction })

    return { id = id, kind = opts.kind, cwd = opts.cwd, name = name }
end

function M.prompt(id, text, run)
    (run or backend.run)({ 'hc', 'send', id, text })
end

function M.focus(id, run)
    (run or backend.run)({ 'herdr-app', 'do', 'agent.focus', '--terminal', id })
end

-- { tab, workspace } of a terminal from its labels. nil if gone, finished or
-- in no space.
function M.location(id, run)
    local ok, t = pcall(hc, run, 'get', id, '--json')
    if not ok or t.state ~= 'live' then return nil end
    local labels = t.labels or {}
    if not labels['herdr.space'] then return nil end
    return { tab = labels['herdr.tab'], workspace = labels['herdr.space'] }
end

return M
