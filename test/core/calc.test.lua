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

TestCalc["test TC#160 결과 수량은 수량 기댓값에 독립 확률과 공유 확률 범위 폭을 곱한다"] = function()
  local function shared(min, max) return { min = min, max = max } end
  local u235 = { amount = 1, independent_probability = 1, shared_probability = shared(0, 0.007) }
  local u238 = { amount = 1, independent_probability = 1, shared_probability = shared(0.007, 1) }
  local ranged = { amount_min = 1, amount_max = 3, independent_probability = 0.5, shared_probability = shared(0, 1) }
  lu.assertAlmostEquals(calc.product_amount(u235), 0.007, 1e-12)
  lu.assertAlmostEquals(calc.product_amount(u238), 0.993, 1e-12)
  lu.assertAlmostEquals(calc.product_amount(ranged), 1, 1e-12)
  lu.assertEquals(calc.product_amount({ amount = 2 }), 2)
end

TestCalc["test TC#186 분당 재료량 줄은 재료 이름순이고 고체는 item, 유체는 fluid 아이콘이다"] = function()
  local machine = F.chem()
  lu.assertEquals(calc.ingredient_lines(F.plastic(), machine, 0, 120), {
    { icon = "[item=coal]", rate = 60 },
    { icon = "[fluid=petroleum-gas]", rate = 1200 },
  })
  lu.assertEquals(calc.ingredient_lines(F.gear(), F.am2(), 0, 60), { { icon = "[item=iron-plate]", rate = 120 } })
end
