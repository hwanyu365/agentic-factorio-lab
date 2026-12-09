local lu = require("luaunit")
local bus = require("core.bus")
local notice = require("core.notice")

local function item(name, amount) return { type = "item", name = name, amount = amount or 1 } end

local function R(name, energy, ingredients, amount, category)
  return {
    name = name, energy = energy, ingredients = ingredients, results = { item(name, amount) },
    categories = { category or "crafting" }, enabled = true,
  }
end

local function recipes()
  return {
    ["automation-science-pack"] = R("automation-science-pack", 5, { item("copper-plate"), item("iron-gear-wheel") }),
    ["logistic-science-pack"] = R("logistic-science-pack", 6, { item("inserter"), item("transport-belt") }),
    inserter = R("inserter", 0.5, { item("electronic-circuit"), item("iron-gear-wheel"), item("iron-plate") }),
    ["transport-belt"] = R("transport-belt", 0.5, { item("iron-plate"), item("iron-gear-wheel") }, 2),
    ["electronic-circuit"] = R("electronic-circuit", 0.5, { item("iron-plate"), item("copper-cable", 3) }),
    ["copper-cable"] = R("copper-cable", 0.5, { item("copper-plate") }, 2),
    ["iron-gear-wheel"] = R("iron-gear-wheel", 0.5, { item("iron-plate", 2) }),
    ["iron-plate"] = R("iron-plate", 3.2, { item("iron-ore") }, 1, "smelting"),
    ["copper-plate"] = R("copper-plate", 3.2, { item("copper-ore") }, 1, "smelting"),
  }
end

local ASSEMBLER = { name = "assembling-machine-1", speed = 0.5, base_productivity = 0 }
local FURNACE = { name = "stone-furnace", speed = 1, base_productivity = 0 }
local YELLOW = { name = "transport-belt", speed = 0.03125 }

local function protos(over)
  over = over or {}
  local t = over.recipes or recipes()
  return {
    recipe = function(name) return t[name] end,
    machine = function(recipe)
      if recipe.categories[1] == "smelting" then return over.furnace or FURNACE end
      return over.assembler or ASSEMBLER
    end,
    belt = over.belt or YELLOW,
  }
end

local function by_item(list)
  local out = {}
  for _, e in ipairs(list) do out[e.item] = e end
  return out
end

local function order(list)
  local out = {}
  for _, e in ipairs(list) do out[#out + 1] = e.item end
  return out
end

TestBus = {}

TestBus["test TC#315 3단계 기본값의 버스 재료·생산 라인·원광과 분당 양 순서"] = function()
  local r = assert(bus.plan(bus.inputs(30, protos())))
  local b = by_item(r.bus)
  lu.assertEquals(order(r.bus), { "iron-plate", "copper-plate" })
  lu.assertAlmostEquals(b["iron-plate"].rate, 225, 1e-9)
  local iron = b["iron-plate"]
  lu.assertEquals({ iron.belts, iron.machines, iron.machine }, { 1, 12, "stone-furnace" })
  lu.assertAlmostEquals(b["copper-plate"].rate, 75, 1e-9)
  lu.assertEquals({ b["copper-plate"].belts, b["copper-plate"].machines }, { 1, 4 })
  lu.assertEquals(order(r.lines), {
    "copper-cable", "iron-gear-wheel", "automation-science-pack", "electronic-circuit", "inserter",
    "logistic-science-pack", "transport-belt",
  })
  local want = {
    ["iron-gear-wheel"] = { 75, 2 }, ["copper-cable"] = { 90, 1 }, ["electronic-circuit"] = { 30, 1 },
    inserter = { 30, 1 }, ["transport-belt"] = { 30, 1 }, ["automation-science-pack"] = { 30, 5 },
    ["logistic-science-pack"] = { 30, 6 },
  }
  for _, e in ipairs(r.lines) do
    lu.assertAlmostEquals(e.rate, want[e.item][1], 1e-9, e.item)
    lu.assertEquals(e.machines, want[e.item][2], e.item)
    lu.assertEquals(e.machine, "assembling-machine-1", e.item)
  end
  lu.assertEquals(order(r.raw), { "iron-ore", "copper-ore" })
  lu.assertAlmostEquals(r.raw[1].rate, 225, 1e-9)
  lu.assertAlmostEquals(r.raw[2].rate, 75, 1e-9)
  lu.assertEquals(r.raw[1].kind, "item")
end

TestBus["test TC#316 기계 속도·결과 수량·기본 생산성·벨트 속도가 식대로 들어간다"] = function()
  local fast = protos({
    assembler = { name = "assembling-machine-2", speed = 0.75, base_productivity = 0 },
    furnace = { name = "electric-furnace", speed = 2, base_productivity = 0.5 },
    belt = { name = "express-transport-belt", speed = 0.09375 },
  })
  local r = assert(bus.plan(bus.inputs(300, fast)))
  local b, l = by_item(r.bus), by_item(r.lines)
  -- 철판 2250/분 ÷ 1.5(생산성) = 1500 광석/분, 용광로 하나 60×2÷3.2×1.5 = 56.25/분
  lu.assertAlmostEquals(b["iron-plate"].rate, 2250, 1e-9)
  lu.assertEquals({ b["iron-plate"].belts, b["iron-plate"].machines }, { 1, 40 })
  lu.assertAlmostEquals(by_item(r.raw)["iron-ore"].rate, 1500, 1e-9)
  -- 구리선 900/분, 기계 하나 60×0.75÷0.5×2 = 180/분
  lu.assertAlmostEquals(l["copper-cable"].rate, 900, 1e-9)
  lu.assertEquals(l["copper-cable"].machines, 5)
  lu.assertEquals(l["copper-cable"].machine, "assembling-machine-2")
end

TestBus["test TC#317 목표·꺼진 레시피·기계 없음·순환 실패"] = function()
  for _, t in ipairs({ 0, -1, math.huge, -math.huge, 0 / 0, "30" }) do
    local r, err = bus.plan(bus.inputs(t, protos()))
    lu.assertNil(r)
    lu.assertEquals(err, { code = "bad_target" }, tostring(t))
  end
  local t = recipes()
  t["iron-gear-wheel"].enabled = false
  t["iron-gear-wheel"].tech = "automation"
  t["logistic-science-pack"].enabled = false
  t["logistic-science-pack"].tech = "logistic-science-pack"
  local _, err = bus.plan(bus.inputs(30, protos({ recipes = t })))
  lu.assertEquals(err, { code = "locked", tech = "automation" })
  t = recipes()
  t["logistic-science-pack"].enabled = false
  t["logistic-science-pack"].tech = "logistic-science-pack"
  _, err = bus.plan(bus.inputs(30, protos({ recipes = t })))
  lu.assertEquals(err, { code = "locked", tech = "logistic-science-pack" })
  local none = protos()
  none.machine = function(recipe) if recipe.name ~= "copper-cable" then return ASSEMBLER end end
  _, err = bus.plan(bus.inputs(30, none))
  lu.assertEquals(err, { code = "bus_no_machine" })
  t = recipes()
  t["copper-cable"].enabled = false
  t["copper-cable"].tech = "electronics"
  none = protos({ recipes = t })
  none.machine = function(recipe) if recipe.name ~= "copper-cable" then return ASSEMBLER end end
  _, err = bus.plan(bus.inputs(30, none))
  lu.assertEquals(err, { code = "locked", tech = "electronics" })
  none = protos()
  none.machine = function(recipe)
    if recipe.name == "inserter" then return { name = "broken", speed = 0, base_productivity = 0 } end
    return ASSEMBLER
  end
  _, err = bus.plan(bus.inputs(30, none))
  lu.assertEquals(err, { code = "bus_no_machine" })
  for _, belt in ipairs({ false, { name = "transport-belt", speed = 0 } }) do
    local p = protos()
    p.belt = belt or nil
    _, err = bus.plan(bus.inputs(30, p))
    lu.assertEquals(err, { code = "bus_no_machine" })
  end
  t = recipes()
  t["iron-plate"].ingredients = { item("iron-gear-wheel") }
  _, err = bus.plan(bus.inputs(30, protos({ recipes = t })))
  lu.assertEquals(err, { code = "bus_cycle" })
end

TestBus["test TC#317 유체 재료·결과에 품목이 없는 레시피는 원광이고 시간 0 레시피는 기계 1대다"] = function()
  local t = recipes()
  t["iron-plate"].ingredients = { item("iron-ore"), { type = "fluid", name = "water", amount = 10 } }
  local r = assert(bus.plan(bus.inputs(30, protos({ recipes = t }))))
  local raw = by_item(r.raw)
  lu.assertEquals(raw.water.kind, "fluid")
  lu.assertAlmostEquals(raw.water.rate, 2250, 1e-9)
  t = recipes()
  t["copper-cable"].results = { item("copper-wire", 2) }
  t["iron-gear-wheel"].results = { item("iron-gear-wheel", 0) }
  t["copper-plate"].energy = 0
  r = assert(bus.plan(bus.inputs(30, protos({ recipes = t }))))
  raw = by_item(r.raw)
  lu.assertAlmostEquals(raw["copper-cable"].rate, 90, 1e-9)
  lu.assertAlmostEquals(raw["iron-gear-wheel"].rate, 75, 1e-9)
  lu.assertEquals(by_item(r.bus)["copper-plate"].machines, 1)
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

TestBus["test TC#318 결과 줄은 버스·생산·원광 세 줄이고 문구 키가 있다"] = function()
  local v = bus.view(assert(bus.plan(bus.inputs(30, protos()))))
  lu.assertEquals(v[1], "")
  lu.assertEquals(v[2], { "afl-bus.bus", { "",
    { "afl-bus.bus-item", "[item=iron-plate]", 225, 1, "[item=stone-furnace]", 12 }, ", ",
    { "afl-bus.bus-item", "[item=copper-plate]", 75, 1, "[item=stone-furnace]", 4 } } })
  lu.assertEquals(v[3], "\n")
  lu.assertEquals(v[4][1], "afl-bus.lines")
  lu.assertEquals(v[4][2][2], { "afl-bus.line-item", "[item=copper-cable]", 90, "[item=assembling-machine-1]", 1 })
  lu.assertEquals(v[5], "\n")
  lu.assertEquals(v[6], { "afl-bus.raw", { "",
    { "afl-bus.raw-item", "[item=iron-ore]", 225 }, ", ", { "afl-bus.raw-item", "[item=copper-ore]", 75 } } })
  local t = recipes()
  t["iron-plate"].ingredients = { { type = "fluid", name = "water", amount = 1 } }
  v = bus.view(assert(bus.plan(bus.inputs(1, protos({ recipes = t })))))
  lu.assertEquals(v[6][2][2], { "afl-bus.raw-item", "[fluid=water]", 7.5 })
  local many = {}
  for i = 1, 30 do many[i] = { item = "x" .. i, rate = 1, kind = "item" } end
  local joined = bus.view({ bus = {}, lines = {}, raw = many })[6][2]
  lu.assertTrue(#joined <= 20)
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "afl-bus.bus", "afl-bus.lines", "afl-bus.raw", "afl-bus.bus-item", "afl-bus.line-item",
      "afl-bus.raw-item", "afl-gui.bus-title", "afl-gui.bus-target", "afl-gui.bus-calc", "afl-notice.bus_cycle",
      "afl-notice.bad_target", "afl-notice.locked", "afl-notice.bus_no_machine" }) do
      lu.assertTrue(keys[k], lang .. " " .. k)
    end
  end
  lu.assertEquals(notice.localise({ code = "bus_cycle" }), { "afl-notice.bus_cycle" })
end

local ELECTRIC = { name = "electric-mining-drill", speed = 0.5, mining_time = 1 }
local BURNER = { name = "burner-mining-drill", speed = 0.25, mining_time = 1, burner = 150000 }

local function with_miner(over, drills)
  local p = protos(over)
  p.miner = function(name) return drills[name] end
  p.fuel = 4000000
  return p
end

TestBus["test TC#428 드릴 조회가 준 원광마다 채광 드릴 이름과 수를 낸다"] = function()
  local r = assert(bus.plan(bus.inputs(30, with_miner(nil, { ["iron-ore"] = ELECTRIC, ["copper-ore"] = BURNER }))))
  local raw = by_item(r.raw)
  lu.assertEquals({ raw["iron-ore"].drill, raw["iron-ore"].drills }, { "electric-mining-drill", 8 })
  lu.assertEquals({ raw["copper-ore"].drill, raw["copper-ore"].drills }, { "burner-mining-drill", 5 })
  r = assert(bus.plan(bus.inputs(30, with_miner(nil, { ["iron-ore"] = BURNER }))))
  raw = by_item(r.raw)
  lu.assertEquals(raw["iron-ore"].drills, 15)
  lu.assertNil(raw["copper-ore"].drills)
  r = assert(bus.plan(bus.inputs(0.01, with_miner(nil, { ["iron-ore"] = ELECTRIC }))))
  lu.assertEquals(by_item(r.raw)["iron-ore"].drills, 1)
  local t = recipes()
  t["iron-plate"].ingredients = { { type = "fluid", name = "iron-ore", amount = 1 } }
  r = assert(bus.plan(bus.inputs(30, with_miner({ recipes = t }, { ["iron-ore"] = ELECTRIC }))))
  lu.assertNil(by_item(r.raw)["iron-ore"].drills)
  r = assert(bus.plan(bus.inputs(30, protos())))
  lu.assertNil(by_item(r.raw)["iron-ore"].drills)
end

TestBus["test TC#429 분당 석탄 소비는 연료 기계·드릴의 소비 전력 합이다"] = function()
  local furnace = { name = "stone-furnace", speed = 1, base_productivity = 0, burner = 90000 }
  local r = assert(bus.plan(bus.inputs(30, with_miner({ furnace = furnace }, { ["iron-ore"] = ELECTRIC }))))
  lu.assertAlmostEquals(r.fuel_per_min, 21.6, 1e-9)
  r = assert(bus.plan(bus.inputs(30, with_miner({ furnace = furnace },
    { ["iron-ore"] = BURNER, ["copper-ore"] = BURNER }))))
  lu.assertAlmostEquals(r.fuel_per_min, 21.6 + 20 * 2.25, 1e-9)
  lu.assertNil(assert(bus.plan(bus.inputs(30, with_miner(nil, { ["iron-ore"] = ELECTRIC })))).fuel_per_min)
  local p = with_miner({ furnace = furnace }, {})
  p.fuel = nil
  lu.assertNil(assert(bus.plan(bus.inputs(30, p))).fuel_per_min)
end

TestBus["test TC#430 드릴 있는 원광은 드릴 키, 연료가 있으면 원광 줄 다음 연료 줄이다"] = function()
  local furnace = { name = "stone-furnace", speed = 1, base_productivity = 0, burner = 90000 }
  local v = bus.view(assert(bus.plan(bus.inputs(30, with_miner({ furnace = furnace }, { ["iron-ore"] = ELECTRIC })))))
  lu.assertEquals(v[6], { "afl-bus.raw", { "",
    { "afl-bus.raw-drill", "[item=iron-ore]", 225, "[item=electric-mining-drill]", 8 }, ", ",
    { "afl-bus.raw-item", "[item=copper-ore]", 75 } } })
  lu.assertEquals({ v[7], v[8] }, { "\n", { "afl-bus.fuel", 21.6 } })
  lu.assertEquals(#v, 8)
  lu.assertEquals(#bus.view(assert(bus.plan(bus.inputs(30, protos())))), 6)
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "afl-bus.raw-drill", "afl-bus.fuel" }) do lu.assertTrue(keys[k], lang .. " " .. k) end
  end
end

TestBus["test TC#319 메인버스 계획 모듈은 게임 전역을 쓰지 않는다"] = function()
  local text = io.open("mod/core/bus.lua"):read("*a")
  for _, name in ipairs({ "game", "defines", "prototypes", "storage", "helpers", "script" }) do
    lu.assertNil(text:find("%f[%w_]" .. name .. "%f[^%w_]"), name)
  end
  lu.assertTrue(#text > 0)
end

TestBus["test TC#374 범주별 최선 기계 중 최선은 전체 후보에서 고른 최선과 같다"] = function()
  local function m(name, speed, prod) return { name = name, speed = speed, base_productivity = prod } end
  local cats = {
    crafting = { m("assembling-machine-2", 0.75, 0), m("assembling-machine-3", 1.25, 0), m("b-same", 1.25, 0) },
    electronics = { m("electromagnetic-plant", 2, 0.5), m("a-fast", 2, 0.5), m("slow", 2, 0) },
    metallurgy = { m("foundry", 4, 0.5) },
  }
  local function pick(list)
    local chosen = false
    for _, x in ipairs(list) do if bus.better(x, chosen) then chosen = x end end
    return chosen
  end
  for _, names in ipairs({ { "crafting" }, { "crafting", "electronics" }, { "electronics", "crafting" },
    { "metallurgy", "crafting", "electronics" } }) do
    local all, per = {}, {}
    for _, c in ipairs(names) do
      for _, x in ipairs(cats[c]) do all[#all + 1] = x end
      per[#per + 1] = pick(cats[c])
    end
    lu.assertEquals(pick(per), pick(all), table.concat(names, ","))
  end
  lu.assertEquals(pick(cats.crafting).name, "assembling-machine-3")
  lu.assertEquals(pick(cats.electronics).name, "a-fast")
  lu.assertEquals(pick({ m("x", 2, 0), m("y", 2, 0.5) }).name, "y")
  lu.assertFalse(bus.better(m("z", 1, 0), m("z", 1, 0)))
end

TestBus["test TC#536 결과 줄은 정한 항목 개수마다 쉼표 뒤에서 줄을 바꾼다"] = function()
  local function flat(t, out)
    out = out or {}
    if type(t) ~= "table" then out[#out + 1] = t return out end
    for i = 2, #t do flat(t[i], out) end
    return out
  end
  lu.assertEquals(flat(bus.join({ "a", "b", "c", "d", "e" }, 2)), { "a", ", ", "b", ",\n", "c", ", ", "d", ",\n", "e" })
  lu.assertEquals(flat(bus.join({ "a", "b", "c" }, 3)), { "a", ", ", "b", ", ", "c" })
  local many = {}
  for i = 1, 30 do many[i] = { item = "x" .. i, rate = 1, kind = "item" } end
  local rows = {}
  for i = 1, 5 do rows[i] = { item = "y" .. i, rate = 1, belts = 1, machine = "m", machines = 1 } end
  local v = bus.view({ bus = rows, lines = rows, raw = many })
  local function breaks(line)
    local n, items = 0, flat(line[2])
    for _, x in ipairs(items) do if x == ",\n" then n = n + 1 end end
    return n
  end
  lu.assertEquals(breaks(v[2]), 2)
  lu.assertEquals(breaks(v[4]), 1)
  lu.assertEquals(breaks(v[6]), 9)
  local function check(t)
    if type(t) ~= "table" then return end
    lu.assertTrue(#t <= 21)
    for i = 2, #t do check(t[i]) end
  end
  check(v[6][2])
  local cracking = {}
  for i = 1, 3 do cracking[i] = { recipe = "c" .. i, machine = "cp", machines = 1 } end
  local o = require("core.oil").view({ bus = {}, lines = {}, raw = {},
    oil = { recipe = "r", machine = "m", refineries = 1, cracking = cracking, crude = 1, yield = 1 } })
  lu.assertEquals(breaks({ nil, o[#o][2] }), 1)
end
