local lu = require("luaunit")
local science = require("core.science")
local catalog = require("core.bp_catalog")

TestScience = {}

TestScience["test TC#687 SPM 에서 팩별 모듈 수와 연구소 수를 낸다"] = function()
  lu.assertEquals(science.modules(60, 1.5), 1)
  lu.assertEquals(science.modules(60, 0.75), 2)
  lu.assertEquals(science.modules(1000, 1.5), 12)
  lu.assertEquals(science.modules(1000, 0.75), 23)
  lu.assertEquals(science.modules(0, 1.5), 0)
  lu.assertEquals(science.modules(-5, 1.5), 0)
  lu.assertEquals(science.labs(60, 60, 1), 60)
  lu.assertEquals(science.labs(60, 60, 2.5), 24)
  lu.assertEquals(science.labs(60, 30, 1), 30)
  lu.assertEquals(science.labs(0, 60, 1), 0)
end

TestScience["test TC#688 모듈을 왼쪽 줄부터 세로로 쌓고 수용량을 낸다"] = function()
  local sq = { x = 17, y = 10, size = 150 }
  local got, cap = science.stack(sq, 20, 13, 5)
  lu.assertEquals(cap, 77)
  lu.assertEquals(#got, 5)
  lu.assertEquals(got[1], { x = 17, y = 10 })
  lu.assertEquals(got[2], { x = 17, y = 23 })
  lu.assertEquals(got[5], { x = 17, y = 62 })
  got = science.stack(sq, 20, 13, 12)
  lu.assertEquals(got[11], { x = 17, y = 140 })
  lu.assertEquals(got[12], { x = 37, y = 10 })
  got, cap = science.stack(sq, 151, 13, 3)
  lu.assertEquals(got, {})
  lu.assertEquals(cap, 0)
end

TestScience["test TC#689 연구소 조각을 위 줄부터 가로로 잇고 줄 끝을 표시한다"] = function()
  local got = science.rows({ x = 0, y = 0, size = 150 }, 24, 34, 8)
  lu.assertEquals(#got, 8)
  lu.assertEquals(got[1], { x = 0, y = 0 })
  lu.assertEquals(got[6], { x = 120, y = 0, last = true })
  lu.assertEquals(got[7], { x = 0, y = 34 })
  lu.assertEquals(got[8], { x = 24, y = 34, last = true })
  for i = 1, 5 do lu.assertNil(got[i].last) end
  lu.assertEquals(#science.rows({ x = 0, y = 0, size = 150 }, 24, 34, 100), 24)
end

TestScience["test TC#690 칸마다 한 키씩 차례로 나누고 못 놓은 수를 센다"] = function()
  local cells = { { x = 0, y = 0 }, { x = 182, y = 0 }, { x = 364, y = 0 } }
  local jobs, short = science.assign(cells, {
    { key = "red", n = 1, cap = 77 }, { key = "yellow", n = 23, cap = 12 }, { key = "labs", n = 2, cap = 24 },
  })
  lu.assertEquals(#jobs, 3)
  lu.assertEquals({ jobs[1].key, jobs[1].n, jobs[1].cell.x }, { "red", 1, 0 })
  lu.assertEquals({ jobs[2].key, jobs[2].n, jobs[2].cell.x }, { "yellow", 12, 182 })
  lu.assertEquals({ jobs[3].key, jobs[3].n, jobs[3].cell.x }, { "yellow", 11, 364 })
  lu.assertEquals(short, 2)
  jobs, short = science.assign(cells, { { key = "red", n = 0, cap = 77 }, { key = "labs", n = 3, cap = 0 } })
  lu.assertEquals(jobs, {})
  lu.assertEquals(short, 3)
end

TestScience["test TC#691 빈 칸만 과학 칸으로 쓴다"] = function()
  lu.assertTrue(science.usable({}, "mixed_empty"))
  lu.assertTrue(science.usable({ key = "mixed_empty" }, "mixed_empty"))
  lu.assertFalse(science.usable({ key = "mixed_st6" }, "mixed_empty"))
  lu.assertFalse(science.usable({ solar = true }, "mixed_empty"))
  lu.assertFalse(science.usable({ science = "sci_red_tile" }, "mixed_empty"))
end

TestScience["test TC#692 과학 모듈 5종과 연구소 조각 2종"] = function()
  local want = {
    ["automation-science-pack"] = 1.5, ["logistic-science-pack"] = 1.5, ["chemical-science-pack"] = 0.75,
    ["production-science-pack"] = 0.75, ["utility-science-pack"] = 0.75,
  }
  local list = catalog.list("science")
  lu.assertEquals(#list, 5)
  for _, e in ipairs(list) do
    lu.assertEquals(e.rate, want[e.variant], e.key)
    lu.assertStrContains(e.label, tostring(e.rate) .. "/s")
    lu.assertTrue((e.info.counts["assembling-machine-2"] or 0) > 0, e.key)
    want[e.variant] = nil
  end
  lu.assertEquals(want, {})
  local labs = catalog.list("labs")
  lu.assertEquals(#labs, 2)
  for _, e in ipairs(labs) do lu.assertEquals(e.info.counts.lab, 35, e.key) end
  lu.assertEquals(catalog.get("labs_tile_end").variant, "end")
end

TestScience["test TC#694 전선이 닿는 전신주끼리 한 묶음이다"] = function()
  local pts = {
    { x = 0, y = 0, reach = 9 }, { x = 8, y = 0, reach = 9 }, { x = 15, y = 0, reach = 7.5 },
    { x = 40, y = 0, reach = 30 }, { x = 60, y = 0, reach = 30 },
  }
  local groups = science.components(pts)
  lu.assertEquals(#groups, 2)
  lu.assertEquals(#groups[1], 3)
  lu.assertEquals(#groups[2], 2)
  pts[3].reach = 6.5
  lu.assertEquals(#science.components(pts), 3)
  lu.assertEquals(science.components({}), {})
end

local function close(a, b, r) return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 <= r * r end

local function free(p, boxes)
  for _, b in ipairs(boxes) do
    if p.x - 0.5 < b[3] and p.x + 0.5 > b[1] and p.y - 0.5 < b[4] and p.y + 0.5 > b[2] then return false end
  end
  return true
end

TestScience["test TC#695 칸 전신주에서 묶음까지 막힌 자리를 피해 전신주를 잇는다"] = function()
  local start, target = { x = 0.5, y = 0.5, reach = 30 }, { x = 40.5, y = 0.5, reach = 7.5 }
  local wall = { { 10, -3, 12, 4 } }
  local path = science.feed({ start }, { target }, 9, wall)
  lu.assertTrue(#path >= 4)
  lu.assertTrue(close(start, path[1], 9))
  for i = 2, #path do lu.assertTrue(close(path[i - 1], path[i], 9), "step " .. i) end
  lu.assertTrue(close(path[#path], target, 7.5))
  for _, p in ipairs(path) do
    lu.assertTrue(free(p, wall), "blocked " .. p.x .. "," .. p.y)
    lu.assertEquals(p.x % 1, 0.5)
  end
  lu.assertEquals(science.feed({ start }, { { x = 5.5, y = 0.5, reach = 7.5 } }, 9, {}), {})
  lu.assertNil(science.feed({ start }, { target }, 9, { { -100, -100, 100, 100 } }))
end

local RECIPES = {
  ["chemical-science-pack"] = { out = 2, ing = { { "engine-unit", 2 }, { "advanced-circuit", 3 }, { "sulfur", 1 } } },
  ["engine-unit"] = { out = 1, ing = { { "steel-plate", 1 }, { "iron-gear-wheel", 1 }, { "pipe", 2 } } },
  ["iron-gear-wheel"] = { out = 1, ing = { { "iron-plate", 2 } } },
  ["pipe"] = { out = 1, ing = { { "iron-plate", 1 } } },
  ["advanced-circuit"] = {
    out = 1, ing = { { "electronic-circuit", 2 }, { "plastic-bar", 2 }, { "copper-cable", 4 } },
  },
  ["electronic-circuit"] = { out = 1, ing = { { "iron-plate", 1 }, { "copper-cable", 3 } } },
  ["copper-cable"] = { out = 2, ing = { { "copper-plate", 1 } } },
  ["plastic-bar"] = { out = 2, ing = { { "petroleum-gas", 20 }, { "coal", 1 } } },
}
local PLATES = { ["iron-plate"] = true, ["copper-plate"] = true, ["steel-plate"] = true, ["stone-brick"] = true }

TestScience["test TC#721 팩 모듈 중간재 수요를 레시피로 펼치고 중간재 모듈 수와 만들 수 없는 품목을 낸다"] = function()
  local inside = { ["engine-unit"] = true, pipe = true, ["iron-gear-wheel"] = true }
  local blue = { item = "chemical-science-pack", rate = 1, inside = inside }
  local only = science.demand(RECIPES, { blue }, {}, PLATES)
  lu.assertAlmostEquals(only.need["advanced-circuit"], 1.5, 1e-9)
  lu.assertAlmostEquals(only.need["sulfur"], 0.5, 1e-9)
  lu.assertAlmostEquals(only.need["steel-plate"], 1, 1e-9)
  lu.assertAlmostEquals(only.need["iron-plate"], 4, 1e-9)
  lu.assertEquals(only.lacking, { "advanced-circuit", "sulfur" })
  local mods = {
    { key = "green", item = "electronic-circuit", rate = 6, inside = { ["copper-cable"] = true } },
    { key = "red", item = "advanced-circuit", rate = 1.25, inside = { ["copper-cable"] = true } },
  }
  local r = science.demand(RECIPES, { blue }, mods, PLATES)
  lu.assertEquals(r.counts, { green = 1, red = 2 })
  lu.assertNil(r.need["advanced-circuit"])
  lu.assertNil(r.need["electronic-circuit"])
  lu.assertAlmostEquals(r.need["iron-plate"], 7, 1e-9)
  lu.assertAlmostEquals(r.need["copper-plate"], 7.5, 1e-9)
  lu.assertAlmostEquals(r.need["plastic-bar"], 3, 1e-9)
  lu.assertEquals(r.lacking, { "plastic-bar", "sulfur" })
  local none = science.demand(RECIPES, {}, mods, PLATES)
  lu.assertEquals(none.counts, { green = 0, red = 0 })
  lu.assertEquals(none.lacking, {})
end

TestScience["test TC#722 중간재 모듈은 전자 회로 6/s·고급 회로 1.25/s·처리 장치 1.35/s·배터리 0.5/s 이고 정보에 레시피가 있다"] = function()
  local want = { ["electronic-circuit"] = 6, ["advanced-circuit"] = 1.25, ["processing-unit"] = 1.35, battery = 0.5 }
  local list = catalog.list("intermediate")
  lu.assertEquals(#list, 4)
  for _, e in ipairs(list) do
    lu.assertEquals(e.rate, want[e.variant], e.key)
    lu.assertTrue(e.info.recipes[e.variant] > 0, e.key)
    want[e.variant] = nil
  end
  lu.assertEquals(want, {})
  for _, e in ipairs(catalog.list("science")) do lu.assertTrue(e.info.recipes[e.variant] > 0, e.key) end
end

local function keys(t)
  local out = {}
  for k in pairs(t) do out[k] = true end
  return out
end

TestScience["test TC#753 노랑 팩 수요는 처리 장치·배터리 모듈로 펼쳐지고 그 입력이 회로 모듈 수에 더해진다"] = function()
  local recipes = {}
  for k, v in pairs(RECIPES) do recipes[k] = v end
  recipes["utility-science-pack"] = {
    out = 3, ing = { { "low-density-structure", 3 }, { "processing-unit", 2 }, { "flying-robot-frame", 1 } },
  }
  recipes["low-density-structure"] = {
    out = 1, ing = { { "steel-plate", 2 }, { "copper-plate", 20 }, { "plastic-bar", 5 } },
  }
  recipes["flying-robot-frame"] = {
    out = 1,
    ing = { { "electric-engine-unit", 1 }, { "battery", 2 }, { "steel-plate", 1 }, { "electronic-circuit", 3 } },
  }
  recipes["electric-engine-unit"] = {
    out = 1, ing = { { "engine-unit", 1 }, { "lubricant", 15 }, { "electronic-circuit", 2 } },
  }
  recipes["processing-unit"] = {
    out = 1, ing = { { "electronic-circuit", 20 }, { "advanced-circuit", 2 }, { "sulfuric-acid", 5 } },
  }
  recipes["battery"] = {
    out = 1, ing = { { "sulfuric-acid", 20 }, { "iron-plate", 1 }, { "copper-plate", 1 } },
  }
  local yellow = catalog.get("sci_yellow_tile")
  local pack = { item = yellow.variant, rate = 3, inside = keys(yellow.info.recipes) }
  local mods = {}
  for _, e in ipairs(catalog.list("intermediate")) do
    mods[#mods + 1] = { key = e.key, item = e.variant, rate = e.rate, inside = keys(e.info.recipes) }
  end
  local r = science.demand(recipes, { pack }, mods, PLATES)
  lu.assertEquals(r.counts, { int_blue_tile = 2, int_battery_tile = 4, int_red_tile = 4, int_green_tile = 9 })
  lu.assertAlmostEquals(r.need["sulfuric-acid"], 50, 1e-9)
  lu.assertAlmostEquals(r.need["lubricant"], 15, 1e-9)
  lu.assertEquals(r.lacking, { "lubricant", "plastic-bar", "sulfuric-acid" })
end

TestScience["test TC#758 과학 구역이 받는 품목은 묶음의 판 하역·광석 하역 조각 품목이다"] = function()
  local got = science.given({ catalog.list("plate_unload"), catalog.list("unload") })
  for _, item in ipairs({ "iron-plate", "plastic-bar", "sulfur", "sulfuric-acid", "lubricant", "iron-ore", "coal" }) do
    lu.assertTrue(got[item], item)
  end
  lu.assertNil(got["processing-unit"])
  lu.assertNil(got["battery"])
  lu.assertEquals(science.given({}), {})
end
