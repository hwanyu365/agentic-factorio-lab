local lu = require("luaunit")
local validate = require("directive.validate")
local execute = require("directive.execute")

local function ctx()
  return { surfaces = { nauvis = { planet = "nauvis", has_grid = true, blocks = { [1] = { [2] = {} } } } } }
end

local function directive()
  return {
    schema = "afl.directive/1",
    id = "d-1",
    actions = {
      { type = "todo", text = "a" },
      { type = "mark_upgrade", surface = "nauvis", bx = 1, by = 2 },
      { type = "alert", text = "b" },
      { type = "mark_deconstruct", surface = "nauvis", bx = 1, by = 2 },
    },
  }
end

local function spy_handlers(overrides)
  local calls = {}
  local handlers = {}
  local types = { "place_block", "place_rails", "mark_upgrade", "map_pin", "todo", "alert", "mark_deconstruct" }
  for _, t in ipairs(types) do
    handlers[t] = function(action, index)
      calls[#calls + 1] = index
      if overrides and overrides[index] then return overrides[index](action) end
      return true
    end
  end
  return handlers, calls
end

TestDirectiveExecute = {}

TestDirectiveExecute["test TC#34 검사만으로는 아무 동작도 실행되지 않고 실행해야 핸들러가 불린다"] = function()
  local handlers, calls = spy_handlers()
  local result = validate.inspect("{}", function() return directive() end, ctx())
  lu.assertTrue(result.ok)
  lu.assertEquals(#calls, 0)

  execute.run(result.directive, {}, handlers, ctx())
  lu.assertEquals(calls, { 1, 2, 3 })
end

TestDirectiveExecute["test TC#40 승인하지 않은 비가역 동작은 실행되지 않는다"] = function()
  local handlers, calls = spy_handlers()
  local record = execute.run(directive(), {}, handlers, ctx())
  lu.assertEquals(calls, { 1, 2, 3 })
  lu.assertEquals(record.results[4], { index = 4, status = "skipped", reason = "not-approved" })
end

TestDirectiveExecute["test TC#40 승인한 비가역 동작은 실행된다"] = function()
  local handlers, calls = spy_handlers()
  local record = execute.run(directive(), { [4] = true }, handlers, ctx())
  lu.assertEquals(calls, { 1, 2, 3, 4 })
  lu.assertEquals(record.results[4], { index = 4, status = "ok" })
end

TestDirectiveExecute["test TC#40 승인 표시는 가역 동작의 실행 여부를 바꾸지 않는다"] = function()
  local handlers, calls = spy_handlers()
  execute.run(directive(), { [1] = false, [2] = false }, handlers, ctx())
  lu.assertEquals(calls, { 1, 2, 3 })
end

TestDirectiveExecute["test TC#41 한 동작이 error 를 내도 나머지를 실행하고 동작별 결과를 기록한다"] = function()
  local handlers, calls = spy_handlers({ [2] = function() error("ghost overlap", 0) end })
  local record = execute.run(directive(), { [4] = true }, handlers, ctx())
  lu.assertEquals(calls, { 1, 2, 3, 4 })
  lu.assertEquals(record, {
    id = "d-1",
    results = {
      { index = 1, status = "ok" },
      { index = 2, status = "failed", reason = "ghost overlap" },
      { index = 3, status = "ok" },
      { index = 4, status = "ok" },
    },
  })
end

TestDirectiveExecute["test TC#41 한 동작이 false 와 사유를 돌려주면 실패로 기록하고 계속한다"] = function()
  local handlers, calls = spy_handlers({ [1] = function() return false, "no space" end })
  local record = execute.run(directive(), {}, handlers, ctx())
  lu.assertEquals(calls, { 1, 2, 3 })
  lu.assertEquals(record.results[1], { index = 1, status = "failed", reason = "no space" })
  lu.assertEquals(record.results[2], { index = 2, status = "ok" })
end

TestDirectiveExecute["test TC#41 error 가 문자열이 아니어도 사유를 문자열로 기록한다"] = function()
  local handlers = spy_handlers({ [3] = function() error({ code = 1 }) end })
  local record = execute.run(directive(), {}, handlers, ctx())
  lu.assertEquals(record.results[3].status, "failed")
  lu.assertEquals(type(record.results[3].reason), "string")
end

TestDirectiveExecute["test TC#43 코드 모양 text 는 실행되지 않고 핸들러에 그대로 전달된다"] = function()
  local code = "AFL_EXECUTED = true"
  local d = directive()
  d.actions[3].text = code
  local got
  local handlers = spy_handlers({ [3] = function(action) got = action.text return true end })
  execute.run(d, {}, handlers, ctx())
  lu.assertEquals(got, code)
  lu.assertNil(rawget(_G, "AFL_EXECUTED"))
end

TestDirectiveExecute["test TC#57 검사를 통과하지 못하는 지시서는 실행 직전 다시 거부되고 아무 동작도 실행하지 않는다"] = function()
  local handlers, calls = spy_handlers()
  local d = directive()
  d.actions[2] = { type = "run_lua", text = "x" }
  local record = execute.run(d, { [4] = true }, handlers, ctx())
  lu.assertEquals(calls, {})
  lu.assertEquals(record, {
    id = "d-1",
    rejected = { path = "actions[2].type", reason = "unknown-action", value = "run_lua" },
    results = {},
  })
end

TestDirectiveExecute["test TC#57 미리보기 뒤 대상 블록이 사라지면 실행 직전 거부된다"] = function()
  local handlers, calls = spy_handlers()
  local c = ctx()
  c.surfaces.nauvis.blocks = {}
  local record = execute.run(directive(), { [4] = true }, handlers, c)
  lu.assertEquals(calls, {})
  lu.assertEquals(record.rejected, { path = "actions[2]", reason = "no-block" })
end

TestDirectiveExecute["test TC#57 승인 표가 없으면 승인 없음으로 보고 비가역 동작만 건너뛴다"] = function()
  local handlers, calls = spy_handlers()
  local record = execute.run(directive(), nil, handlers, ctx())
  lu.assertEquals(calls, { 1, 2, 3 })
  lu.assertEquals(record.results[4], { index = 4, status = "skipped", reason = "not-approved" })
end

TestDirectiveExecute["test TC#99 ctx 나 handlers 가 테이블이 아니면 아무 동작도 실행하지 않고 wrong-type 으로 거부한다"] = function()
  local handlers, calls = spy_handlers()
  for _, args in ipairs({ { handlers, nil }, { nil, ctx() }, { "x", ctx() }, { handlers, 1 } }) do
    local record = execute.run(directive(), { [4] = true }, args[1], args[2])
    lu.assertEquals(record, { id = "d-1", rejected = { path = "", reason = "wrong-type" }, results = {} })
  end
  lu.assertEquals(calls, {})
end

TestDirectiveExecute["test TC#101 핸들러가 안내 표와 함께 실패하면 사유는 안내 code 이고 안내 표가 함께 남는다"] = function()
  local n = { code = "overlap", count = 3, boxes = { {} } }
  local handlers = spy_handlers({ [1] = function() return false, n end })
  local record = execute.run(directive(), {}, handlers, ctx())
  lu.assertEquals(record.results[1], {
    index = 1, status = "failed", reason = "overlap", notice = { code = "overlap", count = 3 },
  })
  lu.assertEquals(record.results[2], { index = 2, status = "ok" })
end
