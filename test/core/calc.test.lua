local lu = require("luaunit")
local calc = require("core.calc")
local F = dofile("test/fixtures.lua")

TestCalc = {}

local function ctx(extra)
  local c = { enabled = { ["iron-gear-wheel"] = true }, unlocked_by = {}, research_prod = 0 }
  for k, v in pairs(extra or {}) do c[k] = v end
  return c
end

TestCalc["test TC#6 톱니 60/분과 조립기 2 는 기계 1대와 철판 120/분이다"] = function()
  local plan = calc.plan(F.gear(), F.am2(), 60, ctx())
  lu.assertEquals(plan.per_machine, 90)
  lu.assertEquals(plan.machines, 1)
  lu.assertEquals(plan.ingredients, { ["iron-plate"] = 120 })
end

TestCalc["test TC#6 기본 생산성과 연구 생산성이 기계당 생산량에 곱해지고 재료량을 줄인다"] = function()
  local machine = F.am2()
  machine.base_productivity = 0.5
  local plan = calc.plan(F.gear(), machine, 270, ctx({ research_prod = 0.5 }))
  lu.assertEquals(plan.per_machine, 180)
  lu.assertEquals(plan.machines, 2)
  lu.assertEquals(plan.ingredients, { ["iron-plate"] = 270 })
end

TestCalc["test TC#7 해금되지 않은 레시피는 해금 기술과 함께 거부된다"] = function()
  local plan, err = calc.plan(F.gear(), F.am2(), 60, ctx({
    enabled = {},
    unlocked_by = { ["iron-gear-wheel"] = "automation" },
  }))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "locked", tech = "automation" })
end
