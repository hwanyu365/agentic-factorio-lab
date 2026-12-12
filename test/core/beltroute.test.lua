local lu = require("luaunit")
local beltroute = require("core.beltroute")

TestBeltroute = {}

local STEP = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }

local function area(x1, y1, x2, y2, holes)
  local f = {}
  for x = x1, x2 do
    for y = y1, y2 do f[x .. "," .. y] = true end
  end
  for _, h in ipairs(holes or {}) do f[h] = nil end
  return f
end

-- 놓는 차례대로 따라가며 벨트가 다음 건물로 이어지고 마지막이 목표 칸에 목표 방향으로 들어가는지 본다.
local function follows(ents, start, goal, free, under)
  local x, y, din = start.x, start.y, start.dir
  local i = 1
  while i <= #ents do
    local e = ents[i]
    if e.x ~= x or e.y ~= y or not free[e.x .. "," .. e.y] then return false, "자리 " .. i end
    if e.dir == (din + 8) % 16 then return false, "되돌아감 " .. i end
    if e.name == "underground" then
      local o = ents[i + 1]
      if e.type ~= "input" or e.dir ~= din or not o or o.type ~= "output" or o.dir ~= e.dir then
        return false, "지하 " .. i
      end
      local s = STEP[e.dir]
      local k = (o.x - e.x) * s[1] + (o.y - e.y) * s[2]
      if k < 1 or k > under or o.x ~= e.x + s[1] * k or o.y ~= e.y + s[2] * k then return false, "거리 " .. i end
      if not free[o.x .. "," .. o.y] then return false, "출구 " .. i end
      x, y, din = o.x + s[1], o.y + s[2], o.dir
      i = i + 2
    else
      local s = STEP[e.dir]
      x, y, din = x + s[1], y + s[2], e.dir
      i = i + 1
    end
  end
  return x == goal.x and y == goal.y and din == goal.dir, "끝 " .. x .. "," .. y .. " " .. din
end

TestBeltroute["test TC#777 벨트 경로는 막힌 칸을 돌거나 지하로 건너 목표 칸에 정한 방향으로 들어간다"] = function()
  local start, goal = { x = 0, y = 0, dir = 4 }, { x = 20, y = 0, dir = 4 }
  local free = area(0, -5, 19, 5)
  local r = beltroute.route(start, goal, free, 8)
  lu.assertTrue(follows(r, start, goal, free, 8))
  local wall = {}
  for y = -5, 5 do wall[#wall + 1] = "10," .. y end
  free = area(0, -5, 19, 5, wall)
  r = beltroute.route(start, goal, free, 8)
  lu.assertTrue(follows(r, start, goal, free, 8))
  local wide = {}
  for x = 5, 13 do
    for y = -5, 5 do wide[#wide + 1] = x .. "," .. y end
  end
  lu.assertNil(beltroute.route(start, goal, area(0, -5, 19, 5, wide), 8))
  free = area(0, -5, 19, 5, wide)
  r = beltroute.route(start, goal, free, 10)
  lu.assertTrue(follows(r, start, goal, free, 10))
  local down = { x = 20, y = 4, dir = 8 }
  free = area(0, -5, 20, 5)
  r = beltroute.route(start, down, free, 8)
  lu.assertTrue(follows(r, start, down, free, 8))
  lu.assertEquals(r[#r].dir, 8)
  local spans = {}
  for x = 2, 18 do spans[x .. ",0h"] = true end
  free = area(0, 0, 19, 0, wall)
  lu.assertNil(beltroute.route(start, goal, free, 8, spans))
  r = beltroute.route(start, goal, area(0, -5, 19, 5, wall), 8, spans)
  local ok = follows(r, start, goal, area(0, -5, 19, 5, wall), 8)
  lu.assertTrue(ok)
  for i, e in ipairs(r) do
    if e.type == "input" and (e.dir == 4 or e.dir == 12) then
      local o = r[i + 1]
      for x = math.min(e.x, o.x), math.max(e.x, o.x) do lu.assertNil(spans[x .. "," .. e.y .. "h"], "겹친 지하 구간") end
    end
  end
  lu.assertNil(beltroute.route(start, goal, {}, 8))
end

TestBeltroute["test TC#778 두 품목 입력은 합류 칸에 양옆에서 들어가고 합류 칸 뒤는 비운다"] = function()
  local goal = { x = 10, y = 0, dir = 8 }
  local free = area(0, -12, 20, -1)
  local m = beltroute.merge(goal, free)
  lu.assertEquals(m.belt, { name = "belt", x = 10, y = -1, dir = 8 })
  lu.assertNil(free["10,-1"])
  lu.assertNil(free["10,-2"])
  lu.assertEquals({ m.a.x, m.a.y }, { 10, -1 })
  lu.assertEquals({ m.b.x, m.b.y }, { 10, -1 })
  lu.assertEquals({ m.a.dir, m.b.dir }, { 12, 4 })
  local ra = beltroute.route({ x = 18, y = -10, dir = 8 }, m.a, free, 8)
  lu.assertTrue(follows(ra, { x = 18, y = -10, dir = 8 }, m.a, free, 8))
  for _, e in ipairs(ra) do free[e.x .. "," .. e.y] = nil end
  local rb = beltroute.route({ x = 2, y = -10, dir = 8 }, m.b, free, 8)
  lu.assertTrue(follows(rb, { x = 2, y = -10, dir = 8 }, m.b, free, 8))
  lu.assertNil(beltroute.merge(goal, area(0, -12, 20, -3)))
end

TestBeltroute["test TC#779 벨트 끝은 다음 칸에 벨트가 없는 벨트·분배기 칸·지하 출구이고 지하 입구는 끝이 아니다"] = function()
  local belts = {
    { kind = "belt", x = 0.5, y = 0.5, dir = 4 }, { kind = "belt", x = 1.5, y = 0.5, dir = 4 },
    { kind = "splitter", x = 10, y = 5.5, dir = 8 },
    { kind = "underground", x = 20.5, y = 0.5, dir = 0, type = "input" },
    { kind = "underground", x = 20.5, y = -4.5, dir = 0, type = "output" },
    { kind = "belt", x = 30.5, y = 0.5, dir = 8 }, { kind = "belt", x = 30.5, y = 1.5, dir = 4 },
  }
  local got = beltroute.ends(belts)
  table.sort(got, function(a, b) return a.x == b.x and a.y < b.y or a.x < b.x end)
  lu.assertEquals(got, {
    { x = 1, y = 0, dir = 4 }, { x = 9, y = 5, dir = 8 }, { x = 10, y = 5, dir = 8 },
    { x = 20, y = -5, dir = 0 }, { x = 30, y = 1, dir = 4 },
  })
  local tiles = beltroute.tiles(belts)
  lu.assertTrue(tiles["9,5"] and tiles["10,5"] and tiles["20,0"] and true)
  lu.assertNil(tiles["20,-1"])
end

TestBeltroute["test TC#780 모듈 입력은 뒤 칸에 벨트가 없는 줄 맨 위만 고르고, 두 품목 입력부터 품목마다 가장 가까운 남은 출구를 배정한다"] = function()
  local inputs = {
    { x = 5.5, y = 0.5, dir = 8, items = { "iron-plate" } },
    { x = 5.5, y = 20.5, dir = 8, items = { "iron-plate" } },
    { x = 9.5, y = 0.5, dir = 8, items = { "copper-plate", "steel-plate" } },
  }
  local occupied = { ["5,19"] = true }
  local tops = beltroute.tops(inputs, occupied)
  lu.assertEquals(#tops, 2)
  lu.assertEquals({ tops[1].x, tops[2].x }, { 5, 9 })
  lu.assertEquals({ tops[1].y, tops[1].dir }, { 0, 8 })
  local sources = {
    { x = 100, y = 0, dir = 8, item = "iron-plate" }, { x = 6, y = -30, dir = 8, item = "iron-plate" },
    { x = 9, y = -40, dir = 8, item = "copper-plate" },
  }
  local r = beltroute.assign(tops, sources)
  lu.assertEquals(#r.jobs, 2)
  lu.assertIs(r.jobs[1].source, sources[3])
  lu.assertEquals(r.jobs[1].item, "copper-plate")
  lu.assertIs(r.jobs[2].source, sources[2])
  lu.assertEquals(r.jobs[2].item, "iron-plate")
  lu.assertEquals(r.missing, { "steel-plate" })
  lu.assertTrue(r.jobs[1].last)
  lu.assertTrue(r.jobs[2].last)
  local again = beltroute.assign({ tops[1], tops[1] }, { sources[2] })
  lu.assertEquals(#again.jobs, 1)
  lu.assertEquals(again.missing, { "iron-plate" })
end

TestBeltroute["test TC#782 칸 사이 수백 칸 경로는 목표 쪽으로 기운 탐색이라 작은 상한 안에서 찾는다"] = function()
  local free = {}
  for x = -5, 405 do
    for y = -5, 405 do
      local wall = y % 50 == 25 and (x + y) % 97 > 3
      if not wall then free[x .. "," .. y] = true end
    end
  end
  local limit = beltroute.LIMIT
  beltroute.LIMIT = 20000
  local ents = beltroute.route({ x = 0, y = 0, dir = 8 }, { x = 400, y = 400, dir = 8 }, free, 4, {})
  beltroute.LIMIT = limit
  lu.assertNotNil(ents)
  local last = ents[#ents]
  lu.assertEquals({ last.x, last.y, last.dir }, { 400, 399, 8 })
end

TestBeltroute["test TC#783 모듈 입력 자리는 표 행의 엔티티 번호로 찾은 게임 청사진 건물 자리·방향이고 출력 행은 뺀다"] = function()
  local rows = {
    { n = 7, x = 0.5, y = 14.5, dir = 0, items = { "copper-plate" }, out = false },
    { n = 9, x = 3.5, y = 0.5, dir = 0, items = { "automation-science-pack" }, out = true },
    { n = 99, x = 1.5, y = 1.5, dir = 0, items = { "iron-plate" }, out = false },
  }
  local ents = {
    { entity_number = 9, name = "fast-transport-belt", position = { x = 3.5, y = -7.5 }, direction = 0 },
    { entity_number = 7, name = "fast-transport-belt", position = { x = -8, y = 7 }, direction = 8 },
  }
  local got = beltroute.inputs(rows, ents, { x = 100, y = 200 }, { x = 1, y = 2 })
  lu.assertEquals(got, { { x = 91, y = 205, dir = 8, items = { "copper-plate" } } })
end

TestBeltroute["test TC#784 입력 뒤 표시 칸 너머에 같은 방향 벨트가 있으면 이음 칸이고, 아니면 이음 칸이 아니다"] = function()
  local inputs = {
    { x = 5, y = 10, dir = 0, items = { "copper-plate" } },
    { x = 5, y = 26, dir = 0, items = { "copper-plate" } },
    { x = 9, y = 10, dir = 0, items = { "iron-plate" } },
  }
  local markers = { ["5,11"] = true, ["5,27"] = true, ["9,11"] = true }
  local belts = {
    { kind = "belt", x = 5.5, y = 12.5, dir = 0 },
    { kind = "belt", x = 9.5, y = 12.5, dir = 4 },
  }
  lu.assertEquals(beltroute.joints(inputs, markers, belts), { { x = 5, y = 11, dir = 0 } })
end

TestBeltroute["test TC#785 짝이 맞는 지하 벨트 사이 칸은 그 축으로 막히고 짝 없는 지하 벨트는 막지 않는다"] = function()
  local got = beltroute.spans({
    { kind = "underground", x = 0.5, y = 0.5, dir = 4, type = "input" },
    { kind = "underground", x = 3.5, y = 0.5, dir = 4, type = "output" },
    { kind = "underground", x = 10.5, y = 10.5, dir = 0, type = "input" },
    { kind = "belt", x = 1.5, y = 5.5, dir = 0 },
  })
  lu.assertEquals(got, { ["0,0h"] = true, ["1,0h"] = true, ["2,0h"] = true, ["3,0h"] = true })
end

TestBeltroute["test TC#786 막힌 칸은 고가 선로·치울 수 있는 건물을 빼고 유령은 넣는다"] = function()
  local got = beltroute.blocked({
    { type = "assembling-machine", box = { 0, 0, 2, 1 } },
    { type = "elevated-straight-rail", box = { 5, 5, 7, 7 } },
    { type = "tree", box = { 10, 0, 11, 1 } },
    { type = "entity-ghost", ghost_type = "transport-belt", box = { 20, 0, 21, 1 } },
    { type = "entity-ghost", ghost_type = "elevated-straight-rail", box = { 30, 0, 31, 1 } },
    { type = "cliff", box = { 40, 0, 41, 1 } },
  }, false)
  lu.assertEquals(got, { ["0,0"] = true, ["1,0"] = true, ["20,0"] = true, ["40,0"] = true })
  lu.assertNil(beltroute.blocked({ { type = "cliff", box = { 40, 0, 41, 1 } } }, true)["40,0"])
end
