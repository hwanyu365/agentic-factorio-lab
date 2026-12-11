local lu = require("luaunit")
local outpost = require("core.outpost")

TestOutpost = {}

local function line_cand()
  local drills, ents = {}, {}
  for i = 0, 5 do
    drills[#drills + 1] = { x = i * 3 + 0.5, y = 0.5 }
    ents[#ents + 1] = drills[#drills]
  end
  local rail = { x = 1, y = -3 }
  ents[#ents + 1] = rail
  return { drills = drills, ents = ents, rail = rail, center = { x = 0, y = 0 } }
end

local function tiles(x1, y1, x2, y2, into)
  local t = into or {}
  for x = x1, x2 do
    for y = y1, y2 do t[x .. "," .. y] = true end
  end
  return t
end

local function world(r, cand, p)
  return outpost.place(r, cand.center, p)
end

TestOutpost["test TC#641 가로 광맥과 세로 광맥은 다른 방향으로 채굴기를 모두 덮는다"] = function()
  local cand = line_cand()
  local h = outpost.fit(cand, { ore = tiles(100, 100, 119, 101), blocked = {} })
  local v = outpost.fit(cand, { ore = tiles(100, 100, 101, 119), blocked = {} })
  lu.assertEquals(h.covered, 6)
  lu.assertEquals(v.covered, 6)
  lu.assertEquals(h.dir % 8, 0)
  lu.assertEquals(v.dir % 8, 4)
  for _, d in ipairs(cand.drills) do
    local w = world(h, cand, d)
    lu.assertTrue(w.y >= 98 and w.y <= 104)
  end
end

TestOutpost["test TC#642 작은 광맥·물 낀 광맥·모두 물"] = function()
  local cand = line_cand()
  local small = outpost.fit(cand, { ore = tiles(50, 50, 50, 50), blocked = {} })
  lu.assertTrue(small.covered >= 1)
  local ore = tiles(100, 100, 119, 101)
  local water = tiles(90, 96, 130, 98)
  local r = outpost.fit(cand, { ore = ore, blocked = water })
  lu.assertEquals(r.covered, 6)
  for _, e in ipairs(cand.ents) do
    local w = world(r, cand, e)
    lu.assertNil(water[math.floor(w.x) .. "," .. math.floor(w.y)])
  end
  lu.assertNil(outpost.fit(cand, { ore = ore, blocked = tiles(60, 60, 160, 160) }))
  lu.assertNil(outpost.fit(cand, { ore = {}, blocked = {} }))
end

TestOutpost["test TC#643 선로 홀짝 유지와 중심 계산"] = function()
  local cand = line_cand()
  for _, ore in ipairs({ tiles(100, 100, 119, 101), tiles(101, 100, 102, 119), tiles(7, 8, 9, 9) }) do
    local r = outpost.fit(cand, { ore = ore, blocked = {} })
    local w = world(r, cand, cand.rail)
    lu.assertEquals({ w.x % 2, w.y % 2 }, { 1, 1 })
  end
  lu.assertEquals(outpost.center({ { -655, 951, -654, 952 }, { -542, 1066, -540, 1068 } }), { x = -598, y = 1009 })
  lu.assertEquals(outpost.place({ x = 1000, y = 1000, dir = 4 }, { x = -598, y = 1009 }, { x = -615, y = 983 }),
    { x = 1026, y = 983 })
end

TestOutpost["test TC#641 후보 중 광맥 위 채굴기가 많은 것을 고른다"] = function()
  local a = line_cand()
  local b = line_cand()
  b.drills = { b.drills[1] }
  local best, r = outpost.choose({ b, a }, { ore = tiles(100, 100, 119, 101), blocked = {} })
  lu.assertIs(best, a)
  lu.assertEquals(r.covered, 6)
  lu.assertNil(outpost.choose({ a }, { ore = {}, blocked = {} }))
end

TestOutpost["test TC#725 놓인 유령과 기대 자리를 가장 많이 맞추는 어긋남을 고른다"] = function()
  local want = {
    { name = "a", x = 0.5, y = 0.5 }, { name = "b", x = 1.5, y = 0.5 },
    { name = "b", x = 2.5, y = 0.5 }, { name = "c", x = 4, y = 4 },
  }
  local got = {
    { name = "b", x = 2.5, y = -1.5 }, { name = "a", x = 1.5, y = -1.5 }, { name = "c", x = 5, y = 2 },
  }
  lu.assertEquals(outpost.shift(want, got), { x = 1, y = -2 })
  lu.assertEquals(outpost.shift(want, {}), { x = 0, y = 0 })
  lu.assertEquals(outpost.shift(want, { { name = "z", x = 9, y = 9 } }), { x = 0, y = 0 })
  local tie = { { name = "a", x = 0.5, y = 0.5 }, { name = "b", x = 2.5, y = 0.5 } }
  lu.assertEquals(outpost.shift(want, tie), { x = 0, y = 0 })
end

TestOutpost["test TC#743 치울 수 있는 건물과 막는 건물을 가르고 절벽은 폭약 연구 뒤에만 치운다"] = function()
  local clear = {
    "tree", "simple-entity", "resource", "character", "corpse", "entity-ghost", "tile-ghost", "item-entity",
  }
  for _, t in ipairs(clear) do
    lu.assertTrue(outpost.clearable(t, false), t)
  end
  local solid = { "container", "assembling-machine", "train-stop", "straight-rail", "simple-entity-with-owner" }
  for _, t in ipairs(solid) do
    lu.assertFalse(outpost.clearable(t, true), t)
  end
  lu.assertFalse(outpost.clearable("cliff", false))
  lu.assertTrue(outpost.clearable("cliff", true))
end

TestOutpost["test TC#751 유령과 겹치면 나무·바위에 철거를 지시하고 절벽은 폭약 연구 뒤에만이다"] = function()
  for _, cliffs in ipairs({ false, true }) do
    lu.assertTrue(outpost.removable("tree", cliffs))
    lu.assertTrue(outpost.removable("simple-entity", cliffs))
    for _, t in ipairs({ "resource", "character", "entity-ghost", "container", "corpse", "item-entity" }) do
      lu.assertFalse(outpost.removable(t, cliffs), t)
    end
  end
  lu.assertFalse(outpost.removable("cliff", false))
  lu.assertTrue(outpost.removable("cliff", true))
end

