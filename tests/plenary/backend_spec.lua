local backend = require('todo-ai.backend')

describe("backend.run", function()
  it("returns stdout", function()
    assert.equals('hi\n', backend.run({ 'sh', '-c', 'echo hi' }))
  end)

  it("errors with stderr on a non-zero exit", function()
    local ok, err = pcall(backend.run, { 'sh', '-c', 'echo boom >&2; exit 3' })
    assert.is_false(ok)
    assert.matches('sh %-c', err)
    assert.matches('boom', err)
  end)

  it("falls back to stdout when stderr is empty", function()
    local _, err = pcall(backend.run, { 'sh', '-c', 'echo "{\\"error\\":1}"; exit 1' })
    assert.matches('error', err)
  end)
end)

describe("backend.unique_name", function()
  it("lowercases the cwd basename and replaces unsafe characters", function()
    assert.equals('ace-step-1-5', backend.unique_name('/x/ACE-Step-1.5', {}))
  end)

  it("prefixes names that would not start with a letter", function()
    assert.equals('agent-2048', backend.unique_name('/x/2048', {}))
  end)

  it("stays within 32 characters even when suffixed", function()
    local long = '/x/' .. string.rep('a', 40)
    local taken = { [string.rep('a', 28)] = true }
    local name = backend.unique_name(long, taken)
    assert.equals(string.rep('a', 28) .. '-2', name)
    assert.is_true(#name <= 32)
  end)

  it("suffixes past taken names", function()
    assert.equals('app-3', backend.unique_name('/w/app', { app = true, ['app-2'] = true }))
  end)
end)
