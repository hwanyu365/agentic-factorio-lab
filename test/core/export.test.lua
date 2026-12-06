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
    lu.assertEquals(bp[i].recipe, entities[i].recipe)
    lu.assertEquals(g.recipe, entities[i].recipe)
  end
  local recipes = 0
  for _, b in ipairs(bp) do if b.recipe then recipes = recipes + 1 end end
  lu.assertTrue(recipes > 0)
end

TestExport["test TC#64 커서 결과는 블록 하나면 청사진이다"] = function()
  local plan = assert(block.generate(F.production({ target = 60 })))
  local r = assert(export.cursor_result(plan, "production"))
  lu.assertEquals(r.type, "blueprint")
  lu.assertEquals(r.entities, export.blueprint_entities(plan.blocks[1].entities))
end

TestExport["test TC#64 블록이 둘 이상이면 생성 순서대로 블록마다 청사진을 담은 책이고 마지막은 남은 목표량의 기계만 가진다"] = function()
  local plan = assert(block.generate(F.production({ target = 1000 })))
  lu.assertEquals(#plan.blocks, 3)
  local r = assert(export.cursor_result(plan, "production"))
  lu.assertEquals(r.type, "blueprint-book")
  lu.assertEquals(#r.pages, 3)
  local function machines(entities)
    local n = 0
    for _, e in ipairs(entities) do if e.name == "assembling-machine-2" then n = n + 1 end end
    return n
  end
  for i, page in ipairs(r.pages) do
    lu.assertEquals(page.entities, export.blueprint_entities(plan.blocks[i].entities))
  end
  lu.assertTrue(machines(r.pages[3].entities) < machines(r.pages[1].entities))
end

TestExport["test TC#64 채굴 종류는 커서 결과가 없다"] = function()
  local plan = assert(block.generate(F.mining()))
  local r, err = export.cursor_result(plan, "mining")
  lu.assertNil(r)
  lu.assertEquals(err.code, "no_cursor_for_mining")
end

local function grid2(name) return name == "straight-rail" or name == "train-stop" end

TestExport["test TC#79 한 틱 묶음은 격자 크기별 청사진으로 나뉘고 기준점은 영역 중심을 내린 점이다"] = function()
  local batch = {
    { name = "belt", position = { x = 10.5, y = 3.5 }, w = 1, h = 1 },
    { name = "straight-rail", position = { x = 39, y = -85 }, w = 2, h = 2 },
    { name = "machine", position = { x = 13.5, y = 6.5 }, w = 3, h = 3 },
    { name = "train-stop", position = { x = 45, y = -83 }, w = 2, h = 2 },
  }
  local groups = export.blueprints(batch, grid2)
  lu.assertEquals(#groups, 2)
  lu.assertEquals(groups[1].items, { batch[1], batch[3] })
  lu.assertEquals(groups[1].anchor, { x = 12, y = 5 })
  lu.assertEquals(groups[2].items, { batch[2], batch[4] })
  lu.assertEquals(groups[2].anchor, { x = 42, y = -84 })
end

TestExport["test TC#79 한 격자만 있으면 청사진 하나이고 2칸 격자는 2칸 단위로 내린다"] = function()
  local rails = {
    { name = "straight-rail", position = { x = 1, y = 1 }, w = 2, h = 2 },
    { name = "straight-rail", position = { x = 5, y = 1 }, w = 2, h = 2 },
  }
  local groups = export.blueprints(rails, grid2)
  lu.assertEquals(#groups, 1)
  lu.assertEquals(groups[1].anchor, { x = 2, y = 0 })
  lu.assertEquals(#export.blueprints({}, grid2), 0)
end

TestExport["test TC#120 4방위 이름은 게임 방향 값으로, 16방위 숫자 방향은 그 숫자 그대로 청사진 방향이 된다"] = function()
  local dirs = { north = 0, east = 4, south = 8, west = 12 }
  lu.assertEquals(export.direction("east", dirs), 4)
  lu.assertEquals(export.direction("north", dirs), 0)
  lu.assertEquals(export.direction(6, dirs), 6)
  lu.assertEquals(export.direction(14, dirs), 14)
  local plan = assert(block.generate(F.production()))
  local seen = 0
  for _, e in ipairs(export.blueprint_entities(plan.blocks[1].entities)) do
    if e.name == "half-diagonal-rail" then
      lu.assertEquals(type(e.direction), "number")
      seen = seen + 1
    end
  end
  lu.assertEquals(seen, 4)
end
