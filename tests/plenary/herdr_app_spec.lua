local herdr_app = require('todo-ai.herdr_app')

local function fixture(name)
  local f = assert(io.open('tests/fixtures/' .. name, 'r'))
  local s = f:read('*a')
  f:close()
  return s
end

-- Fake runner keyed by program and subcommand ("hc ls", "herdr-app do", ...).
local function runner(responses)
  local calls = {}
  local run = function(argv)
    table.insert(calls, argv)
    local r = responses[argv[1] .. ' ' .. argv[2]]
    if type(r) == 'function' then return r(argv) end
    if r == nil then error('unexpected: ' .. table.concat(argv, ' ')) end
    return r
  end
  return run, calls
end

local function find(calls, sub)
  for _, argv in ipairs(calls) do
    if argv[1] .. ' ' .. argv[2] == sub then return argv end
  end
end

describe("herdr_app", function()
  local saved

  before_each(function()
    saved = vim.env.HC_TERMINAL_ID
    vim.env.HC_TERMINAL_ID = 't2'
  end)

  after_each(function()
    vim.env.HC_TERMINAL_ID = saved
  end)

  it("is available inside an hc terminal", function()
    assert.is_true(herdr_app.available(function(k) return ({ HC_TERMINAL_ID = 't2' })[k] end))
    assert.is_false(herdr_app.available(function() return nil end))
  end)

  it("identifies itself by its terminal address", function()
    assert.equals('t2', herdr_app.self_pane())
  end)

  describe("list", function()
    -- t2 is the editor's shell: hc names its program but it reports no status.
    -- t1's terminal started in /work; its agent runs in /work/app.
    -- t1 and t2 share a tab, so t1 is told apart by its terminal title; t3
    -- cannot be read and falls back to its tab.
    local function list_runner()
      return runner({
        ['hc get'] = function(argv)
          if argv[3] == 't2' then return fixture('hc_get.json') end
          if argv[3] == 't1' then return fixture('hc_get_agent.json') end
          error('no terminal ' .. argv[3])
        end,
        ['hc ls'] = fixture('hc_ls.json'),
      })
    end

    it("returns the agent terminals in the editor's space, skipping shells", function()
      local run, calls = list_runner()
      assert.same({
        { id = 't1', kind = 'claude-code', cwd = '/work/app', title = 'Fix login bug' },
        { id = 't3', kind = 'pi', cwd = '/work/app/api', title = 'App / api', name = 'reviewer' },
      }, herdr_app.list(run))
      assert.same({ 'hc', 'get', 't2', '--json' }, find(calls, 'hc get'))
      assert.same({ 'hc', 'ls', '--json', '--label', 'herdr.space=sp1' }, find(calls, 'hc ls'))
    end)

    it("returns nothing when the space has no agents", function()
      local run = runner({
        ['hc get'] = fixture('hc_get.json'),
        ['hc ls'] = '{"terminals":[{"address":"t2","cwd":"/work/app","state":"live"}]}',
      })
      assert.same({}, herdr_app.list(run))
    end)

    it("errors when the editor's terminal is in no space", function()
      local run = runner({ ['hc get'] = '{"address":"t2","state":"live","labels":{}}' })
      assert.has_error(function() herdr_app.list(run) end)
    end)
  end)

  describe("location", function()
    it("reads a terminal's tab and space from its labels", function()
      local run = runner({ ['hc get'] = fixture('hc_get.json') })
      assert.same({ tab = 'tb1', workspace = 'sp1' }, herdr_app.location('t2', run))
    end)

    it("returns nil for a terminal that is gone", function()
      local run = runner({ ['hc get'] = function() error('no terminal "t99"') end })
      assert.is_nil(herdr_app.location('t99', run))
    end)

    it("returns nil for a finished terminal", function()
      local run = runner({
        ['hc get'] = '{"address":"t2","state":"finished","labels":{"herdr.space":"sp1","herdr.tab":"tb1"}}',
      })
      assert.is_nil(herdr_app.location('t2', run))
    end)
  end)

  describe("commands", function()
    it("prompts an agent", function()
      local run, calls = runner({ ['hc send'] = '' })
      herdr_app.prompt('t1', 'what does this do?', run)
      assert.same({ 'hc', 'send', 't1', 'what does this do?' }, calls[1])
    end)

    it("focuses an agent", function()
      local run, calls = runner({ ['herdr-app do'] = '{}' })
      herdr_app.focus('t1', run)
      assert.same({ 'herdr-app', 'do', 'agent.focus', '--terminal', 't1' }, calls[1])
    end)
  end)

  describe("spawn", function()
    it("starts the agent and places it beside the editor", function()
      local run, calls = runner({
        ['hc ls'] = fixture('hc_ls.json'),
        ['hc run'] = fixture('hc_run.json'),
        ['herdr-app do'] = '{}',
      })
      local agent = herdr_app.spawn({ kind = 'claude', cwd = '/work/app', direction = 'down' }, run)

      assert.same({ 'hc', 'run', '--bg', '--json', '--keep', '--no-parent',
        '--name', 'app', '--cwd', '/work/app', '--', 'claude' }, find(calls, 'hc run'))
      assert.same({ 'herdr-app', 'do', 'terminal.keep', '--terminal', 't9', '--place', 'down' },
        find(calls, 'herdr-app do'))
      assert.same({ id = 't9', kind = 'claude', cwd = '/work/app', name = 'app' }, agent)
    end)

    it("suffixes the name when a live terminal already has it", function()
      local run, calls = runner({
        ['hc ls'] = '{"terminals":[{"address":"t1","name":"reviewer"},{"address":"t4","name":"reviewer-2"}]}',
        ['hc run'] = fixture('hc_run.json'),
        ['herdr-app do'] = '{}',
      })
      herdr_app.spawn({ kind = 'claude', cwd = '/w/reviewer', direction = 'right' }, run)
      assert.equals('reviewer-3', find(calls, 'hc run')[8])
    end)
  end)
end)
