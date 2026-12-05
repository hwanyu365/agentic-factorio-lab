local lu = require("luaunit")
local placement = require("core.placement")

TestPlacement = {}

TestPlacement["test TC#19 데몰리셔 영역 청크에 걸친 블록은 확인 전 배치 대상에서 빠진다"] = function()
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
