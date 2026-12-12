local rex = require('todo-ai.rex')

local function fixture(name)
  local f = assert(io.open('tests/fixtures/' .. name, 'r'))
  local s = f:read('*a')
  f:close()
  return s
end

-- Fake runner keyed by subcommand ("split", "send", "block ls", "block call
-- process", ...). A response is stdout or a function of argv.
local function runner(responses)
  local calls = {}
  local run = function(argv)
    table.insert(calls, argv)
    local key = argv[2]
    if key == 'block' then
      key = key .. ' ' .. argv[3]
      if argv[3] == 'call' then key = key .. ' ' .. argv[6] end
    end
    local r = responses[key]
    if type(r) == 'function' then return r(argv) end
    if r == nil then error('unexpected: ' .. table.concat(argv, ' ')) end
    return r
  end
  return run, calls
end

describe("rex", function()
  local saved

  before_each(function()
    saved = vim.env.REX_BLOCK
    vim.env.REX_BLOCK = 'block:ed1'
    package.loaded['todo-ai.config'] = nil
    require('todo-ai.config').setup({})
  end)

  after_each(function()
    vim.env.REX_BLOCK = saved
  end)

  it("is available inside a Rex block", function()
    assert.is_true(rex.available(function(k) return ({ REX_BLOCK = 'block:ed1' })[k] end))
    assert.is_false(rex.available(function() return nil end))
  end)

  it("identifies itself by its block id", function()
    assert.equals('block:ed1', rex.self_pane())
  end)

  describe("list", function()
    -- ed1 runs nvim, sh1 an idle shell, fs1 is not a terminal, gone closed
    -- after ls. ag1 has a terminal title; ag2 falls back to its label.
    local function list_runner(ls)
      local processes = vim.json.decode(fixture('rex_process.json'))
      return runner({
        ['block ls'] = ls or fixture('rex_block_ls.json'),
        ['block call process'] = function(argv)
          local p = processes[argv[5]]
          if not p then error('block target "' .. argv[5] .. '" not found') end
          return vim.json.encode(p)
        end,
        ['block call title'] = function(argv)
          if argv[5] == 'block:ag1' then return '{"title":"Fix login bug","owner":{"pid":20,"name":"claude"}}' end
          return '{"title":""}'
        end,
      })
    end

    it("returns the blocks running an agent command, skipping the rest", function()
      local run, calls = list_runner()
      assert.same({
        { id = 'block:ag1', kind = 'claude', cwd = '/work/app', title = 'Fix login bug' },
        { id = 'block:ag2', kind = 'pi', cwd = '/work/app/api', title = 'reviewer' },
      }, rex.list(run))
      assert.same({ 'rex', 'block', 'ls', '--json', '-s', 'block:ed1' }, calls[1])
    end)

    it("follows config.agent_commands", function()
      require('todo-ai.config').setup({ agent_commands = { 'pi' } })
      local agents = rex.list((list_runner()))
      assert.equals(1, #agents)
      assert.equals('block:ag2', agents[1].id)
    end)

    it("returns nothing when the session has no agents", function()
      local run = list_runner('{"blocks":[{"block_id":"block:ed1","label":"shell",'
        .. '"creator_name":"com.superlogical.terminal","window_id":"window:w1"}]}')
      assert.same({}, rex.list(run))
    end)

    it("errors when the session cannot be listed", function()
      local run = runner({ ['block ls'] = function() error('session not found') end })
      assert.has_error(function() rex.list(run) end)
    end)
  end)

  describe("location", function()
    it("reads a block's window and session", function()
      local run, calls = runner({ ['block inspect'] = fixture('rex_block_inspect.json') })
      assert.same({ tab = 'window:w1', workspace = 'session:s1' }, rex.location('block:ag1', run))
      assert.same({ 'rex', 'block', 'inspect', 'block:ag1', '--json' }, calls[1])
    end)

    it("returns nil for a block that is gone", function()
      local run = runner({ ['block inspect'] = function() error('block target not found') end })
      assert.is_nil(rex.location('block:zz', run))
    end)
  end)

  describe("commands", function()
    it("types the prompt, then presses enter", function()
      local run, calls = runner({ ['send'] = '', ['send-key'] = '' })
      rex.prompt('block:ag1', 'what does this do?', run)
      assert.same({
        { 'rex', 'send', '-b', 'block:ag1', '--', 'what does this do?' },
        { 'rex', 'send-key', '-b', 'block:ag1', 'enter' },
      }, calls)
    end)

    it("passes awkward text through unchanged", function()
      local run, calls = runner({ ['send'] = '', ['send-key'] = '' })
      local text = '-n "quoted" \'single\'\nsecond line'
      rex.prompt('block:ag1', text, run)
      assert.equals(text, calls[1][6])
    end)

    it("focuses an agent by its full id", function()
      local run, calls = runner({ ['focus'] = '' })
      rex.focus('block:ag1', run)
      assert.same({ 'rex', 'focus', 'block:ag1' }, calls[1])
    end)
  end)

  describe("spawn", function()
    it("splits the editor's block without taking focus", function()
      local run, calls = runner({ ['split'] = fixture('rex_split.json') })
      local agent = rex.spawn({ kind = 'claude', cwd = '/work/app', direction = 'right', size = 0.3 }, run)

      assert.same({ 'rex', 'split', '-b', 'block:ed1', '--split', 'right', '--ratio', '30',
        '-c', '/work/app', '--focus=false', '--json', '--', 'claude' }, calls[1])
      assert.same({ id = 'block:new1', kind = 'claude', cwd = '/work/app' }, agent)
    end)

    it("splits below for direction down", function()
      local run, calls = runner({ ['split'] = fixture('rex_split.json') })
      rex.spawn({ kind = 'pi', cwd = '/w', direction = 'down', size = 0.3 }, run)
      assert.equals('below', calls[1][6])
    end)
  end)
end)
