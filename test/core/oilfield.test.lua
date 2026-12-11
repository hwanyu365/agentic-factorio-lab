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
