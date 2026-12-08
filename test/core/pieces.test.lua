local lu = require("luaunit")
local pieces = require("core.pieces")

TestPieces = {}

TestPieces["test TC#133 조각은 이름·위치·방향이 모두 같을 때만 같은 조각이다"] = function()
  local set = pieces.set({
    { name = "straight-rail", position = { x = 1, y = 2 }, direction = 0 },
    { name = "straight-rail", position = { x = 123456.5, y = 0 }, direction = 0 },
    { name = "straight-rail", position = { x = 1234567, y = -1234568 }, direction = 0 },
  })
  lu.assertTrue(pieces.has(set, "straight-rail", { x = 1, y = 2 }, 0))
  lu.assertFalse(pieces.has(set, "straight-rail", { x = 1, y = 2 }, 4))
  lu.assertFalse(pieces.has(set, "curved-rail-a", { x = 1, y = 2 }, 0))
  lu.assertFalse(pieces.has(set, "straight-rail", { x = 1, y = 3 }, 0))
  lu.assertFalse(pieces.has(set, "straight-rail", { x = 2, y = 2 }, 0))
  lu.assertTrue(pieces.has(set, "straight-rail", { x = 123456.5, y = 0 }, 0))
  lu.assertFalse(pieces.has(set, "straight-rail", { x = 123457, y = 0 }, 0))
  lu.assertTrue(pieces.has(set, "straight-rail", { x = 1234567, y = -1234568 }, 0))
  lu.assertFalse(pieces.has(set, "straight-rail", { x = 1234568, y = -1234568 }, 0))
  lu.assertFalse(pieces.has(set, "straight-rail", { x = 1234567.00390625, y = -1234568 }, 0))
end

TestPieces["test TC#133 놓을 조각 중 같은 키의 놓인 유령이 없는 것만 빠진 조각이다"] = function()
  local items = {
    { name = "straight-rail", position = { x = 1, y = 1 }, direction = 0 },
    { name = "straight-rail", position = { x = 1, y = 1 }, direction = 4 },
    { name = "rail-signal", position = { x = 3.5, y = 0.5 }, direction = 8 },
  }
  local set = pieces.set({
    { name = "straight-rail", position = { x = 1, y = 1 }, direction = 0 },
    { name = "rail-signal", position = { x = 3.5, y = 0.5 }, direction = 8 },
  })
  local missing = pieces.missing(items, set)
  lu.assertEquals(missing, { items[2] })
  lu.assertEquals(pieces.missing(items, pieces.set({})), items)
end

TestPieces["test TC#133 놓을 조각의 방향은 넘긴 변환을 거친 뒤 대조한다"] = function()
  local items = {
    { name = "straight-rail", position = { x = 1, y = 1 }, direction = "east" },
    { name = "straight-rail", position = { x = 3, y = 1 }, direction = "north" },
  }
  local set = pieces.set({ { name = "straight-rail", position = { x = 1, y = 1 }, direction = 4 } })
  local missing = pieces.missing(items, set, function(d) return ({ north = 0, east = 4 })[d] end)
  lu.assertEquals(missing, { items[2] })
end
