local lu = require("luaunit")
local export = require("core.export")
local block = require("core.block")
local grid = require("core.grid")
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

TestExport["test TC#333 격자가 주어진 커서 결과는 피치 크기 절대 스냅을 갖고 모든 쪽 좌표가 블록 칸 좌상단 기준이다"] = function()
  local B = grid.CONST.B
  for _, target in ipairs({ 60, 1000 }) do
    local plan = assert(block.generate(F.production({ target = target })))
    for _, origin in ipairs({ { x = 0, y = 0 }, { x = -150, y = 40 }, { x = 230, y = -2 } }) do
      local r = assert(export.cursor_result(plan, "production", { origin = origin, pitch = 100 }))
      lu.assertEquals(r.snap, { size = 100, offset = { x = origin.x % 100, y = origin.y % 100 } })
      local pages = r.type == "blueprint" and { { entities = r.entities } } or r.pages
      lu.assertEquals(#pages, #plan.blocks)
      for i, page in ipairs(pages) do
        local plain = export.blueprint_entities(plan.blocks[i].entities)
        lu.assertEquals(#page.entities, #plain)
        for k, e in ipairs(page.entities) do
          lu.assertEquals(e.position, { x = plain[k].position.x + B, y = plain[k].position.y + B }, e.name)
          lu.assertEquals(e.name, plain[k].name)
        end
      end
    end
  end
end

TestExport["test TC#333 격자 없이 만든 커서 결과는 스냅이 없고 좌표가 그대로다"] = function()
  local plan = assert(block.generate(F.production({ target = 60 })))
  local r = assert(export.cursor_result(plan, "production"))
  lu.assertNil(r.snap)
  lu.assertEquals(r.entities, export.blueprint_entities(plan.blocks[1].entities))
end

TestExport["test TC#334 계획 번호가 주어진 커서 결과는 서로 다른 쪽 목록마다 표지 건물에 표지 태그를 단다"] = function()
  local plan = assert(block.generate(F.production({ target = 1000 })))
  local cfg = { origin = { x = 0, y = 0 }, pitch = 100 }
  local r = assert(export.cursor_result(plan, "production", cfg, 7))
  local lists = {}
  for i, page in ipairs(r.pages) do
    lu.assertNotNil(page.list, "쪽 " .. i)
    lists[page.list] = lists[page.list] or page.entities
    lu.assertIs(lists[page.list], page.entities)
    lu.assertEquals(page.entities[1].tags.afl_plan, 7)
    lu.assertEquals(page.entities[1].tags.afl_list, page.list)
    lu.assertEquals(page.entities[1].tags.afl_check, export.check(plan.blocks[i].entities))
    local marked = {}
    for m, k in ipairs(export.marker_indexes(plan.blocks[i].entities)) do
      marked[k] = true
      local t = page.entities[k].tags
      lu.assertEquals({ t.afl_plan, t.afl_list, t.afl_mark }, { 7, page.list, m })
      lu.assertEquals(t.afl_check, export.check(plan.blocks[i].entities))
    end
    for k = 2, #page.entities do
      if not marked[k] then lu.assertNil(page.entities[k].tags and page.entities[k].tags.afl_plan, "표지 건물만") end
    end
  end
  lu.assertEquals(#lists, 2)
  lu.assertNotEquals(export.check(plan.blocks[1].entities), export.check(plan.blocks[3].entities))
  local small = assert(block.generate(F.production({ target = 60 })))
  local one = assert(export.cursor_result(small, "production", cfg, 8))
  local check = export.check(small.blocks[1].entities)
  lu.assertEquals(one.entities[1].tags, { afl_plan = 8, afl_list = 1, afl_check = check, afl_mark = 1 })
  local stations = 0
  for _, e in ipairs(one.entities) do if e.tags and e.tags.station then stations = stations + 1 end end
  lu.assertTrue(stations > 0, "정거장 태그 유지")
  lu.assertNil(export.cursor_result(plan, "production", cfg).pages[1].entities[1].tags)
end

local function at(name, x, y, direction, w)
  return { name = name, x = x, y = y, w = w or 1, h = w or 1, direction = direction }
end

TestExport["test TC#508 표지 건물은 첫 건물과 네 귀퉁이에 가장 가까운 벨트·인서터다"] = function()
  local list = {
    at("straight-rail", 4, 0, "north", 2),
    at("small-electric-pole", 0, 0),
    at("transport-belt", 1, 1, "east"),
    at("fast-inserter", 9, 0, "south"),
    at("transport-belt", 9, 1, "north"),
    at("assembling-machine-2", 0, 7, "north", 3),
    at("inserter", 3, 9, "west"),
    at("turbo-transport-belt", 8, 9, "west"),
    at("bulk-inserter", 7, 9, "east"),
    at("underground-belt", 9, 9, "north"),
  }
  lu.assertEquals(export.marker_indexes(list), { 1, 3, 4, 7, 8 })
  local tie = {
    at("medium-electric-pole", 5, 5), at("transport-belt", 0, 1, "east"), at("transport-belt", 1, 0, "east"),
  }
  lu.assertEquals(export.marker_indexes(tie), { 1, 2, 3 })
  local first = { at("transport-belt", 0, 0, "east"), at("transport-belt", 5, 5, "east") }
  lu.assertEquals(export.marker_indexes(first), { 1, 2 })
  local solar = {
    at("substation", 0, 0, "north", 2), at("solar-panel", 2, 0, nil, 3), at("accumulator", 10, 10, nil, 2),
  }
  lu.assertEquals(export.marker_indexes(solar), { 1 })
  lu.assertEquals(export.marker_indexes({}), {})
end

TestExport["test TC#508 틀의 표지 목록은 표지 건물의 내부 중심 좌표와 방향 번호다"] = function()
  local list = { at("straight-rail", 4, 0, "north", 2), at("transport-belt", 0, 0, "east"), at("inserter", 9, 9, 6) }
  local names = { north = 0, east = 4, south = 8, west = 12 }
  lu.assertEquals(export.markers(list, names), {
    { x = 5, y = 1, direction = 0 }, { x = 0.5, y = 0.5, direction = 4 }, { x = 9.5, y = 9.5, direction = 6 },
  })
  lu.assertEquals(export.markers({ at("substation", 0, 0, nil, 2) }, names), { { x = 1, y = 1, direction = 0 } })
end

TestExport["test TC#508 청사진 건물로 옮기는 태그는 표지 태그 네 값만이다"] = function()
  lu.assertEquals(export.marker_tags({ afl_plan = 3, afl_list = 2, afl_check = "C", afl_mark = 4, station = "x" }),
    { afl_plan = 3, afl_list = 2, afl_check = "C", afl_mark = 4 })
  lu.assertEquals(export.marker_tags({ afl_plan = 3, afl_list = 1, afl_check = "C" }),
    { afl_plan = 3, afl_list = 1, afl_check = "C" })
  lu.assertNil(export.marker_tags({ station = "x" }))
  lu.assertNil(export.marker_tags(nil))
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
  lu.assertEquals(seen, 6)
end

local function reach_of(wire) return function(name) if name:find("electric%-pole") then return wire end end end

local function find(parent, i)
  while parent[i] ~= i do i = parent[i] end
  return i
end

local function assert_spanning(input)
  local list = export.blueprint_entities(assert(block.generate(input)).blocks[1].entities)
  local wire = input.pole.wire
  local wires = export.pole_wires(list, reach_of(wire))
  local poles, parent = {}, {}
  for i, e in ipairs(list) do
    if e.name == input.pole.name then poles[#poles + 1] = i; parent[i] = i end
  end
  lu.assertTrue(#poles > 1)
  lu.assertEquals(#wires, #poles - 1)
  for _, w in ipairs(wires) do
    local a, b = list[w[1]], list[w[2]]
    lu.assertEquals(a.name, input.pole.name)
    lu.assertEquals(b.name, input.pole.name)
    local dx, dy = a.position.x - b.position.x, a.position.y - b.position.y
    lu.assertTrue(dx * dx + dy * dy <= wire * wire)
    parent[find(parent, w[1])] = find(parent, w[2])
  end
  local root = find(parent, poles[1])
  for _, i in ipairs(poles) do lu.assertEquals(find(parent, i), root) end
end

TestExport["test TC#146 청사진 전선은 블록 안 모든 전주를 연결 거리 안의 전선으로 잇는 최소 개수다"] = function()
  assert_spanning(F.production({ target = 400 }))
  assert_spanning(F.mining())
end

TestExport["test TC#146 두 전주 중 짧은 연결 거리를 넘으면 잇지 않고 가까운 쌍부터 잇는다"] = function()
  local list = {
    { name = "big", position = { x = 0.5, y = 0.5 } },
    { name = "belt", position = { x = 1.5, y = 0.5 } },
    { name = "small", position = { x = 8.5, y = 0.5 } },
    { name = "big", position = { x = 20.5, y = 0.5 } },
    { name = "big", position = { x = 4.5, y = 0.5 } },
  }
  local reach = { big = 30, small = 7.5 }
  local wires = export.pole_wires(list, function(name) return reach[name] end)
  lu.assertEquals(wires, { { 1, 5 }, { 3, 5 }, { 4, 5 } })
end

TestExport["test TC#464 청사진 전선은 건물 이름마다 연결 거리를 한 번만 묻는다"] = function()
  local list = export.blueprint_entities(assert(block.generate(F.production({ target = 4000 }))).blocks[1].entities)
  local asked = {}
  export.pole_wires(list, function(name)
    asked[name] = (asked[name] or 0) + 1
    if name == "small-electric-pole" then return 7.5 end
  end)
  lu.assertTrue(asked["small-electric-pole"] ~= nil)
  for name, n in pairs(asked) do lu.assertEquals({ name, n }, { name, 1 }) end
end

local function all_pairs_wires(list, reach)
  local poles = {}
  for i, e in ipairs(list) do
    local r = reach(e.name)
    if r then poles[#poles + 1] = { i = i, p = e.position, r = r } end
  end
  local edges = {}
  for a = 1, #poles do
    for b = a + 1, #poles do
      local A, B = poles[a], poles[b]
      local dx, dy = A.p.x - B.p.x, A.p.y - B.p.y
      local d2, r = dx * dx + dy * dy, math.min(A.r, B.r)
      if d2 <= r * r then edges[#edges + 1] = { d2 = d2, a = A.i, b = B.i } end
    end
  end
  table.sort(edges, function(x, y)
    if x.d2 ~= y.d2 then return x.d2 < y.d2 end
    if x.a ~= y.a then return x.a < y.a end
    return x.b < y.b
  end)
  local parent, out = {}, {}
  for _, p in ipairs(poles) do parent[p.i] = p.i end
  for _, e in ipairs(edges) do
    local ra, rb = find(parent, e.a), find(parent, e.b)
    if ra ~= rb then
      parent[ra] = rb
      out[#out + 1] = { e.a, e.b }
    end
  end
  return out
end

TestExport["test TC#465 청사진 전선은 모든 전주 쌍을 비교한 최소 연결과 쌍·순서가 같다"] = function()
  local reach = { big = 30, sub = 18, medium = 9, small = 7.5, tiny = 0.5 }
  local names = { "big", "sub", "medium", "small", "tiny", "belt", "small", "medium" }
  local function ask(name) return reach[name] end
  math.randomseed(7)
  for _ = 1, 300 do
    local list, span = {}, math.random(4, 80)
    for i = 1, math.random(0, 60) do
      list[i] = {
        name = names[math.random(#names)],
        position = { x = math.random(-span, span) + 0.5 * math.random(0, 1), y = math.random(-span, span) + 0.5 },
      }
    end
    lu.assertEquals(export.pole_wires(list, ask), all_pairs_wires(list, ask))
  end
  for _, input in ipairs({ F.production({ target = 4000 }), F.mining() }) do
    local list = export.blueprint_entities(assert(block.generate(input)).blocks[1].entities)
    local ask_block = reach_of(input.pole.wire)
    lu.assertEquals(export.pole_wires(list, ask_block), all_pairs_wires(list, ask_block))
  end
end

TestExport["test TC#155 청사진 항목과 유령 항목은 인서터 필터를 담는다"] = function()
  local entities = { { name = "inserter", x = 3, y = 2, w = 1, h = 1, direction = "north", filter = "iron-plate" } }
  lu.assertEquals(export.blueprint_entities(entities)[1].filter, "iron-plate")
  lu.assertEquals(export.ghost(entities[1], { x = 0, y = 0 }).filter, "iron-plate")
end

TestExport["test TC#176 지하 벨트 입구·출구 종류가 청사진·유령 항목에 그대로 나온다"] = function()
  local list = {
    { name = "underground-belt", x = 0, y = 0, w = 1, h = 1, direction = "east", type = "input" },
    { name = "underground-belt", x = 3, y = 0, w = 1, h = 1, direction = "east", type = "output" },
  }
  local bp = export.blueprint_entities(list)
  lu.assertEquals({ bp[1].type, bp[2].type }, { "input", "output" })
  local g = export.ghosts(list, { x = 0, y = 0 })
  lu.assertEquals({ g[1].type, g[2].type }, { "input", "output" })
  local seen = 0
  for _, e in ipairs(export.blueprint_entities(assert(block.generate(F.fluid())).blocks[1].entities)) do
    if e.name == "underground-belt" then
      lu.assertTrue(e.type == "input" or e.type == "output")
      seen = seen + 1
    end
  end
  lu.assertTrue(seen > 0)
end

TestExport["test TC#356 청사진 항목과 유령이 건물의 모듈을 옮긴다"] = function()
  local entities = {
    {
      name = "beacon", x = 0, y = 0, w = 3, h = 3, direction = "north",
      modules = { name = "speed-module", count = 2 },
    },
    { name = "inserter", x = 3, y = 0, w = 1, h = 1, direction = "north" },
  }
  local bp = export.blueprint_entities(entities)
  local ghosts = export.ghosts(entities, { x = 0, y = 0 })
  lu.assertEquals(bp[1].modules, { name = "speed-module", count = 2 })
  lu.assertEquals(ghosts[1].modules, { name = "speed-module", count = 2 })
  lu.assertNil(bp[2].modules)
end

TestExport["test TC#634 놓인 유령이 계획 자리에서 한 거리만큼 어긋났으면 그 거리를 돌려준다"] = function()
  local items = {
    { name = "train-stop", position = { x = 97, y = 71 }, direction = "south" },
    { name = "curved-rail-a", position = { x = 103, y = 84 }, direction = 0 },
    { name = "straight-rail", position = { x = 101, y = 71 }, direction = "north" },
    { name = "straight-rail", position = { x = 101, y = 73 }, direction = "north" },
  }
  local function moved(dx, dy, list)
    local out = {}
    for i, it in ipairs(list or items) do
      local p = { x = it.position.x + dx, y = it.position.y + dy }
      out[i] = { name = it.name, position = p, direction = it.direction }
    end
    return out
  end
  lu.assertEquals(export.landing_shift(items, moved(0, 0)), { x = 0, y = 0 })
  lu.assertEquals(export.landing_shift(items, moved(4, 6)), { x = 4, y = 6 })
  lu.assertEquals(export.landing_shift(items, moved(-2, 0, { items[2], items[4] })), { x = -2, y = 0 })
  lu.assertEquals(export.landing_shift(items, {}), { x = 0, y = 0 })
  local split = moved(2, 0)
  split[1].position.x = split[1].position.x + 2
  lu.assertNil(export.landing_shift(items, split))
  local turned = moved(2, 0)
  turned[1].direction = "north"
  lu.assertEquals(export.landing_shift(items, turned), { x = 2, y = 0 })
  lu.assertNil(export.landing_shift(items, { { name = "rail-signal", position = { x = 97, y = 71 }, direction = 0 } }))
end

TestExport["test TC#634 제자리면 두고, 처음 어긋나면 맞춤점에서 그 거리를 빼 다시 놓고, 다시 놓은 뒤에도 어긋나거나 거리가 없으면 지운다"] = function()
  local items = {
    { name = "train-stop", position = { x = 97, y = 71 } }, { name = "curved-rail-a", position = { x = 103, y = 84 } },
  }
  local anchor = { x = 100, y = 76 }
  local function landed_at(dx, dy)
    return {
      { name = "train-stop", position = { x = 97 + dx, y = 71 + dy } },
      { name = "curved-rail-a", position = { x = 103 + dx, y = 84 + dy } },
    }
  end
  lu.assertEquals(export.landing_next(items, landed_at(0, 0), anchor, false), { keep = true })
  lu.assertEquals(export.landing_next(items, landed_at(0, 0), anchor, true), { keep = true })
  lu.assertEquals(export.landing_next(items, landed_at(4, -2), anchor, false), { retry = { x = 96, y = 78 } })
  lu.assertEquals(export.landing_next(items, landed_at(4, -2), anchor, true), { drop = true })
  local split = landed_at(2, 0)
  split[1].position.x = 101
  lu.assertEquals(export.landing_next(items, split, anchor, false), { drop = true })
end
