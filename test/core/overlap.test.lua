local lu = require("luaunit")
local overlap = require("core.overlap")

TestOverlap = {}

TestOverlap["test TC#50 캐릭터·차량·열차 차량은 겹침에서 빠지고 같은 유령은 건너뛰며 다른 유령과 건물은 겹침이다"] = function()
  local planned = {
    { name = "assembling-machine-2", x = 0, y = 0, w = 3, h = 3, direction = "north" },
    { name = "inserter", x = 5, y = 0, w = 1, h = 1, direction = "north" },
    { name = "inserter", x = 7, y = 0, w = 1, h = 1, direction = "north" },
  }
  local found = {
    { type = "character", name = "character", x = 0.5, y = 0.5, w = 1, h = 1 },
    { type = "car", name = "car", x = 0, y = 0, w = 2, h = 2 },
    { type = "locomotive", name = "locomotive", x = 1, y = 1, w = 2, h = 2 },
    { type = "cargo-wagon", name = "cargo-wagon", x = 1, y = 1, w = 2, h = 2 },
    { type = "entity-ghost", ghost_name = "inserter", x = 5, y = 0, w = 1, h = 1, direction = "north" },
    { type = "entity-ghost", ghost_name = "transport-belt", x = 7, y = 0, w = 1, h = 1, direction = "north" },
    { type = "container", name = "wooden-chest", x = 2, y = 2, w = 1, h = 1 },
  }
  local result = overlap.check(planned, found)
  lu.assertEquals(result.skip, { [2] = true })
  lu.assertEquals(#result.blocking, 2)
  lu.assertEquals(result.blocking[1].index, 1)
  lu.assertEquals(result.blocking[1].found.name, "wooden-chest")
  lu.assertEquals(result.blocking[2].index, 3)
  lu.assertEquals(result.blocking[2].found.ghost_name, "transport-belt")
end

TestOverlap["test TC#50 방향이 다른 같은 이름 유령은 겹침이다"] = function()
  local result = overlap.check(
    { { name = "inserter", x = 0, y = 0, w = 1, h = 1, direction = "north" } },
    { { type = "entity-ghost", ghost_name = "inserter", x = 0, y = 0, w = 1, h = 1, direction = "east" } })
  lu.assertEquals(#result.blocking, 1)
  lu.assertEquals(result.skip, {})
end
