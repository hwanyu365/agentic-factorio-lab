local lu = require("luaunit")
local oil = require("core.oil")
local notice = require("core.notice")

local function item(name, amount) return { type = "item", name = name, amount = amount or 1 } end
local function fluid(name, amount) return { type = "fluid", name = name, amount = amount } end

local function R(name, energy, ingredients, results, category)
  if type(results) == "number" then results = { item(name, results) } end
  return {
    name = name, energy = energy, ingredients = ingredients, results = results or { item(name) },
    categories = { category or "crafting" }, enabled = true,
  }
end

local function recipes()
  local t = {
    ["chemical-science-pack"] = R("chemical-science-pack", 24,
      { item("engine-unit", 2), item("advanced-circuit", 3), item("sulfur") }, 2),
    ["engine-unit"] = R("engine-unit", 10, { item("steel-plate"), item("iron-gear-wheel"), item("pipe", 2) }),
    ["advanced-circuit"] = R("advanced-circuit", 6,
      { item("electronic-circuit", 2), item("plastic-bar", 2), item("copper-cable", 4) }),
    ["plastic-bar"] = R("plastic-bar", 1, { fluid("petroleum-gas", 20), item("coal") }, 2, "chemistry"),
    sulfur = R("sulfur", 1, { fluid("water", 30), fluid("petroleum-gas", 30) }, 2, "chemistry"),
    ["electronic-circuit"] = R("electronic-circuit", 0.5, { item("iron-plate"), item("copper-cable", 3) }),
    ["copper-cable"] = R("copper-cable", 0.5, { item("copper-plate") }, 2),
    ["iron-gear-wheel"] = R("iron-gear-wheel", 0.5, { item("iron-plate", 2) }),
    pipe = R("pipe", 0.5, { item("iron-plate") }),
    ["iron-plate"] = R("iron-plate", 3.2, { item("iron-ore") }, 1, "smelting"),
    ["copper-plate"] = R("copper-plate", 3.2, { item("copper-ore") }, 1, "smelting"),
    ["steel-plate"] = R("steel-plate", 16, { item("iron-plate", 5) }, 1, "smelting"),
    ["basic-oil-processing"] = R("basic-oil-processing", 5, { fluid("crude-oil", 100) },
      { fluid("petroleum-gas", 45) }, "oil-processing"),
    ["advanced-oil-processing"] = R("advanced-oil-processing", 5, { fluid("water", 50), fluid("crude-oil", 100) },
      { fluid("heavy-oil", 25), fluid("light-oil", 45), fluid("petroleum-gas", 55) }, "oil-processing"),
    ["heavy-oil-cracking"] = R("heavy-oil-cracking", 2, { fluid("water", 30), fluid("heavy-oil", 40) },
      { fluid("light-oil", 30) }, "chemistry"),
    ["light-oil-cracking"] = R("light-oil-cracking", 2, { fluid("water", 30), fluid("light-oil", 30) },
      { fluid("petroleum-gas", 20) }, "chemistry"),
  }
  for _, n in ipairs({ "advanced-oil-processing", "heavy-oil-cracking", "light-oil-cracking" }) do
    t[n].enabled, t[n].tech = false, "advanced-oil-processing"
  end
  return t
end

local MACHINES = {
  crafting = { name = "assembling-machine-2", speed = 0.75, base_productivity = 0 },
  smelting = { name = "stone-furnace", speed = 1, base_productivity = 0 },
  chemistry = { name = "chemical-plant", speed = 1, base_productivity = 0 },
  ["oil-processing"] = { name = "oil-refinery", speed = 1, base_productivity = 0 },
}

local function protos(t, machines)
  t = t or recipes()
  machines = machines or MACHINES
  return {
    recipe = function(name) return t[name] end,
    machine = function(recipe) return machines[recipe.categories[1]] end,
    belt = { name = "transport-belt", speed = 0.03125 },
  }
end

local function advanced(t, heavy, light)
  t["advanced-oil-processing"].enabled = true
  t["heavy-oil-cracking"].enabled = heavy
  t["light-oil-cracking"].enabled = light
  return t
end

local function by_item(list)
  local out = {}
  for _, e in ipairs(list) do out[e.item] = e end
  return out
end

local function cracks(r)
  local out = {}
  for _, c in ipairs(r.oil.cracking) do out[c.recipe] = c end
  return out
end

TestOil = {}

TestOil["test TC#321 기본 정유 4단계 기본값의 정유소·원유·물과 트리"] = function()
  local r = assert(oil.plan(oil.inputs(30, protos())))
  lu.assertEquals({ r.oil.recipe, r.oil.refineries, r.oil.machine }, { "basic-oil-processing", 3, "oil-refinery" })
  lu.assertEquals(r.oil.cracking, {})
  lu.assertAlmostEquals(r.oil.crude, 2500, 1e-9)
  lu.assertAlmostEquals(r.oil.yield, 2500 / 6, 1e-9)
  local raw = by_item(r.raw)
  lu.assertAlmostEquals(raw["crude-oil"].rate, 2500, 1e-9)
  lu.assertEquals(raw["crude-oil"].kind, "fluid")
  lu.assertAlmostEquals(raw.water.rate, 225, 1e-9)
  lu.assertAlmostEquals(raw.coal.rate, 45, 1e-9)
  for _, f in ipairs({ "petroleum-gas", "light-oil", "heavy-oil" }) do lu.assertNil(raw[f], f) end
  local b, l = by_item(r.bus), by_item(r.lines)
  lu.assertEquals({ b["iron-plate"].rate, b["iron-plate"].machines }, { 360, 20 })
  lu.assertEquals({ b["copper-plate"].rate, b["copper-plate"].machines }, { 225, 12 })
  lu.assertEquals({ b["steel-plate"].rate, b["steel-plate"].machines }, { 30, 8 })
  lu.assertEquals(l["chemical-science-pack"].machines, 8)
  lu.assertEquals(l["engine-unit"].machines, 7)
  lu.assertEquals(l["advanced-circuit"].machines, 6)
  local plastic = l["plastic-bar"]
  lu.assertEquals({ plastic.rate, plastic.machines, plastic.machine }, { 90, 1, "chemical-plant" })
  lu.assertEquals({ l["copper-cable"].rate, l["copper-cable"].machines }, { 450, 3 })
end

TestOil["test TC#322 고급 정유와 분해의 실행 횟수·화학 공장·원유·물"] = function()
  local r = assert(oil.plan(oil.inputs(30, protos(advanced(recipes(), true, true)))))
  local x = 1125 / 97.5
  lu.assertEquals({ r.oil.recipe, r.oil.refineries }, { "advanced-oil-processing", 1 })
  lu.assertAlmostEquals(r.oil.runs, 11.538, 1e-3)
  local c = cracks(r)
  lu.assertEquals(#r.oil.cracking, 2)
  lu.assertEquals({ r.oil.cracking[1].recipe, r.oil.cracking[2].recipe },
    { "heavy-oil-cracking", "light-oil-cracking" })
  lu.assertAlmostEquals(c["heavy-oil-cracking"].input, 25 * x, 1e-6)
  lu.assertAlmostEquals(c["light-oil-cracking"].input, (1125 - 55 * x) * 1.5, 1e-6)
  lu.assertEquals({ c["heavy-oil-cracking"].machines, c["light-oil-cracking"].machines }, { 1, 1 })
  lu.assertEquals(c["heavy-oil-cracking"].machine, "chemical-plant")
  lu.assertAlmostEquals(r.oil.crude, 100 * x, 1e-6)
  lu.assertAlmostEquals(r.oil.yield, 100 * x / 6, 1e-6)
  local water = 225 + 50 * x + 30 * (25 * x / 40) + 30 * ((1125 - 55 * x) * 1.5 / 30)
  lu.assertAlmostEquals(by_item(r.raw).water.rate, water, 1e-6)
  lu.assertAlmostEquals(water, 1753.846, 1e-3)

  -- 분해가 꺼져 있으면 가스 하한만 남는다 → 1125 / 55 실행
  r = assert(oil.plan(oil.inputs(30, protos(advanced(recipes(), false, false)))))
  lu.assertEquals({ r.oil.refineries, #r.oil.cracking }, { 2, 0 })
  lu.assertAlmostEquals(r.oil.crude, 100 * 1125 / 55, 1e-6)

  -- 중유 수요 225/분, 가스 900/분: 경유 분해 뒤 모자란 경유만 중유에서 분해한다
  local t = advanced(recipes(), true, true)
  t.sulfur.ingredients = { fluid("water", 30), fluid("heavy-oil", 30) }
  r = assert(oil.plan(oil.inputs(30, protos(t))))
  x = (900 + (2 / 3) * 0.75 * 225) / 97.5
  c = cracks(r)
  lu.assertAlmostEquals(r.oil.crude, 100 * x, 1e-6)
  lu.assertAlmostEquals(c["light-oil-cracking"].input, (900 - 55 * x) * 1.5, 1e-6)
  lu.assertAlmostEquals(c["heavy-oil-cracking"].input, 25 * x - 225, 1e-6)

  -- 경유만 분해할 수 있으면 남는 중유는 버린다 → 가스 하한 (900 + 2/3·0) / (55 + 2/3·45)
  t = advanced(recipes(), false, true)
  t.sulfur.ingredients = { fluid("water", 30), fluid("heavy-oil", 30) }
  r = assert(oil.plan(oil.inputs(30, protos(t))))
  x = math.max(225 / 25, 900 / 85)
  lu.assertAlmostEquals(r.oil.crude, 100 * x, 1e-6)
  lu.assertNil(cracks(r)["heavy-oil-cracking"])

  -- 기본 생산성은 결과에만 곱한다 → 실행 횟수와 원유가 줄고, 기계 수는 실행 횟수로 센다
  -- 플라스틱·황도 생산성 0.5 화학 기계라 가스 수요는 1125 / 1.5 = 750 이다
  local m = {}
  for k, v in pairs(MACHINES) do m[k] = v end
  m["oil-processing"] = { name = "big-refinery", speed = 1, base_productivity = 0.5 }
  m.chemistry = { name = "biochamber", speed = 2, base_productivity = 0.5 }
  r = assert(oil.plan(oil.inputs(30, protos(nil, m))))
  lu.assertAlmostEquals(r.oil.runs, 750 / 67.5, 1e-9)
  lu.assertAlmostEquals(r.oil.crude, 100 * 750 / 67.5, 1e-9)
  lu.assertEquals(r.oil.refineries, 1)
  r = assert(oil.plan(oil.inputs(30, protos(advanced(recipes(), true, true), m))))
  x = 750 / (82.5 + 1 * (67.5 + 1.125 * 37.5))
  lu.assertAlmostEquals(r.oil.runs, x, 1e-9)
  c = cracks(r)
  lu.assertAlmostEquals(c["light-oil-cracking"].input, 750 - 82.5 * x, 1e-6)
  lu.assertEquals(c["light-oil-cracking"].machines, 1)

  -- 중유가 하한을 정하면 가스는 남고 분해 줄이 없다
  t = advanced(recipes(), true, true)
  t.sulfur.ingredients = { fluid("water", 30), fluid("heavy-oil", 300) }
  r = assert(oil.plan(oil.inputs(30, protos(t))))
  lu.assertAlmostEquals(r.oil.crude, 100 * 2250 / 25, 1e-6)
  lu.assertEquals(#r.oil.cracking, 0)
end

TestOil["test TC#323 정유 레시피·기계 실패와 트리 실패"] = function()
  local t = recipes()
  t["basic-oil-processing"].enabled, t["basic-oil-processing"].tech = false, "oil-processing"
  local _, err = oil.plan(oil.inputs(30, protos(t)))
  lu.assertEquals(err, { code = "locked", tech = "oil-processing" })
  t = recipes()
  t.sulfur.ingredients = { fluid("water", 30), fluid("light-oil", 30) }
  _, err = oil.plan(oil.inputs(30, protos(t)))
  lu.assertEquals(err, { code = "locked", tech = "advanced-oil-processing" })
  local m = {}
  for k, v in pairs(MACHINES) do m[k] = v end
  m["oil-processing"] = nil
  _, err = oil.plan(oil.inputs(30, protos(nil, m)))
  lu.assertEquals(err, { code = "bus_no_machine" })
  t = advanced(recipes(), true, true)
  local only = function(recipe)
    if recipe.name == "light-oil-cracking" then return nil end
    return MACHINES[recipe.categories[1]]
  end
  local p = protos(t)
  p.machine = only
  _, err = oil.plan(oil.inputs(30, p))
  lu.assertEquals(err, { code = "bus_no_machine" })
  _, err = oil.plan(oil.inputs(0, protos()))
  lu.assertEquals(err, { code = "bad_target" })
  t = recipes()
  t["plastic-bar"].enabled, t["plastic-bar"].tech = false, "plastics"
  _, err = oil.plan(oil.inputs(30, protos(t)))
  lu.assertEquals(err, { code = "locked", tech = "plastics" })
end

local function locale_keys(lang)
  local keys, section = {}, nil
  for line in io.lines("mod/locale/" .. lang .. "/locale.cfg") do
    local name = line:match("^%[(.+)%]$")
    if name then
      section = name
    else
      local k = line:match("^([^=]+)=")
      if k then keys[section .. "." .. k] = true end
    end
  end
  return keys
end

TestOil["test TC#324 결과 줄은 버스·생산·원광·정유 네 줄이고 문구 키가 있다"] = function()
  local v = oil.view(assert(oil.plan(oil.inputs(30, protos()))))
  lu.assertEquals({ v[1], v[2][1], v[3], v[4][1], v[5], v[6][1], v[7] }, {
    "", "afl-bus.bus", "\n", "afl-bus.lines", "\n", "afl-bus.raw", "\n",
  })
  lu.assertEquals(v[8], { "afl-oil.oil", { "",
    { "afl-oil.machine-item", "[recipe=basic-oil-processing]", "[item=oil-refinery]", 3 } }, 2500, 416.7 })
  v = oil.view(assert(oil.plan(oil.inputs(30, protos(advanced(recipes(), true, true))))))
  lu.assertEquals(v[8][2], { "",
    { "afl-oil.machine-item", "[recipe=advanced-oil-processing]", "[item=oil-refinery]", 1 }, ", ",
    { "afl-oil.machine-item", "[recipe=heavy-oil-cracking]", "[item=chemical-plant]", 1 }, ", ",
    { "afl-oil.machine-item", "[recipe=light-oil-cracking]", "[item=chemical-plant]", 1 } })
  lu.assertEquals({ v[8][3], v[8][4] }, { 1153.8, 192.3 })
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "afl-oil.oil", "afl-oil.machine-item", "afl-gui.oil-title", "afl-gui.oil-target",
      "afl-gui.oil-calc" }) do
      lu.assertTrue(keys[k], lang .. " " .. k)
    end
  end
  lu.assertEquals(notice.localise({ code = "locked", tech = "oil-processing" }),
    { "afl-notice.locked", { "technology-name.oil-processing" } })
end

TestOil["test TC#431 석유 계획도 원광 드릴과 연료 줄을 낸다"] = function()
  local machines = {}
  for k, v in pairs(MACHINES) do machines[k] = v end
  machines.smelting = { name = "stone-furnace", speed = 1, base_productivity = 0, burner = 90000 }
  local p = protos(nil, machines)
  p.miner = function(name)
    if name == "iron-ore" then return { name = "electric-mining-drill", speed = 0.5, mining_time = 1 } end
  end
  p.fuel = 4000000
  local r = assert(oil.plan(oil.inputs(30, p)))
  local drill
  for _, e in ipairs(r.raw) do
    if e.item == "iron-ore" then drill = e end
  end
  lu.assertEquals(drill.drill, "electric-mining-drill")
  lu.assertEquals(drill.drills, math.ceil(drill.rate / 30 - 1e-9))
  lu.assertTrue(r.fuel_per_min > 0)
  local v = oil.view(r)
  lu.assertEquals(v[7], "\n")
  lu.assertEquals(v[8][1], "afl-bus.fuel")
  lu.assertEquals(v[10][1], "afl-oil.oil")
end

TestOil["test TC#325 석유 계획 모듈은 게임 전역을 쓰지 않는다"] = function()
  local text = io.open("mod/core/oil.lua"):read("*a")
  for _, name in ipairs({ "game", "defines", "prototypes", "storage", "helpers", "script" }) do
    lu.assertNil(text:find("%f[%w_]" .. name .. "%f[^%w_]"), name)
  end
  lu.assertTrue(#text > 0)
end
