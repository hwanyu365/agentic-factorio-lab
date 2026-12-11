local lu = require("luaunit")
local trunk = require("core.trunk")
local outpost = require("core.outpost")
local catalog = require("core.bp_catalog")

TestTrunk = {}

local function pieces()
  local out = {}
  for _, key in ipairs({ "trunk_straight", "trunk_half", "trunk_corner" }) do
    local i = catalog.get(key).info
    out[catalog.get(key).variant] = {
      key = key, ends = i.ends, ports = trunk.ports(i.ends),
      center = { x = math.floor((i.min.x + i.max.x) / 2), y = math.floor((i.min.y + i.max.y) / 2) },
    }
  end
  return out
end

local function open_ends(r, P)
  local n = {}
  local function add(x, y) local k = x .. "," .. y; n[k] = (n[k] or 0) + 1 end
  local by = {}
  for _, p in pairs(P) do by[p.key] = p end
  for _, pc in ipairs(r.pieces) do
    local p = by[pc.key]
    for _, e in ipairs(p.ends) do
      local w = outpost.place(pc, p.center, e)
      add(w.x, w.y)
    end
  end
  for _, rl in ipairs(r.rails) do
    if rl.dir == 0 then add(rl.x, rl.y - 1); add(rl.x, rl.y + 1) else add(rl.x - 1, rl.y); add(rl.x + 1, rl.y) end
  end
  local out = {}
  for k, c in pairs(n) do if c == 1 then out[#out + 1] = k end end
  table.sort(out)
  return out
end

local function port_ends(p)
  local lx, ly = (p.dir == 0 or p.dir == 8) and 3 or 0, (p.dir == 4 or p.dir == 12) and 3 or 0
  return { (p.x - lx) .. "," .. (p.y - ly), (p.x + lx) .. "," .. (p.y + ly) }
end

local function expect(a, b)
  local t = {}
  for _, k in ipairs(port_ends(a)) do t[#t + 1] = k end
  for _, k in ipairs(port_ends(b)) do t[#t + 1] = k end
  table.sort(t)
  return t
end

TestTrunk["test TC#648 간격 6 인 끝 쌍만 출입구가 된다"] = function()
  lu.assertEquals(trunk.ports(catalog.get("mine_iron_cbb").info.ends), { { x = -598, y = 1068, dir = 8 } })
  lu.assertEquals(trunk.ports(catalog.get("unload_iron_cbb").info.ends),
    { { x = 50, y = 0, dir = 0 }, { x = 50, y = 100, dir = 8 } })
  lu.assertEquals(trunk.ports(catalog.get("trunk_corner").info.ends),
    { { x = -292, y = 952, dir = 12 }, { x = -242, y = 1002, dir = 8 } })
  lu.assertEquals(trunk.ports({ { x = 0, y = 0, dir = 8 }, { x = 4, y = 0, dir = 8 }, { x = 10, y = 0, dir = 4 } }), {})
end

TestTrunk["test TC#649 정거장으로 놓기 위치를 되짚는다"] = function()
  local c, sb = { x = 3, y = 5 }, { x = 10, y = 20, dir = 8 }
  for _, rot in ipairs({ 0, 4, 8, 12 }) do
    local r = { x = 100, y = 200, dir = rot }
    local w = outpost.place(r, c, sb)
    lu.assertEquals(trunk.locate(c, sb, { x = w.x, y = w.y, dir = (sb.dir + rot) % 16 }), r)
  end
end

TestTrunk["test TC#650 직선·L·Z·U 경로는 출발·도착 끝 말고 열린 끝이 없다"] = function()
  local P = pieces()
  local s = { x = 0, y = 0, dir = 8 }
  for _, g in ipairs({
    { x = 0, y = 500, dir = 0 }, { x = 300, y = 400, dir = 12 }, { x = -300, y = 400, dir = 4 },
    { x = 200, y = 600, dir = 0 }, { x = 300, y = -100, dir = 8 }, { x = 0, y = 136, dir = 0 },
  }) do
    local r = trunk.route(s, g, P, {})
    lu.assertNotNil(r, g.x .. "," .. g.y)
    lu.assertEquals(open_ends(r, P), expect(s, g), g.x .. "," .. g.y)
  end
end

TestTrunk["test TC#650 맞지 않는 배치와 모두 막힌 배치는 nil, 일부 막히면 다른 모양"] = function()
  local P = pieces()
  local s = { x = 0, y = 0, dir = 8 }
  lu.assertNil(trunk.route(s, { x = 0, y = 501, dir = 0 }, P, {}))
  lu.assertNil(trunk.route(s, { x = 1, y = 500, dir = 0 }, P, {}))
  for _, g in ipairs({ { x = 2, y = 500, dir = 0 }, { x = 0, y = -500, dir = 8 } }) do
    local r = trunk.route(s, g, P, {})
    lu.assertNotNil(r, g.x .. "," .. g.y)
    lu.assertEquals(open_ends(r, P), expect(s, g), g.x .. "," .. g.y)
  end
  local all = {}
  for x = -400, 400 do for y = 50, 60 do all[x .. "," .. y] = true end end
  lu.assertNil(trunk.route(s, { x = 0, y = 500, dir = 0 }, P, all))
  local water = {}
  for x = -10, 10 do for y = 150, 300 do water[x .. "," .. y] = true end end
  local g = { x = 200, y = 600, dir = 0 }
  local r = trunk.route(s, g, P, water)
  lu.assertNotNil(r)
  lu.assertEquals(open_ends(r, P), expect(s, g))
  for _, rl in ipairs(r.rails) do lu.assertNil(water[math.floor(rl.x) .. "," .. math.floor(rl.y)]) end
end

local function corners(r)
  local n = 0
  for _, pc in ipairs(r.pieces) do if pc.key == "trunk_corner" then n = n + 1 end end
  return n
end

TestTrunk["test TC#767 출발 뒤쪽 출입구는 회전 3·4번으로 잇고, 회전 2번 이하 경로가 있으면 그것을 고른다"] = function()
  local P = pieces()
  local s = { x = 0, y = 0, dir = 12 }
  for _, g in ipairs({ { x = -800, y = 300, dir = 8 }, { x = -400, y = 600, dir = 8 } }) do
    local r = trunk.route(s, g, P, {})
    lu.assertNotNil(r, g.x .. "," .. g.y)
    lu.assertEquals(corners(r), 3)
    lu.assertEquals(open_ends(r, P), expect(s, g), g.x .. "," .. g.y)
  end
  local up = { x = 0, y = 0, dir = 0 }
  local g4 = { x = -400, y = 600, dir = 8 }
  local r4 = trunk.route(up, g4, P, {})
  lu.assertNotNil(r4)
  lu.assertEquals(corners(r4), 4)
  lu.assertEquals(open_ends(r4, P), expect(up, g4))
  local down = { x = 0, y = 0, dir = 8 }
  lu.assertEquals(corners(trunk.route(down, { x = 0, y = 500, dir = 0 }, P, {})), 0)
  lu.assertEquals(corners(trunk.route(down, { x = 300, y = 400, dir = 12 }, P, {})), 1)
  lu.assertEquals(corners(trunk.route(down, { x = 300, y = -100, dir = 8 }, P, {})), 2)
end

TestTrunk["test TC#769 U자 구간이 막히면 더 넓게 돌아가는 경로를 고른다"] = function()
  local P = pieces()
  local up = { x = 0, y = 0, dir = 0 }
  local g = { x = -400, y = 600, dir = 8 }
  local base = trunk.route(up, g, P, {})
  local wall = {}
  for x = g.x + 92, up.x - 92 do
    for y = 100, 500 do wall[x .. "," .. y] = true end
  end
  local r = trunk.route(up, g, P, wall)
  lu.assertNotNil(r)
  lu.assertTrue(r.length > base.length)
  lu.assertEquals(open_ends(r, P), expect(up, g))
  for _, rl in ipairs(r.rails) do lu.assertNil(wall[math.floor(rl.x) .. "," .. math.floor(rl.y)]) end
end

TestTrunk["test TC#770 간선 경로를 막는 것은 지나갈 수 있는 종류 밖의 건물과 그 유령이다"] = function()
  local pass = { "tree", "simple-entity", "resource", "cliff", "fish", "character", "item-entity" }
  for _, t in ipairs(pass) do
    lu.assertFalse(trunk.solid(t), t)
    lu.assertFalse(trunk.solid("entity-ghost", t), "ghost " .. t)
  end
  local solid = {
    "assembling-machine", "storage-tank", "pipe", "electric-pole", "wall", "train-stop", "container",
    "straight-rail", "curved-rail-a", "elevated-straight-rail", "rail-support", "rail-ramp", "rail-signal",
  }
  for _, t in ipairs(solid) do
    lu.assertTrue(trunk.solid(t), t)
    lu.assertTrue(trunk.solid("entity-ghost", t), "ghost " .. t)
  end
end

TestTrunk["test TC#766 빈 판 적재 칸 출입구가 있으면 그 출입구만 고를 대상이다"] = function()
  local u1, u2 = { x = 0, y = 500, dir = 0 }, { x = 0, y = 900, dir = 8 }
  local p1 = { x = -300, y = 400, dir = 8 }
  lu.assertEquals(trunk.goals({ u1, u2 }, { p1 }, {}), { p1 })
  local f = trunk.front(p1)
  lu.assertEquals(trunk.goals({ u1, u2 }, { p1 }, { [f.x .. "," .. f.y] = true }), { u1, u2, p1 })
  lu.assertEquals(trunk.goals({ u1, u2 }, {}, {}), { u1, u2 })
end

TestTrunk["test TC#700 앞자리가 막힌 출입구는 건너뛰고 남은 출입구 가운데 가장 짧은 경로를 고른다"] = function()
  local P = pieces()
  local s = { x = 0, y = 0, dir = 8 }
  local near, far = { x = 0, y = 500, dir = 0 }, { x = 0, y = 900, dir = 0 }
  local r, goal = trunk.pick(s, { far, near }, {}, P, {})
  lu.assertIs(goal, near)
  lu.assertEquals(r.length, 500)
  local front = trunk.front(near)
  lu.assertEquals(front, { x = 0, y = 499 })
  local _, far_goal = trunk.pick(s, { far, near }, { [front.x .. "," .. front.y] = true }, P, {})
  lu.assertIs(far_goal, far)
  lu.assertNil((trunk.pick(s, { near }, { [front.x .. "," .. front.y] = true }, P, {})))
  lu.assertEquals(trunk.front({ x = 10, y = 20, dir = 4 }), { x = 11, y = 20 })
  lu.assertEquals(trunk.free({ far, near }, { [front.x .. "," .. front.y] = true }), { far })
  lu.assertEquals(trunk.free({ near }, { [front.x .. "," .. front.y] = true }), {})
  local water = {}
  for y = 200, 300 do for x = -500, 500 do water[x .. "," .. y] = true end end
  local seen = {}
  local function per_goal(g)
    seen[#seen + 1] = g
    return g == near and water or {}
  end
  local _, around = trunk.pick(s, { near, far }, {}, P, per_goal)
  lu.assertIs(around, far)
  lu.assertEquals(#seen, 2)
end
