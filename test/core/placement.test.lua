local lu = require("luaunit")
local placement = require("core.placement")

TestPlacement = {}

TestPlacement["test TC#19 데몰리셔 영역 블록 중 확인하지 않은 블록을 경고 대상으로 골라 낸다"] = function()
  local blocks = { { bx = 0, by = 0 }, { bx = 1, by = 0 } }
  local function in_territory(b) return b.bx == 1 end
  local targets, warnings = placement.targets(blocks, in_territory, {})
  lu.assertEquals(targets, { { bx = 0, by = 0 } })
  lu.assertEquals(warnings, { { bx = 1, by = 0 } })
  targets, warnings = placement.targets(blocks, in_territory, { ["1,0"] = true })
  lu.assertEquals(targets, blocks)
  lu.assertEquals(warnings, {})
end

TestPlacement["test TC#19 블록이 걸친 청크 목록은 블록 영역의 모든 청크다"] = function()
  local chunks = placement.chunks_of({ x = 0, y = 0 }, 100, 0, 0)
  lu.assertEquals(#chunks, 16)
  lu.assertEquals(chunks[1], { x = 0, y = 0 })
  lu.assertEquals(chunks[16], { x = 3, y = 3 })
end

TestPlacement["test TC#96 경고한 블록은 같은 표면·격자에서 성공할 때까지 확인한 것으로 남는다"] = function()
  local grid = { origin = { x = 0, y = 0 }, pitch = 100 }
  local function warn(blocks) return { code = "demolisher_territory", blocks = blocks } end
  local memo = placement.settle(nil, 1, grid, warn({ { bx = 1, by = 0 }, { bx = 2, by = -1 } }))
  lu.assertEquals(placement.confirmed(memo, 1, grid), { ["1,0"] = true, ["2,-1"] = true })
  lu.assertEquals(placement.confirmed(memo, 2, grid), {})
  lu.assertEquals(placement.confirmed(memo, 1, { origin = { x = 0, y = 0 }, pitch = 90 }), {})
  lu.assertEquals(placement.confirmed(memo, 1, { origin = { x = 2, y = 0 }, pitch = 100 }), {})
  lu.assertEquals(placement.confirmed(nil, 1, grid), {})
  local blocks = { { bx = 1, by = 0 }, { bx = 3, by = 0 } }
  local targets, warnings = placement.targets(blocks, function() return true end, placement.confirmed(memo, 1, grid))
  lu.assertEquals(targets, { { bx = 1, by = 0 } })
  lu.assertEquals(warnings, { { bx = 3, by = 0 } })
  memo = placement.settle(memo, 1, grid, warn(warnings))
  targets, warnings = placement.targets(blocks, function() return true end, placement.confirmed(memo, 1, grid))
  lu.assertEquals(warnings, {})
  lu.assertEquals(targets, blocks)
  lu.assertIs(placement.settle(memo, 1, grid, { code = "overlap" }), memo)
  lu.assertNil(placement.settle(memo, 1, grid, nil))
  memo = placement.settle(memo, 2, grid, warn({ { bx = 5, by = 5 } }))
  lu.assertEquals(placement.confirmed(memo, 2, grid), { ["5,5"] = true })
  lu.assertEquals(placement.confirmed(memo, 1, grid), {})
end

TestPlacement["test TC#98 데몰리셔가 남은 영역에 걸친 블록만 영역 블록이고 모르는 청크는 경고하지 않는다"] = function()
  local territories = { live = { units = 2 }, cleared = { units = 0 } }
  local owner = { ["1,0"] = "live", ["0,1"] = "cleared" }
  local calls = 0
  local function territory_of(c) return territories[owner[c.x .. "," .. c.y]] end
  local function alive(t) calls = calls + 1; return t.units > 0 end
  local judge = placement.in_territory({ x = 0, y = 0 }, 32, territory_of, alive)
  lu.assertTrue(judge({ bx = 1, by = 0 }))
  lu.assertFalse(judge({ bx = 0, by = 1 }))
  lu.assertFalse(judge({ bx = 0, by = 0 }))
  lu.assertTrue(judge({ bx = 1, by = 0 }))
  lu.assertEquals(calls, 2)
  local corner = placement.in_territory({ x = 0, y = 0 }, 64, function(c)
    if c.x == 1 and c.y == 1 then return territories.live end
  end, alive)
  lu.assertTrue(corner({ bx = 0, by = 0 }))
end
