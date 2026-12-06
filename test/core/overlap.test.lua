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
  for i, p in ipairs(planned) do
    for _, f in ipairs(found) do
      local hit = p.x < f.x + f.w and p.x + p.w > f.x and p.y < f.y + f.h and p.y + p.h > f.y
      if not moving[f.type] and hit then
        local same = f.type == "entity-ghost" and f.ghost_name == p.name and f.x == p.x and f.y == p.y
          and f.direction == p.direction
        if same then
          result.skip[i] = true
        else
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
