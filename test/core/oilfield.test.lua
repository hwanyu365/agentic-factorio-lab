local lu = require("luaunit")
local oilfield = require("core.oilfield")
local catalog = require("core.bp_catalog")

TestOilfield = {}

local function k(x, y) return x .. "," .. y end

local function rect(x1, y1, x2, y2, set)
  set = set or {}
  for x = x1, x2 do
    for y = y1, y2 do set[k(x, y)] = true end
  end
  return set
end

local function ring_walls(x1, y1, x2, y2)
  local w = {}
  for x = x1, x2 do w[k(x, y1)], w[k(x, y2)] = true, true end
  for y = y1, y2 do w[k(x1, y)], w[k(x2, y)] = true, true end
  return w
end

local STEP = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }
local OUT = { [0] = { 1, -2 }, [4] = { 2, 1 }, [8] = { -1, 2 }, [12] = { -2, -1 } }

local function reaches(r, ring)
  local pipe, ptg = {}, {}
  for _, e in ipairs(r.ents) do
    if e.name == "pipe" then pipe[k(e.x, e.y)] = true else ptg[k(e.x, e.y)] = e end
  end
  local function partner(e)
    local back = STEP[(e.dir + 8) % 16]
    for d = 1, 10 do
      local o = ptg[k(e.x + back[1] * d, e.y + back[2] * d)]
      if o then return o.dir == (e.dir + 8) % 16 and o or nil end
    end
  end
  local function walk(x, y, seen)
    local key = k(x, y)
    if ring[key] then return true end
    if seen[key] then return false end
    seen[key] = true
    if pipe[key] then
      for _, s in pairs(STEP) do
        local n = k(x + s[1], y + s[2])
        if (pipe[n] or ring[n]) and walk(x + s[1], y + s[2], seen) then return true end
        local o = ptg[n]
        if o and o.x - STEP[o.dir][1] == x and o.y - STEP[o.dir][2] == y then
          if walk(o.x, o.y, seen) then return true end
        end
      end
      return false
    end
    local e = ptg[key]
    if not e then return false end
    local f = STEP[e.dir]
    local fx, fy = x + f[1], y + f[2]
    local n = k(fx, fy)
    if pipe[n] or ring[n] then
      if walk(fx, fy, seen) then return true end
    elseif ptg[n] and STEP[ptg[n].dir][1] == -f[1] and STEP[ptg[n].dir][2] == -f[2] then
      if walk(fx, fy, seen) then return true end
    end
    local o = partner(e)
    return o ~= nil and walk(o.x, o.y, seen)
  end
  for _, j in ipairs(r.jacks) do
    local o = OUT[j.dir]
    local ox, oy = math.floor(j.x) + o[1], math.floor(j.y) + o[2]
    local key, s = k(ox, oy), STEP[j.dir]
    local ok = ring[key] or (pipe[key] and walk(ox, oy, {}))
    local e = ptg[key]
    if e then ok = STEP[e.dir][1] == -s[1] and STEP[e.dir][2] == -s[2] and walk(ox, oy, {}) end
    if not ok then return false, j end
  end
  return true
end

TestOilfield["test TC#732 유전 채굴 기지 후보와 닫힌 안쪽 칸"] = function()
  local list = catalog.list("oilfield")
  lu.assertEquals(#list, 1)
  local names = {}
  for _, s in ipairs(list[1].info.stops) do names[s.name] = true end
  lu.assertTrue(names.Oil)
  lu.assertTrue(names["Mining Base Supply"])
  local walls = ring_walls(0, 0, 20, 20)
  local inside = oilfield.interior(walls, { x = 10, y = 10 })
  local n = 0
  for _ in pairs(inside) do n = n + 1 end
  lu.assertEquals(n, 19 * 19)
  lu.assertNil(inside[k(0, 0)])
  lu.assertNil(inside[k(-1, 5)])
  lu.assertTrue(inside[k(1, 1)])
  walls[k(20, 7)] = nil
  lu.assertNil(oilfield.interior(walls, { x = 10, y = 10 }))
end

local function cand(free)
  local ents = {}
  for key in pairs(free) do
    local x, y = key:match("^(-?%d+),(-?%d+)$")
    ents[#ents + 1] = { x = tonumber(x) + 0.5, y = tonumber(y) + 0.5 }
  end
  return { free = free, ents = ents, rail = { x = 1, y = 1 }, center = { x = 5, y = 5 } }
end

TestOilfield["test TC#733 우물이 가장 많이 드는 자리와 방향을 고른다"] = function()
  local strip = cand(rect(4, 0, 7, 8))
  local wells = { { x = 100.5, y = 200.5 }, { x = 103.5, y = 200.5 }, { x = 106.5, y = 200.5 } }
  local r = oilfield.fit(strip, wells, {})
  lu.assertEquals(r.covered, 3)
  lu.assertTrue(r.dir == 4 or r.dir == 12)
  local world = oilfield.world(strip, r, strip.free)
  for _, w in ipairs(wells) do
    for dx = -1, 1 do
      for dy = -1, 1 do lu.assertTrue(world[k(math.floor(w.x) + dx, math.floor(w.y) + dy)]) end
    end
  end
  local wide = { { x = 100.5, y = 200.5 }, { x = 140.5, y = 200.5 } }
  lu.assertEquals(oilfield.fit(cand(rect(0, 0, 10, 10)), wide, {}).covered, 1)
  local holed = rect(4, 4, 6, 6)
  holed[k(5, 4)] = nil
  lu.assertNil(oilfield.fit(cand(holed), { { x = 100.5, y = 200.5 } }, {}))
  local wet = rect(0, 150, 300, 300)
  lu.assertNil(oilfield.fit(cand(rect(4, 4, 6, 6)), { { x = 100.5, y = 200.5 } }, wet))
end

TestOilfield["test TC#734 펌프잭 출구에서 둘레 파이프까지 잇고 선로는 지하 파이프로 건넌다"] = function()
  local ring = rect(0, 0, 0, 12)
  local free = rect(1, 0, 25, 12)
  for y = 0, 12 do free[k(10, y)], free[k(11, y)] = nil, nil end
  rect(40, 0, 45, 12, free)
  local wells = {
    { x = 4.5, y = 5.5 }, { x = 16.5, y = 3.5 }, { x = 16.5, y = 8.5 }, { x = 21.5, y = 6.5 }, { x = 42.5, y = 6.5 },
  }
  local r = oilfield.pipes(wells, free, ring, {})
  lu.assertEquals(#r.jacks, 4)
  for _, j in ipairs(r.jacks) do lu.assertTrue(j.x < 30) end
  lu.assertTrue((reaches(r, ring)))
  local ptgs, used = 0, {}
  for _, e in ipairs(r.ents) do
    local key = k(e.x, e.y)
    lu.assertTrue(free[key], key)
    lu.assertNil(used[key], key)
    used[key] = true
    if e.name == "pipe-to-ground" then ptgs = ptgs + 1 end
  end
  lu.assertTrue(ptgs >= 2)
  lu.assertEquals(ptgs % 2, 0)
  for _, j in ipairs(r.jacks) do
    for dx = -1, 1 do
      for dy = -1, 1 do lu.assertNil(used[k(math.floor(j.x) + dx, math.floor(j.y) + dy)]) end
    end
  end
  local near = oilfield.pipes({ { x = 2.5, y = 3.5 } }, rect(1, 0, 8, 12), ring, {})
  lu.assertEquals(#near.jacks, 1)
  lu.assertEquals(#near.ents, 0)
  lu.assertEquals(near.jacks[1].dir, 12)
end

TestOilfield["test TC#735 모든 펌프잭을 덮는 변전소를 전선 거리 안으로 잇는다"] = function()
  local free = rect(-5, -12, 70, 12)
  local jacks = { { x = 40.5, y = 0.5 }, { x = 60.5, y = 5.5 }, { x = 3.5, y = 3.5 } }
  for _, j in ipairs(jacks) do
    for dx = -1, 1 do
      for dy = -1, 1 do free[k(math.floor(j.x) + dx, math.floor(j.y) + dy)] = nil end
    end
  end
  local subs = { { x = 0, y = 0 } }
  local added = oilfield.power(jacks, free, subs)
  lu.assertTrue(#added >= 2)
  local all = { subs[1] }
  for _, s in ipairs(added) do all[#all + 1] = s end
  for _, j in ipairs(jacks) do
    local ok = false
    for _, s in ipairs(all) do
      if math.abs(j.x - s.x) < 10.5 and math.abs(j.y - s.y) < 10.5 then ok = true end
    end
    lu.assertTrue(ok, j.x)
  end
  local linked = { [1] = true }
  local grew = true
  while grew do
    grew = false
    for i, s in ipairs(all) do
      if not linked[i] then
        for l in pairs(linked) do
          local o = all[l]
          if not linked[i] and (s.x - o.x) ^ 2 + (s.y - o.y) ^ 2 <= 18 * 18 then linked[i], grew = true, true end
        end
      end
    end
  end
  for i = 1, #all do lu.assertTrue(linked[i], i) end
  for _, s in ipairs(added) do
    for dx = -1, 0 do
      for dy = -1, 0 do lu.assertTrue(free[k(s.x + dx, s.y + dy)]) end
    end
  end
  lu.assertEquals(oilfield.power({ { x = 3.5, y = 3.5 } }, free, subs), {})
end

TestOilfield["test TC#737 저장 탱크로 넣는 펌프의 뒤 칸만 펌프잭 파이프 목표다"] = function()
  local tank = rect(4, 6, 6, 8)
  local pumps = {
    { x = 5.5, y = 10, dir = 0 },
    { x = 5.5, y = 4, dir = 0 },
    { x = 8.5, y = 10, dir = 0 },
    { x = 3, y = 7.5, dir = 4 },
  }
  lu.assertEquals(oilfield.inlets(pumps, tank), { [k(5, 11)] = true, [k(1, 7)] = true })
end

TestOilfield["test TC#738 채굴 기지 목록은 광석·유전 기지이고 정거장 이름이 겹치지 않으며 원유 기지는 원유 하역 칸과 짝이다"] = function()
  local outpost = require("core.outpost")
  local list = outpost.bases(catalog.list)
  local seen, names = {}, {}
  for _, e in ipairs(list) do
    seen[e.key] = true
    for _, s in ipairs(e.info.stops) do
      if s.name ~= "Mining Base Supply" then
        lu.assertNil(names[s.name], s.name)
        names[s.name] = e
      end
    end
  end
  for _, e in ipairs(catalog.list("mining")) do lu.assertTrue(seen[e.key], e.key) end
  lu.assertTrue(seen.mine_oil_cbb)
  lu.assertEquals(names.Oil.key, "mine_oil_cbb")
  local unload
  for _, u in ipairs(catalog.list("unload")) do
    if u.variant == names.Oil.variant then unload = unload or u end
  end
  lu.assertEquals(unload.info.stops[1].name, "Main Base Oil")
end

TestOilfield["test TC#739 원천의 나가는 방향 가운데 가장 짧은 것으로 잇고 막힌 원천은 건너뛰며 limit 에서 멈춘다"] = function()
  local ring = rect(0, 0, 0, 12)
  local free = rect(1, 0, 20, 12)
  local function src(x, y)
    return { cells = { k(x, y) }, outs = { { x = x + 3, y = y, dir = 4 }, { x = x - 1, y = y, dir = 12 } } }
  end
  local blocked = src(30, 3)
  local r = oilfield.feed({ blocked, src(5, 2), src(8, 6), src(12, 9) }, free, ring, {}, 2)
  lu.assertEquals(#r.used, 2)
  lu.assertEquals(r.used[1].out.dir, 12)
  lu.assertEquals(r.used[1].source.cells[1], k(5, 2))
  lu.assertEquals(r.used[2].source.cells[1], k(8, 6))
  for _, e in ipairs(r.ents) do
    lu.assertTrue(free[k(e.x, e.y)])
    lu.assertTrue(e.x < 8, e.x)
  end
  lu.assertEquals(#oilfield.feed({ src(5, 2) }, free, ring, {}, 0).used, 0)
end

TestOilfield["test TC#740 넓힌 범위에 물가가 드는 자리 가운데 끈 곳에 가장 가까운 자리를 고른다"] = function()
  local c = cand(rect(0, 0, 10, 10))
  local shore = {}
  for y = 200, 230 do shore[#shore + 1] = { x = 100, y = y } end
  local at = { x = 100, y = 215 }
  local r = oilfield.fit_shore(c, shore, {}, 5, at)
  lu.assertTrue(r.covered > 0)
  lu.assertTrue(math.abs(r.x - at.x) <= 1 and math.abs(r.y - at.y) <= 1, r.x .. "," .. r.y)
  local wet = {}
  for x = 90, 110 do
    for y = 190, 240 do wet[k(x, y)] = true end
  end
  local dry = oilfield.fit_shore(c, shore, wet, 15, at)
  lu.assertNotNil(dry)
  local world = oilfield.world(c, dry, c.free)
  for key in pairs(world) do lu.assertNil(wet[key], key) end
  lu.assertTrue(math.abs(dry.x - at.x) <= 22, dry.x)
  lu.assertNil(oilfield.fit_shore(c, shore, wet, 2, at))
  lu.assertNil(oilfield.fit_shore(c, {}, {}, 5, at))
end

TestOilfield["test TC#744 파이프가 닿는 양수기가 없으면 물 기지 계획은 실패한다"] = function()
  local free = {}
  for x = 0, 10 do free[k(x, 0)] = true end
  local goals = { [k(10, 0)] = true }
  local near = { cells = { k(0, 0) }, outs = { { x = 1, y = 0, dir = 4 } } }
  local far = { cells = { k(0, 50) }, outs = { { x = 1, y = 50, dir = 4 } } }
  local r, err = oilfield.shore_plan({}, free, goals, {}, 2)
  lu.assertNil(r)
  lu.assertEquals(err, "waterfield_no_pump")
  r, err = oilfield.shore_plan({ far }, free, goals, {}, 2)
  lu.assertNil(r)
  lu.assertEquals(err, "waterfield_no_pump")
  r = oilfield.shore_plan({ far, near }, free, goals, {}, 2)
  lu.assertEquals(#r.used, 1)
  lu.assertIs(r.used[1].source, near)
end

TestOilfield["test TC#742 채굴 기지 정거장의 하역 칸은 Main Base {정거장} 정거장이 있는 첫 하역 칸이다"] = function()
  local outpost = require("core.outpost")
  local unloads = catalog.list("unload")
  local cases = {
    ["Iron Ore"] = "unload_iron_cbb", Oil = "unload_oil_cbb", Water = "unload_oil_cbb", Coal = "unload_coal_cbb",
  }
  for name, want in pairs(cases) do
    local e, s = outpost.unload_for(name, unloads)
    lu.assertEquals(e.key, want, name)
    lu.assertEquals(s.name, "Main Base " .. name)
  end
  lu.assertNil(outpost.unload_for("Uranium Ore", unloads))
  local kinds = {}
  for _, e in ipairs(outpost.bases(catalog.list)) do kinds[e.key] = e.kind end
  lu.assertEquals(kinds.mine_water_cbb, "waterfield")
end

local function line_free(x1, x2)
  local f = {}
  for x = x1, x2 do f[x .. ",0"] = true end
  return f
end

local function pipes(x1, x2)
  local out = {}
  for x = x1, x2 do out[#out + 1] = { name = "pipe", x = x, y = 0 } end
  return out
end

local function chain(pairs_, gap)
  local out, x = {}, 0
  for _ = 1, pairs_ do
    out[#out + 1] = { name = "pipe-to-ground", x = x, y = 0, dir = 12 }
    out[#out + 1] = { name = "pipe-to-ground", x = x + gap, y = 0, dir = 4 }
    x = x + gap + 1
  end
  return out
end

-- 펌프로 나눈 구간마다 가로 칸 수를 잰다. 펌프 두 칸은 양쪽 구간에 모두 넣는다.
local function widths(ents, head, tail)
  local out, lo, hi = {}, head[1], head[3]
  for _, e in ipairs(ents) do
    if e.name == "pump" then
      hi = math.max(hi, e.x, e.x2)
      out[#out + 1] = hi - lo + 1
      lo, hi = math.min(e.x, e.x2), math.max(e.x, e.x2)
    else
      lo, hi = math.min(lo, e.x), math.max(hi, e.x)
    end
  end
  out[#out + 1] = math.max(hi, tail[3]) - math.min(lo, tail[1]) + 1
  return out
end

local function at_most(list, n)
  for _, w in ipairs(list) do
    if w > n then return false end
  end
  return true
end

TestOilfield["test TC#774 관 구간이 한계를 넘기 전 곧은 두 칸에 펌프를 넣고 지하 관 끝을 당긴다"] = function()
  local head, tail = { -3, -1, -1, 1 }, { 251, -1, 253, 1 }
  local short = oilfield.cut(pipes(0, 40), 4, head, { 41, -1, 43, 1 }, line_free(-1, 50), 100)
  lu.assertEquals(#short.pumps, 0)
  lu.assertEquals(#short.ents, 41)
  local r = oilfield.cut(pipes(0, 250), 4, head, tail, line_free(-1, 260), 100)
  lu.assertTrue(#r.pumps >= 2)
  lu.assertTrue(at_most(widths(r.ents, head, tail), 100))
  for _, p in ipairs(r.pumps) do
    lu.assertEquals(p.dir, 12)
    lu.assertEquals(math.abs(p.x2 - p.x), 1)
  end
  lu.assertEquals(r.tail, { math.min(r.pumps[#r.pumps].x, r.pumps[#r.pumps].x2), -1, 253, 1 })
  local u = oilfield.cut(chain(30, 10), 4, head, { 330, -1, 332, 1 }, line_free(-1, 340), 100)
  lu.assertTrue(#u.pumps >= 3)
  lu.assertTrue(at_most(widths(u.ents, head, { 330, -1, 332, 1 }), 100))
  local seen, open = {}, nil
  for _, e in ipairs(u.ents) do
    lu.assertNil(seen[e.x])
    seen[e.x] = true
    if e.name == "pipe-to-ground" then
      if open then
        lu.assertEquals(e.dir, 4)
        lu.assertTrue(e.x - open > 0 and e.x - open <= 10)
        open = nil
      else
        lu.assertEquals(e.dir, 12)
        open = e.x
      end
    else
      lu.assertNil(open)
    end
  end
  lu.assertNil(oilfield.cut(chain(30, 10), 4, head, { 330, -1, 332, 1 }, {}, 100))
  local near = oilfield.cut(pipes(0, 250), 4, head, tail, line_free(-1, 260), 100, function(x) return x <= 60 end)
  lu.assertTrue(math.min(near.pumps[1].x, near.pumps[1].x2) <= 60)
  lu.assertTrue(math.max(r.pumps[1].x, r.pumps[1].x2) > 60)
  lu.assertTrue(at_most(widths(near.ents, head, tail), 100))
end
