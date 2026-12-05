local lu = require("luaunit")
local export = require("core.export")
local block = require("core.block")
local F = dofile("test/fixtures.lua")

TestExport = {}

TestExport["test TC#13 유령 배치와 커서 청사진이 같은 건물 목록이다"] = function()
  local entities = assert(block.generate(F.production({ target = 400 }))).blocks[1].entities
  local origin = { x = 210, y = -90 }
  local bp = export.blueprint_entities(entities)
  local ghosts = export.ghosts(entities, origin)
  lu.assertEquals(#bp, #entities)
  lu.assertEquals(#ghosts, #entities)
  for i, g in ipairs(ghosts) do
    lu.assertEquals(bp[i].entity_number, i)
    lu.assertEquals(bp[i].name, g.name)
    lu.assertEquals(bp[i].direction, g.direction)
    lu.assertEquals(bp[i].position.x + origin.x, g.position.x)
    lu.assertEquals(bp[i].position.y + origin.y, g.position.y)
  end
end
