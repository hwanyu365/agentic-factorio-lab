local lu = require("luaunit")
local plateload = require("core.plateload")

TestPlateload = {}

local PROV = {
  inputs = { { x = 4.5, y = 42.5 }, { x = 5.5, y = 42.5 }, { x = 6.5, y = 42.5 }, { x = 7.5, y = 42.5 } },
  track = 0, rail = 7, box = { l = -1.5, t = -1.5, r = 10.5, b = 42 },
}
local LINE = { lane = 6, rail = 1, top = 0, bottom = 100 }
local EX = -3.5

local function exits(n)
  local out = {}
  for i = 1, n do out[i] = { x = EX, y = 44.5 + i } end
  return out
end

local function odd(v) return v % 2 == 1 end

local function inside(p, b, x, y)
  return x > p.x + b.l and x < p.x + b.r and y > p.y + b.t and y < p.y + b.b
end

TestPlateload["test TC#710 뒤집기는 축 아래·경계 뒤 건물만 위치와 남북 방향을 바꾼다"] = function()
  local ents = {
    { entity_number = 1, name = "train-stop", position = { x = 0, y = 19 }, direction = 12 },
    { entity_number = 2, name = "stack-inserter", position = { x = 1.5, y = 22.5 }, direction = 0,
      wires = { { 1, 2, 3, 2 } } },
    { entity_number = 3, name = "turbo-splitter", position = { x = 4, y = 26.5 }, direction = 12,
      input_priority = "left", output_priority = "right" },
    { entity_number = 4, name = "steel-chest", position = { x = 2.5, y = 23.5 } },
    { entity_number = 5, name = "arithmetic-combinator", position = { x = 5.5, y = 24 }, direction = 2 },
    { entity_number = 6, name = "turbo-transport-belt", position = { x = 6.5, y = 25.5 } },
    { entity_number = 7, name = "decider-combinator", position = { x = -0.5, y = 23 }, direction = 0 },
  }
  local m = plateload.mirror(ents, 21, 0)
  lu.assertEquals(m[1].position, { x = 0, y = 19 })
  lu.assertEquals(m[1].direction, 12)
  lu.assertEquals(m[2].position, { x = 1.5, y = 19.5 })
  lu.assertEquals(m[2].direction, 8)
  lu.assertEquals(m[2].wires, { { 1, 2, 3, 2 } })
  lu.assertEquals(m[3].position, { x = 4, y = 15.5 })
  lu.assertEquals(m[3].direction, 12)
  lu.assertEquals(m[3].input_priority, "right")
  lu.assertEquals(m[3].output_priority, "left")
  lu.assertEquals(m[4].position, { x = 2.5, y = 18.5 })
  lu.assertNil(m[4].direction)
  lu.assertEquals(m[5].direction, 6)
  lu.assertEquals(m[6].direction, 8)
  lu.assertEquals(m[7].position, { x = -0.5, y = 23 })
  lu.assertEquals(m[7].direction, 0)
  lu.assertEquals(ents[2].position, { x = 1.5, y = 22.5 })
end

TestPlateload["test TC#711 공급 조각 둘이 출구 줄 앞뒤로 같은 차선에 놓이고 직선 조각이 덮는다"] = function()
  local r = plateload.layout(exits(10), PROV, LINE)
  lu.assertEquals(#r.provs, 2)
  local a, b = r.provs[1], r.provs[2]
  local lane = r.line.x + LINE.lane
  lu.assertEquals(a.x + PROV.track, lane)
  lu.assertEquals(b.x + PROV.track, lane)
  lu.assertTrue(odd(lane))
  lu.assertTrue(odd(a.y + PROV.rail) and odd(b.y + PROV.rail))
  lu.assertTrue(odd(r.line.y + LINE.rail))
  lu.assertEquals(r.line.y % 1, 0)
  lu.assertTrue(a.y + PROV.inputs[1].y < 45.5)
  lu.assertTrue(b.y + PROV.box.t > 48.5)
  lu.assertTrue(a.y + PROV.box.t >= r.line.y + LINE.top and b.y + PROV.box.b <= r.line.y + LINE.bottom)
end

TestPlateload["test TC#712 연결 벨트는 출구 서쪽에서 시작해 뒤쪽 입구에서 북쪽으로 끝나고 끊기거나 겹치지 않는다"] = function()
  local r = plateload.layout(exits(10), PROV, LINE)
  local at, ends = {}, {}
  local lane = r.line.x + LINE.lane
  for _, e in ipairs(r.belts) do
    local k = e.x .. "," .. e.y
    lu.assertNil(at[k], k)
    at[k] = e
    for _, p in ipairs(r.provs) do lu.assertFalse(inside(p, PROV.box, e.x, e.y), k) end
    lu.assertTrue(math.abs(e.x - lane) > 1 and math.abs(e.x - (lane - 6)) > 1, k)
    if e.dir == 8 then lu.assertTrue(e.x <= EX - 4, k) end
  end
  for i, ex in ipairs(exits(8)) do lu.assertNotNil(at[(ex.x - 1) .. "," .. ex.y], i) end
  lu.assertNil(at[(EX - 1) .. "," .. 53.5])
  lu.assertNil(at[(EX - 1) .. "," .. 54.5])
  for _, p in ipairs(r.provs) do
    for _, inp in ipairs(PROV.inputs) do
      local k = (p.x + inp.x) .. "," .. (p.y + inp.y)
      lu.assertEquals(at[k].dir, 0, k)
      ends[k] = true
    end
  end
  local step = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }
  for k, e in pairs(at) do
    if not ends[k] then
      local d = step[e.dir]
      local nxt = at[(e.x + d[1]) .. "," .. (e.y + d[2])]
      lu.assertNotNil(nxt, k)
      lu.assertNotEquals((nxt.dir + 8) % 16, e.dir, k)
    end
  end
end

TestPlateload["test TC#713 출구가 8줄 미만이면 자리를 내지 않는다"] = function()
  lu.assertNil(plateload.layout(exits(7), PROV, LINE))
  lu.assertNil(plateload.layout({}, PROV, LINE))
end

TestPlateload["test TC#748 뒤 조각이 맨 뒤 출구 하나만 아래에서 받는다"] = function()
  local ex = {}
  for i = 1, 7 do ex[i] = { x = EX, y = 44.5 + i } end
  ex[8] = { x = EX, y = 120.5 }
  local r = plateload.layout(ex, PROV, LINE, true)
  lu.assertNotNil(r)
  lu.assertEquals(r.used, { 1, 2, 3, 4, 8 })
  local a, b = r.provs[1], r.provs[2]
  local seen, at = {}, {}
  for _, bl in ipairs(r.belts) do
    local key = bl.x .. "," .. bl.y
    lu.assertNil(seen[key], key)
    seen[key] = true
    at[key] = bl.dir
    lu.assertFalse(inside(a, PROV.box, bl.x, bl.y), key)
    lu.assertFalse(inside(b, PROV.box, bl.x, bl.y), key)
  end
  lu.assertEquals(at[(EX - 1) .. ",120.5"], 12)
  lu.assertEquals(at[(b.x + 7.5) .. "," .. (b.y + 42.5)], 0)
  for i = 5, 7 do lu.assertNil(at[(EX - 1) .. "," .. ex[i].y], i) end
  for k = 1, 4 do lu.assertEquals(at[(a.x + PROV.inputs[5 - k].x) .. "," .. (a.y + 42.5)], 0, k) end
end


local function busy_of(list)
  local t = {}
  for _, c in ipairs(list) do t[c[1] .. "," .. c[2]] = true end
  return t
end

TestPlateload["test TC#762 정거장 행은 남쪽부터 조각 칸이 빈 자리에 겹치지 않게 홀짝을 지켜 고른다"] = function()
  local cells = { { 2, -3 } }
  for dy = -10, 1 do cells[#cells + 1] = { 0, dy } end
  lu.assertEquals(plateload.slots({}, 0, 40, cells, 2, 1), { 39, 27 })
  lu.assertEquals(plateload.slots({}, 0, 40, cells, 2, 0), { 38, 26 })
  lu.assertEquals(plateload.slots(busy_of({ { 2, 36 } }), 0, 40, cells, 1, 1), { 37 })
  lu.assertEquals(plateload.slots(busy_of({ { 1, 36 } }), 0, 40, cells, 1, 1), { 39 })
  lu.assertEquals(plateload.slots(busy_of({ { 0, 20 } }), 0, 40, cells, 2, 1), { 39, 17 })
  lu.assertEquals(plateload.slots({}, 0, 5, cells, 2, 1), {})
end

TestPlateload["test TC#763 다른 유체 칸과 맞닿거나 겹치는 칸은 빠지고 대각선 칸은 남는다"] = function()
  local free = {}
  for _, k in ipairs({ "0,0", "1,0", "2,0", "0,1", "1,1", "2,2", "5,5" }) do free[k] = true end
  local want = {}
  for _, k in ipairs({ "0,0", "2,0", "2,2", "5,5" }) do want[k] = true end
  lu.assertEquals(plateload.fluid_free(free, { ["1,1"] = true }), want)
  lu.assertEquals(plateload.fluid_free(free, {}), free)
end
