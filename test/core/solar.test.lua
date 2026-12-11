local lu = require("luaunit")
local solar = require("core.solar")
local catalog = require("core.bp_catalog")

TestSolar = {}

local function area(l, t, r, b)
  return { left_top = { x = l, y = t }, right_bottom = { x = r, y = b } }
end

TestSolar["test TC#680 끈 범위에 통째로 든 100칸 칸만 고르고 없으면 가운데 칸"] = function()
  lu.assertEquals(solar.cells(area(-5, 95, 210, 210), 100), { { x = 0, y = 100 }, { x = 100, y = 100 } })
  lu.assertEquals(solar.cells(area(0, 0, 100, 100), 100), { { x = 0, y = 0 } })
  lu.assertEquals(solar.cells(area(10, 10, 60, 60), 100), { { x = 0, y = 0 } })
  lu.assertEquals(solar.cells(area(-160, -40, -140, -20), 100), { { x = -200, y = -100 } })
  lu.assertEquals(solar.cells(area(-250, -50, 10, 150), 100), { { x = -200, y = 0 }, { x = -100, y = 0 } })
end

TestSolar["test TC#681 상자와 겹치지 않는 가장 큰 빈 정사각형"] = function()
  local boxes = {
    { 0, 0, 30, 2 }, { 0, 28, 30, 30 }, { 0, 0, 2, 30 }, { 28, 0, 30, 30 },
    { 14, 2, 16, 10 },
  }
  lu.assertEquals(solar.free_square(boxes), { x = 2, y = 10, size = 18 })
  lu.assertEquals(solar.free_square({ { 0, 0, 10, 1 }, { 0, 9, 10, 10 } }), { x = 0, y = 1, size = 8 })
  lu.assertNil(solar.free_square({}))
end

TestSolar["test TC#682 정사각형 안에 42칸 조각을 가운데 맞춰 채운다"] = function()
  local got = solar.fill({ x = 17, y = 10, size = 150 }, 42)
  lu.assertEquals(#got, 9)
  lu.assertEquals(got[1], { x = 29, y = 22 })
  lu.assertEquals(got[2], { x = 71, y = 22 })
  lu.assertEquals(got[3], { x = 113, y = 22 })
  lu.assertEquals(got[9], { x = 113, y = 106 })
  lu.assertEquals(solar.fill({ x = 0, y = 0, size = 41 }, 42), {})
end

TestSolar["test TC#683 전력 조각은 Solar Block 과 42칸 태양광 조각이다"] = function()
  local list = catalog.list("power")
  lu.assertEquals(#list, 2)
  local cbb, tile = catalog.get("power_solar_cbb"), catalog.get("power_solar_mixed")
  lu.assertEquals({ cbb.info.snap.w, cbb.info.snap.h, cbb.info.snap.absolute }, { 100, 100, true })
  lu.assertTrue(cbb.info.counts["solar-panel"] > 0)
  lu.assertTrue(cbb.info.counts.accumulator > 0)
  lu.assertTrue(cbb.info.counts["big-electric-pole"] > 0)
  lu.assertEquals({ tile.info.snap.w, tile.info.snap.h, tile.info.snap.absolute }, { 42, 42, true })
  lu.assertTrue(tile.info.counts["solar-panel"] > 0)
  lu.assertTrue(tile.info.counts.substation > 0)
end

TestSolar["test TC#685 조각 변전소가 칸 전신주에 닿는 여유 이동을 찾는다"] = function()
  local sq = { x = 0, y = 0, size = 50 }
  local subs = { { x = 21, y = 8 } }
  lu.assertEquals(solar.link(sq, 42, subs, { { x = 25, y = 12, reach = 30 } }, 18), { x = 4, y = 4 })
  lu.assertEquals(solar.link(sq, 42, subs, { { x = 21, y = -10, reach = 30 } }, 18), { x = 0, y = 0 })
  lu.assertNil(solar.link(sq, 42, subs, { { x = 21, y = -10, reach = 9 } }, 18))
  lu.assertNil(solar.link(sq, 42, subs, { { x = 200, y = 200, reach = 30 } }, 18))
  lu.assertNil(solar.link({ x = 0, y = 0, size = 41 }, 42, subs, { { x = 21, y = 8, reach = 30 } }, 18))
end

TestSolar["test TC#686 정거장 칸·놓은 칸·빈 자리 없음은 거절하고 빈 칸은 받는다"] = function()
  local tiles = { { x = 0, y = 0 } }
  lu.assertEquals(solar.check({ key = "mixed_st6" }, "mixed_empty", tiles), "solar_cell_busy")
  lu.assertEquals(solar.check({ solar = true }, "mixed_empty", tiles), "solar_cell_done")
  lu.assertEquals(solar.check({ key = "mixed_empty", solar = true }, "mixed_empty", tiles), "solar_cell_done")
  lu.assertEquals(solar.check({}, "mixed_empty", {}), "solar_no_space")
  lu.assertEquals(solar.check({}, "mixed_empty", nil), "solar_no_space")
  lu.assertNil(solar.check({}, "mixed_empty", tiles))
  lu.assertNil(solar.check({ key = "mixed_empty" }, "mixed_empty", tiles))
end
