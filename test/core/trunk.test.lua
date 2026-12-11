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
  lu.assertNil(trunk.route(s, { x = 2, y = 500, dir = 0 }, P, {}))
  lu.assertNil(trunk.route(s, { x = 0, y = 501, dir = 0 }, P, {}))
  lu.assertNil(trunk.route(s, { x = 0, y = -500, dir = 8 }, P, {}))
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
  for y = 200, 300 do for x = -10, 10 do water[x .. "," .. y] = true end end
  local seen = {}
  local function per_goal(g)
    seen[#seen + 1] = g
    return g == near and water or {}
  end
  local _, around = trunk.pick(s, { near, far }, {}, P, per_goal)
  lu.assertIs(around, far)
  lu.assertEquals(#seen, 2)
end
