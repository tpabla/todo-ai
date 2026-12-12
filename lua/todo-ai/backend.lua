-- Shared by the multiplexer backends (herdr, tmux, rex, herdr_app).

local M = {}

-- argv -> stdout; errors with the command and its output on non-zero exit.
function M.run(argv)
    local r = vim.system(argv, { text = true }):wait()
    if r.code ~= 0 then
        error(string.format('todo-ai: %s failed: %s',
            table.concat(argv, ' ', 1, math.min(3, #argv)),
            vim.trim(r.stderr ~= '' and r.stderr or r.stdout)), 0)
    end
    return r.stdout
end

-- A 0-1 share as a whole percent string: 0.3 -> '30'.
function M.percent(share)
    return tostring(math.floor(share * 100 + 0.5))
end

-- A name from cwd's basename matching [a-z][a-z0-9_-]{0,31}, suffixed -2, -3,
-- ... past the names in `taken` (a set).
function M.unique_name(cwd, taken)
    local base = vim.fs.basename(cwd):lower():gsub('[^a-z0-9_-]', '-')
    if not base:match('^[a-z]') then base = 'agent-' .. base end
    base = base:sub(1, 28)

    local name, n = base, 1
    while taken[name] do
        n = n + 1
        name = base .. '-' .. n
    end
    return name
end

return M
