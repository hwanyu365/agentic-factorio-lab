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
