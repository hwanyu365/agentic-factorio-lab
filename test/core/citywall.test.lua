local lu = require("luaunit")
local citywall = require("core.citywall")
local cityblock = require("core.cityblock")
local outpost = require("core.outpost")
local empty = require("blueprints.mixed_empty")

local EXT = { min = empty.info.min, max = empty.info.max }

local function grid(nx, ny, skip)
  local cells = {}
  for j = 0, ny - 1 do
    for i = 0, nx - 1 do
      cells[#cells + 1] = { i = i, j = j, x = 1000 + i * 182, y = -500 + j * 182, skip = skip and skip[i .. "," .. j] }
    end
  end
  return { cells = cells }
end

local function setup(nx, ny, skip)
  local g = grid(nx, ny, skip)
  local ports = cityblock.edge_ports(g, empty.info.ends)
  return g, ports, citywall.ring(g, EXT, ports)
end

local function covered(ring, side)
  local spans = {}
  for _, t in ipairs(ring.tiles) do
    if t.kind == "wall" and t.dir == side then
      if side == 0 then spans[#spans + 1] = { t.x + 0.5, t.x + 13.5 }
      elseif side == 8 then spans[#spans + 1] = { t.x - 13.5, t.x - 0.5 }
      elseif side == 4 then spans[#spans + 1] = { t.y + 0.5, t.y + 13.5 }
      else spans[#spans + 1] = { t.y - 13.5, t.y - 0.5 } end
    end
  end
  local horizontal = side == 0 or side == 8
  local lo, hi = horizontal and ring.W + 13.5 or ring.N + 13.5, horizontal and ring.E - 13.5 or ring.S - 13.5
  spans[#spans + 1] = { lo - 18, lo }
  spans[#spans + 1] = { hi, hi + 18 }
  table.sort(spans, function(a, b) return a[1] < b[1] end)
  for i = 2, #spans do
    if spans[i][1] > spans[i - 1][2] + 1 then return false end
  end
  return true
end

TestCitywall = {}

TestCitywall["test TC#664 성벽 둘레는 격자 바깥을 빈틈없이 두르고 모서리 4개와 성 밖 선 자리에 맞춘 14칸 조각이다"] = function()
  for _, size in ipairs({ { 1, 1 }, { 2, 2 }, { 3, 2 } }) do
    local _, ports, ring = setup(size[1], size[2])
    local corners = 0
    for _, t in ipairs(ring.tiles) do if t.kind == "corner" then corners = corners + 1 end end
    lu.assertEquals(corners, 4)
    lu.assertEquals((ring.E - ring.W) % 14, 0)
    lu.assertEquals((ring.S - ring.N) % 14, 0)
    lu.assertTrue(ring.N + 13.5 < ring.content.t and ring.W + 13.5 < ring.content.l)
    lu.assertTrue(ring.E - 13.5 > ring.content.r and ring.S - 13.5 > ring.content.b)
    for _, side in ipairs({ 0, 4, 8, 12 }) do lu.assertTrue(covered(ring, side), "side " .. side) end
    for _, p in ipairs(ports) do
      if p.dir == 0 and citywall.outer(p, ring) then lu.assertEquals((p.x - 11 - ring.W) % 14, 0) end
      if p.dir == 4 and citywall.outer(p, ring) then lu.assertEquals((p.y - 11 - ring.N) % 14, 0) end
    end
  end
end

TestCitywall["test TC#665 성 밖 선은 바깥 북·동 끝에서 직선 조각을 성벽 너머까지 잇고 U턴으로 끝나며 지나는 성벽 조각을 성문으로 고른다"] = function()
  local _, ports, ring = setup(2, 2)
  local seen = { [0] = 0, [4] = 0 }
  for _, p in ipairs(ports) do
    if citywall.outer(p, ring) then
      local r = citywall.line(p, ring, 2)
      seen[p.dir] = seen[p.dir] + 1
      local last = r.pieces[#r.pieces]
      lu.assertEquals(last.key, "mixed_uturn")
      lu.assertEquals(#r.pieces, r.length + 1)
      for k = 1, r.length do
        local s = r.pieces[k]
        lu.assertEquals(s.key, "mixed_straight")
        if p.dir == 0 then
          lu.assertEquals({ s.x, s.y }, { p.x - 11, p.y + 2 - 14 * k })
        else
          lu.assertEquals({ s.x, s.y }, { p.x + 14 * k, p.y - 11 })
        end
      end
      local far = r.pieces[r.length]
      if p.dir == 0 then lu.assertTrue(far.y < ring.N - 4.5 - 14) else lu.assertTrue(far.x > ring.E + 4.5 + 14) end
      local gate = ring.tiles[r.gate]
      lu.assertEquals(gate.kind, "wall")
      lu.assertEquals(gate.dir, p.dir)
      if p.dir == 0 then lu.assertEquals(gate.x, p.x - 11) else lu.assertEquals(gate.y, p.y - 11) end
    end
  end
  lu.assertEquals(seen, { [0] = 2, [4] = 4 })
end

TestCitywall["test TC#666 성 밖 선은 남·서 끝과 격자 안쪽 끝에서는 알린다"] = function()
  local _, ports, ring = setup(2, 1, { ["1,0"] = true })
  local codes = {}
  for _, p in ipairs(ports) do
    local r, err = citywall.line(p, ring)
    if not r then codes[err.code] = true end
    if p.dir == 4 and p.x < ring.content.r then lu.assertEquals(err.code, "wall_line_inner") end
  end
  lu.assertEquals(codes, { wall_line_side = true, wall_line_inner = true })
end

TestCitywall["test TC#669 정비 로보포트는 성벽 안쪽 줄에 변마다 4조각 이하 간격으로 놓이고 성 밖 선 자리를 피한다"] = function()
  for _, size in ipairs({ { 1, 1 }, { 2, 2 }, { 3, 2 } }) do
    local _, ports, ring = setup(size[1], size[2])
    local lines = {}
    for _, p in ipairs(ports) do
      if citywall.outer(p, ring) then lines[p.dir .. ":" .. (p.dir == 0 and p.x - 11 or p.y - 11)] = true end
    end
    local along = { [0] = {}, [4] = {}, [8] = {}, [12] = {} }
    for _, m in ipairs(ring.maint) do
      local inner = { [0] = { 0, 14 }, [4] = { -14, 0 }, [8] = { 0, -14 }, [12] = { 14, 0 } }
      local tile = { x = m.x - inner[m.dir][1], y = m.y - inner[m.dir][2] }
      local found = false
      for _, t in ipairs(ring.tiles) do
        if t.kind == "wall" and t.dir == m.dir and t.x == tile.x and t.y == tile.y then found = true end
      end
      lu.assertTrue(found, "maint on wall row " .. m.x .. "," .. m.y)
      local key = (m.dir == 0 or m.dir == 8) and tile.x or tile.y
      lu.assertNil(lines[m.dir .. ":" .. key], "line column")
      along[m.dir][#along[m.dir] + 1] = key
    end
    for dir, keys in pairs(along) do
      table.sort(keys)
      lu.assertTrue(#keys >= 1, "side " .. dir)
      local lo = (dir == 0 or dir == 8) and ring.W or ring.N
      local hi = (dir == 0 or dir == 8) and ring.E or ring.S
      lu.assertTrue(keys[1] - lo <= 4 * 14, "first " .. dir)
      lu.assertTrue(hi - keys[#keys] <= 4 * 14, "last " .. dir)
      for i = 2, #keys do lu.assertTrue(keys[i] - keys[i - 1] <= 4 * 14, "gap " .. dir) end
    end
  end
end

TestCitywall["test TC#670 포격 자리는 네 안쪽 모서리 칸이고 성벽 안·격자 밖이며 로보포트와 겹치지 않고 물류 범위 안이다"] = function()
  local _, _, ring = setup(2, 2)
  lu.assertEquals(#ring.arty, 4)
  for _, a in ipairs(ring.arty) do
    lu.assertTrue(a.x >= ring.W + 14 and a.x + 14 <= ring.E - 14)
    lu.assertTrue(a.y >= ring.N + 14 and a.y + 14 <= ring.S - 14)
    local c = ring.content
    local inside = a.x + 14 > c.l and a.x < c.r and a.y + 14 > c.t and a.y < c.b
    lu.assertFalse(inside)
    for _, m in ipairs(ring.maint) do
      local dx = ({ [0] = 0, [4] = -14, [8] = -14, [12] = 0 })[m.dir]
      local dy = ({ [0] = 0, [4] = 0, [8] = -14, [12] = -14 })[m.dir]
      local mx, my = m.x + dx, m.y + dy
      local overlap = mx < a.x + 14 and a.x < mx + 14 and my < a.y + 14 and a.y < my + 14
      lu.assertFalse(overlap, "maint " .. m.x .. "," .. m.y .. "/" .. m.dir .. " arty " .. a.x .. "," .. a.y)
    end
    local supplied = false
    for _, m in ipairs(ring.maint) do
      local rx, ry = outpost.rotate(7, 7, m.dir)
      if math.abs(m.x + rx - (a.x + 7)) <= 25 and math.abs(m.y + ry - (a.y + 7)) <= 25 then supplied = true end
    end
    lu.assertTrue(supplied, "arty " .. a.x .. "," .. a.y)
  end
end

TestCitywall["test TC#671 막는 것이 철거 표시 대상(나무·바위·광맥·절벽)뿐이고 물에 닿지 않는 지상 건물만 유령을 놓는다"] = function()
  lu.assertTrue(citywall.placeable("stone-wall", { "tree", "simple-entity" }, false))
  lu.assertTrue(citywall.placeable("roboport", { "resource", "cliff" }, false))
  lu.assertTrue(citywall.placeable("gate", {}, false))
  lu.assertFalse(citywall.placeable("stone-wall", { "tree", "wall" }, false))
  lu.assertFalse(citywall.placeable("stone-wall", { "entity-ghost" }, false))
  lu.assertFalse(citywall.placeable("radar", { "tree" }, true))
  lu.assertFalse(citywall.placeable("rail-support", { "tree" }, false))
  lu.assertFalse(citywall.placeable("elevated-straight-rail", {}, false))
end

TestCitywall["test TC#672 성문 교체는 성벽을 이미 두른 뒤 처음 지나는 성벽 조각에서만 한다"] = function()
  lu.assertTrue(citywall.swap_gate({ walled = true, gates = {} }, 3))
  lu.assertFalse(citywall.swap_gate({ walled = true, gates = { [3] = true } }, 3))
  lu.assertFalse(citywall.swap_gate({ walled = false, gates = {} }, 3))
  lu.assertFalse(citywall.swap_gate({ walled = true, gates = {} }, nil))
end

TestCitywall["test TC#673 격자를 다시 깔면 걷어 낼 성벽 쪽 자리는 성벽·정비 로보포트·포격·성 밖 선 조각 전부다"] = function()
  local _, ports, ring = setup(2, 2)
  local lines = {}
  for _, p in ipairs(ports) do
    if citywall.outer(p, ring) then lines[#lines + 1] = citywall.line(p, ring, 1) end
  end
  local old = { wall = ring, walled = true, gates = { [lines[1].gate] = true }, lines = lines }
  local spots = citywall.teardown(old)
  local n = #ring.tiles + #ring.maint + #ring.arty
  for _, l in ipairs(lines) do n = n + #l.pieces end
  lu.assertEquals(#spots, n)
  local keys = {}
  for _, s in ipairs(spots) do keys[s.key] = (keys[s.key] or 0) + 1 end
  lu.assertEquals(keys.mixed_wall_gate, 1)
  lu.assertEquals(keys.mixed_wall_corner, 4)
  lu.assertEquals(keys.mixed_wall_roboport, #ring.maint)
  lu.assertEquals(keys.rb_artillery, 4)
  lu.assertEquals(keys.mixed_uturn, #lines)
  lu.assertEquals(citywall.teardown({ cells = {} }), {})
  lu.assertEquals(citywall.teardown({ wall = ring, gates = {} }), {})
end
