local lu = require("luaunit")
local city = require("core.city")
local block = require("core.block")
local bus = require("core.bus")
local notice = require("core.notice")
local memo = require("core.memo")

local function I(name, amount) return { type = "item", name = name, amount = amount } end
local function F(name, amount) return { type = "fluid", name = name, amount = amount } end

local function R(energy, ingredients, results)
  return { energy = energy, ingredients = ingredients, results = results, categories = { "crafting" }, enabled = true }
end

-- 2.1.25 덤프의 과학 팩 5종 트리 레시피
local function recipes()
  local t = {
    ["automation-science-pack"] = R(5, { I("copper-plate", 1), I("iron-gear-wheel", 1) },
      { I("automation-science-pack", 1) }),
    ["copper-plate"] = R(3.2, { I("copper-ore", 1) }, { I("copper-plate", 1) }),
    ["iron-gear-wheel"] = R(0.5, { I("iron-plate", 2) }, { I("iron-gear-wheel", 1) }),
    ["iron-plate"] = R(3.2, { I("iron-ore", 1) }, { I("iron-plate", 1) }),
    ["logistic-science-pack"] = R(6, { I("inserter", 1), I("transport-belt", 1) }, { I("logistic-science-pack", 1) }),
    ["inserter"] = R(0.5, { I("electronic-circuit", 1), I("iron-gear-wheel", 1), I("iron-plate", 1) },
      { I("inserter", 1) }),
    ["electronic-circuit"] = R(0.5, { I("iron-plate", 1), I("copper-cable", 3) }, { I("electronic-circuit", 1) }),
    ["copper-cable"] = R(0.5, { I("copper-plate", 1) }, { I("copper-cable", 2) }),
    ["transport-belt"] = R(0.5, { I("iron-plate", 1), I("iron-gear-wheel", 1) }, { I("transport-belt", 2) }),
    ["chemical-science-pack"] = R(24, { I("engine-unit", 2), I("advanced-circuit", 3), I("sulfur", 1) },
      { I("chemical-science-pack", 2) }),
    ["engine-unit"] = R(10, { I("steel-plate", 1), I("iron-gear-wheel", 1), I("pipe", 2) }, { I("engine-unit", 1) }),
    ["steel-plate"] = R(16, { I("iron-plate", 5) }, { I("steel-plate", 1) }),
    ["pipe"] = R(0.5, { I("iron-plate", 1) }, { I("pipe", 1) }),
    ["advanced-circuit"] = R(6, { I("electronic-circuit", 2), I("plastic-bar", 2), I("copper-cable", 4) },
      { I("advanced-circuit", 1) }),
    ["plastic-bar"] = R(1, { F("petroleum-gas", 20), I("coal", 1) }, { I("plastic-bar", 2) }),
    ["sulfur"] = R(1, { F("water", 30), F("petroleum-gas", 30) }, { I("sulfur", 2) }),
    ["production-science-pack"] = R(21, { I("electric-furnace", 1), I("productivity-module", 1), I("rail", 30) },
      { I("production-science-pack", 3) }),
    ["electric-furnace"] = R(5, { I("steel-plate", 10), I("advanced-circuit", 5), I("stone-brick", 10) },
      { I("electric-furnace", 1) }),
    ["stone-brick"] = R(3.2, { I("stone", 2) }, { I("stone-brick", 1) }),
    ["productivity-module"] = R(15, { I("advanced-circuit", 5), I("electronic-circuit", 5) },
      { I("productivity-module", 1) }),
    ["rail"] = R(0.5, { I("stone", 1), I("iron-stick", 1), I("steel-plate", 1) }, { I("rail", 2) }),
    ["iron-stick"] = R(0.5, { I("iron-plate", 1) }, { I("iron-stick", 2) }),
    ["utility-science-pack"] = R(21, { I("low-density-structure", 3), I("processing-unit", 2),
      I("flying-robot-frame", 1) }, { I("utility-science-pack", 3) }),
    ["low-density-structure"] = R(15, { I("steel-plate", 2), I("copper-plate", 20), I("plastic-bar", 5) },
      { I("low-density-structure", 1) }),
    ["processing-unit"] = R(10, { I("electronic-circuit", 20), I("advanced-circuit", 2), F("sulfuric-acid", 5) },
      { I("processing-unit", 1) }),
    ["sulfuric-acid"] = R(1, { I("sulfur", 5), I("iron-plate", 1), F("water", 100) }, { F("sulfuric-acid", 50) }),
    ["flying-robot-frame"] = R(20, { I("electric-engine-unit", 1), I("battery", 2), I("steel-plate", 1),
      I("electronic-circuit", 3) }, { I("flying-robot-frame", 1) }),
    ["electric-engine-unit"] = R(10, { I("engine-unit", 1), F("lubricant", 15), I("electronic-circuit", 2) },
      { I("electric-engine-unit", 1) }),
    ["lubricant"] = R(1, { F("heavy-oil", 10) }, { F("lubricant", 10) }),
    ["battery"] = R(4, { F("sulfuric-acid", 20), I("iron-plate", 1), I("copper-plate", 1) }, { I("battery", 1) }),
  }
  for name, r in pairs(t) do r.name = name end
  return t
end

local MACHINE = { name = "assembling-machine-3", speed = 1, base_productivity = 0 }

local function protos(t, machine)
  t = t or recipes()
  return {
    recipe = function(name) return t[name] end,
    machine = function() return machine == nil and MACHINE or machine end,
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

TestCity = {}

TestCity["test TC#369 과학 팩 5종 각 60/분의 레시피 줄·원료 줄과 분당 양 순서"] = function()
  local r = assert(city.plan(city.inputs(60, protos())))
  local rows = by_item(r.rows)
  for item, rate in pairs({
    rail = 600, ["electric-furnace"] = 20, ["productivity-module"] = 20, ["low-density-structure"] = 60,
    ["processing-unit"] = 40, ["flying-robot-frame"] = 20, ["sulfuric-acid"] = 1000, lubricant = 300,
  }) do
    lu.assertNotNil(rows[item], item)
    lu.assertAlmostEquals(rows[item].rate, rate, 1e-6, item)
  end
  lu.assertEquals(rows["sulfuric-acid"].kind, "fluid")
  lu.assertEquals(rows.lubricant.kind, "fluid")
  lu.assertEquals(rows.rail.kind, "item")
  lu.assertEquals(rows.rail.machines, 3)
  lu.assertEquals(rows.rail.machine, "assembling-machine-3")
  lu.assertEquals(order(r.raw), { "petroleum-gas", "iron-ore", "copper-ore", "water", "stone", "coal", "heavy-oil" })
  local raw = by_item(r.raw)
  for item, rate in pairs({
    ["petroleum-gas"] = 12350, ["iron-ore"] = 6320, ["copper-ore"] = 4740, water = 3950, stone = 700, coal = 520,
    ["heavy-oil"] = 300,
  }) do
    lu.assertAlmostEquals(raw[item].rate, rate, 1e-6, item)
  end
  lu.assertEquals(raw["heavy-oil"].kind, "fluid")
  lu.assertEquals(raw.stone.kind, "item")
  lu.assertNil(raw["sulfuric-acid"])
  lu.assertNil(raw.lubricant)
  for i = 2, #r.rows do
    local a, b = r.rows[i - 1], r.rows[i]
    lu.assertTrue(a.rate > b.rate or (a.rate == b.rate and a.item < b.item), b.item)
  end
end

TestCity["test TC#370 목표·꺼진 레시피·기계 없음·유체 순환 실패와 메인버스 계획은 유체를 따라가지 않는다"] = function()
  for _, t in ipairs({ 0, -1, math.huge, 0 / 0, "60" }) do
    local r, err = city.plan(city.inputs(t, protos()))
    lu.assertNil(r)
    lu.assertEquals(err, { code = "bad_target" }, tostring(t))
  end
  local t = recipes()
  t["rail"].enabled, t["rail"].tech = false, "railway"
  t["battery"].enabled, t["battery"].tech = false, "battery"
  t["sulfur"].enabled, t["sulfur"].tech = false, "sulfur-processing"
  local _, err = city.plan(city.inputs(60, protos(t)))
  lu.assertEquals(err, { code = "locked", tech = "sulfur-processing" })
  t = recipes()
  t["rail"].enabled, t["rail"].tech = false, "railway"
  t["battery"].enabled, t["battery"].tech = false, "battery"
  _, err = city.plan(city.inputs(60, protos(t)))
  lu.assertEquals(err, { code = "locked", tech = "railway" })
  _, err = city.plan(city.inputs(60, protos(nil, false)))
  lu.assertEquals(err, { code = "bus_no_machine" })
  t = recipes()
  t["lubricant"].ingredients = { F("lubricant", 10) }
  _, err = city.plan(city.inputs(60, protos(t)))
  lu.assertEquals(err, { code = "bus_cycle" })
  local p = protos()
  p.belt = { name = "transport-belt", speed = 0.03125 }
  local b = assert(bus.plan({ target = 60, targets = city.TARGETS, recipe = p.recipe, machine = p.machine,
    belt = p.belt }))
  local raw = by_item(b.raw)
  lu.assertEquals(raw["sulfuric-acid"].kind, "fluid")
  lu.assertEquals(raw.lubricant.kind, "fluid")
  lu.assertNil(by_item(b.lines)["sulfuric-acid"])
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

TestCity["test TC#371 보기는 레시피 줄마다 블록 버튼, 자원 조회가 이름을 돌려주는 원료 줄에만 그 이름의 채굴 버튼을 담고 문구 키가 있다"] = function()
  local r = {
    rows = {
      { item = "sulfuric-acid", kind = "fluid", rate = 1000, machines = 2, machine = "chemical-plant" },
      { item = "rail", kind = "item", rate = 600.04, machines = 3, machine = "assembling-machine-3" },
    },
    raw = {
      { item = "petroleum-gas", kind = "fluid", rate = 12350 },
      { item = "iron-ore", kind = "item", rate = 6320.01 },
      { item = "water", kind = "fluid", rate = 3950 },
      { item = "wood", kind = "item", rate = 2 },
    },
  }
  local asked = {}
  local v = city.view(r, function(item)
    asked[#asked + 1] = item
    return ({ ["iron-ore"] = "iron-ore", water = "offshore-pump" })[item]
  end)
  lu.assertEquals(v.rows, {
    { kind = "fluid", item = "sulfuric-acid", rate = 1000, machine = "chemical-plant", machines = 2,
      action = { kind = "production", name = "sulfuric-acid", target = 1000 } },
    { kind = "item", item = "rail", rate = 600, machine = "assembling-machine-3", machines = 3,
      action = { kind = "production", name = "rail", target = 601 } },
  })
  lu.assertEquals(v.raw, {
    { kind = "fluid", item = "petroleum-gas", rate = 12350 },
    { kind = "item", item = "iron-ore", rate = 6320, action = { kind = "mining", name = "iron-ore", target = 6321 } },
    { kind = "fluid", item = "water", rate = 3950,
      action = { kind = "mining", name = "offshore-pump", target = 3950 } },
    { kind = "item", item = "wood", rate = 2 },
  })
  lu.assertEquals(asked, { "petroleum-gas", "iron-ore", "water", "wood" })
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "afl-gui.city-title", "afl-gui.city-target", "afl-gui.city-calc", "afl-gui.city-block",
      "afl-gui.city-mine", "afl-bus.city-rate", "afl-bus.city-machine",
      "afl-bus.city-filled", "afl-bus.city-missing", "afl-notice.bad_target",
      "afl-notice.locked", "afl-notice.bus_no_machine", "afl-notice.bus_cycle" }) do
      lu.assertTrue(keys[k], lang .. " " .. k)
    end
  end
  lu.assertEquals(notice.localise({ code = "bus_no_machine" }), { "afl-notice.bus_no_machine" })
  local text = io.open("mod/core/city.lua"):read("*a")
  for _, name in ipairs({ "game", "defines", "prototypes", "storage", "helpers", "script" }) do
    lu.assertNil(text:find("%f[%w_]" .. name .. "%f[^%w_]"), name)
  end
end

TestCity["test TC#379 정유 조회가 레시피를 내는 유체 원료 줄에만 정유 블록 버튼을 담는다"] = function()
  local r = {
    rows = {},
    raw = {
      { item = "petroleum-gas", kind = "fluid", rate = 1200.4 },
      { item = "heavy-oil", kind = "fluid", rate = 300 },
      { item = "iron-ore", kind = "item", rate = 50 },
    },
  }
  local function ore(item) return item == "iron-ore" and item or nil end
  local asked = {}
  local v = city.view(r, ore, nil, function(item)
    asked[#asked + 1] = item
    return item == "petroleum-gas" and { recipe = "advanced-oil-processing" } or nil
  end)
  lu.assertEquals(v.raw[1].action, { kind = "production", name = "advanced-oil-processing", target = 1201 })
  lu.assertNil(v.raw[2].action)
  lu.assertEquals(v.raw[3].action, { kind = "mining", name = "iron-ore", target = 50 })
  lu.assertEquals(asked, { "petroleum-gas", "heavy-oil" })
  lu.assertNil(city.view(r, ore).raw[1].action)
end

TestCity["test TC#379 정유 판정은 정유 모양 레시피를 이름순으로 보고 마지막 분해 결과가 그 유체인 첫 레시피를 낸다"] = function()
  local function fl(name, box) return { type = "fluid", name = name, amount = 10, box = box } end
  local function rec(name, ins, outs) return { name = name, energy = 1, ingredients = ins, results = outs } end
  local aop = rec("b-oil", { fl("water", 1), fl("crude-oil", 2) },
    { fl("heavy-oil", 1), fl("light-oil", 2), fl("petroleum-gas", 3) })
  local alt = rec("a-oil", { fl("water", 1), fl("crude-oil", 2) },
    { fl("heavy-oil", 1), fl("light-oil", 2), fl("petroleum-gas", 3) })
  local basic = rec("basic", { fl("crude-oil", 1) }, { fl("petroleum-gas", 1) })
  local cracks = {
    { recipe = rec("hc", { fl("water", 1), fl("heavy-oil", 2) }, { fl("light-oil", 1) }) },
    { recipe = rec("lc", { fl("water", 1), fl("light-oil", 2) }, { fl("petroleum-gas", 1) }) },
  }
  local asked = {}
  local function cracking(t)
    asked[#asked + 1] = t.name
    return t.name == "b-oil" and cracks or {}
  end
  lu.assertEquals(city.refinery("petroleum-gas", { aop, basic, alt }, cracking), "b-oil")
  lu.assertEquals(asked, { "a-oil", "b-oil" })
  lu.assertNil(city.refinery("light-oil", { aop }, cracking))
  lu.assertEquals(asked, { "a-oil", "b-oil", "b-oil" })
  lu.assertNil(city.refinery("petroleum-gas", { basic }, cracking))
  local locked_first = {
    { recipe = rec("a-hc", { fl("water", 1), fl("heavy-oil", 2) }, { fl("light-oil", 1) }), enabled = false },
    cracks[1], cracks[2],
  }
  lu.assertNil(city.refinery("petroleum-gas", { aop }, function() return locked_first end))
  locked_first[1].enabled = true
  lu.assertEquals(city.refinery("petroleum-gas", { aop }, function() return locked_first end), "b-oil")
  local plastic = { recipe = rec("a-plastic", { fl("petroleum-gas", 1), { type = "item", name = "coal", amount = 1 } },
    { { type = "item", name = "plastic-bar", amount = 2 } }) }
  local mixed = { plastic, cracks[1], cracks[2] }
  local shaped = {}
  for _, c in ipairs(mixed) do
    if block.crack_shape(c.recipe) then shaped[#shaped + 1] = c end
  end
  lu.assertEquals(shaped, cracks)
  lu.assertEquals(block.refinery_chain(aop, shaped), block.refinery_chain(aop, mixed))
end

TestCity["test TC#412 정유 판정은 사슬의 첫 결과(중유)에도 같은 레시피와 싣는 유체를 낸다"] = function()
  local function fl(name, box) return { type = "fluid", name = name, amount = 10, box = box } end
  local function rec(name, ins, outs) return { name = name, energy = 1, ingredients = ins, results = outs } end
  local aop = rec("b-oil", { fl("water", 1), fl("crude-oil", 2) },
    { fl("heavy-oil", 1), fl("light-oil", 2), fl("petroleum-gas", 3) })
  local cracks = {
    { recipe = rec("hc", { fl("water", 1), fl("heavy-oil", 2) }, { fl("light-oil", 1) }) },
    { recipe = rec("lc", { fl("water", 1), fl("light-oil", 2) }, { fl("petroleum-gas", 1) }) },
  }
  local function cracking() return cracks end
  local name, chain, product = city.refinery("heavy-oil", { aop }, cracking)
  lu.assertEquals(name, "b-oil")
  lu.assertEquals(chain.x, "heavy-oil")
  lu.assertEquals(product, "heavy-oil")
  local gas, _, none = city.refinery("petroleum-gas", { aop }, cracking)
  lu.assertEquals(gas, "b-oil")
  lu.assertNil(none)
  lu.assertNil(city.refinery("light-oil", { aop }, cracking))
end

TestCity["test TC#412 메가시티 보기에서 싣는 유체를 낸 정유 줄의 [블록] 은 그 유체를 담고 재료 비를 더한다"] = function()
  local r = {
    rows = {},
    raw = {
      { item = "petroleum-gas", kind = "fluid", rate = 1000 },
      { item = "heavy-oil", kind = "fluid", rate = 200 },
    },
  }
  local function res(item) if item == "crude-oil" then return item end end
  local v = city.view(r, res, nil, function(item)
    if item == "petroleum-gas" then
      return { recipe = "advanced-oil-processing", feed = { ["crude-oil"] = 1 } }
    end
    if item == "heavy-oil" then
      return { recipe = "advanced-oil-processing", product = "heavy-oil", feed = { ["crude-oil"] = 4 } }
    end
  end)
  lu.assertEquals(v.raw[1].action, { kind = "production", name = "advanced-oil-processing", target = 1000 })
  lu.assertEquals(v.raw[2].action,
    { kind = "production", name = "advanced-oil-processing", target = 200, product = "heavy-oil" })
  lu.assertEquals(v.raw[3].item, "crude-oil")
  lu.assertEquals(v.raw[3].rate, 1800)
end

TestCity["test TC#409 정유 블록이 쓰는 원유는 새 원료 줄로, 물은 있는 물 줄에 더한다"] = function()
  local r = {
    rows = {},
    raw = {
      { item = "petroleum-gas", kind = "fluid", rate = 1000 },
      { item = "water", kind = "fluid", rate = 100 },
      { item = "iron-ore", kind = "item", rate = 50 },
    },
  }
  local function res(item)
    if item == "iron-ore" or item == "crude-oil" then return item end
    if item == "water" then return "offshore-pump" end
  end
  local seen = {}
  local function trains(item, kind, rate)
    seen[item] = { kind, rate }
    return math.ceil(rate / 1000)
  end
  local feed = { ["crude-oil"] = 1.03, water = 0.5 }
  local v = city.view(r, res, trains, function(item)
    if item == "petroleum-gas" then return { recipe = "advanced-oil-processing", feed = feed } end
  end)
  lu.assertEquals(#v.raw, 4)
  lu.assertEquals(v.raw[2].item, "water")
  lu.assertEquals(v.raw[2].rate, 600)
  lu.assertEquals(v.raw[2].action, { kind = "mining", name = "offshore-pump", target = 600 })
  lu.assertEquals(v.raw[2].trains, 1)
  lu.assertEquals(v.raw[4].item, "crude-oil")
  lu.assertEquals(v.raw[4].kind, "fluid")
  lu.assertEquals(v.raw[4].rate, 1030)
  lu.assertEquals(v.raw[4].action, { kind = "mining", name = "crude-oil", target = 1030 })
  lu.assertEquals(v.raw[4].trains, 2)
  lu.assertEquals(seen["crude-oil"], { "fluid", 1030 })
  lu.assertEquals(v.raw[1].action, { kind = "production", name = "advanced-oil-processing", target = 1000 })

  local dry = { rows = {}, raw = { { item = "petroleum-gas", kind = "fluid", rate = 10 } } }
  local w = city.view(dry, res, nil, function() return { recipe = "advanced-oil-processing", feed = feed } end)
  lu.assertEquals(#w.raw, 3)
  lu.assertEquals(w.raw[2].item, "crude-oil")
  lu.assertEquals(w.raw[2].rate, 10.3)
  lu.assertEquals(w.raw[2].action.target, 11)
  lu.assertEquals(w.raw[3].item, "water")
  lu.assertEquals(w.raw[3].rate, 5)

  local plain = city.view(dry, res, nil, function() return { recipe = "advanced-oil-processing" } end)
  lu.assertEquals(#plain.raw, 1)
  lu.assertEquals(#city.view(dry, res).raw, 1)
end

local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copy(x) end
  return out
end

TestCity["test TC#451 같은 조회 함수로 계획·보기를 되풀이해도 결과가 같고 조회 결과 표는 바뀌지 않는다"] = function()
  local t = recipes()
  local before = copy(t)
  local machine = { name = "assembling-machine-3", speed = 1.25, base_productivity = 0.5 }
  local p = protos(t, machine)
  local oil = { recipe = "advanced-oil-processing", feed = { ["crude-oil"] = 0.5, water = 0.25 } }
  local oil_before = copy(oil)
  local refinery = memo.each(function(item) return item == "petroleum-gas" and oil or nil end)
  local function ore(item) return (item == "iron-ore" or item == "crude-oil") and item or nil end
  local function once()
    local r = assert(city.plan(city.inputs(60, p)))
    return r, city.view(r, ore, nil, refinery)
  end
  local r1, v1 = once()
  local r2, v2 = once()
  lu.assertEquals(r2, r1)
  lu.assertEquals(v2, v1)
  lu.assertEquals(t, before)
  lu.assertEquals(machine, { name = "assembling-machine-3", speed = 1.25, base_productivity = 0.5 })
  lu.assertEquals(oil, oil_before)
end

TestCity["test TC#453 결과 표 그리기는 [계산] 다음 틱에 플레이어마다 마지막 보기 하나만 나오고 보기가 없으면 대기를 지운다"] = function()
  local cursor = require("core.cursor")
  local pending = {}
  city.defer_show(pending, 1, 10, { rows = { "a" } })
  city.defer_show(pending, 1, 10, { rows = { "b" } })
  city.defer_show(pending, 2, 10, { rows = { "c" } })
  lu.assertEquals(cursor.due(pending, 10), {})
  lu.assertEquals(cursor.due(pending, 11), {
    { player_index = 1, result = { rows = { "b" } } }, { player_index = 2, result = { rows = { "c" } } },
  })
  lu.assertEquals(cursor.due(pending, 12), {})
  city.defer_show(pending, 1, 20, { rows = { "d" } })
  city.defer_show(pending, 1, 20, nil)
  lu.assertEquals(cursor.due(pending, 21), {})
  lu.assertNil(next(pending))
end

TestCity["test TC#454 메인버스·메가시티 계획기는 레시피 재료·결과의 상함 여부를 읽지 않는다"] = function()
  local guard = {
    __index = function(_, k)
      if k == "spoils" then error("spoils read") end
    end,
  }
  local t = recipes()
  for _, r in pairs(t) do
    for _, list in ipairs({ r.ingredients, r.results }) do
      for _, e in ipairs(list) do setmetatable(e, guard) end
    end
  end
  local p = protos(t)
  local r = assert(city.plan(city.inputs(60, p)))
  city.view(r, function() return nil end, nil, nil)
  p.belt = { name = "transport-belt", speed = 1 / 32 }
  assert(bus.plan(bus.inputs(30, p)))
end

TestCity["test TC#487 표 줄 구성은 머리 줄, 레시피 줄, 원료 줄이 있을 때만 구분 줄, 원료 줄 순서이고 보기가 없으면 비며 문구 키가 있다"] = function()
  lu.assertEquals(city.lines(nil), {})
  local a, b, c = { item = "a" }, { item = "b" }, { item = "c" }
  lu.assertEquals(city.lines({ rows = { a, b }, raw = { c } }), {
    { head = true }, { line = a }, { line = b }, { section = "raw" }, { line = c },
  })
  lu.assertEquals(city.lines({ rows = { a }, raw = {} }), { { head = true }, { line = a } })
  local view = { rows = { a }, raw = { c } }
  lu.assertTrue(city.lines(view)[2].line == a)
  lu.assertTrue(city.lines(view)[4].line == c)
  lu.assertEquals(city.HEAD, { "city-head-item", "city-head-rate", "city-head-machine", "city-head-trains" })
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs(city.HEAD) do lu.assertTrue(keys["afl-bus." .. k], lang .. " " .. k) end
    lu.assertTrue(keys["afl-bus.city-head-raw"], lang .. " city-head-raw")
  end
end

TestCity["test TC#527 놓은 기계는 그 세력의 생산 블록 항목만 레시피별 기계 수를 더하고 중간재 기계는 중간재 레시피로 센다"] = function()
  local function e(kind, force, recipe, counts, state)
    return { kind = kind, force = force, request = { kind = kind, recipe = recipe }, recipe_machines = counts,
      state = state }
  end
  local blocks = require("core.blocks")
  local two_stage = {
    { name = "assembling-machine-2", recipe = "electronic-circuit" },
    { name = "assembling-machine-2", recipe = "electronic-circuit" },
    { name = "assembling-machine-2", recipe = "copper-cable" },
    { name = "inserter" },
  }
  local furnaces = { { name = "electric-furnace" }, { name = "electric-furnace" }, { name = "inserter" } }
  local map = {
    [0] = {
      [0] = e("production", "player", "iron-gear-wheel", { ["iron-gear-wheel"] = 12 }, "planned"),
      [1] = e("production", "player", "electronic-circuit",
        blocks.recipe_machines(two_stage, "assembling-machine-2", "electronic-circuit"), "built"),
    },
    [1] = {
      [0] = e("production", "player", "iron-gear-wheel", { ["iron-gear-wheel"] = 3 }, "building"),
      [1] = e("production", "enemy", "iron-gear-wheel", { ["iron-gear-wheel"] = 50 }),
      [2] = e("mining", "player", nil, nil),
      [3] = { kind = "depot", force = "player", request = { kind = "depot", target = 3 } },
      [4] = { kind = "power", force = "player", request = { kind = "power", target = 60 } },
      [5] = { kind = "nuclear", force = "player", request = { kind = "nuclear", target = 160 } },
      [6] = { kind = "production", force = "player", request = { kind = "production", recipe = "iron-plate" },
        entities = furnaces, level = { machine = "electric-furnace" }, machines = 2 },
    },
  }
  lu.assertEquals(city.placed(map, "player"), {
    ["iron-gear-wheel"] = 15, ["electronic-circuit"] = 2, ["copper-cable"] = 1, ["iron-plate"] = 2,
  })
  lu.assertEquals(city.placed(nil, "player"), {})
end

TestCity["test TC#528 보기는 놓은 기계 표를 받으면 레시피 줄에만 놓은 수를 담고 없으면 담지 않는다"] = function()
  local r = {
    rows = {
      { item = "rail", kind = "item", rate = 600, machines = 3, machine = "assembling-machine-3" },
      { item = "sulfuric-acid", kind = "fluid", rate = 1000, machines = 2, machine = "chemical-plant" },
    },
    raw = { { item = "iron-ore", kind = "item", rate = 10 } },
  }
  local none = function() return nil end
  local v = city.view(r, none, nil, nil, { rail = 2, ["iron-ore"] = 9 })
  lu.assertEquals(v.rows[1].placed, 2)
  lu.assertEquals(v.rows[2].placed, 0)
  lu.assertNil(v.raw[1].placed)
  v = city.view(r, none)
  lu.assertNil(v.rows[1].placed)
  lu.assertNil(v.rows[2].placed)
end
