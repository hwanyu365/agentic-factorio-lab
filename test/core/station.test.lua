local lu = require("luaunit")
local station = require("core.station")
local block = require("core.block")
local F = dofile("test/fixtures.lua")

TestStation = {}

TestStation["test TC#10 하역 정거장 이름은 역할·품목 아이콘, 적재 정거장 이름은 역할만으로 붙고 열차 제한이 1 이다"] = function()
  lu.assertEquals(station.name("load", "iron-plate"), "적재")
  lu.assertEquals(station.name("unload", "iron-plate"), "하역 [item=iron-plate]")
  local plan = assert(block.generate(F.production()))
  local stops = {}
  for _, e in ipairs(plan.blocks[1].entities) do
    if e.name == "train-stop" then stops[#stops + 1] = e.tags end
  end
  table.sort(stops, function(a, b) return a.station < b.station end)
  lu.assertEquals(stops, {
    { station = "적재", limit = 1, unload = "하역 [item=iron-gear-wheel]" },
    { station = "하역 [item=iron-plate]", limit = 1 },
    { station = "하역 [item=iron-plate]", limit = 1 },
  })
end

TestStation["test TC#11 범용 일정에 대기 기록과 적재·하역·연료 인터럽트가 있다"] = function()
  local s = station.schedule_data()
  lu.assertEquals(#s.records, 1)
  lu.assertEquals(s.records[1].station, "대기")
  local names = {}
  for _, i in ipairs(s.interrupts) do names[#names + 1] = i.name end
  lu.assertEquals(names, { "empty_to_load", "cargo_to_unload", "fluid_to_unload", "fuel" })
  lu.assertEquals(s.interrupts[4].targets[1].station, "연료")
end

local function interrupt(data, name)
  for _, i in ipairs(data.interrupts) do
    if i.name == name then return i end
  end
end

local function has_condition(i, cond)
  for _, c in ipairs(i.conditions) do
    if c.type == cond.type and c.station == cond.station then return true end
  end
  return false
end

TestStation["test TC#11 게임에 넣는 범용 일정에서 하역 대상은 품목 매개변수 이름이고 적재·하역은 대상이 모두 차면 걸리지 않는다"] = function()
  local data = station.schedule_data()
  lu.assertEquals(#data.records, 1)
  lu.assertEquals(data.records[1].station, "대기")
  lu.assertTrue(#data.records[1].wait_conditions > 0)
  local load, unload = interrupt(data, "empty_to_load"), interrupt(data, "cargo_to_unload")
  local fuel = interrupt(data, "fuel")
  local unload_name = "하역 [virtual-signal=signal-item-parameter]"
  lu.assertEquals(load.targets[1].station, "적재")
  lu.assertEquals(unload.targets[1].station, unload_name)
  lu.assertEquals(fuel.targets[1].station, "연료")
  lu.assertTrue(has_condition(load, { type = "empty" }))
  lu.assertTrue(has_condition(load, { type = "specific_destination_not_full", station = "적재" }))
  lu.assertTrue(has_condition(unload, { type = "item_count" }))
  lu.assertTrue(has_condition(unload, { type = "specific_destination_not_full", station = unload_name }))
  for _, c in ipairs(unload.conditions) do
    if c.type == "item_count" then
      lu.assertEquals(c.condition.first_signal, { type = "virtual", name = "signal-item-parameter" })
    end
  end
  lu.assertTrue(fuel.inside_interrupt)
end

TestStation["test TC#11 설정이 켜져 있고 기록·인터럽트가 없는 새 열차에만 범용 일정을 넣는다"] = function()
  lu.assertTrue(station.should_apply(true, { records = 0, interrupts = 0 }))
  lu.assertFalse(station.should_apply(false, { records = 0, interrupts = 0 }))
  lu.assertFalse(station.should_apply(true, { records = 1, interrupts = 0 }))
  lu.assertFalse(station.should_apply(true, { records = 0, interrupts = 1 }))
end

TestStation["test TC#174 유체 하역 인터럽트는 유체 매개변수 신호의 유체 수가 0 보다 크고 대상이 차 있지 않을 때 유체 하역 정거장으로 가서 비운다"] = function()
  local i = interrupt(station.schedule_data(), "fluid_to_unload")
  local name = "하역 [virtual-signal=signal-fluid-parameter]"
  lu.assertNotNil(i)
  lu.assertEquals(i.targets, { { station = name, wait_conditions = { { type = "empty" } } } })
  lu.assertTrue(has_condition(i, { type = "specific_destination_not_full", station = name }))
  local fluid
  for _, c in ipairs(i.conditions) do if c.type == "fluid_count" then fluid = c end end
  lu.assertEquals(fluid.condition, {
    first_signal = { type = "virtual", name = "signal-fluid-parameter" }, comparator = ">", constant = 0,
  })
end

TestStation["test TC#181 유체 화차만 단 열차는 대기 기록과 유체 적재·유체 하역·연료 인터럽트만 받고 화물 화차가 있으면 전체 범용 일정을 받는다"] = function()
  lu.assertEquals(station.schedule_kind(0, 2), "fluid")
  lu.assertNil(station.schedule_kind(2, 0))
  lu.assertNil(station.schedule_kind(1, 1))
  lu.assertNil(station.schedule_kind(0, 0))
  local data = station.schedule_data("fluid")
  lu.assertEquals(data.records, station.schedule_data().records)
  local names = {}
  for _, i in ipairs(data.interrupts) do names[#names + 1] = i.name end
  lu.assertEquals(names, { "empty_fluid_to_load", "fluid_to_unload", "fuel" })
  local full = { "empty_to_load", "cargo_to_unload", "fluid_to_unload", "fuel" }
  local fluid = { "empty_fluid_to_load", "fluid_to_unload", "fuel" }
  lu.assertEquals(station.schedule_action(true, { records = 0, interrupts = 0, names = {} }, "fluid"), "apply")
  lu.assertEquals(station.schedule_action(true, { records = 1, interrupts = 4, names = full }, "fluid"), "replace")
  lu.assertEquals(station.schedule_action(true, { records = 1, interrupts = 3, names = fluid }, nil), "replace")
  lu.assertNil(station.schedule_action(true, { records = 1, interrupts = 3, names = fluid }, "fluid"))
  lu.assertNil(station.schedule_action(true, { records = 1, interrupts = 4, names = full }, nil))
  lu.assertNil(station.schedule_action(true, { records = 1, interrupts = 1, names = { "mine" } }, "fluid"))
  lu.assertNil(station.schedule_action(true, { records = 2, interrupts = 4, names = full }, "fluid"))
  lu.assertNil(station.schedule_action(false, { records = 0, interrupts = 0, names = {} }, "fluid"))
end

TestStation["test TC#187 유체 범용 일정은 빈 열차를 유체 적재로 보내는 인터럽트가 맨 앞이고 화물 열차 일정에는 없다"] = function()
  lu.assertEquals(station.name("load", "lubricant", "fluid"), "유체 적재")
  local i = interrupt(station.schedule_data("fluid"), "empty_fluid_to_load")
  lu.assertEquals(station.schedule_data("fluid").interrupts[1].name, "empty_fluid_to_load")
  lu.assertEquals(i.conditions, {
    { type = "empty" },
    { type = "specific_destination_not_full", station = "유체 적재", compare_type = "and" },
  })
  lu.assertEquals(i.targets, { { station = "유체 적재", wait_conditions = { { type = "full" } } } })
  lu.assertNil(interrupt(station.schedule_data(), "empty_fluid_to_load"))
end

local function fuel_of(data)
  for _, i in ipairs(data.interrupts) do
    if i.name == "fuel" then return i end
  end
end

TestStation["test TC#406 연료 인터럽트는 설정 연료 품목 신호가 5 미만일 때 걸리고 연료 정거장은 가득 참 또는 무활동 300틱까지 기다린다"] = function()
  for _, kind in ipairs({ "item", "fluid" }) do
    for _, case in ipairs({ { "solid-fuel", "solid-fuel" }, { nil, "coal" } }) do
      local fuel = fuel_of(station.schedule_data(kind, case[1]))
      lu.assertEquals(fuel.conditions, { {
        type = "fuel_item_count_any",
        condition = { first_signal = { type = "item", name = case[2] }, comparator = "<", constant = 5 },
      } })
      lu.assertTrue(fuel.inside_interrupt)
      lu.assertEquals(fuel.targets, { {
        station = "연료",
        wait_conditions = {
          { type = "fuel_full" },
          { type = "inactivity", ticks = 300, compare_type = "or" },
        },
      } })
    end
  end
end

local function read_section(path, section)
  local out, inside = {}, false
  for line in io.lines(path) do
    local head = line:match("^%[(.-)%]$")
    if head then
      inside = head == section
    elseif inside then
      local k, v = line:match("^([^=]+)=(.*)$")
      if k then out[k] = v end
    end
  end
  return out
end

TestStation["test TC#407 범용 일정 판정은 기록 하나와 전체 또는 유체 범용 일정 인터럽트 이름일 때만 참이다"] = function()
  local full = { "empty_to_load", "cargo_to_unload", "fluid_to_unload", "fuel" }
  local fluid = { "empty_fluid_to_load", "fluid_to_unload", "fuel" }
  lu.assertTrue(station.universal({ records = 1, names = full }))
  lu.assertTrue(station.universal({ records = 1, names = fluid }))
  lu.assertFalse(station.universal({ records = 2, names = full }))
  lu.assertFalse(station.universal({ records = 0, names = {} }))
  lu.assertFalse(station.universal({ records = 1, names = { "empty_to_load", "cargo_to_unload", "fuel" } }))
  lu.assertFalse(station.universal({ records = 1, names = { "fuel" } }))
end

TestStation["test TC#407 열차 연료 설정은 허용 값 6개와 기본 석탄으로 정의되고 이름·설명·값 이름이 en·ko 에 있다"] = function()
  local defs = {}
  _G.data = { extend = function(_, list) for _, d in ipairs(list) do defs[d.name] = d end end }
  dofile("mod/settings.lua")
  _G.data = nil
  local values = { "coal", "wood", "carbon", "solid-fuel", "rocket-fuel", "nuclear-fuel" }
  local d = defs["afl-train-fuel"]
  lu.assertEquals(d.type, "string-setting")
  lu.assertEquals(d.setting_type, "runtime-global")
  lu.assertEquals(d.default_value, "coal")
  lu.assertEquals(d.allowed_values, values)
  for _, lang in ipairs({ "en", "ko" }) do
    local path = "mod/locale/" .. lang .. "/locale.cfg"
    lu.assertNotNil(read_section(path, "mod-setting-name")["afl-train-fuel"], lang)
    lu.assertNotNil(read_section(path, "mod-setting-description")["afl-train-fuel"], lang)
    local named = read_section(path, "string-mod-setting")
    for _, v in ipairs(values) do lu.assertNotNil(named["afl-train-fuel-" .. v], lang .. " " .. v) end
  end
end

TestStation["test TC#610 적재 정거장 열차 제한은 하역 정거장 유무와 모드가 닫았는지로 정한다"] = function()
  local cases = {
    { false, false, 1, 0, true },
    { false, false, 3, 0, true },
    { false, false, 0, nil, false },
    { false, true, 0, nil, true },
    { false, true, 2, nil, true },
    { true, true, 0, 1, false },
    { true, true, 2, nil, false },
    { true, false, 0, nil, false },
    { true, false, 1, nil, false },
  }
  for i, c in ipairs(cases) do
    local limit, closed = station.load_limit(c[1], c[2], c[3])
    lu.assertEquals(limit, c[4], "case " .. i)
    lu.assertEquals(closed, c[5], "case " .. i)
  end
  lu.assertEquals({ station.load_limit(false, false, 1, true) }, { nil, false })
  lu.assertEquals({ station.load_limit(true, true, 0, true) }, { nil, true })
end

local function load_tags(input)
  local out = {}
  for _, e in ipairs(assert(block.generate(input)).blocks[1].entities) do
    if e.name == "train-stop" and (e.tags.station == "적재" or e.tags.station == "유체 적재" or e.tags.station == "대기") then
      out[#out + 1] = e.tags.station .. " " .. tostring(e.tags.unload)
    end
  end
  table.sort(out)
  return out
end

TestStation["test TC#611 적재 정거장 태그는 실을 품목의 하역 정거장 이름이고 대기 정거장에는 없다"] = function()
  lu.assertEquals(load_tags(F.production()), { "적재 하역 [item=iron-gear-wheel]" })
  lu.assertEquals(load_tags(F.mining()), { "적재 하역 [item=iron-ore]" })
  lu.assertEquals(load_tags(F.fluid({ recipe = F.lubricant() })), { "유체 적재 하역 [fluid=lubricant]" })
  lu.assertEquals(load_tags(F.depot()), { "대기 nil", "대기 nil", "대기 nil" })
end

TestStation["test TC#610 범용 일정 설정이 꺼져 있으면 하역 정거장이 모두 있는 것으로 본다"] = function()
  local names = { ["하역 [item=iron-ore]"] = true }
  lu.assertTrue(station.has_unload(true, names, "하역 [item=iron-ore]"))
  lu.assertFalse(station.has_unload(true, names, "하역 [item=iron-plate]"))
  lu.assertTrue(station.has_unload(false, names, "하역 [item=iron-plate]"))
  lu.assertTrue(station.has_unload(false, {}, "하역 [item=iron-ore]"))
  lu.assertFalse(station.has_unload(true, {}, "하역 [item=iron-ore]"))
end

TestStation["test TC#720 새 열차 목록은 처음 나온 차례대로 중복 없이 꺼내고 목록을 비운다"] = function()
  local q = { 7, 3, 7, 9, 3 }
  lu.assertEquals(station.take_new_trains(q), { 7, 3, 9 })
  lu.assertEquals(#q, 0)
  lu.assertEquals(station.take_new_trains(q), {})
  lu.assertEquals(station.take_new_trains(nil), {})
end

TestStation["test TC#726 기관차 연료 요청을 설정 연료 한 묶음으로 바꾼다"] = function()
  local function req(item, inventory)
    return { { id = { name = item }, items = { in_inventory = { { inventory = inventory, stack = 0 } } } } }
  end
  local ents = {
    { name = "locomotive", items = req("nuclear-fuel", 1) },
    { name = "cargo-wagon", items = req("nuclear-fuel", 1) },
    { name = "locomotive", items = req("iron-plate", 2) },
    { name = "locomotive" },
  }
  lu.assertEquals(station.refuel(ents, "coal", 50), 1)
  lu.assertEquals(ents[1].items[1].id.name, "coal")
  lu.assertEquals(ents[1].items[1].items.in_inventory[1].count, 50)
  lu.assertEquals(ents[2].items[1].id.name, "nuclear-fuel")
  lu.assertEquals(ents[3].items[1].id.name, "iron-plate")
  lu.assertNil(ents[4].items)
  local slots = { { inventory = 1, stack = 0 }, { inventory = 1, stack = 1 }, { inventory = 1, stack = 2 } }
  local two = {
    name = "locomotive",
    items = { req("iron-plate", 2)[1], { id = { name = "nuclear-fuel" }, items = { in_inventory = slots } } },
  }
  lu.assertEquals(station.refuel({ two }, "solid-fuel", 50), 1)
  lu.assertEquals(two.items[1].id.name, "iron-plate")
  lu.assertNil(two.items[1].items.in_inventory[1].count)
  lu.assertEquals(two.items[2].id.name, "solid-fuel")
  for _, slot in ipairs(slots) do lu.assertEquals(slot.count, 50) end
end
