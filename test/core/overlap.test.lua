local lu = require("luaunit")
local overlap = require("core.overlap")

TestOverlap = {}

TestOverlap["test TC#50 캐릭터·차량·열차 차량은 겹침에서 빠지고 같은 유령은 건너뛰며 다른 유령과 건물은 겹침이다"] = function()
  local planned = {
    { name = "assembling-machine-2", x = 0, y = 0, w = 3, h = 3, direction = "north" },
    { name = "inserter", x = 5, y = 0, w = 1, h = 1, direction = "north" },
    { name = "inserter", x = 7, y = 0, w = 1, h = 1, direction = "north" },
  }
  local found = {
    { type = "character", name = "character", x = 0.5, y = 0.5, w = 1, h = 1 },
    { type = "car", name = "car", x = 0, y = 0, w = 2, h = 2 },
    { type = "locomotive", name = "locomotive", x = 1, y = 1, w = 2, h = 2 },
    { type = "cargo-wagon", name = "cargo-wagon", x = 1, y = 1, w = 2, h = 2 },
    { type = "entity-ghost", ghost_name = "inserter", x = 5, y = 0, w = 1, h = 1, direction = "north" },
    { type = "entity-ghost", ghost_name = "transport-belt", x = 7, y = 0, w = 1, h = 1, direction = "north" },
    { type = "container", name = "wooden-chest", x = 2, y = 2, w = 1, h = 1 },
  }
  local result = overlap.check(planned, found)
  lu.assertEquals(result.skip, { [2] = true })
  lu.assertEquals(#result.blocking, 2)
  lu.assertEquals(result.blocking[1].index, 1)
  lu.assertEquals(result.blocking[1].found.name, "wooden-chest")
  lu.assertEquals(result.blocking[2].index, 3)
  lu.assertEquals(result.blocking[2].found.ghost_name, "transport-belt")
end

TestOverlap["test TC#50 방향이 다른 같은 이름 유령은 겹침이다"] = function()
  local result = overlap.check(
    { { name = "inserter", x = 0, y = 0, w = 1, h = 1, direction = "north" } },
    { { type = "entity-ghost", ghost_name = "inserter", x = 0, y = 0, w = 1, h = 1, direction = "east" } })
  lu.assertEquals(#result.blocking, 1)
  lu.assertEquals(result.skip, {})
end

local function brute(planned, found)
  local moving = { character = true, car = true }
  local result = { blocking = {}, skip = {} }
  local function own(f)
    for _, q in ipairs(planned) do
      if f.type == "entity-ghost" and not f.foreign and f.ghost_name == q.name and f.direction == q.direction
        and f.x + f.w / 2 == q.x + q.w / 2 and f.y + f.h / 2 == q.y + q.h / 2 then return true end
    end
    return false
  end
  for i, p in ipairs(planned) do
    for _, f in ipairs(found) do
      local hit = p.x < f.x + f.w and p.x + p.w > f.x and p.y < f.y + f.h and p.y + p.h > f.y
      if not moving[f.type] and hit then
        local same = f.type == "entity-ghost" and not f.foreign and f.ghost_name == p.name
          and f.direction == p.direction
          and f.x + f.w / 2 == p.x + p.w / 2 and f.y + f.h / 2 == p.y + p.h / 2
        if same then
          result.skip[i] = true
        elseif not own(f) then
          result.blocking[#result.blocking + 1] = { index = i, found = f }
        end
      end
    end
  end
  return result
end

TestOverlap["test TC#75 겹침 검사 결과가 계획·발견 건물 전수 비교와 같다"] = function()
  local planned, found = {}, {}
  local seed = 7
  local function rnd(n)
    seed = (seed * 1103515245 + 12345) % 2147483648
    return seed % n
  end
  for i = 1, 60 do
    local w = 1 + rnd(3)
    planned[i] = { name = "e" .. rnd(3), x = rnd(30), y = rnd(30), w = w, h = w, direction = "north" }
  end
  local types = { "container", "entity-ghost", "character", "car" }
  for i = 1, 60 do
    local w = 1 + rnd(3)
    found[i] = {
      type = types[1 + rnd(4)], ghost_name = "e" .. rnd(3), x = rnd(30), y = rnd(30), w = w, h = w,
      direction = rnd(2) == 0 and "north" or "east",
    }
  end
  for i = 1, 10 do
    local p = planned[i]
    found[#found + 1] = {
      type = "entity-ghost", ghost_name = p.name, x = p.x, y = p.y, w = p.w, h = p.h, direction = p.direction,
    }
  end
  found[#found + 1] = { type = "character", x = 0.5, y = 0.5, w = 1, h = 1 }
  lu.assertEquals(overlap.check(planned, found), brute(planned, found))
end

TestOverlap["test TC#75 발견 건물이 한쪽에 몰려 있어도 겹침 검사 결과가 전수 비교와 같다"] = function()
  local planned, found = {}, {}
  local seed = 11
  local function rnd(n)
    seed = (seed * 1103515245 + 12345) % 2147483648
    return seed % n
  end
  for i = 1, 80 do
    local w = 1 + rnd(3)
    planned[i] = { name = "e" .. rnd(2), x = rnd(60), y = rnd(60), w = w, h = w, direction = "north" }
  end
  for i = 1, 20 do
    local w = 1 + rnd(4)
    found[i] = { type = "container", x = rnd(8) - 2, y = rnd(8) - 2, w = w, h = w, direction = "north" }
  end
  found[#found + 1] = { type = "entity-ghost", ghost_name = planned[1].name, x = planned[1].x, y = planned[1].y,
    w = planned[1].w, h = planned[1].h, direction = "north" }
  lu.assertEquals(overlap.check(planned, found), brute(planned, found))
end

TestOverlap["test TC#121 계획 선로·신호와 이미 있는 선로·신호(유령 포함)는 겹침이 아니고 그 밖의 건물과는 겹침이다"] = function()
  local track = {
    ["straight-rail"] = true, ["curved-rail-a"] = true, ["curved-rail-b"] = true,
    ["rail-signal"] = true, ["rail-chain-signal"] = true,
  }
  local planned = {
    { name = "curved-rail-a", x = 0, y = 0, w = 2, h = 2, direction = 6 },
    { name = "rail-signal", x = 5, y = 0, w = 1, h = 1, direction = 4 },
    { name = "curved-rail-b", x = 10, y = 0, w = 2, h = 2, direction = 6 },
    { name = "assembling-machine-2", x = 20, y = 0, w = 3, h = 3, direction = 0 },
  }
  local found = {
    { type = "straight-rail", name = "straight-rail", x = 0, y = 0, w = 2, h = 2, direction = 4 },
    { type = "entity-ghost", ghost_name = "rail-chain-signal", x = 5, y = 0, w = 1, h = 1, direction = 4 },
    { type = "assembling-machine", name = "assembling-machine-2", x = 10, y = 0, w = 3, h = 3, direction = 0 },
    { type = "straight-rail", name = "straight-rail", x = 20, y = 0, w = 2, h = 2, direction = 4 },
  }
  local result = overlap.check(planned, found, track)
  local hit = {}
  for _, b in ipairs(result.blocking) do hit[#hit + 1] = b.index end
  lu.assertEquals(hit, { 3, 4 })
  lu.assertEquals(result.skip, {})
end

local N, E = "neutral", "enemy"

-- { 종류, 이름, 세력, 충돌 층 있음, 철거 표시 가능, 겹침 }
local FOREIGN = {
  { "simple-entity", "big-rock", N, true, true, false },
  { "tree", "tree-01", N, true, true, false },
  { "resource", "iron-ore", N, true, true, false },
  { "fire", "crash-site-fire-flame", N, false, true, false },
  { "corpse", "small-remnants", E, false, false, false },
  { "unit", "small-biter", E, true, false, false },
  { "spider-unit", "small-strafer-pentapod", E, true, false, false },
  { "segmented-unit", "small-demolisher", E, true, false, false },
  { "segment", "small-demolisher-segment", E, true, false, false },
  { "spider-leg", "small-strafer-pentapod-leg", E, true, false, false },
  { "container", "crash-site-spaceship-wreck-big-1", N, true, false, true },
  { "simple-entity-with-owner", "crash-site-spaceship-wreck-small-1", N, true, false, true },
  { "unit-spawner", "biter-spawner", E, true, false, true },
  { "turret", "small-worm-turret", E, true, false, true },
  { "cliff", "cliff", N, true, true, false },
  { "cliff", "cliff-vulcanus", N, true, false, true },
  { "simple-entity", "huge-rock", N, true, false, true },
  { "container", "wooden-chest", "player", true, true, true },
  { "container", "steel-chest", "team-b", true, false, true },
}

TestOverlap["test TC#122 플레이어 세력 밖 건물은 움직이는 것·충돌 층 없는 것·철거 표시할 수 있는 중립 건물만 빠지고 나머지는 겹침이다"] = function()
  local planned, found, want = {}, {}, {}
  for i, c in ipairs(FOREIGN) do
    local x = i * 10
    planned[i] = { name = "assembling-machine-2", x = x, y = 0, w = 3, h = 3, direction = "north" }
    found[i] = {
      type = c[1], name = c[2], foreign = true, force = c[3], collides = c[4], deconstructable = c[5],
      x = x + 1, y = 1, w = 1, h = 1,
    }
    if c[6] then want[#want + 1] = c[2] end
  end
  local got = {}
  for _, b in ipairs(overlap.check(planned, found).blocking) do got[#got + 1] = b.found.name end
  lu.assertEquals(got, want)
end

TestOverlap["test TC#122 배치하는 세력의 건물은 세력 이름·철거 표시 여부와 무관하게 겹침이다"] = function()
  local chest = { type = "container", name = "wooden-chest", force = N, collides = true, deconstructable = true }
  chest.x, chest.y, chest.w, chest.h = 0, 0, 1, 1
  local result = overlap.check({ { name = "inserter", x = 0, y = 0, w = 1, h = 1, direction = "north" } }, { chest })
  lu.assertEquals(#result.blocking, 1)
end

TestOverlap["test TC#122 다른 세력의 선로·신호는 계획 선로와 겹쳐도 겹침이다"] = function()
  local track = { ["straight-rail"] = true, ["rail-signal"] = true }
  local planned = { { name = "straight-rail", x = 0, y = 0, w = 2, h = 2, direction = "east" } }
  local own = { type = "straight-rail", name = "straight-rail", x = 0, y = 0, w = 2, h = 2 }
  lu.assertEquals(#overlap.check(planned, { own }, track).blocking, 0)
  local other = { type = "straight-rail", name = "straight-rail", foreign = true, force = "team-b", collides = true }
  other.deconstructable, other.x, other.y, other.w, other.h = false, 0, 0, 2, 2
  lu.assertEquals(#overlap.check(planned, { other }, track).blocking, 1)
end

TestOverlap["test TC#124 막는 건물은 계획 건물 여럿과 겹치거나 여러 블록 검사에 함께 나와도 한 번만 센다"] = function()
  local wreck = { type = "container", name = "wreck", foreign = true, force = N, collides = true }
  wreck.deconstructable, wreck.x, wreck.y, wreck.w, wreck.h = false, 1, 1, 2, 2
  local chest = { type = "container", name = "wooden-chest", x = 10, y = 0, w = 1, h = 1 }
  local planned = {
    { name = "transport-belt", x = 1, y = 1, w = 1, h = 1, direction = "north" },
    { name = "transport-belt", x = 2, y = 2, w = 1, h = 1, direction = "north" },
    { name = "inserter", x = 10, y = 0, w = 1, h = 1, direction = "north" },
  }
  local first = overlap.check(planned, { wreck, chest })
  local again = {}
  for k, v in pairs(wreck) do again[k] = v end
  local second = overlap.check(planned, { again })
  lu.assertEquals(#first.blocking + #second.blocking, 5)
  local names = {}
  for _, f in ipairs(overlap.blockers({ first, second })) do names[#names + 1] = f.name end
  lu.assertEquals(names, { "wreck", "wooden-chest" })
end

TestOverlap["test TC#131 같은 선택의 계획과 같은 유령은 다른 계획 건물과 경계 상자가 겹쳐도 막지 않는다"] = function()
  local curve = { name = "curved-rail-a", x = 34.5, y = 10, w = 2, h = 2, direction = "north" }
  local belt = { name = "transport-belt", x = 35, y = 13, w = 1, h = 1, direction = "east" }
  local ghost = { type = "entity-ghost", ghost_name = "curved-rail-a", x = 34, y = 8, w = 3, h = 6 }
  ghost.direction, ghost.cx, ghost.cy = "north", 35.5, 11
  local stray = { type = "entity-ghost", ghost_name = "inserter", x = 50, y = 12, w = 1, h = 1, direction = "north" }
  local result = overlap.check({ curve, belt }, { ghost, stray })
  lu.assertEquals(result.skip, { [1] = true })
  lu.assertEquals(#result.blocking, 0)

  local other = { name = "transport-belt", x = 36, y = 13, w = 1, h = 1, direction = "east" }
  local results = overlap.check_all({
    { planned = { curve }, found = {} },
    { planned = { belt, other }, found = { ghost, stray } },
  })
  lu.assertEquals(results[1], { blocking = {}, skip = {} })
  lu.assertEquals(results[2].skip, {})
  lu.assertEquals(#results[2].blocking, 0)

  local result3 = overlap.check({ belt }, { ghost, stray })
  lu.assertEquals(#result3.blocking, 1)
  lu.assertEquals(result3.blocking[1].found.ghost_name, "curved-rail-a")

  stray.x, stray.y = 35, 13
  local result4 = overlap.check({ curve, belt }, { ghost, stray })
  local names = {}
  for _, f in ipairs(overlap.blockers({ result4 })) do names[#names + 1] = f.ghost_name end
  lu.assertEquals(names, { "inserter" })
end

TestOverlap["test TC#131 다른 세력의 유령은 같은 계획과 이름·위치·방향이 같아도 건너뛰지 않고 겹침이다"] = function()
  local curve = { name = "curved-rail-a", x = 34.5, y = 10, w = 2, h = 2, direction = "north" }
  local belt = { name = "transport-belt", x = 35, y = 13, w = 1, h = 1, direction = "east" }
  local ghost = { type = "entity-ghost", ghost_name = "curved-rail-a", x = 34, y = 8, w = 3, h = 6 }
  ghost.direction, ghost.cx, ghost.cy = "north", 35.5, 11
  ghost.foreign, ghost.force, ghost.collides, ghost.deconstructable = true, "enemy", true, false
  local result = overlap.check({ curve, belt }, { ghost })
  lu.assertEquals(result.skip, {})
  lu.assertEquals(#result.blocking, 2)
end

TestOverlap["test TC#132 막는 건물은 이름·위치·방향이 모두 같을 때만 한 번으로 센다"] = function()
  local function rail(dir)
    return { type = "straight-rail", name = "straight-rail", x = 0, y = 0, w = 2, h = 2, direction = dir,
      foreign = true, force = E, collides = true, deconstructable = false }
  end
  local r = overlap.check({ { name = "transport-belt", x = 0, y = 0, w = 1, h = 1, direction = "north" } },
    { rail(0), rail(4), rail(0) })
  local dirs = {}
  for _, f in ipairs(overlap.blockers({ r })) do dirs[#dirs + 1] = f.direction end
  lu.assertEquals(dirs, { 0, 4 })
end

TestOverlap["test TC#134 같은 계획 유령은 경계 상자를 읽지 않고 건너뛰며, 결과는 경계 상자를 읽은 판정과 같다"] = function()
  local planned = {
    { name = "inserter", x = 5, y = 0, w = 1, h = 1, direction = "north" },
    { name = "assembling-machine-2", x = 0, y = 0, w = 3, h = 3, direction = "north" },
    { name = "transport-belt", x = 7, y = 0, w = 1, h = 1, direction = "east" },
  }
  local reads = {}
  local function lazy(f, key, bb)
    reads[key] = 0
    return setmetatable(f, { __index = function(_, k)
      if bb[k] ~= nil then reads[key] = reads[key] + 1 return bb[k] end
    end })
  end
  local own = lazy({ type = "entity-ghost", ghost_name = "inserter", direction = "north", cx = 5.5, cy = 0.5 },
    "own", { x = 5, y = 0, w = 1, h = 1 })
  local own2 = lazy({ type = "entity-ghost", ghost_name = "assembling-machine-2", direction = "north",
    cx = 1.5, cy = 1.5 }, "own2", { x = 0, y = 0, w = 3, h = 3 })
  local stray = lazy({ type = "entity-ghost", ghost_name = "inserter", direction = "east", cx = 7.5, cy = 0.5 },
    "stray", { x = 7, y = 0, w = 1, h = 1 })
  local result = overlap.check(planned, { own, own2, stray })
  lu.assertEquals(result.skip, { [1] = true, [2] = true })
  lu.assertEquals(#result.blocking, 1)
  lu.assertEquals(result.blocking[1].index, 3)
  lu.assertEquals(reads.own, 0)
  lu.assertEquals(reads.own2, 0)
  lu.assertTrue(reads.stray > 0)

  local plain = {
    { type = "entity-ghost", ghost_name = "inserter", direction = "north", x = 5, y = 0, w = 1, h = 1 },
    { type = "entity-ghost", ghost_name = "assembling-machine-2", direction = "north", x = 0, y = 0, w = 3, h = 3 },
    { type = "entity-ghost", ghost_name = "inserter", direction = "east", x = 7, y = 0, w = 1, h = 1 },
  }
  local expected = brute(planned, plain)
  lu.assertEquals(result.skip, expected.skip)
  lu.assertEquals(#result.blocking, #expected.blocking)
end

TestOverlap["test TC#366 찾은 건물이 없으면 계획 목록을 만들지 않고, 있으면 만든 목록으로 같은 판정을 한다"] = function()
  local planned = { { name = "inserter", x = 0, y = 0, w = 1, h = 1, direction = "north" } }
  local calls = 0
  local function lazy()
    calls = calls + 1
    return planned
  end
  local results = overlap.check_all({ { planned = lazy, found = {} }, { planned = lazy, found = {} } })
  lu.assertEquals(calls, 0)
  lu.assertEquals(results, { { blocking = {}, skip = {} }, { blocking = {}, skip = {} } })
  local chest = { type = "container", name = "wooden-chest", x = 0, y = 0, w = 1, h = 1 }
  local targets = { { planned = lazy, found = {} }, { planned = lazy, found = { chest } } }
  results = overlap.check_all(targets)
  lu.assertEquals(calls, 2)
  lu.assertIs(targets[2].planned, lazy)
  lu.assertEquals(results[1], { blocking = {}, skip = {} })
  lu.assertEquals(results[2], overlap.check(planned, { chest }))
end
