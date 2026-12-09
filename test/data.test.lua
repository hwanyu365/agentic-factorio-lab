local lu = require("luaunit")
local block = require("core.block")
local F = dofile("test/fixtures.lua")

TestData = {}

local function load_prototypes()
  local defined = {}
  local env = setmetatable({
    data = { extend = function(_, list) for _, p in ipairs(list) do defined[#defined + 1] = p end end },
  }, { __index = _G })
  local chunk = assert(loadfile("mod/data.lua", "t", env))
  chunk()
  return defined
end

local allowed_types = { ["selection-tool"] = true, shortcut = true, ["custom-input"] = true }

TestData["test TC#24 데이터 단계가 정의하는 아이템은 커서 전용 선택 도구뿐이고 건물·타일은 없다"] = function()
  local defined = load_prototypes()
  lu.assertTrue(#defined > 0)
  local tools = 0
  for _, p in ipairs(defined) do
    lu.assertTrue(allowed_types[p.type], "unexpected prototype type " .. tostring(p.type))
    if p.type == "selection-tool" then
      tools = tools + 1
      local flags = {}
      for _, f in ipairs(p.flags or {}) do flags[f] = true end
      lu.assertTrue(flags["only-in-cursor"], p.name)
      lu.assertTrue(flags["spawnable"], p.name)
    end
  end
  lu.assertEquals(tools, 1)
end

TestData["test TC#24 생성 결과에는 입력으로 받은 기본 게임 건물 이름만 나온다"] = function()
  local cases = { F.production({ target = 2000, planet = "fulgora" }), F.mining({ target = 100000 }) }
  for _, input in ipairs(cases) do
    local names = {
      [input.belt.name] = true, [input.inserter] = true, [input.pole.name] = true,
      [input.rail] = true, [input.stop] = true, [input.rod.name] = true, [input.signal] = true,
      [input.curved_a] = true, [input.curved_b] = true, [input.half_diagonal] = true,
    }
    if input.machine then names[input.machine.name] = true end
    if input.drill then names[input.drill.name] = true end
    local plan = assert(block.generate(input))
    for _, b in ipairs(plan.blocks) do
      for _, e in ipairs(b.entities) do lu.assertTrue(names[e.name], e.name) end
    end
  end
end

TestData["test TC#468 선택 도구는 끌기 중 이벤트를 켜고 일반·Shift 선택 모드가 영역만 고른다"] = function()
  local tools = 0
  for _, p in ipairs(load_prototypes()) do
    if p.type == "selection-tool" then
      tools = tools + 1
      lu.assertTrue(p.send_pre_selection_events, p.name)
      lu.assertEquals(p.select.mode, { "nothing" }, p.name)
      lu.assertEquals(p.alt_select.mode, { "nothing" }, p.name)
    end
  end
  lu.assertEquals(tools, 1)
end

TestData["test TC#553 lua 동작 단축 버튼은 같은 이름의 단축키를 툴팁 키로 가리킨다"] = function()
  local inputs, n = {}, 0
  local defined = load_prototypes()
  for _, p in ipairs(defined) do
    if p.type == "custom-input" then inputs[p.name] = true end
  end
  for _, p in ipairs(defined) do
    if p.type == "shortcut" and p.action == "lua" then
      n = n + 1
      lu.assertEquals(p.associated_control_input, p.name)
      lu.assertTrue(inputs[p.name], p.name)
    end
  end
  lu.assertTrue(n > 0)
end

TestData["test TC#587 창 단축 버튼은 켜고 끄는 버튼이고 선택 도구 단축 버튼은 아니다"] = function()
  local toggleable = {}
  for _, p in ipairs(load_prototypes()) do
    if p.type == "shortcut" then toggleable[p.name] = p.toggleable == true end
  end
  lu.assertEquals(toggleable, { ["afl-toggle-window"] = true, ["afl-block-selector"] = false })
end
