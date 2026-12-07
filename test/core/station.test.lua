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
    { station = "적재", limit = 1 },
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
  lu.assertEquals(names, { "empty_to_load", "cargo_to_unload", "fuel" })
  lu.assertEquals(s.interrupts[3].targets[1].station, "연료")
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
