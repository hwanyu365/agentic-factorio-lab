local lu = require("luaunit")
local state = require("directive.state")

local function input()
  return {
    tick = 12345,
    surfaces = {
      {
        index = 1,
        name = "nauvis",
        planet = "nauvis",
        grid = {
          origin = { x = 0, y = 0 }, pitch = 100, cars = 5, car_gap = 7, cache = "drop",
        },
        blocks = {
          [2] = {
            [-1] = {
              kind = "production",
              inputs = { recipe = "iron-plate", per_minute = 900 },
              status = "built",
              entities = "drop",
            },
          },
          [-3] = { [5] = { kind = "mining", inputs = { resource = "iron-ore" }, status = "planned" } },
        },
        production = { ["iron-plate"] = { produced = 900, consumed = 850 } },
      },
      { index = 2, name = "vulcanus", planet = "vulcanus", production = {} },
    },
    unlocked = { recipes = { "iron-plate" }, technologies = { "automation" } },
    last_directive = { id = "d-1", results = { { index = 1, status = "ok" } } },
  }
end

TestDirectiveState = {}

TestDirectiveState["test TC#32 상태 직렬화 결과가 4.1 필드를 모두 갖고 schema 가 afl.state/1 이다"] = function()
  local out = state.serialize(input())
  lu.assertEquals(out.schema, "afl.state/1")
  lu.assertEquals(out.tick, 12345)
  lu.assertEquals(out.unlocked, { recipes = { "iron-plate" }, technologies = { "automation" } })
  lu.assertEquals(out.last_directive, { id = "d-1", results = { { index = 1, status = "ok" } } })

  local s = out.surfaces[1]
  lu.assertEquals(s.index, 1)
  lu.assertEquals(s.name, "nauvis")
  lu.assertEquals(s.planet, "nauvis")
  lu.assertEquals(s.grid, { origin = { x = 0, y = 0 }, pitch = 100, cars = 5, car_gap = 7 })
  lu.assertEquals(s.blocks, {
    { bx = -3, by = 5, kind = "mining", inputs = { resource = "iron-ore" }, status = "planned" },
    { bx = 2, by = -1, kind = "production", inputs = { recipe = "iron-plate", per_minute = 900 }, status = "built" },
  })
  lu.assertEquals(s.production, { ["iron-plate"] = { produced = 900, consumed = 850 } })
end

TestDirectiveState["test TC#32 격자·블록·마지막 지시서가 없어도 필드를 빈 값으로 갖는다"] = function()
  local i = input()
  i.last_directive = nil
  local out = state.serialize(i)
  local s = out.surfaces[2]
  lu.assertEquals(s.name, "vulcanus")
  lu.assertNil(s.grid)
  lu.assertEquals(s.blocks, {})
  lu.assertEquals(s.production, {})
  lu.assertEquals(out.last_directive, { results = {} })
end

TestDirectiveState["test TC#32 표면은 index 순으로 나온다"] = function()
  local i = input()
  i.surfaces[1], i.surfaces[2] = i.surfaces[2], i.surfaces[1]
  local out = state.serialize(i)
  lu.assertEquals(out.surfaces[1].index, 1)
  lu.assertEquals(out.surfaces[2].index, 2)
end

TestDirectiveState["test TC#108 실행 직전 거부된 마지막 지시서는 거부 사유와 함께 나간다"] = function()
  local i = input()
  i.last_directive = { id = "d-2", rejected = { path = "actions[1]", reason = "no-block" }, results = {} }
  lu.assertEquals(state.serialize(i).last_directive, {
    id = "d-2", rejected = { path = "actions[1]", reason = "no-block" }, results = {},
  })
end
