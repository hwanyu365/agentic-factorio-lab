local lu = require("luaunit")
local station = require("core.station")
local block = require("core.block")
local F = dofile("test/fixtures.lua")

TestStation = {}

TestStation["test TC#10 정거장 이름이 역할·품목 아이콘 규칙대로 붙고 열차 제한이 1 이다"] = function()
  lu.assertEquals(station.name("load", "iron-plate"), "적재 [item=iron-plate]")
  lu.assertEquals(station.name("unload", "iron-plate"), "하역 [item=iron-plate]")
  local plan = assert(block.generate(F.production()))
  local stops = {}
  for _, e in ipairs(plan.blocks[1].entities) do
    if e.name == "train-stop" then stops[#stops + 1] = e.tags end
  end
  table.sort(stops, function(a, b) return a.station < b.station end)
  lu.assertEquals(stops, {
    { station = "적재 [item=iron-gear-wheel]", limit = 1 },
    { station = "하역 [item=iron-plate]", limit = 1 },
  })
end

TestStation["test TC#11 범용 일정에 대기 기록과 적재·하역·연료 인터럽트가 있다"] = function()
  local s = station.universal_schedule()
  lu.assertEquals(s.records, { { station = "대기" } })
  local names = {}
  for _, i in ipairs(s.interrupts) do names[#names + 1] = i.name end
  lu.assertEquals(names, { "empty_to_load", "cargo_to_unload", "fuel" })
  lu.assertEquals(s.interrupts[3].target, "연료")
end

TestStation["test TC#11 설정이 켜져 있고 기록·인터럽트가 없는 새 열차에만 범용 일정을 넣는다"] = function()
  lu.assertTrue(station.should_apply(true, { records = 0, interrupts = 0 }))
  lu.assertFalse(station.should_apply(false, { records = 0, interrupts = 0 }))
  lu.assertFalse(station.should_apply(true, { records = 1, interrupts = 0 }))
  lu.assertFalse(station.should_apply(true, { records = 0, interrupts = 1 }))
end
