local lu = require("luaunit")
local block = require("core.block")
local rails = require("core.rails")
local station = require("core.station")
local grid = require("core.grid")
local F = dofile("test/fixtures.lua")

TestBlock = {}

local function count(entities, name)
  local n = 0
  for _, e in ipairs(entities) do if e.name == name then n = n + 1 end end
  return n
end

local function center(e) return e.x + e.w / 2, e.y + e.h / 2 end

local function circuit()
  return {
    name = "electronic-circuit", energy = 0.5,
    ingredients = {
      { type = "item", name = "iron-plate", amount = 1 }, { type = "item", name = "copper-cable", amount = 3 },
    },
    results = { { type = "item", name = "electronic-circuit", amount = 1 } },
  }
end

TestBlock["test TC#9 생산 블록 용량은 기계·결과 간선·재료 간선 제약 중 최솟값이다"] = function()
  local plan = assert(block.generate(F.production()))
  lu.assertEquals(plan.limits.machine, 4 * 2 * 20 * 90)
  lu.assertEquals(plan.limits.output, 900)
  lu.assertEquals(plan.limits.input, 450)
  lu.assertEquals(plan.capacity, 450)
  lu.assertEquals(#plan.blocks, 1)
end

TestBlock["test TC#9 재료가 2종이면 재료마다 벨트 한 줄 처리량으로 제한된다"] = function()
  local recipe = {
    name = "electronic-circuit", energy = 0.5,
    ingredients = {
      { type = "item", name = "iron-plate", amount = 1 },
      { type = "item", name = "copper-cable", amount = 3 },
    },
    results = { { type = "item", name = "electronic-circuit", amount = 1 } },
  }
  local plan = assert(block.generate(F.production({ recipe = recipe })))
  lu.assertEquals(plan.limits.input, 150)
  lu.assertEquals(plan.capacity, 150)
end

TestBlock["test TC#9 목표량이 용량을 넘으면 블록 수가 용량으로 나뉘어 나온다"] = function()
  local plan = assert(block.generate(F.production({ target = 1000 })))
  lu.assertEquals(#plan.blocks, 3)
end

TestBlock["test TC#9 고체 재료 5종과 유체 레시피와 틀보다 큰 기계는 사유와 함께 실패한다"] = function()
  local three = F.gear()
  three.ingredients = {
    { type = "item", name = "a", amount = 1 },
    { type = "item", name = "b", amount = 1 },
    { type = "item", name = "c", amount = 1 },
    { type = "item", name = "d", amount = 1 },
    { type = "item", name = "e", amount = 1 },
  }
  local plan, err = block.generate(F.production({ recipe = three }))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_inputs" })

  local fluid = F.gear()
  fluid.ingredients[2] = { type = "fluid", name = "water", amount = 10 }
  plan, err = block.generate(F.production({ recipe = fluid }))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "fluid" })

  local big = F.am2()
  big.w = 40
  plan, err = block.generate(F.production({ machine = big }))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "machine_too_big" })
end

TestBlock["test TC#29 목표량이 용량보다 작으면 필요한 수만큼만 기계를 놓는다"] = function()
  local plan = assert(block.generate(F.production({ target = 60 })))
  lu.assertEquals(count(plan.blocks[1].entities, "assembling-machine-2"), 1)
end

TestBlock["test TC#29 블록이 여럿이면 마지막 블록에만 남은 목표량에 필요한 기계를 놓는다"] = function()
  local plan = assert(block.generate(F.production({ target = 1000 })))
  local counts = {}
  for i, b in ipairs(plan.blocks) do counts[i] = count(b.entities, "assembling-machine-2") end
  lu.assertEquals(counts, { 5, 5, 2 })
end

TestBlock["test TC#30 같은 입력이면 같은 청사진이 나온다"] = function()
  lu.assertEquals(block.generate(F.production({ target = 700 })), block.generate(F.production({ target = 700 })))
  lu.assertEquals(block.generate(F.mining()), block.generate(F.mining()))
end

TestBlock["test TC#18 불카누스에서 틀이 용암 칸에 걸리면 blocked_tiles 로 실패한다"] = function()
  local plan = assert(block.generate(F.production({ planet = "vulcanus" })))
  local machine
  for _, e in ipairs(plan.blocks[1].entities) do
    if e.name == "assembling-machine-2" then machine = e end
  end
  local tile = machine.x .. "," .. machine.y
  local failed, err = block.generate(F.production({ planet = "vulcanus", blocked_tiles = { [tile] = "lava" } }))
  lu.assertNil(failed)
  lu.assertEquals(err, { code = "blocked_tiles", tiles = { tile } })
  lu.assertNotNil(block.generate(F.production({ planet = "vulcanus", blocked_tiles = { ["0,0"] = "lava" } })))
end

local function covered_by_rods(input)
  local plan = assert(block.generate(input))
  local entities = plan.blocks[1].entities
  local rods = {}
  for _, e in ipairs(entities) do if e.name == input.rod.name then rods[#rods + 1] = e end end
  lu.assertTrue(#rods > 0)
  for _, e in ipairs(entities) do
    local ex, ey = center(e)
    local ok = false
    for _, r in ipairs(rods) do
      local rx, ry = center(r)
      if (ex - rx) ^ 2 + (ey - ry) ^ 2 <= input.rod.range ^ 2 then ok = true break end
    end
    lu.assertTrue(ok, e.name .. " at " .. e.x .. "," .. e.y .. " is outside every rod range")
  end
end

TestBlock["test TC#20 풀고라 블록의 모든 건물이 피뢰 범위 안에 있다"] = function()
  covered_by_rods(F.production({ planet = "fulgora", target = 1000 }))
  covered_by_rods(F.production({ planet = "fulgora", target = 60 }))
  covered_by_rods(F.production({ planet = "fulgora", target = 1000, recipe = circuit() }))
  covered_by_rods(F.mining({ planet = "fulgora" }))
  local full = {}
  for x = 0, 89 do
    for y = 0, 89 do full[#full + 1] = { x = x, y = y } end
  end
  local two = F.mining({
    planet = "fulgora", target = 100000, resource = { name = "iron-ore", mining_time = 1, tiles = full },
  })
  lu.assertEquals(count(assert(block.generate(two)).blocks[1].entities, two.stop), 2)
  covered_by_rods(two)
  covered_by_rods(F.fluid({ recipe = F.explosives(), planet = "fulgora" }))
  covered_by_rods(F.fluid({ recipe = F.sulfuric_acid(), planet = "fulgora" }))
end

TestBlock["test TC#20 풀고라가 아니면 피뢰침을 놓지 않는다"] = function()
  local plan = assert(block.generate(F.production()))
  lu.assertEquals(count(plan.blocks[1].entities, "lightning-rod"), 0)
end

local function drills_on_resource(input, plan)
  local tiles = {}
  for _, t in ipairs(input.resource.tiles) do tiles[t.x .. "," .. t.y] = true end
  local drills = 0
  for _, e in ipairs(plan.blocks[1].entities) do
    if e.name == "electric-mining-drill" then
      drills = drills + 1
      local cx, cy = center(e)
      local found = false
      for tx = math.floor(cx - 2.49), math.floor(cx + 2.49) do
        for ty = math.floor(cy - 2.49), math.floor(cy + 2.49) do
          if tiles[tx .. "," .. ty] then found = true end
        end
      end
      lu.assertTrue(found)
    end
  end
  return drills
end

TestBlock["test TC#45 채굴 블록은 자원 칸이 채굴 범위에 있는 자리에만 채굴기를 놓는다"] = function()
  local input = F.mining({ target = 900 })
  local plan = assert(block.generate(input))
  local drills = drills_on_resource(input, plan)
  lu.assertTrue(drills > 0)
  lu.assertEquals(plan.capacity, math.min(plan.limits.machine, 900))
  lu.assertEquals(drills, math.ceil(plan.capacity / 30))
  local big = F.mining({ target = 100000 })
  local split = assert(block.generate(big))
  lu.assertEquals(count(split.blocks[1].entities, big.stop), 2)
  lu.assertEquals(drills_on_resource(big, split), math.ceil(split.capacity / 30))
  lu.assertTrue(plan.limits.machine >= plan.capacity)
end

TestBlock["test TC#45 채굴 생산성 연구가 용량에 반영되고 필요한 수만큼만 채굴기를 놓는다"] = function()
  local plan = assert(block.generate(F.mining({ target = 120, mining_prod = 0.5 })))
  lu.assertEquals(plan.per_machine, 45)
  lu.assertEquals(count(plan.blocks[1].entities, "electric-mining-drill"), 3)
end

local BAND = {
  ["curved-rail-a"] = true, ["curved-rail-b"] = true, ["half-diagonal-rail"] = true, ["rail-signal"] = true,
}

local function assert_inside_frame(input, east)
  local plan = assert(block.generate(input))
  local L = input.pitch - grid.CONST.B
  local C = grid.CONST.C
  local checked = {}
  for _, b in ipairs(plan.blocks) do
    local entities = checked[b.entities] and {} or b.entities
    checked[b.entities] = true
    for _, e in ipairs(entities) do
      if not BAND[e.name] then
        local msg = e.name .. " at " .. e.x .. "," .. e.y
        local west = e.x >= 0 and e.x + e.w <= C and e.y >= C and e.y + e.h <= L - C
        local east_band = east and e.x >= L - C and e.x + e.w <= L and e.y >= C and e.y + e.h <= L - C
        lu.assertTrue(west or east_band or (e.x >= C and e.x + e.w <= L - C), msg)
        lu.assertTrue(e.y >= 0 and e.y + e.h <= L, msg)
      end
    end
  end
  return plan, L
end

TestBlock["test TC#49 블록의 모든 건물이 모서리 예약 밖 기계 영역·정거장 띠·간선 안에 있다"] = function()
  assert_inside_frame(F.production({ target = 2000 }))
  assert_inside_frame(F.production({ target = 2000, recipe = circuit() }))
  assert_inside_frame(F.production({ target = 2000, planet = "fulgora" }))
  assert_inside_frame(F.mining({ target = 100000 }))
  assert_inside_frame(F.mining({ target = 100000, planet = "fulgora" }))
end

TestBlock["test TC#49 정거장 분기 선로의 바깥 끝점이 테두리 철도 안쪽 선로 위에 있다"] = function()
  local plan, L = assert_inside_frame(F.production())
  local B = grid.CONST.B
  lu.assertTrue(grid.CONST.C >= grid.CONST.J)
  local north_y = rails.TRACK_OFFSETS[2] - B
  local south_y = L + rails.TRACK_OFFSETS[1]
  local ends = { north = 0, south = 0 }
  for _, t in ipairs(plan.blocks[1].tracks) do
    if t.branch and not t.west then
      local y = t.outer.y
      lu.assertTrue(y == north_y or y == south_y)
      lu.assertTrue(t.outer.x >= grid.CONST.C and t.outer.x <= L - grid.CONST.J)
      if y == north_y then ends.north = ends.north + 1 else ends.south = ends.south + 1 end
    end
  end
  lu.assertEquals(ends, { north = 2, south = 2 })
end

TestBlock["test TC#163 생산 블록의 서쪽 분기 선로 바깥 끝점이 서쪽 철도 띠 안쪽 선로 위에 있다"] = function()
  for _, input in ipairs({ F.production({ target = 2000, recipe = circuit() }), F.production() }) do
    local plan, L = assert_inside_frame(input)
    local west_x = rails.TRACK_OFFSETS[2] - grid.CONST.B
    local n = 0
    for _, t in ipairs(plan.blocks[1].tracks) do
      if t.branch and t.west then
        n = n + 1
        lu.assertEquals(t.outer.x, west_x)
        lu.assertTrue(t.outer.y >= grid.CONST.J and t.outer.y <= L - grid.CONST.C, "west branch end y " .. t.outer.y)
      end
    end
    lu.assertEquals(n, 2)
  end
end

local function overlaps(e, px, py, r)
  return e.x < px + r and e.x + e.w > px - r and e.y < py + r and e.y + e.h > py - r
end

local function assert_powered(input)
  local plan = assert(block.generate(input))
  local consumers = F.consumers()
  local checked = {}
  for _, b in ipairs(plan.blocks) do
    if checked[b.entities] then goto continue end
    checked[b.entities] = true
    local poles = {}
    for _, e in ipairs(b.entities) do if e.name == input.pole.name then poles[#poles + 1] = e end end
    lu.assertTrue(#poles > 0)
    -- 큰 블록은 전주·소비 건물이 수천 개라 모든 쌍을 보면 테스트가 수십 초 걸린다 → 전주를 칸으로 묶어 닿을 수 있는 칸만 본다.
    local EMPTY = {}
    local function buckets(size)
      local cells = {}
      for i, p in ipairs(poles) do
        local px, py = center(p)
        local k = math.floor(px / size) * 65536 + math.floor(py / size)
        cells[k] = cells[k] or {}
        table.insert(cells[k], i)
      end
      return function(x1, y1, x2, y2, fn)
        for cx = math.floor(x1 / size), math.floor(x2 / size) do
          for cy = math.floor(y1 / size), math.floor(y2 / size) do
            for _, i in ipairs(cells[cx * 65536 + cy] or EMPTY) do
              if fn(i) then return true end
            end
          end
        end
      end
    end
    local supply = input.pole.supply
    local near = buckets(math.max(supply, 1))
    for _, e in ipairs(b.entities) do
      if consumers[e.name] then
        local ok = near(e.x - supply, e.y - supply, e.x + e.w + supply, e.y + e.h + supply, function(i)
          local px, py = center(poles[i])
          return overlaps(e, px, py, supply)
        end)
        lu.assertTrue(ok, e.name .. " at " .. e.x .. "," .. e.y .. " has no power")
      end
    end
    local wire = input.pole.wire
    local wired = buckets(wire)
    local seen, stack = { [1] = true }, { 1 }
    while #stack > 0 do
      local i = table.remove(stack)
      local ax, ay = center(poles[i])
      wired(ax - wire, ay - wire, ax + wire, ay + wire, function(j)
        local bx, by = center(poles[j])
        if not seen[j] and (ax - bx) ^ 2 + (ay - by) ^ 2 <= wire ^ 2 then
          seen[j] = true
          stack[#stack + 1] = j
        end
      end)
    end
    for j = 1, #poles do lu.assertTrue(seen[j], "pole " .. j .. " is not connected") end
    ::continue::
  end
end

TestBlock["test TC#51 모든 전력 소비 건물이 전주 공급 범위 안에 있고 전주가 하나의 망을 이룬다"] = function()
  assert_powered(F.production({ target = 2000 }))
  assert_powered(F.production({ target = 2000, recipe = circuit() }))
  assert_powered(F.production({ target = 60, recipe = circuit() }))
  assert_powered(F.production({ target = 2000, recipe = circuit(), planet = "fulgora" }))
  assert_powered(F.production({
    target = 2000, recipe = circuit(), pole = { name = "medium-electric-pole", supply = 3.5, wire = 9 },
  }))
  assert_powered(F.production({ target = 2000, planet = "fulgora" }))
  assert_powered(F.mining({ target = 100000 }))
  assert_powered(F.production({ target = 2000, pole = { name = "medium-electric-pole", supply = 3.5, wire = 9 } }))
end

local PICK = { north = { 0, -1 }, south = { 0, 1 }, east = { 1, 0 }, west = { -1, 0 } }

local function covering(entities, x, y)
  for _, e in ipairs(entities) do
    if x >= e.x and x < e.x + e.w and y >= e.y and y < e.y + e.h then return e end
  end
end

local function inserter_moves(input)
  local entities = assert(block.generate(input)).blocks[1].entities
  local function kind(e)
    if not e then return "none" end
    if e.name == input.belt.name then return "belt" end
    if e.name == input.rail then return "rail" end
    if input.machine and e.name == input.machine.name then return "machine" end
    return e.name
  end
  local moves, belt_rows = {}, {}
  for _, e in ipairs(entities) do
    if e.name == input.belt.name and e.direction == "east" and e.x >= grid.CONST.C then belt_rows[e.y] = true end
  end
  for _, e in ipairs(entities) do
    if e.name == input.inserter then
      local d = PICK[e.direction]
      local from = covering(entities, e.x + d[1], e.y + d[2])
      local to = covering(entities, e.x - d[1], e.y - d[2])
      moves[#moves + 1] = { from = kind(from), to = kind(to), from_y = from and from.y, to_y = to and to.y }
    end
  end
  local rows = {}
  for y in pairs(belt_rows) do rows[#rows + 1] = y end
  table.sort(rows)
  return moves, rows, entities
end

TestBlock["test TC#148 생산 블록 인서터는 가운데 재료 벨트에서 기계로, 기계에서 바깥 결과 벨트로, 하역 화차에서 벨트로, 벨트에서 적재 화차로 옮긴다"] = function()
  for _, target in ipairs({ 400, 2000 }) do
    local input = F.production({ target = target })
    local moves, rows, entities = inserter_moves(input)
    local middle = {}
    lu.assertEquals(#rows % 3, 0)
    for k = 2, #rows, 3 do middle[rows[k]] = true end
    local machines = count(entities, input.machine.name)
    local n = {}
    for _, m in ipairs(moves) do
      local key = m.from .. ">" .. m.to
      n[key] = (n[key] or 0) + 1
      if key == "belt>machine" then lu.assertTrue(middle[m.from_y], "재료는 가운데 벨트에서 집는다") end
      if key == "machine>belt" then lu.assertNil(middle[m.to_y], "결과는 바깥 벨트에 놓는다") end
    end
    lu.assertEquals(n["belt>machine"], machines)
    lu.assertEquals(n["machine>belt"], machines)
    lu.assertTrue(n["rail>belt"] > 0)
    lu.assertEquals(n["rail>belt"], 2 * n["belt>rail"])
    lu.assertEquals(#moves, 2 * machines + n["rail>belt"] + n["belt>rail"])
  end
end

TestBlock["test TC#148 채굴 블록 인서터는 벨트에서 적재 화차로 옮긴다"] = function()
  local moves = inserter_moves(F.mining())
  lu.assertTrue(#moves > 0)
  for _, m in ipairs(moves) do lu.assertEquals(m.from .. ">" .. m.to, "belt>rail") end
end

local STEP = { north = { 0, -1 }, south = { 0, 1 }, east = { 1, 0 }, west = { -1, 0 } }

local function cell_key(x, y) return x .. "," .. y end

-- 벨트는 향한 칸으로, 분배기는 두 칸 모두 향한 쪽으로 넘긴다.
local function flow(input, entities, starts)
  local at = {}
  for _, e in ipairs(entities) do
    if e.name == input.belt.name or e.name == input.splitter then
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do at[cell_key(x, y)] = { e = e, x = x, y = y } end
      end
    end
  end
  local seen, queue = {}, {}
  for _, c in ipairs(starts) do
    local k = cell_key(c[1], c[2])
    if at[k] and not seen[k] then seen[k] = true; queue[#queue + 1] = at[k] end
  end
  local i = 1
  while queue[i] do
    local c = queue[i]
    i = i + 1
    local d = STEP[c.e.direction]
    local k = cell_key(c.x + d[1], c.y + d[2])
    if at[k] and not seen[k] then seen[k] = true; queue[#queue + 1] = at[k] end
  end
  return seen
end

local function inserter_ends(input, entities)
  local out = { unload = {}, load = {}, take = {}, give = {} }
  for _, e in ipairs(entities) do
    if e.name == input.inserter then
      local d = PICK[e.direction]
      local take, give = { e.x + d[1], e.y + d[2] }, { e.x - d[1], e.y - d[2] }
      local from = covering(entities, take[1], take[2])
      local to = covering(entities, give[1], give[2])
      if from and from.name == input.rail then out.unload[#out.unload + 1] = give
      elseif to and to.name == input.rail then out.load[#out.load + 1] = take
      elseif from and from.name == input.belt.name then out.take[#out.take + 1] = take
      else out.give[#out.give + 1] = give end
    end
  end
  return out
end

local function assert_reaches(seen, cells, msg)
  for _, c in ipairs(cells) do lu.assertTrue(seen[cell_key(c[1], c[2])], msg .. " " .. cell_key(c[1], c[2])) end
end

local function assert_misses(seen, cells, msg)
  for _, c in ipairs(cells) do lu.assertNil(seen[cell_key(c[1], c[2])], msg .. " " .. cell_key(c[1], c[2])) end
end

TestBlock["test TC#150 생산 블록 벨트는 하역 재료를 모든 넣는 인서터에 보내고 결과에 섞지 않으며 모든 결과를 적재 인서터로 보낸다"] = function()
  for _, input in ipairs({
    F.production({ target = 400 }), F.production({ target = 2000 }),
    F.production({ target = 2000, recipe = circuit() }),
  }) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local ends = inserter_ends(input, entities)
    lu.assertTrue(#ends.take > 0 and #ends.give > 0 and #ends.unload > 0 and #ends.load > 0)
    local from_unload = flow(input, entities, ends.unload)
    assert_reaches(from_unload, ends.take, "재료가 닿지 않는 넣는 인서터")
    assert_misses(from_unload, ends.give, "재료가 섞이는 결과 벨트")
    assert_misses(from_unload, ends.load, "재료가 섞이는 적재 벨트")
    assert_reaches(flow(input, entities, ends.give), ends.load, "결과가 닿지 않는 적재 인서터")
  end
end

TestBlock["test TC#150 채굴 블록 벨트는 모든 채굴기 결과를 적재 인서터로 보낸다"] = function()
  local input = F.mining()
  local entities = assert(block.generate(input)).blocks[1].entities
  local ends = inserter_ends(input, entities)
  lu.assertTrue(#ends.load > 0)
  local starts = {}
  for _, e in ipairs(entities) do
    if e.name == input.drill.name then
      local d = STEP[e.direction]
      local mid = math.floor(e.w / 2)
      starts[#starts + 1] = d[2] > 0 and { e.x + mid, e.y + e.h } or { e.x + mid, e.y - 1 }
    end
  end
  lu.assertTrue(#starts > 0)
  local seen = flow(input, entities, starts)
  for _, c in ipairs(starts) do lu.assertTrue(seen[cell_key(c[1], c[2])], "채굴기 앞 벨트 " .. cell_key(c[1], c[2])) end
  assert_reaches(seen, ends.load, "결과가 닿지 않는 적재 인서터")
end

local function left_of(d) return { d[2], -d[1] } end

local function lane_of(d, v)
  local l = left_of(d)
  return (l[1] == v[1] and l[2] == v[2]) and "L" or "R"
end

-- 옆에서만 하나 들어오는 벨트는 꺾여 줄을 잇고, 뒤에서 들어오거나 옆에서 둘 들어오면 옆에서 온 것을 가까운 줄에 얹는다.
local function lane_flow(input, entities, drops)
  local at = {}
  for _, e in ipairs(entities) do
    if e.name == input.belt.name or e.name == input.splitter then
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do at[cell_key(x, y)] = { e = e, x = x, y = y, d = STEP[e.direction] } end
      end
    end
  end
  local function points_into(c, n) return c and c.x + c.d[1] == n.x and c.y + c.d[2] == n.y end
  local function enters(c, n)
    if n.e.name == input.splitter or (n.d[1] == c.d[1] and n.d[2] == c.d[2]) then return "keep" end
    local back = at[cell_key(n.x - n.d[1], n.y - n.d[2])]
    local sides = 0
    for _, v in ipairs({ left_of(n.d), { -left_of(n.d)[1], -left_of(n.d)[2] } }) do
      if points_into(at[cell_key(n.x + v[1], n.y + v[2])], n) then sides = sides + 1 end
    end
    if not points_into(back, n) and sides == 1 then return "keep" end
    return lane_of(n.d, { c.x - n.x, c.y - n.y })
  end
  local seen, queue = {}, {}
  local function push(c, lane)
    local k = cell_key(c.x, c.y) .. lane
    if not seen[k] then seen[k] = true; queue[#queue + 1] = { c = c, lane = lane } end
  end
  for _, d in ipairs(drops) do
    local b = at[cell_key(d.to[1], d.to[2])]
    if b then push(b, lane_of(b.d, { d.to[1] - d.from[1], d.to[2] - d.from[2] })) end
  end
  local i = 1
  while queue[i] do
    local q = queue[i]
    i = i + 1
    local outs = {}
    if q.c.e.name == input.splitter then
      for x = q.c.e.x, q.c.e.x + q.c.e.w - 1 do
        for y = q.c.e.y, q.c.e.y + q.c.e.h - 1 do outs[#outs + 1] = at[cell_key(x, y)] end
      end
    else
      outs[1] = q.c
    end
    for _, o in ipairs(outs) do
      local n = at[cell_key(o.x + o.d[1], o.y + o.d[2])]
      if n then
        local how = enters(o, n)
        push(n, how == "keep" and q.lane or how)
      end
    end
  end
  return seen
end

TestBlock["test TC#154 재료 2종 생산 블록은 북쪽 하역 인서터의 첫 재료와 서쪽 하역 인서터의 둘째 재료가 넣는 인서터 칸마다 서로 다른 한 줄로 온다"] = function()
  local input = F.production({ target = 2000, recipe = circuit() })
  local entities = assert(block.generate(input)).blocks[1].entities
  local ends = inserter_ends(input, entities)
  local drops = { ["iron-plate"] = {}, ["copper-cable"] = {} }
  for _, e in ipairs(entities) do
    if e.name == input.inserter then
      local d = PICK[e.direction]
      local from = covering(entities, e.x + d[1], e.y + d[2])
      if from and from.name == input.rail then
        lu.assertNotNil(drops[e.filter or ""], "하역 인서터 필터 " .. tostring(e.filter))
        local list = drops[e.filter]
        list[#list + 1] = { from = { e.x, e.y }, to = { e.x - d[1], e.y - d[2] } }
      end
    end
  end
  lu.assertTrue(#drops["iron-plate"] > 0 and #drops["copper-cable"] > 0)
  for _, m in ipairs(drops["iron-plate"]) do lu.assertEquals(m.from[2], 2, "첫 재료 하역 인서터는 북쪽 띠") end
  for _, m in ipairs(drops["copper-cable"]) do lu.assertEquals(m.from[1], 2, "둘째 재료 하역 인서터는 서쪽 띠") end
  local iron = lane_flow(input, entities, drops["iron-plate"])
  local cable_ = lane_flow(input, entities, drops["copper-cable"])
  for _, c in ipairs(ends.take) do
    local k = cell_key(c[1], c[2])
    local i_l = (iron[k .. "L"] and "L" or "") .. (iron[k .. "R"] and "R" or "")
    local c_l = (cable_[k .. "L"] and "L" or "") .. (cable_[k .. "R"] and "R" or "")
    lu.assertTrue(#i_l == 1 and #c_l == 1 and i_l ~= c_l, k .. " iron " .. i_l .. " cable " .. c_l)
  end
  for _, c in ipairs(ends.give) do
    local k = cell_key(c[1], c[2])
    lu.assertNil(iron[k .. "L"] or iron[k .. "R"] or cable_[k .. "L"] or cable_[k .. "R"], "재료가 섞이는 결과 " .. k)
  end
end

TestBlock["test TC#154 재료 1종 생산 블록 하역 인서터는 거르지 않는다"] = function()
  local input = F.production({ target = 2000 })
  for _, e in ipairs(assert(block.generate(input)).blocks[1].entities) do
    if e.name == input.inserter then lu.assertNil(e.filter) end
  end
end

TestBlock["test TC#166 재료 1종 생산 블록은 북쪽·서쪽 하역 인서터의 재료가 넣는 인서터 칸마다 서로 다른 줄로 와 두 줄이 모두 찬다"] = function()
  local input = F.production({ target = 2000 })
  local entities = assert(block.generate(input)).blocks[1].entities
  local ends = inserter_ends(input, entities)
  local drops = { north = {}, west = {} }
  for _, e in ipairs(entities) do
    if e.name == input.inserter then
      local d = PICK[e.direction]
      local from = covering(entities, e.x + d[1], e.y + d[2])
      if from and from.name == input.rail then
        local list = e.y == 2 and drops.north or e.x == 2 and drops.west or nil
        lu.assertNotNil(list, "하역 인서터 자리 " .. e.x .. "," .. e.y)
        list[#list + 1] = { from = { e.x, e.y }, to = { e.x - d[1], e.y - d[2] } }
      end
    end
  end
  lu.assertTrue(#drops.north > 0 and #drops.west > 0)
  local north = lane_flow(input, entities, drops.north)
  local west = lane_flow(input, entities, drops.west)
  lu.assertTrue(#ends.take > 0)
  for _, c in ipairs(ends.take) do
    local k = cell_key(c[1], c[2])
    local n_l = (north[k .. "L"] and "L" or "") .. (north[k .. "R"] and "R" or "")
    local w_l = (west[k .. "L"] and "L" or "") .. (west[k .. "R"] and "R" or "")
    lu.assertEquals(#n_l, 1, "북쪽 재료 줄 " .. k .. " " .. n_l)
    lu.assertEquals(#w_l, 1, "서쪽 재료 줄 " .. k .. " " .. w_l)
    lu.assertNotEquals(n_l, w_l, "두 정거장이 같은 줄 " .. k)
  end
end

local function stops_of(entities)
  local out = {}
  for _, e in ipairs(entities) do
    if e.tags and e.tags.station then out[e.tags.station] = { e = e, limit = e.tags.limit } end
  end
  return out
end

TestBlock["test TC#162 재료 2종 생산 블록은 재료마다 그 재료 이름의 하역 정거장을 북쪽·서쪽에 둔다"] = function()
  local input = F.production({ target = 2000, recipe = circuit() })
  local stops = stops_of(assert(block.generate(input)).blocks[1].entities)
  local north, west = stops["하역 [item=iron-plate]"], stops["하역 [item=copper-cable]"]
  lu.assertNotNil(north)
  lu.assertNotNil(west)
  lu.assertNotNil(stops["적재"])
  lu.assertEquals({ north.e.y, north.e.direction, north.limit }, { 2, "east", 1 })
  lu.assertEquals({ west.e.x, west.e.direction, west.limit }, { 2, "north", 1 })
  local n = 0
  for _ in pairs(stops) do n = n + 1 end
  lu.assertEquals(n, 3)
  local filters = { north = {}, west = {} }
  for _, e in ipairs(assert(block.generate(input)).blocks[1].entities) do
    if e.name == input.inserter and e.y == 2 and e.x >= grid.CONST.C then filters.north[tostring(e.filter)] = true end
    if e.name == input.inserter and e.x == 2 then filters.west[tostring(e.filter)] = true end
  end
  lu.assertEquals(filters, { north = { ["iron-plate"] = true }, west = { ["copper-cable"] = true } })
end

TestBlock["test TC#162 재료 1종 생산 블록은 그 재료 이름의 하역 정거장을 북쪽·서쪽에 하나씩 둔다"] = function()
  local input = F.production({ target = 2000 })
  local got = {}
  for _, e in ipairs(assert(block.generate(input)).blocks[1].entities) do
    if e.tags and e.tags.station then
      local side = e.y == 2 and "north" or e.x == 2 and "west" or "other"
      got[#got + 1] = table.concat({ e.tags.station, side, e.direction, e.tags.limit }, " ")
    end
  end
  table.sort(got)
  lu.assertEquals(got, {
    "적재 other west 1",
    "하역 [item=iron-plate] north east 1",
    "하역 [item=iron-plate] west north 1",
  })
end

TestBlock["test TC#162 채굴 블록에는 서쪽 정거장 띠 건물이 없다"] = function()
  local input = F.mining({ target = 100000 })
  local L = input.pitch - grid.CONST.B
  for _, e in ipairs(assert(block.generate(input)).blocks[1].entities) do
    local in_west = e.x < grid.CONST.C and e.y >= grid.CONST.C and e.y < L - grid.CONST.C
    lu.assertFalse(in_west, e.name .. " at " .. e.x .. "," .. e.y)
  end
end

TestBlock["test TC#164 서쪽·동쪽 분기 본선 신호는 철도 생성이 그 세로 변에 두는 본선 신호와 이름·칸·방향이 같다"] = function()
  local input = F.production({ target = 2000, recipe = circuit() })
  local plan = assert(rails.generate({
    pitch = input.pitch, origin = { x = 0, y = 0 }, blocks = { { 0, 0 } }, blocked = {}, planet = "nauvis",
    elevated_unlocked = false, foundations_unlocked = false, support_range = 11, ramp_range = 9,
    station_length = 35, rail = "straight-rail", chain_signal = "rail-chain-signal", signal = input.signal,
    enabled = setmetatable({}, { __index = function() return true end }), unlocked_by = {},
  }))
  local main, east_main
  for _, sg in ipairs(plan.signals) do
    if sg.main and sg.edge == "v:0,0" and sg.track == 2 then main = sg end
    if sg.main and sg.edge == "v:1,0" and sg.track == 1 then east_main = sg end
  end
  lu.assertNotNil(main)
  lu.assertNotNil(east_main)
  local B = grid.CONST.B
  local L = input.pitch - B
  local function hits(one, want, side)
    local hit = 0
    for _, e in ipairs(assert(block.generate(one)).blocks[1].entities) do
      if e.name == one.signal and side(e) then
        local same = e.x + B + 0.5 == want.position.x and e.y + B + 0.5 == want.position.y
        if same and e.direction == want.direction then hit = hit + 1 end
      end
    end
    return hit
  end
  for _, one in ipairs({ input, F.production(), F.fluid({ recipe = F.explosives() }) }) do
    lu.assertEquals(hits(one, main, function(e) return e.x < 0 end), 1)
  end
  for _, recipe in ipairs({ F.explosives(), F.sulfuric_acid() }) do
    lu.assertEquals(hits(F.fluid({ recipe = recipe }), east_main, function(e) return e.x >= L end), 1)
  end
end

TestBlock["test TC#311 북쪽·남쪽 분기 본선 신호는 철도 생성이 그 가로 변에 두는 본선 신호와 이름·칸·방향이 같다"] = function()
  local input = F.production({ target = 2000, recipe = circuit() })
  local plan = assert(rails.generate({
    pitch = input.pitch, origin = { x = 0, y = 0 }, blocks = { { 0, 0 } }, blocked = {}, planet = "nauvis",
    elevated_unlocked = false, foundations_unlocked = false, support_range = 11, ramp_range = 9,
    station_length = 35, rail = "straight-rail", chain_signal = "rail-chain-signal", signal = input.signal,
    enabled = setmetatable({}, { __index = function() return true end }), unlocked_by = {},
  }))
  local north, south
  for _, sg in ipairs(plan.signals) do
    if sg.main and sg.edge == "h:0,0" and sg.track == 2 then north = sg end
    if sg.main and sg.edge == "h:0,1" and sg.track == 1 then south = sg end
  end
  lu.assertNotNil(north)
  lu.assertNotNil(south)
  local B = grid.CONST.B
  local L = input.pitch - B
  local function hits(one, want, side)
    local hit = 0
    for _, e in ipairs(assert(block.generate(one)).blocks[1].entities) do
      if e.name == one.signal and side(e) then
        local same = e.x + B + 0.5 == want.position.x and e.y + B + 0.5 == want.position.y
        if same and e.direction == want.direction then hit = hit + 1 end
      end
    end
    return hit
  end
  for _, one in ipairs({ input, F.production() }) do
    lu.assertEquals(hits(one, north, function(e) return e.y < 0 end), 1)
    lu.assertEquals(hits(one, south, function(e) return e.y >= L end), 1)
  end
end

TestBlock["test TC#314 필요한 블록 수가 1000 이면 블록 1000 개, 넘으면 블록 목록 없이 too_many_blocks 로 실패한다"] = function()
  for _, make in ipairs({ F.production, F.oil, F.power }) do
    local one = assert(block.generate(make()))
    local per = one.capacity
    if make == F.power then per = per / 1e6 end
    local plan = assert(block.generate(make({ target = per * 999.5 })))
    lu.assertEquals(plan.blocks_needed, 1000)
    lu.assertEquals(#plan.blocks, 1000)
    local _, err = block.generate(make({ target = per * 1000.5 }))
    lu.assertEquals(err, { code = "too_many_blocks", needed = 1001, max = 1000 })
    _, err = block.generate(make({ target = 1e12 }))
    lu.assertEquals(err.code, "too_many_blocks")
    lu.assertEquals(err.needed, math.ceil(1e12 / per - 1e-9))
  end
end

local TURN = { east = "north", north = "west", west = "south", south = "east" }

local function turned(e, L)
  local d = type(e.direction) == "number" and (e.direction + 12) % 16 or TURN[e.direction]
  return table.concat({ e.name, e.y, L - e.x - e.w, e.h, e.w, d }, " ")
end

local function assert_west_turned(input)
  local entities = assert(block.generate(input)).blocks[1].entities
  local L = input.pitch - grid.CONST.B
  local C = grid.CONST.C
  local kinds = {
    [input.rail] = true, [input.signal] = true, [input.stop] = true, [input.inserter] = true,
    ["curved-rail-a"] = true, ["half-diagonal-rail"] = true,
  }
  local want, got = {}, {}
  for _, e in ipairs(entities) do
    if kinds[e.name] then
      if e.y + e.h <= 3 and e.x >= C - 2 then want[#want + 1] = turned(e, L) end
      if e.x + e.w <= 3 and e.y >= 0 and e.y < L then
        got[#got + 1] = table.concat({ e.name, e.x, e.y, e.w, e.h, e.direction }, " ")
      end
    end
  end
  table.sort(want)
  table.sort(got)
  lu.assertTrue(#want > 10)
  lu.assertEquals(got, want)
  local used = {}
  for _, e in ipairs(entities) do
    for x = e.x, e.x + e.w - 1 do
      for y = e.y, e.y + e.h - 1 do
        local k = x .. "," .. y
        lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
        used[k] = e.name
      end
    end
  end
end

TestBlock["test TC#163 서쪽 정거장 띠는 북쪽 하역 띠를 (x, y) → (y, L − x) 로 돌린 자리·방향이고 건물 칸이 겹치지 않는다"] = function()
  for _, input in ipairs({ F.production({ target = 2000, recipe = circuit() }), F.production() }) do
    assert_west_turned(input)
  end
end

TestBlock["test TC#52 지원 행성이 아닌 표면에서는 unsupported_planet 으로 생성하지 않는다"] = function()
  for _, planet in ipairs({ "aquilo" }) do
    local plan, err = block.generate(F.production({ planet = planet }))
    lu.assertNil(plan)
    lu.assertEquals(err, { code = "unsupported_planet", planet = planet })
  end
  local no_planet = F.production()
  no_planet.planet = nil
  local plan, err = block.generate(no_planet)
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "unsupported_planet" })
end

TestBlock["test TC#143 재료나 결과 중 하나라도 상하는 레시피는 행성과 무관하게 spoils 로 생성하지 않는다"] = function()
  local spoiling_ingredient = F.gear()
  spoiling_ingredient.ingredients[1].spoils = true
  local spoiling_result = F.gear()
  spoiling_result.results[1].spoils = true
  for _, planet in ipairs({ "nauvis", "gleba" }) do
    for _, recipe in ipairs({ spoiling_ingredient, spoiling_result }) do
      local plan, err = block.generate(F.production({ planet = planet, recipe = recipe }))
      lu.assertNil(plan)
      lu.assertEquals(err, { code = "does_not_fit", reason = "spoils" })
    end
  end
end

TestBlock["test TC#144 글레바 표면에서 상하지 않는 레시피의 생산 블록과 채굴 블록이 생성된다"] = function()
  local plan, err = block.generate(F.production({ planet = "gleba" }))
  lu.assertNil(err)
  local same = assert(block.generate(F.production()))
  lu.assertEquals(plan.capacity, same.capacity)
  lu.assertEquals(#plan.blocks[1].entities, #same.blocks[1].entities)
  plan, err = block.generate(F.mining({ planet = "gleba" }))
  lu.assertNil(err)
  lu.assertTrue(plan.capacity > 0)
end

TestBlock["test TC#7 해금되지 않은 레시피의 블록은 해금 기술과 함께 locked 로 실패한다"] = function()
  local plan, err = block.generate(F.production({ enabled = {}, unlocked_by = { ["iron-gear-wheel"] = "automation" } }))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "locked", tech = "automation" })
end

TestBlock["test TC#9 생산·채굴 블록 모두 필요한 블록 수를 낸다"] = function()
  lu.assertEquals(assert(block.generate(F.production({ target = 1000 }))).blocks_needed, 3)
  lu.assertEquals(assert(block.generate(F.production({ target = 60 }))).blocks_needed, 1)
  lu.assertEquals(assert(block.generate(F.mining({ target = 120 }))).blocks_needed, 1)
end

TestBlock["test TC#54 정거장 선로와 화차 칸 인서터가 입력 차량 수·간격을 따른다"] = function()
  local plan = assert(block.generate(F.production({ cars = 4, car_gap = 8 })))
  local xs = grid.CONST.C + grid.CONST.S
  local rails_north, inserters_north = 0, {}
  for _, e in ipairs(plan.blocks[1].entities) do
    if e.name == "straight-rail" and e.y == 0 then rails_north = rails_north + 1 end
    if e.name == "inserter" and e.y == 2 then inserters_north[#inserters_north + 1] = e.x end
  end
  lu.assertEquals(rails_north, 16)
  table.sort(inserters_north)
  local want = {}
  for k = 1, 3 do
    for x = xs + (k - 1) * 8, xs + (k - 1) * 8 + 5 do want[#want + 1] = x end
  end
  lu.assertEquals(inserters_north, want)
end

TestBlock["test TC#70 차량 간격이 홀수여도 정거장 철도 건물이 2칸 격자에 놓이고 정거장은 정거장 선로 끝 레일 옆이며 화차 인서터가 정거장에 선 열차의 화차에 맞는다"] = function()
  local input = F.production({ cars = 5, car_gap = 7 })
  local plan = assert(block.generate(input))
  local last_rail, first_rail = {}, {}
  local stops = {}
  for _, e in ipairs(plan.blocks[1].entities) do
    if e.name == input.rail or e.name == input.stop then
      lu.assertEquals(e.x % 2, 0, e.name .. " x " .. e.x)
      lu.assertEquals(e.y % 2, 0, e.name .. " y " .. e.y)
    end
    if e.name == input.rail then
      last_rail[e.y] = math.max(last_rail[e.y] or e.x, e.x)
      first_rail[e.y] = math.min(first_rail[e.y] or e.x, e.x)
    end
    if e.name == input.stop and e.x >= grid.CONST.C then stops[#stops + 1] = e end
  end
  lu.assertEquals(#stops, 2)
  for _, s in ipairs(stops) do
    if s.direction == "east" then
      lu.assertEquals(s.x, last_rail[0])
    else
      local south = 0
      for y in pairs(first_rail) do south = math.max(south, y) end
      lu.assertEquals(s.x, first_rail[south])
    end
  end
  for _, t in ipairs(plan.blocks[1].tracks) do
    for _, p in ipairs({ t.a, t.b, t.inner }) do
      local along = p and (t.west and p.y or p.x)
      if p then lu.assertEquals(along % 2, 0, "track " .. p.x .. "," .. p.y) end
    end
  end
  local L = input.pitch - grid.CONST.B
  local starts = { [2] = {}, [L - 3] = {} }
  local seen = {}
  for _, e in ipairs(plan.blocks[1].entities) do
    if e.name == input.inserter and starts[e.y] then seen[e.y .. "," .. e.x] = true end
  end
  for y, list in pairs(starts) do
    for k in pairs(seen) do
      local ey, ex = k:match("^(-?%d+),(-?%d+)$")
      if tonumber(ey) == y and not seen[y .. "," .. (tonumber(ex) - 1)] then list[#list + 1] = tonumber(ex) end
    end
    table.sort(list)
  end
  lu.assertEquals(starts[2], { 29, 36, 43, 50 })
  lu.assertEquals(starts[L - 3], { 36, 43, 50, 57 })
end

TestBlock["test TC#55 피뢰침 후보 칸의 거리가 같으면 y·x 가 작은 칸을 고른다"] = function()
  local cands = { { 6, 5 }, { 4, 5 }, { 5, 6 }, { 5, 4 } }
  lu.assertEquals(block.nearest_tile(cands, 5.5, 5.5, 100), { 5, 4 })
  lu.assertEquals(block.nearest_tile({ { 6, 5 }, { 4, 5 } }, 5.5, 5.5, 100), { 4, 5 })
  lu.assertNil(block.nearest_tile({ { 40, 5 } }, 5.5, 5.5, 100))
end

TestBlock["test TC#56 채굴기가 닿는 자원 칸이 없으면 no_resource 로 실패한다"] = function()
  local plan, err = block.generate(F.mining({ resource = { name = "iron-ore", mining_time = 1, tiles = {} } }))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "no_resource" })
end

TestBlock["test TC#74 필요 블록이 셋 이상이면 가득 찬 블록은 한 번 만든 건물 목록을 함께 쓰고 마지막 블록만 따로 만든다"] = function()
  local plan = assert(block.generate(F.production({ target = 1500 })))
  lu.assertTrue(#plan.blocks >= 3)
  local n = #plan.blocks
  for i = 2, n - 1 do lu.assertTrue(rawequal(plan.blocks[1].entities, plan.blocks[i].entities), "block " .. i) end
  lu.assertFalse(rawequal(plan.blocks[1].entities, plan.blocks[n].entities))
  local machine = "assembling-machine-2"
  lu.assertTrue(count(plan.blocks[n].entities, machine) < count(plan.blocks[1].entities, machine))
end

local function rods_by_rule(input, entities, rows, col)
  local L = input.pitch - grid.CONST.B
  local C = grid.CONST.C
  local used, targets = {}, {}
  for _, e in ipairs(entities) do
    if e.name ~= input.rod.name then
      targets[#targets + 1] = e
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do used[x .. "," .. y] = true end
      end
    end
  end
  local range2 = input.rod.range ^ 2
  local rods = {}
  for _, e in ipairs(targets) do
    local ex, ey = center(e)
    local hit = false
    for _, r in ipairs(rods) do
      if (ex - r[1] - 0.5) ^ 2 + (ey - r[2] - 0.5) ^ 2 <= range2 then
        hit = true
        break
      end
    end
    if not hit then
      local best, best_d
      local cands = {}
      for _, y in ipairs(rows) do
        for x = C, L - C - 1 do cands[#cands + 1] = { x, y } end
      end
      if col then
        for y = C, L - C - 1 do cands[#cands + 1] = { col, y } end
      end
      for _, c in ipairs(cands) do
        local x, y = c[1], c[2]
        if not used[x .. "," .. y] then
          local d = (x + 0.5 - ex) ^ 2 + (y + 0.5 - ey) ^ 2
          local better = not best or d < best_d or (d == best_d and (y < best[2] or (y == best[2] and x < best[1])))
          if d <= range2 and better then best, best_d = { x, y }, d end
        end
      end
      if best then
        rods[#rods + 1] = best
        used[best[1] .. "," .. best[2]] = true
      end
    end
  end
  return rods
end

TestBlock["test TC#72 풀고라 생산 블록의 피뢰침 위치가 후보 칸 전수 비교로 규칙을 적용한 위치와 같다"] = function()
  local cases = {
    { F.production({ planet = "fulgora", target = 1000 }), 5 },
    { F.production({ planet = "fulgora", target = 1000, recipe = circuit() }), 5 },
    { F.fluid({ planet = "fulgora" }), 5 },
  }
  for _, c in ipairs(cases) do
    local input = c[1]
    local plan = assert(block.generate(input))
    local L = input.pitch - grid.CONST.B
    local unit = 2 * input.machine.w + 7 + 1
    local pairs_n = math.floor((L - 2 * grid.CONST.C - 1) / unit)
    local rows = { 5, L - 6 }
    for k = 0, pairs_n do rows[#rows + 1] = grid.CONST.C + k * unit end
    for _, b in ipairs(plan.blocks) do
      local got = {}
      for _, e in ipairs(b.entities) do
        if e.name == input.rod.name then got[#got + 1] = { e.x, e.y } end
      end
      lu.assertTrue(#got > 0)
      lu.assertEquals(got, rods_by_rule(input, b.entities, rows, c[2]))
    end
  end
end

local function with_locked(names, overrides)
  local enabled, by = {}, {}
  for _, n in ipairs(names) do
    enabled[n] = false
    by[n] = "tech-" .. n
  end
  local o = overrides or {}
  o.enabled = setmetatable(enabled, { __index = function() return true end })
  o.unlocked_by = by
  return o
end

TestBlock["test TC#73 미해금 건물이 있으면 블록 생성이 레시피·선로·정거장·신호·피뢰침 순으로 처음 걸린 해금 기술과 함께 거부된다"] = function()
  local cases = {
    { F.production(with_locked({ "iron-gear-wheel", "straight-rail" })), "tech-iron-gear-wheel" },
    { F.production(with_locked({ "straight-rail", "train-stop" })), "tech-straight-rail" },
    { F.production(with_locked({ "train-stop", "rail-signal" })), "tech-train-stop" },
    { F.production(with_locked({ "rail-signal", "lightning-rod" }, { planet = "fulgora" })), "tech-rail-signal" },
    { F.production(with_locked({ "lightning-rod" }, { planet = "fulgora" })), "tech-lightning-rod" },
    { F.mining(with_locked({ "train-stop" })), "tech-train-stop" },
    { F.fluid(with_locked({ "lightning-rod", "pump" }, { planet = "fulgora" })), "tech-lightning-rod" },
    { F.fluid(with_locked({ "pump", "underground-belt" })), "tech-pump" },
  }
  for i, c in ipairs(cases) do
    local plan, err = block.generate(c[1])
    lu.assertNil(plan, "case " .. i)
    lu.assertEquals(err, { code = "locked", tech = c[2] }, "case " .. i)
  end
  lu.assertNotNil(block.generate(F.production(with_locked({ "lightning-rod" }))))
end

TestBlock["test TC#231 기계·벨트·분배기·인서터·전주 중 미해금이 있으면 레시피 다음 선로 앞 순서로 그 해금 기술과 함께 거부된다"] = function()
  local cases = {
    { F.production(with_locked({ "iron-gear-wheel", "assembling-machine-2" })), "tech-iron-gear-wheel" },
    { F.production(with_locked({ "assembling-machine-2", "transport-belt" })), "tech-assembling-machine-2" },
    { F.production(with_locked({ "transport-belt", "splitter" })), "tech-transport-belt" },
    { F.production(with_locked({ "splitter", "inserter" })), "tech-splitter" },
    { F.production(with_locked({ "inserter", "small-electric-pole" })), "tech-inserter" },
    { F.production(with_locked({ "small-electric-pole", "straight-rail" })), "tech-small-electric-pole" },
    { F.mining(with_locked({ "electric-mining-drill", "transport-belt" })), "tech-electric-mining-drill" },
    { F.mining(with_locked({ "inserter", "small-electric-pole" })), "tech-inserter" },
    { F.mining(with_locked({ "small-electric-pole", "train-stop" })), "tech-small-electric-pole" },
  }
  for i, c in ipairs(cases) do
    local plan, err = block.generate(c[1])
    lu.assertNil(plan, "case " .. i)
    lu.assertEquals(err, { code = "locked", tech = c[2] }, "case " .. i)
    lu.assertEquals(block.unlock_error(c[1]), err, "case " .. i)
  end
  lu.assertNil(block.unlock_error(F.mining()))
  lu.assertNil(block.unlock_error(F.production()))
end

TestBlock["test TC#116 정거장마다 양 끝 분기 S자 조각과 분기점 신호 3개가 정해진 칸에 진행 방향 반대 방향 값으로 들어가고 다른 건물과 겹치지 않는다"] = function()
  local plan = assert(block.generate(F.production()))
  local got = {}
  local L = F.production().pitch - grid.CONST.B
  for _, e in ipairs(plan.blocks[1].entities) do
    if BAND[e.name] then
      local west = e.x + e.w <= 3 and e.y >= 0 and e.y < L
      if not west then got[#got + 1] = { e.name, e.x, e.y, e.w, e.h, e.direction } end
      lu.assertTrue(e.band, e.name)
    else
      lu.assertNil(e.band, e.name)
    end
  end
  table.sort(got, function(a, b)
    if a[1] ~= b[1] then return a[1] < b[1] end
    if a[3] ~= b[3] then return a[3] < b[3] end
    return a[2] < b[2]
  end)
  lu.assertEquals(got, {
    { "curved-rail-a", 15, -4, 2, 2, 6 },
    { "curved-rail-a", 75, -4, 2, 2, 12 },
    { "curved-rail-a", 25, 0, 2, 2, 14 },
    { "curved-rail-a", 65, 0, 2, 2, 4 },
    { "curved-rail-a", 25, 88, 2, 2, 12 },
    { "curved-rail-a", 65, 88, 2, 2, 6 },
    { "curved-rail-a", 15, 92, 2, 2, 4 },
    { "curved-rail-a", 75, 92, 2, 2, 14 },
    { "half-diagonal-rail", 20, -2, 2, 2, 6 },
    { "half-diagonal-rail", 70, -2, 2, 2, 4 },
    { "half-diagonal-rail", 20, 90, 2, 2, 4 },
    { "half-diagonal-rail", 70, 90, 2, 2, 6 },
    { "rail-signal", 23, -2, 1, 1, 12 },
    { "rail-signal", 68, 1, 1, 1, 11 },
    { "rail-signal", 27, 2, 1, 1, 12 },
    { "rail-signal", 64, 87, 1, 1, 4 },
    { "rail-signal", 23, 88, 1, 1, 3 },
    { "rail-signal", 68, 91, 1, 1, 4 },
  })
  local used = {}
  for _, e in ipairs(plan.blocks[1].entities) do
    for x = e.x, e.x + e.w - 1 do
      for y = e.y, e.y + e.h - 1 do
        local k = x .. "," .. y
        lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
        used[k] = e.name
      end
    end
  end
end

TestBlock["test TC#117 신호가 해금되지 않았으면 정거장 블록 생성이 신호를 해금하는 기술과 함께 거부된다"] = function()
  for _, input in ipairs({ F.production(with_locked({ "rail-signal" })), F.mining(with_locked({ "rail-signal" })) }) do
    local plan, err = block.generate(input)
    lu.assertNil(plan)
    lu.assertEquals(err, { code = "locked", tech = "tech-rail-signal" })
  end
end

local function cable()
  return {
    name = "copper-cable", energy = 0.5,
    ingredients = { { type = "item", name = "copper-plate", amount = 1 } },
    results = { { type = "item", name = "copper-cable", amount = 2 } },
  }
end

local function fast_turbo(overrides)
  local input = F.production({
    machine = { name = "assembling-machine-3", w = 3, speed = 1.25, base_productivity = 0 },
    belt = { name = "turbo-transport-belt", speed = 0.125 },
    inserter = "bulk-inserter", inserter_rotation = 0.04, inserter_hand = 1,
  })
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

TestBlock["test TC#140 인서터 한도는 기계 수 × 기계 하나의 넣기·빼기 한도이고 가장 작은 제약이 용량이다"] = function()
  local plan = assert(block.generate(fast_turbo()))
  local machines = plan.limits.machine / plan.per_machine
  lu.assertAlmostEquals(plan.limits.inserter, machines * 2.73 / 2 * 60, 1e-6)
  local l = plan.limits
  lu.assertEquals(plan.capacity, math.min(l.machine, l.output, l.input, l.inserter))

  plan = assert(block.generate(fast_turbo({ recipe = cable() })))
  machines = plan.limits.machine / plan.per_machine
  lu.assertAlmostEquals(plan.limits.inserter, machines * 2.5 * 60, 1e-6)

  plan = assert(block.generate(fast_turbo({ pitch = 60 })))
  l = plan.limits
  lu.assertTrue(l.inserter < math.min(l.machine, l.input))
  lu.assertAlmostEquals(l.output, l.inserter, 1e-6)
  lu.assertAlmostEquals(plan.capacity, l.inserter, 1e-6)
end

TestBlock["test TC#140 손 크기가 크면 측정 표의 값을, 표보다 크면 마지막 값을 쓴다"] = function()
  local plan = assert(block.generate(fast_turbo({ inserter_hand = 4 })))
  local machines = plan.limits.machine / plan.per_machine
  lu.assertAlmostEquals(plan.limits.inserter, machines * math.min(10 / 2, 8.67) * 60, 1e-6)
  plan = assert(block.generate(fast_turbo({ inserter_hand = 20, recipe = cable() })))
  lu.assertAlmostEquals(plan.limits.inserter, machines * math.min(19.73 * 2, 18.37) * 60, 1e-6)
  plan = assert(block.generate(fast_turbo({ inserter = "inserter", inserter_rotation = 0.014, inserter_hand = 2 })))
  lu.assertAlmostEquals(plan.limits.inserter, machines * 1.87 / 2 * 60, 1e-6)
end

TestBlock["test TC#140 느린 벨트에서는 벨트 줄 처리량이 넣기·빼기를 막는다"] = function()
  local slow = { name = "slow-belt", speed = 0.02 }
  local plan = assert(block.generate(fast_turbo({ belt = slow, inserter_hand = 12, recipe = cable() })))
  local machines = plan.limits.machine / plan.per_machine
  lu.assertAlmostEquals(plan.limits.inserter, machines * 4.8 * 60, 1e-6)
  local yellow = { name = "transport-belt", speed = 0.03125 }
  plan = assert(block.generate(fast_turbo({ belt = yellow, inserter_hand = 12, inserter_belt_stack = true })))
  machines = plan.limits.machine / plan.per_machine
  lu.assertAlmostEquals(plan.limits.inserter, machines * 15 / 2 * 60, 1e-6)
end

TestBlock["test TC#142 놓기 처리량은 결과 벨트 속도의 놓기 표를 쓴다"] = function()
  local cases = {
    { 0.03125, 6.8 }, { 0.0625, 10.77 }, { 0.125, 15 }, { 0.1, 13.37 },
  }
  for _, c in ipairs(cases) do
    local belt = { name = "belt-" .. c[1], speed = c[1] }
    local plan = assert(block.generate(fast_turbo({ belt = belt, inserter_hand = 10, recipe = cable(), pitch = 60 })))
    local machines = plan.limits.machine / plan.per_machine
    local lane = c[1] * 240
    lu.assertAlmostEquals(plan.limits.inserter, machines * math.min(c[2], lane) * 60, 1e-6, "belt " .. c[1])
  end
  local slow = { name = "slow-belt", speed = 0.02 }
  local plan = assert(block.generate(fast_turbo({
    belt = slow, inserter = "inserter", inserter_rotation = 0.014, inserter_hand = 4, recipe = cable(), pitch = 60,
  })))
  local machines = plan.limits.machine / plan.per_machine
  lu.assertAlmostEquals(plan.limits.inserter, machines * 2.8 * 60, 1e-6)
end

TestBlock["test TC#140 표에 없는 회전 속도는 인서터 한도가 없고, 쌓아 놓는 인서터는 놓기 한도가 없다"] = function()
  local plan = assert(block.generate(fast_turbo({ inserter_rotation = 0.02 })))
  lu.assertNil(plan.limits.inserter)
  plan = assert(block.generate(F.production()))
  lu.assertNil(plan.limits.inserter)
  plan = assert(block.generate(fast_turbo({ recipe = cable(), inserter_hand = 5, inserter_belt_stack = true })))
  local machines = plan.limits.machine / plan.per_machine
  lu.assertAlmostEquals(plan.limits.inserter, machines * 10 * 2 * 60, 1e-6)
end

local function slow_chem()
  local m = F.chem()
  m.speed = 0.1
  return F.fluid({ machine = m, target = 900 })
end

local function fluid_frame(input)
  local L, C = input.pitch - grid.CONST.B, grid.CONST.C
  local w = input.machine.w
  return L, C, w, 2 * w + 7
end

TestBlock["test TC#178 유체 모서리 판정은 한 변 3칸이고 북향 입력 유체 연결이 (−1, −1)·(1, −1) 북향에 모두 있는 기계만 참이다"] = function()
  local function m(w, list) return { name = "m", w = w, fluid_inputs = list } end
  local NW, NE = { x = -1, y = -1, dir = 0 }, { x = 1, y = -1, dir = 0 }
  lu.assertTrue(block.fluid_corners(F.chem()))
  lu.assertTrue(block.fluid_corners(m(3, { NE, { x = 0, y = 1, dir = 8 }, NW })))
  lu.assertFalse(block.fluid_corners(F.am2()))
  lu.assertFalse(block.fluid_corners(m(5, { NW, NE })))
  lu.assertFalse(block.fluid_corners(m(3, { NW })))
  lu.assertFalse(block.fluid_corners(m(3, { { x = 0, y = -1, dir = 0 } })))
  lu.assertFalse(block.fluid_corners(m(3, { NW, { x = 1, y = -1, dir = 4 } })))
end

TestBlock["test TC#168 지원하는 유체 레시피 모양과 맞는 유체 모서리 기계만 블록을 만들고 그 밖의 유체 모양은 fluid 로 실패한다"] = function()
  lu.assertNotNil(block.generate(F.fluid()))
  lu.assertNotNil(block.generate(F.fluid({ recipe = F.solid_fuel() })))
  local function recipe(ings, res)
    local list = {}
    for _, i in ipairs(ings) do list[#list + 1] = { type = i[1], name = i[2], amount = 1 } end
    local out = {}
    for _, r in ipairs(res) do out[#out + 1] = { type = r[1], name = r[2], amount = 1 } end
    return { name = "plastic-bar", energy = 1, ingredients = list, results = out }
  end
  local gas, coal, a, b = { "fluid", "petroleum-gas" }, { "item", "coal" }, { "item", "a" }, { "item", "b" }
  local x = { "fluid", "x" }
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ gas }, { x }) })))
  local water = { "fluid", "water" }
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ water, gas }, { a }) })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ water, gas }, { x }) })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ coal, b, gas }, { a }) })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ gas }, { a }), machine = F.foundry() })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ coal, b, gas }, { x }) })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ a, b }, { x }), machine = F.foundry() })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ a }, { x }), machine = F.foundry() })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ a, b }, { x }) })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ coal, b, gas }, { x }), machine = F.foundry() })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ coal, b, gas }, { x }), machine = F.refinery() })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ a }, { x }) })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ coal, gas }, { a }), machine = F.foundry() })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ coal, gas, water }, { a }), machine = F.foundry() })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ coal, b, gas }, { a }), machine = F.foundry() })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ coal, gas }, { a }), machine = F.am3() })))
  lu.assertNotNil(block.generate(F.fluid({ recipe = recipe({ coal, b, gas }, { a }), machine = F.am3() })))
  local narrow = { name = "narrow", w = 3, speed = 1, fluid_inputs = { { x = 0, y = -1, dir = 0 } } }
  local one_x = F.foundry()
  one_x.fluid_inputs = { { x = -1, y = 2, dir = 8 } }
  local no_out = F.chem()
  no_out.fluid_outputs = { { x = 0, y = 1, dir = 8 } }
  local cases = {
    F.fluid({ recipe = recipe({ gas }, { x, a }) }),
    F.fluid({ recipe = recipe({ water, gas }, { a, b }) }),
    F.fluid({ recipe = recipe({ water, gas }, { x, a }) }),
    F.fluid({ recipe = recipe({ water, gas }, { x }), machine = no_out }),
    F.fluid({ recipe = recipe({ gas }, { a, x }) }),
    F.fluid({ recipe = recipe({ gas }, { x }), machine = no_out }),
    F.fluid({ recipe = recipe({ coal, gas }, { x }) }),
    F.fluid({ recipe = recipe({ coal, gas }, { a, x }) }),
    F.fluid({ recipe = recipe({ coal, gas, { "fluid", "water" } }, { a }) }),
    F.fluid({ recipe = recipe({ gas }, { a, b }) }),
    F.fluid({ recipe = recipe({ coal, b, gas }, { x }), machine = no_out }),
    F.fluid({ recipe = recipe({ coal, b, gas }, { x, a }) }),
    F.fluid({ recipe = recipe({ coal, b, gas }, { a }), machine = F.am2() }),
    F.fluid({ machine = F.am2() }),
    F.fluid({ recipe = recipe({ coal, gas, water }, { a }), machine = narrow }),
    F.fluid({ recipe = recipe({ coal, gas }, { x }), machine = narrow }),
    F.fluid({ recipe = recipe({ coal, gas }, { a, b }), machine = narrow }),
    F.fluid({ recipe = recipe({ coal, gas }, { a }), machine = one_x }),
    F.fluid({ recipe = recipe({ coal, b, gas }, { a }), machine = one_x }),
    F.fluid({ recipe = recipe({ coal, gas, water }, { x }), machine = F.foundry() }),
    F.fluid({ recipe = recipe({ coal, gas, water }, { a }), machine = one_x }),
    F.fluid({ recipe = recipe({ coal, gas }, { a, b }), machine = F.foundry() }),
    F.fluid({ recipe = recipe({ gas, coal }, { x, a }), machine = F.foundry() }),
    F.fluid({ recipe = recipe({ coal, gas }, { x }), machine = F.foundry() }),
    F.fluid({ recipe = recipe({ gas }, { x }), machine = F.foundry() }),
    F.fluid({ recipe = recipe({ water, gas }, { a }), machine = F.foundry() }),
    F.fluid({ recipe = recipe({ a }, { x }), machine = F.am2() }),
    F.fluid({ recipe = recipe({ a, b, coal }, { x }), machine = F.foundry() }),
    F.fluid({ recipe = recipe({ a, b }, { x, a }), machine = F.foundry() }),
  }
  for i, input in ipairs(cases) do
    local plan, err = block.generate(input)
    lu.assertNil(plan, "case " .. i)
    lu.assertEquals(err, { code = "does_not_fit", reason = "fluid" }, "case " .. i)
  end
  local spoiling = recipe({ coal, gas }, { x })
  spoiling.ingredients[1].spoils = true
  local _, err = block.generate(F.fluid({ recipe = spoiling }))
  lu.assertEquals(err, { code = "does_not_fit", reason = "spoils" })
end

TestBlock["test TC#170 유체 생산 블록 위쪽 기계는 남향, 아래쪽 기계는 북향이고 x = C + 2 부터 열당 floor((W − 1) ÷ w) 대다"] = function()
  local input = slow_chem()
  local L, C, w, unit = fluid_frame(input)
  local per_row = math.floor((L - 2 * C - 3) / w)
  local rows = {}
  for _, e in ipairs(assert(block.generate(input)).blocks[1].entities) do
    if e.name == input.machine.name then
      local r = (e.y - C) % unit
      lu.assertTrue(r == 2 or r == 5 + w, "machine row " .. e.y)
      lu.assertEquals(e.direction, r == 2 and "south" or "north", "machine at " .. e.x .. "," .. e.y)
      lu.assertEquals((e.x - (C + 2)) % w, 0, "machine x " .. e.x)
      lu.assertTrue(e.x >= C + 2 and e.x + w <= L - C - 1, "machine x " .. e.x)
      rows[e.y] = (rows[e.y] or 0) + 1
    end
  end
  lu.assertEquals(rows[C + 2], per_row)
  lu.assertEquals(rows[C + 5 + w], per_row)
  lu.assertTrue(rows[C + unit + 2] > 0)
end

local FSTEP = { north = { 0, -1 }, south = { 0, 1 }, east = { 1, 0 }, west = { -1, 0 } }
local OPPOSITE = { north = "south", south = "north", east = "west", west = "east" }

-- 연결점 목록: { 칸, 이웃 칸 } → 두 건물이 서로를 가리키는 연결점이 있으면 이어진다.
local function fluid_ports(input, e)
  local out = {}
  local function port(x, y, d)
    local s = FSTEP[d]
    out[#out + 1] = { x, y, x + s[1], y + s[2] }
  end
  if e.name == input.pipe then
    for d in pairs(FSTEP) do port(e.x, e.y, d) end
  elseif e.name == input.pipe_to_ground.name then
    port(e.x, e.y, e.direction)
  elseif e.name == input.pump.name and (e.direction == "south" or e.direction == "north") and e.y <= 2 then
    port(e.x, e.y + e.h - 1, "south")
  elseif e.name == input.pump.name and e.direction == "south" then
    port(e.x, e.y, "north")
  elseif e.name == input.pump.name and e.direction == "west" then
    port(e.x, e.y, "west")
  elseif e.name == input.pump.name then
    lu.assertEquals(e.direction, "east")
    port(e.x + e.w - 1, e.y, "east")
  elseif e.name == input.machine.name and not block.fluid_corners(input.machine) then
    local cx, cy = e.x + (e.w - 1) / 2, e.y + (e.h - 1) / 2
    local turn = e.direction == "south" and -1 or 1
    local side = { [0] = "north", [8] = "south" }
    for _, list in ipairs({ input.machine.fluid_inputs, input.machine.fluid_outputs }) do
      for _, c in ipairs(list or {}) do
        local d = side[(c.dir + (turn == -1 and 8 or 0)) % 16]
        port(cx + turn * c.x, cy + turn * c.y, d)
      end
    end
  elseif e.name == input.machine.name then
    local south = e.direction == "south"
    local by = south and e.y + e.h - 1 or e.y
    port(e.x, by, south and "south" or "north")
    port(e.x + e.w - 1, by, south and "south" or "north")
    local oy = south and e.y or e.y + e.h - 1
    port(e.x, oy, south and "north" or "south")
    port(e.x + e.w - 1, oy, south and "north" or "south")
  end
  return out
end

-- split 이면 기계 입력 모서리를 유체 상자별 노드(f1: 북향 기준 왼쪽, f2: 오른쪽)로 나눈다.
local function fluid_network(input, entities, split)
  local nodes, at = {}, {}
  for _, e in ipairs(entities) do
    local ports = fluid_ports(input, e)
    local groups = { { side = "in", ports = ports } }
    if e.name == input.machine.name and not block.fluid_corners(input.machine) then
      local n = #(input.machine.fluid_inputs or {})
      local ins, outs = {}, {}
      for i, pt in ipairs(ports) do
        if i <= n then ins[#ins + 1] = pt else outs[#outs + 1] = pt end
      end
      groups = { { side = "in", ports = ins }, { side = "out", ports = outs } }
      if split then
        groups = { { side = "out", ports = outs } }
        for i = 1, n do groups[#groups + 1] = { side = "f" .. i, ports = { ins[i] } } end
      end
    elseif e.name == input.machine.name then
      groups = { { side = "in", ports = { ports[1], ports[2] } }, { side = "out", ports = { ports[3], ports[4] } } }
      if split then
        local left, right = ports[1], ports[2]
        if e.direction == "south" then left, right = right, left end
        groups = { { side = "f1", ports = { left } }, { side = "f2", ports = { right } }, groups[2] }
      end
    end
    for _, g in ipairs(groups) do
      if #g.ports > 0 then
        nodes[#nodes + 1] = { e = e, side = g.side, ports = g.ports, links = {} }
        for _, p in ipairs(g.ports) do at[cell_key(p[1], p[2]) .. ">" .. cell_key(p[3], p[4])] = #nodes end
      end
    end
  end
  for _, n in ipairs(nodes) do
    for _, p in ipairs(n.ports) do
      local j = at[cell_key(p[3], p[4]) .. ">" .. cell_key(p[1], p[2])]
      if j then n.links[#n.links + 1] = j end
    end
    if n.e.name == input.pipe_to_ground.name then
      local back = FSTEP[OPPOSITE[n.e.direction]]
      for k = 1, input.pipe_to_ground.max + 1 do
        local c = covering(entities, n.e.x + back[1] * k, n.e.y + back[2] * k)
        if c and c.name == input.pipe_to_ground.name then
          if c.direction == OPPOSITE[n.e.direction] then
            lu.assertTrue(k <= input.pipe_to_ground.max, "지하 배관 거리 " .. k)
            for j, m in ipairs(nodes) do if m.e == c then n.links[#n.links + 1] = j end end
          end
          break
        end
      end
    end
  end
  return nodes
end

local function assert_fluid_rows(input, entities, no_solid)
  local L, C, w, unit = fluid_frame(input)
  local by_row = {}
  for _, e in ipairs(entities) do
    if e.name == input.machine.name then
      local in_y = e.direction == "south" and e.y + w or e.y - 1
      by_row[in_y] = by_row[in_y] or {}
      table.insert(by_row[in_y], e.x)
    end
  end
  local n = 0
  for y, xs in pairs(by_row) do
    table.sort(xs)
    local ptg = covering(entities, C - 1, y)
    lu.assertEquals(ptg and { ptg.name, ptg.direction }, { input.pipe_to_ground.name, "west" }, "row " .. y)
    for j = 1, #xs, 2 do
      local x0 = xs[j]
      local feed = no_solid and "none" or input.inserter
      local want = { feed, input.pipe_to_ground.name .. " east", input.pipe }
      if xs[j + 1] then
        want[#want + 1] = input.pipe
        want[#want + 1] = input.pipe_to_ground.name .. " west"
        want[#want + 1] = feed
      end
      local got = {}
      for i = 1, #want do
        local e = covering(entities, x0 + i - 1, y)
        local name = e and e.name or "none"
        if e and e.name == input.pipe_to_ground.name then name = name .. " " .. e.direction end
        got[i] = name
      end
      lu.assertEquals(got, want, "row " .. y .. " pair x " .. x0)
      n = n + 1
    end
  end
  lu.assertTrue(n > 0)
  return L, C, unit
end

local function assert_one_fluid_network(input, entities)
    local nodes = fluid_network(input, entities)
    local start
    for i, n in ipairs(nodes) do if n.e.name == input.pump.name then start = start or i end end
    lu.assertNotNil(start)
    local seen, stack = { [start] = true }, { start }
    while #stack > 0 do
      local i = table.remove(stack)
      for _, j in ipairs(nodes[i].links) do
        if not seen[j] then seen[j] = true; stack[#stack + 1] = j end
      end
    end
    local machines, pumps = 0, 0
    for i, n in ipairs(nodes) do
      if n.side == "in" and (n.e.name == input.machine.name or n.e.name == input.pump.name) then
        lu.assertTrue(seen[i], n.e.name .. " at " .. n.e.x .. "," .. n.e.y .. " is not on the pipe network")
        if n.e.name == input.machine.name then machines = machines + 1 else pumps = pumps + 1 end
      end
    end
    lu.assertTrue(machines > 0 and pumps > 0)
end

TestBlock["test TC#169 유체 생산 블록 넣는 인서터 행은 기계 쌍마다 인서터·지하 배관·배관 무늬이고 모든 기계 입력 모서리가 모든 펌프와 한 배관망이다"] = function()
  for _, input in ipairs({ F.fluid(), slow_chem() }) do
    local entities = assert(block.generate(input)).blocks[1].entities
    assert_fluid_rows(input, entities)
    assert_one_fluid_network(input, entities)
  end
end

TestBlock["test TC#182 고체 재료가 없는 유체 생산 블록은 북쪽 하역·재료 간선·넣는 인서터·재료 벨트가 없고 배관망·전주망이 하나다"] = function()
  local inputs = {
    F.fluid({ recipe = F.solid_fuel() }),
    F.fluid({ recipe = F.solid_fuel(), target = 200 }),
    F.fluid({ recipe = F.solid_fuel(), planet = "fulgora" }),
  }
  for _, input in ipairs(inputs) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local stops = {}
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then stops[#stops + 1] = e.tags.station end
      if e.y < grid.CONST.D and e.x >= C and e.x < L - C then
        lu.assertEquals(e.name, input.rod.name, e.name .. " in north band at " .. e.x .. "," .. e.y)
      end
      lu.assertNotEquals(e.name, input.splitter)
      lu.assertNotEquals(e.name, input.underground.name)
      if e.name == input.belt.name then lu.assertNotEquals(e.x, C, "material trunk at y " .. e.y) end
    end
    table.sort(stops)
    lu.assertEquals(stops, { "적재", "하역 [fluid=petroleum-gas]" })
    for _, e in ipairs(entities) do
      if e.name == input.machine.name and e.direction == "south" then
        local material_y = e.y + w + 1
        for x = e.x, e.x + w - 1 do
          local c = covering(entities, x, material_y)
          lu.assertNil(c, "material row " .. x .. "," .. material_y .. " " .. tostring(c and c.name))
        end
      end
    end
    assert_fluid_rows(input, entities, true)
    assert_one_fluid_network(input, entities)
    assert_inside_frame(input)
    assert_powered(input)
  end
end

TestBlock["test TC#183 고체 재료가 없는 유체 생산 블록 용량에는 재료 간선 제약이 없고 인서터 한도는 빼는 인서터 놓기 처리량이다"] = function()
  local input = F.fluid({ recipe = F.solid_fuel(), inserter_rotation = 0.04, inserter_hand = 1 })
  local L, C, w = fluid_frame(input)
  local plan = assert(block.generate(input))
  local machines = 4 * 2 * math.floor((L - 2 * C - 3) / w)
  lu.assertEquals(plan.limits.machine, machines * 30)
  lu.assertNil(plan.limits.input)
  lu.assertAlmostEquals(plan.limits.inserter, machines * 2.5 * 60, 1e-6)
  lu.assertEquals(plan.limits.fluid, 12 * 1200 * 60 * 1 / 20)
  lu.assertEquals(plan.capacity, math.min(machines * 30, plan.limits.output, plan.limits.inserter, plan.limits.fluid))
  local stacked = F.fluid({
    recipe = F.solid_fuel(), inserter_rotation = 0.04, inserter_hand = 1, inserter_belt_stack = true,
  })
  lu.assertEquals(assert(block.generate(stacked)).limits.inserter, math.huge)
end

TestBlock["test TC#184 고체 재료가 없는 유체 생산 블록은 지하 벨트를 해금 검사하지 않고 펌프·배관·지하 배관은 검사한다"] = function()
  lu.assertNotNil(block.generate(F.fluid(with_locked({ "underground-belt" }, { recipe = F.solid_fuel() }))))
  local cases = {
    { { "pump" }, "tech-pump" },
    { { "pipe" }, "tech-pipe" },
    { { "pipe-to-ground" }, "tech-pipe-to-ground" },
  }
  for i, c in ipairs(cases) do
    local plan, err = block.generate(F.fluid(with_locked(c[1], { recipe = F.solid_fuel() })))
    lu.assertNil(plan, "case " .. i)
    lu.assertEquals(err, { code = "locked", tech = c[2] }, "case " .. i)
  end
end

-- 지하 벨트 입구는 같은 방향의 가장 가까운 출구로 건너뛰고, 분배기는 두 칸 모두 향한 쪽으로 넘긴다.
local function fluid_belt_flow(input, entities, starts)
  local ug = input.underground.name
  local at = {}
  for _, e in ipairs(entities) do
    if e.name == input.belt.name or e.name == input.splitter or e.name == ug then
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do at[cell_key(x, y)] = { e = e, x = x, y = y } end
      end
    end
  end
  local seen, queue = {}, {}
  local function push(k) if at[k] and not seen[k] then seen[k] = true; queue[#queue + 1] = at[k] end end
  for _, c in ipairs(starts) do push(cell_key(c[1], c[2])) end
  local i = 1
  while queue[i] do
    local c = queue[i]
    i = i + 1
    local d = FSTEP[c.e.direction]
    if c.e.name == ug and c.e.type == "input" then
      for k = 1, input.underground.max + 1 do
        local o = at[cell_key(c.x + d[1] * k, c.y + d[2] * k)]
        if o and o.e.name == ug and o.e.direction == c.e.direction and o.e.type == "output" then
          lu.assertTrue(k <= input.underground.max, "지하 벨트 거리 " .. k)
          push(cell_key(o.x, o.y))
          break
        end
      end
    elseif c.e.name == input.splitter then
      for x = c.e.x, c.e.x + c.e.w - 1 do
        for y = c.e.y, c.e.y + c.e.h - 1 do push(cell_key(x + d[1], y + d[2])) end
      end
    else
      push(cell_key(c.x + d[1], c.y + d[2]))
    end
  end
  return seen
end

TestBlock["test TC#171 유체 생산 블록 재료 벨트 행은 집는 칸만 벨트이고 쌍 가운데는 지하 벨트·전주 2개이며 모든 넣는 인서터에 재료가 온다"] = function()
  for _, input in ipairs({ F.fluid(), slow_chem() }) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local _, C, w = fluid_frame(input)
    local takes = {}
    for _, e in ipairs(entities) do
      if e.name == input.machine.name and e.direction == "south" then
        local my = e.y + w + 1
        takes[my] = takes[my] or {}
        table.insert(takes[my], e.x)
      end
    end
    for y, xs in pairs(takes) do
      table.sort(xs)
      for j = 1, #xs, 2 do
        local x0 = xs[j]
        local function at(dx)
          local e = covering(entities, x0 + dx, y)
          if not e then return "none" end
          if e.name == input.underground.name then return e.type .. " " .. e.direction end
          return e.name
        end
        if xs[j + 1] then
          lu.assertEquals({ at(0), at(1), at(2), at(3), at(4), at(5) }, {
            input.belt.name, "input east", input.pole.name, input.pole.name, "output east", input.belt.name,
          }, "row " .. y .. " pair x " .. x0)
        else
          lu.assertEquals(at(0), input.belt.name)
        end
      end
      lu.assertEquals(covering(entities, C + 1, y).name, input.belt.name)
    end
    local ends = inserter_ends(input, entities)
    lu.assertTrue(#ends.take > 0 and #ends.give > 0 and #ends.unload > 0 and #ends.load > 0)
    local from_unload = fluid_belt_flow(input, entities, ends.unload)
    assert_reaches(from_unload, ends.take, "재료가 닿지 않는 넣는 인서터")
    assert_misses(from_unload, ends.give, "재료가 섞이는 결과 벨트")
    assert_misses(from_unload, ends.load, "재료가 섞이는 적재 벨트")
    assert_reaches(fluid_belt_flow(input, entities, ends.give), ends.load, "결과가 닿지 않는 적재 인서터")
    assert_powered(input)
  end
  assert_powered(F.fluid({ planet = "fulgora" }))
end

TestBlock["test TC#172 유체 생산 블록은 북쪽 고체 하역 정거장과 서쪽 유체 하역 정거장을 두고 서쪽 띠에는 화차 칸마다 펌프 3개가 있다"] = function()
  lu.assertEquals(station.name("unload", "petroleum-gas", "fluid"), "하역 [fluid=petroleum-gas]")
  for _, input in ipairs({ F.fluid(), F.fluid({ planet = "fulgora" }) }) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C = fluid_frame(input)
    local got = {}
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then
        local side = e.y == 2 and "north" or e.x == 2 and "west" or "other"
        got[#got + 1] = table.concat({ e.tags.station, side, e.direction, e.tags.limit }, " ")
      end
    end
    table.sort(got)
    lu.assertEquals(got, {
      "적재 other west 1",
      "하역 [fluid=petroleum-gas] west north 1",
      "하역 [item=coal] north east 1",
    })
    local north = {}
    for _, e in ipairs(entities) do
      if e.name == input.inserter and e.y == 2 and e.x >= C then north[#north + 1] = e.x end
      local unload_kind = e.name == input.inserter or e.name == input.belt.name
      local west = e.x + e.w <= 4 and e.y >= C and e.y < L - C
      lu.assertFalse(west and unload_kind, e.name .. " in west band at " .. e.x .. "," .. e.y)
    end
    table.sort(north)
    local want = {}
    for i = 1, #north, 6 do
      local a = L - 1 - (north[i] + 5)
      for _, dy in ipairs({ 1, 3, 6 }) do want[#want + 1] = a + dy end
    end
    table.sort(want)
    local pumps = {}
    for _, e in ipairs(entities) do
      if e.name == input.pump.name then
        lu.assertEquals({ e.x, e.w, e.h, e.direction }, { 2, 2, 1, "east" })
        pumps[#pumps + 1] = e.y
      end
    end
    table.sort(pumps)
    lu.assertEquals(pumps, want)
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
  assert_inside_frame(F.fluid())
  assert_inside_frame(F.fluid({ planet = "fulgora" }))
end

TestBlock["test TC#173 유체 생산 블록 용량은 고체 한 줄 간선·유체 펌프·고체만 센 인서터 한도로 제한된다"] = function()
  local input = F.fluid({ inserter_rotation = 0.04, inserter_hand = 1 })
  local L, C, w = fluid_frame(input)
  local plan = assert(block.generate(input))
  local machines = 4 * 2 * math.floor((L - 2 * C - 3) / w)
  lu.assertEquals(plan.limits.machine, machines * 120)
  lu.assertEquals(plan.limits.input, 900 / 2 * 2 / 1)
  lu.assertAlmostEquals(plan.limits.inserter, machines * math.min(2.5, 2.73 * 2 / 1) * 60, 1e-6)
  lu.assertEquals(plan.limits.fluid, 12 * 1200 * 60 * 2 / 20)
  plan = assert(block.generate(F.fluid({ pump = { name = "pump", speed = 1 } })))
  lu.assertEquals(plan.limits.fluid, 12 * 60 * 2 / 20)
  lu.assertEquals(plan.capacity, 72)
  lu.assertNil(assert(block.generate(F.production())).limits.fluid)
end

TestBlock["test TC#175 유체 생산 블록은 펌프·배관·지하 배관·지하 벨트 순으로 처음 미해금 건물과 함께 거부되고 고체 블록은 검사하지 않는다"] = function()
  local cases = {
    { { "rail-signal", "pump" }, "tech-rail-signal" },
    { { "pump", "pipe" }, "tech-pump" },
    { { "pipe", "pipe-to-ground" }, "tech-pipe" },
    { { "pipe-to-ground", "underground-belt" }, "tech-pipe-to-ground" },
    { { "underground-belt" }, "tech-underground-belt" },
  }
  for i, c in ipairs(cases) do
    local plan, err = block.generate(F.fluid(with_locked(c[1])))
    lu.assertNil(plan, "case " .. i)
    lu.assertEquals(err, { code = "locked", tech = c[2] }, "case " .. i)
  end
  local plan, err = block.generate(F.fluid(with_locked({ "lightning-rod", "pump" }, { planet = "fulgora" })))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "locked", tech = "tech-lightning-rod" })
  lu.assertNotNil(block.generate(F.production(with_locked({ "pump", "pipe", "pipe-to-ground", "underground-belt" }))))
end

TestBlock["test TC#179 유체 재료 레시피는 유체 모서리 기계 중 가장 빠른 것을, 없으면 전체 중 가장 빠른 것을 고른다"] = function()
  local cryo = { name = "cryogenic-plant", w = 5, speed = 2, fluid_inputs = {} }
  local chem = F.chem()
  local am3 = { name = "assembling-machine-3", w = 3, speed = 1.25, fluid_inputs = { { x = 0, y = -1, dir = 0 } } }
  local fast_chem = F.chem()
  fast_chem.name, fast_chem.speed = "b-chem", 1
  lu.assertEquals(block.choose_machine({ cryo, chem }, F.plastic()).name, "chemical-plant")
  lu.assertEquals(block.choose_machine({ fast_chem, cryo, chem }, F.plastic()).name, "b-chem")
  lu.assertEquals(block.choose_machine({ am3, cryo }, F.plastic()).name, "assembling-machine-3")
  lu.assertEquals(block.choose_machine({ am3, cryo }, F.sulfuric_acid()).name, "cryogenic-plant")
  lu.assertEquals(block.choose_machine({ chem, am3 }, F.gear()).name, "assembling-machine-3")
  lu.assertNil(block.choose_machine({}, F.plastic()))
end

TestBlock["test TC#210 유체 모서리 후보가 없으면 유체 재료 1종 → 고체 레시피는 유체 변 후보 중 가장 빠른 기계를 고른다"] = function()
  local side_cryo = { name = "cryogenic-plant", w = 5, speed = 2, fluid_inputs = { { x = 0, y = 2, dir = 8 } } }
  local am2 = { name = "assembling-machine-2", w = 3, speed = 0.75, fluid_inputs = { { x = 0, y = -1, dir = 0 } } }
  local am3 = { name = "assembling-machine-3", w = 3, speed = 1.25, fluid_inputs = { { x = 0, y = -1, dir = 0 } } }
  local fast = { name = "fast", w = 3, speed = 9, fluid_inputs = { { x = 0, y = 0, dir = 0 } } }
  lu.assertEquals(block.choose_machine({ am2, am3, F.foundry() }, F.casting_iron()).name, "foundry")
  lu.assertEquals(block.choose_machine({ am2, fast }, F.casting_iron()).name, "assembling-machine-2")
  lu.assertEquals(block.choose_machine({ side_cryo, F.chem() }, F.solid_fuel()).name, "chemical-plant")
  lu.assertEquals(block.choose_machine({ am2, fast }, F.plastic()).name, "assembling-machine-2")
  local em = { name = "electromagnetic-plant", w = 4, speed = 2, fluid_inputs = { { x = -1.5, y = 0.5, dir = 12 } } }
  lu.assertEquals(block.choose_machine({ am3, em }, F.electric_engine()).name, "assembling-machine-3")
  lu.assertEquals(block.choose_machine({ am2, am3, F.foundry() }, F.electric_engine()).name, "foundry")
  lu.assertEquals(block.choose_machine({ fast }, F.casting_iron()).name, "fast")
end

local function fluid_reach(nodes, start)
  local seen, stack = { [start] = true }, { start }
  while #stack > 0 do
    local i = table.remove(stack)
    for _, j in ipairs(nodes[i].links) do
      if not seen[j] then seen[j] = true; stack[#stack + 1] = j end
    end
  end
  return seen
end

local function out_rows(input, entities)
  local w = input.machine.w
  local by_row = {}
  for _, e in ipairs(entities) do
    if e.name == input.machine.name then
      local y = e.direction == "south" and e.y - 1 or e.y + w
      by_row[y] = by_row[y] or {}
      table.insert(by_row[y], e.x)
    end
  end
  return by_row
end

TestBlock["test TC#188 유체 결과 블록 빼는 인서터 행은 전주·지하 배관·배관 무늬로 결과 간선 열에 닿고 출력 배관망이 남쪽 펌프와 하나다"] = function()
  local inputs = {
    F.fluid({ recipe = F.lubricant(), target = 20000 }),
    F.fluid({ recipe = F.lubricant(), target = 3000 }),
    F.fluid({ recipe = F.lubricant(), target = 20000, planet = "fulgora" }),
    F.fluid({ recipe = F.lubricant(), target = 200000, pitch = 104 }),
  }
  for _, input in ipairs(inputs) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local per_row = math.floor((L - 2 * C - 4) / w)
    for y, xs in pairs(out_rows(input, entities)) do
      lu.assertTrue(#xs <= per_row, "out row " .. y .. " has " .. #xs)
      if input.target == 200000 then lu.assertEquals(#xs, per_row, "out row " .. y) end
    end
    for _, e in ipairs(entities) do
      for _, bad in ipairs({ input.inserter, input.belt.name, input.splitter, input.underground.name }) do
        lu.assertNotEquals(e.name, bad, e.name .. " at " .. e.x .. "," .. e.y)
      end
    end
    assert_fluid_rows(input, entities, true)
    local ptg, pipe, pole = input.pipe_to_ground.name, input.pipe, input.pole.name
    for y, xs in pairs(out_rows(input, entities)) do
      table.sort(xs)
      local function name_at(x)
        local e = covering(entities, x, y)
        if not e then return "none" end
        if e.name == ptg then return ptg .. " " .. e.direction end
        return e.name
      end
      local tail
      for j = 1, #xs, 2 do
        local x0 = xs[j]
        local want = { pole, ptg .. " east", pipe }
        if xs[j + 1] then
          for _, n in ipairs({ pipe, ptg .. " west", pole }) do want[#want + 1] = n end
        end
        local got = {}
        for i = 1, #want do got[i] = name_at(x0 + i - 1) end
        lu.assertEquals(got, want, "out row " .. y .. " pair x " .. x0)
        tail = xs[j + 1] and x0 + 6 or x0 + 3
        if xs[j + 1] then
          local want_end = j + 1 == #xs and ptg .. " east" or pole
          lu.assertEquals(name_at(x0 + 6), want_end, "out row " .. y .. " x " .. (x0 + 6))
        end
      end
      local from = name_at(tail) == ptg .. " east" and tail + 1 or tail
      for x = from, L - C - 1 do lu.assertEquals(name_at(x), pipe, "out row " .. y .. " x " .. x) end
      for x = C - 1, xs[1] - 1 do lu.assertNotEquals(name_at(x):sub(1, #ptg), ptg, "west of out row " .. y) end
    end
    local nodes = fluid_network(input, entities)
    local south, west
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name then
        if n.e.direction == "south" then south = south or i else west = west or i end
      end
    end
    lu.assertNotNil(south)
    lu.assertNotNil(west)
    local out, inn = fluid_reach(nodes, south), fluid_reach(nodes, west)
    for i, n in ipairs(nodes) do
      local at = n.e.name .. " " .. tostring(n.side) .. " at " .. n.e.x .. "," .. n.e.y
      lu.assertFalse(out[i] and inn[i] or false, at .. " joins input and output")
      local want_out = n.side == "out" or (n.e.name == input.pump.name and n.e.direction == "south")
      if n.e.name == input.machine.name or n.e.name == input.pump.name then
        lu.assertTrue(want_out and out[i] or (not want_out and inn[i]) or false, at)
      end
    end
    assert_powered(input)
    assert_inside_frame(input)
  end
end

TestBlock["test TC#189 유체 결과 블록 남쪽 정거장은 유체 적재이고 화차 칸마다 펌프 3개가 남향으로 있다"] = function()
  local inputs = { F.fluid({ recipe = F.lubricant() }), F.fluid({ recipe = F.lubricant(), planet = "fulgora" }) }
  for _, input in ipairs(inputs) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L = fluid_frame(input)
    local stops = {}
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then stops[#stops + 1] = e.tags.station .. " " .. e.tags.limit end
    end
    table.sort(stops)
    lu.assertEquals(stops, { "유체 적재 1", "하역 [fluid=heavy-oil] 1" })
    local south = {}
    for _, e in ipairs(entities) do
      if e.name == input.pump.name and e.direction == "south" then
        lu.assertEquals({ e.y, e.w, e.h }, { L - 4, 1, 2 })
        south[#south + 1] = e.x
      end
    end
    table.sort(south)
    local want = {}
    for _, a in ipairs({ 36, 43, 50, 57 }) do
      for _, dx in ipairs({ 1, 3, 6 }) do want[#want + 1] = a + dx end
    end
    lu.assertEquals(south, want)
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
end

TestBlock["test TC#190 유체 결과 블록 결과 제약은 남쪽 펌프 처리량이고 인서터 한도가 없으며 펌프·배관·지하 배관을 해금 검사한다"] = function()
  local input = F.fluid({ recipe = F.lubricant() })
  local plan = assert(block.generate(input))
  lu.assertEquals(plan.limits.output, 12 * 1200 * 60)
  lu.assertNil(plan.limits.inserter)
  lu.assertNil(plan.limits.input)
  lu.assertNotNil(block.generate(F.fluid(with_locked({ "underground-belt" }, { recipe = F.lubricant() }))))
  local locks = { { "pump", "tech-pump" }, { "pipe", "tech-pipe" }, { "pipe-to-ground", "tech-pipe-to-ground" } }
  for _, c in ipairs(locks) do
    local _, err = block.generate(F.fluid(with_locked({ c[1] }, { recipe = F.lubricant() })))
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end

TestBlock["test TC#192 유체 결과 판정은 유체 모서리 기계이고 북향 출력 유체 연결이 (−1, 1)·(1, 1) 남향에 모두 있는 기계만 참이다"] = function()
  local NW, NE = { x = -1, y = -1, dir = 0 }, { x = 1, y = -1, dir = 0 }
  local SW, SE = { x = -1, y = 1, dir = 8 }, { x = 1, y = 1, dir = 8 }
  local function m(w, ins, outs) return { name = "m", w = w, fluid_inputs = ins, fluid_outputs = outs } end
  lu.assertTrue(block.fluid_out_corners(F.chem()))
  lu.assertTrue(block.fluid_out_corners(m(3, { NW, NE }, { SE, { x = 0, y = -1, dir = 0 }, SW })))
  lu.assertFalse(block.fluid_out_corners(m(3, { NW, NE }, { SW })))
  lu.assertFalse(block.fluid_out_corners(m(3, { NW, NE }, { SW, { x = 1, y = 1, dir = 4 } })))
  lu.assertFalse(block.fluid_out_corners(m(3, { NW, NE }, {})))
  lu.assertFalse(block.fluid_out_corners(m(3, { NW }, { SW, SE })))
  lu.assertFalse(block.fluid_out_corners(m(5, { NW, NE }, { SW, SE })))
end

local function two_fluid_machines(input, entities)
  local top, bottom = {}, {}
  for _, e in ipairs(entities) do
    if e.name == input.machine.name then
      if e.direction == "south" then top[#top + 1] = e else bottom[#bottom + 1] = e end
    end
  end
  return top, bottom
end

TestBlock["test TC#193 두 유체 블록은 위쪽 기계를 4칸 간격, 아래쪽 기계를 2칸 밀어 두고 고체 재료 쪽 건물이 없다"] = function()
  local inputs = {
    F.fluid({ recipe = F.sulfur(), target = 100000, belt = { name = "turbo-transport-belt", speed = 2 } }),
    F.fluid({ recipe = F.sulfur(), target = 700 }),
    F.fluid({ recipe = F.sulfur(), target = 100000, planet = "fulgora" }),
  }
  for _, input in ipairs(inputs) do
    local plan = assert(block.generate(input))
    local entities = plan.blocks[1].entities
    local L, C, w = fluid_frame(input)
    local per_row = math.floor((L - 2 * C - 4) / 4)
    local top, bottom = two_fluid_machines(input, entities)
    lu.assertTrue(#top > 0)
    lu.assertTrue(#bottom <= #top)
    local rows = {}
    for _, list in ipairs({ top, bottom }) do
      for _, e in ipairs(list) do
        rows[e.y] = rows[e.y] or {}
        table.insert(rows[e.y], e.x)
      end
    end
    for y, xs in pairs(rows) do
      table.sort(xs)
      lu.assertTrue(#xs <= per_row, "row " .. y)
      local south = covering(entities, xs[1], y).direction == "south"
      for i, x in ipairs(xs) do lu.assertEquals(x, C + 2 + 4 * (i - 1) + (south and 0 or 2), "row " .. y) end
      if not south then
        local above = covering(entities, xs[1] - 2, y - w - 3)
        lu.assertNotNil(above, "bottom row " .. y .. " has a top row")
      end
    end
    if input.belt.speed == 2 then
      for _, xs in pairs(rows) do lu.assertEquals(#xs, per_row) end
    end
    for _, e in ipairs(entities) do
      lu.assertNotEquals(e.name, input.splitter)
      lu.assertNotEquals(e.name, input.underground.name)
      if e.name == input.inserter and e.y < L - 6 then
        lu.assertTrue(e.y > 4, "north band inserter at " .. e.x .. "," .. e.y)
        local m = covering(entities, e.x, e.direction == "south" and e.y + 1 or e.y - 1)
        lu.assertTrue(m and m.name == input.machine.name, "inserter " .. e.x .. "," .. e.y .. " picks from a machine")
      end
    end
    local belts = 0
    for _, e in ipairs(entities) do if e.name == input.belt.name and e.x == L - C - 1 then belts = belts + 1 end end
    lu.assertTrue(belts > 0, "result trunk")
    assert_powered(input)
    assert_inside_frame(input)
  end
end

TestBlock["test TC#194 두 유체 블록은 첫째 유체 모서리가 서쪽 펌프와, 둘째 유체 모서리가 북쪽 펌프와 한 망이고 두 망은 다르다"] = function()
  for _, input in ipairs({
    F.fluid({ recipe = F.sulfur(), target = 100000 }),
    F.fluid({ recipe = F.sulfur(), target = 700 }),
    F.fluid({ recipe = F.sulfur(), target = 30000, planet = "fulgora" }),
  }) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local nodes = fluid_network(input, entities, true)
    local north, west
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name then
        if n.e.direction == "south" then north = north or i else west = west or i end
      end
    end
    lu.assertNotNil(north)
    lu.assertNotNil(west)
    local a, b = fluid_reach(nodes, west), fluid_reach(nodes, north)
    local machines = 0
    for i, n in ipairs(nodes) do
      local at = n.e.name .. " " .. tostring(n.side) .. " at " .. n.e.x .. "," .. n.e.y
      lu.assertFalse(a[i] and b[i] or false, at .. " joins both fluids")
      if n.side == "f1" then lu.assertTrue(a[i] or false, at); machines = machines + 1 end
      if n.side == "f2" then lu.assertTrue(b[i] or false, at) end
      if n.e.name == input.pump.name then
        lu.assertTrue((n.e.direction == "south" and b[i]) or (n.e.direction ~= "south" and a[i]) or false, at)
      end
    end
    lu.assertTrue(machines > 0)
  end
end

TestBlock["test TC#195 두 유체 블록은 서쪽에 첫째 유체, 북쪽에 둘째 유체 하역 정거장을 두고 북쪽 펌프는 화차 칸마다 a − 1·a + 2·a + 4 다"] = function()
  for _, input in ipairs({ F.fluid({ recipe = F.sulfur() }), F.fluid({ recipe = F.sulfur(), planet = "fulgora" }) }) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local stops = {}
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then stops[#stops + 1] = e.tags.station .. " " .. e.tags.limit end
    end
    table.sort(stops)
    lu.assertEquals(stops, { "적재 1", "하역 [fluid=petroleum-gas] 1", "하역 [fluid=water] 1" })
    local north = {}
    for _, e in ipairs(entities) do
      if e.name == input.pump.name and e.direction == "south" then
        lu.assertEquals({ e.y, e.w, e.h }, { 2, 1, 2 })
        north[#north + 1] = e.x
      end
    end
    table.sort(north)
    local want = {}
    for _, a in ipairs({ 29, 36, 43, 50 }) do
      for _, dx in ipairs({ -1, 2, 4 }) do want[#want + 1] = a + dx end
    end
    lu.assertEquals(north, want)
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
end

TestBlock["test TC#196 두 유체 블록 용량의 유체 제약은 두 유체 중 작은 값이고 펌프·배관·지하 배관을 해금 검사한다"] = function()
  local recipe = F.sulfur()
  recipe.ingredients[2].amount = 60
  local plan = assert(block.generate(F.fluid({ recipe = recipe })))
  lu.assertEquals(plan.limits.fluid, 12 * 1200 * 60 * 2 / 60)
  lu.assertNil(plan.limits.input)
  local slow = F.fluid({ recipe = F.sulfur(), inserter_rotation = 0.04, inserter_hand = 1 })
  local L, C = fluid_frame(slow)
  local machines = 4 * 2 * math.floor((L - 2 * C - 4) / 4)
  lu.assertAlmostEquals(assert(block.generate(slow)).limits.inserter, machines * 2.5 * 60, 1e-6)
  lu.assertNotNil(block.generate(F.fluid(with_locked({ "underground-belt" }, { recipe = F.sulfur() }))))
  local locks = { { "pump", "tech-pump" }, { "pipe", "tech-pipe" }, { "pipe-to-ground", "tech-pipe-to-ground" } }
  for _, c in ipairs(locks) do
    local _, err = block.generate(F.fluid(with_locked({ c[1] }, { recipe = F.sulfur() })))
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end

local function cracking_inputs()
  return {
    F.fluid({ recipe = F.cracking(), target = 100000 }),
    F.fluid({ recipe = F.cracking(), target = 20000 }),
    F.fluid({ recipe = F.cracking(), target = 700 }),
    F.fluid({ recipe = F.cracking(), target = 100000, planet = "fulgora" }),
    F.fluid({ recipe = F.cracking(), target = 100000, pitch = 102 }),
  }
end

TestBlock["test TC#198 두 유체 결과 블록은 두 유체 블록 배치에 열당 floor((W − 3) ÷ 4) 대이고 빼는 행이 결과 간선 열까지 배관이며 인서터·벨트가 없다"] = function()
  for _, input in ipairs(cracking_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local per_row = math.floor((L - 2 * C - 2 - 3) / 4)
    local top, bottom = two_fluid_machines(input, entities)
    lu.assertTrue(#top > 0)
    lu.assertTrue(#bottom <= #top)
    local rows = {}
    for _, list in ipairs({ top, bottom }) do
      for _, e in ipairs(list) do
        rows[e.y] = rows[e.y] or {}
        table.insert(rows[e.y], e.x)
      end
    end
    for y, xs in pairs(rows) do
      table.sort(xs)
      lu.assertTrue(#xs <= per_row, "row " .. y)
      if input.target == 100000 then lu.assertEquals(#xs, per_row, "row " .. y) end
      local south = covering(entities, xs[1], y).direction == "south"
      for i, x in ipairs(xs) do lu.assertEquals(x, C + 2 + 4 * (i - 1) + (south and 0 or 2), "row " .. y) end
      local out_y = south and y - 1 or y + w
      for x = C + 2, L - C - 1 do
        local e = covering(entities, x, out_y)
        lu.assertEquals(e and e.name, input.pipe, "out row " .. out_y .. " x " .. x)
      end
    end
    for _, e in ipairs(entities) do
      for _, bad in ipairs({ input.inserter, input.belt.name, input.splitter, input.underground.name }) do
        lu.assertNotEquals(e.name, bad, e.name .. " at " .. e.x .. "," .. e.y)
      end
    end
    assert_powered(input)
    assert_inside_frame(input)
  end
end

TestBlock["test TC#199 두 유체 결과 블록은 첫째 유체 모서리가 서쪽 펌프, 둘째 유체 모서리가 북쪽 펌프, 출력 모서리가 남쪽 펌프와 한 망이고 세 망은 다르다"] = function()
  for _, input in ipairs(cracking_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local nodes = fluid_network(input, entities, true)
    local north, west, south
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name then
        if n.e.direction ~= "south" then west = west or i
        elseif n.e.y <= 2 then north = north or i
        else south = south or i end
      end
    end
    lu.assertNotNil(north)
    lu.assertNotNil(west)
    lu.assertNotNil(south)
    local a, b, o = fluid_reach(nodes, west), fluid_reach(nodes, north), fluid_reach(nodes, south)
    local machines = 0
    for i, n in ipairs(nodes) do
      local at = n.e.name .. " " .. tostring(n.side) .. " at " .. n.e.x .. "," .. n.e.y
      local hits = (a[i] and 1 or 0) + (b[i] and 1 or 0) + (o[i] and 1 or 0)
      lu.assertTrue(hits <= 1, at .. " joins two networks")
      if n.side == "f1" then lu.assertTrue(a[i] or false, at); machines = machines + 1 end
      if n.side == "f2" then lu.assertTrue(b[i] or false, at) end
      if n.side == "out" then lu.assertTrue(o[i] or false, at) end
      if n.e.name == input.pump.name then lu.assertEquals(hits, 1, at) end
    end
    lu.assertTrue(machines > 0)
  end
end

TestBlock["test TC#200 두 유체 결과 블록은 서쪽·북쪽 유체 하역과 남쪽 유체 적재 정거장을 두고 결과 제약은 남쪽 펌프 처리량, 유체 제약은 두 유체 중 작은 값이다"] = function()
  local both = { F.fluid({ recipe = F.cracking() }), F.fluid({ recipe = F.cracking(), planet = "fulgora" }) }
  for _, input in ipairs(both) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L = fluid_frame(input)
    local stops = {}
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then stops[#stops + 1] = e.tags.station .. " " .. e.tags.limit end
    end
    table.sort(stops)
    lu.assertEquals(stops, { "유체 적재 1", "하역 [fluid=heavy-oil] 1", "하역 [fluid=water] 1" })
    local south = 0
    for _, e in ipairs(entities) do
      if e.name == input.pump.name and e.direction == "south" and e.y == L - 4 then south = south + 1 end
    end
    lu.assertEquals(south, 12)
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
  local plan = assert(block.generate(F.fluid({ recipe = F.cracking() })))
  local pump_rate = 12 * 1200 * 60
  lu.assertEquals(plan.limits.output, pump_rate)
  lu.assertNil(plan.limits.inserter)
  lu.assertNil(plan.limits.input)
  lu.assertEquals(plan.limits.fluid, pump_rate * 30 / 40)
  lu.assertNotNil(block.generate(F.fluid(with_locked({ "underground-belt" }, { recipe = F.cracking() }))))
  local locks = { { "pump", "tech-pump" }, { "pipe", "tech-pipe" }, { "pipe-to-ground", "tech-pipe-to-ground" } }
  for _, c in ipairs(locks) do
    local _, err = block.generate(F.fluid(with_locked({ c[1] }, { recipe = F.cracking() })))
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end

-- 동쪽 공급 행: 서쪽 끝 지하 배관이 없고 행 끝이 x = L − C 동향 지하 배관과 이어진다.
local function assert_fluid_rows_east(input, entities)
  local L, C, w = fluid_frame(input)
  local ptg = input.pipe_to_ground.name
  local rows = {}
  for _, e in ipairs(entities) do
    if e.name == input.machine.name then
      local in_y = e.direction == "south" and e.y + w or e.y - 1
      rows[in_y] = true
    end
  end
  local n = 0
  for y in pairs(rows) do
    local west = covering(entities, C - 1, y)
    lu.assertNil(west and west.name == ptg and west or nil, "row " .. y .. " has a west pipe-to-ground")
    local east = covering(entities, L - C, y)
    lu.assertEquals(east and { east.name, east.direction }, { ptg, "east" }, "row " .. y)
    local col = covering(entities, L - C + 1, y)
    lu.assertEquals(col and col.name, input.pipe, "row " .. y)
    n = n + 1
  end
  lu.assertTrue(n > 0)
end

local function explosives_inputs()
  return {
    F.fluid({ recipe = F.explosives(), target = 100000, belt = { name = "turbo-transport-belt", speed = 2 } }),
    F.fluid({ recipe = F.explosives(), target = 300 }),
    F.fluid({ recipe = F.explosives(), target = 1300, belt = { name = "turbo-transport-belt", speed = 0.5 } }),
    F.fluid({
      recipe = F.explosives(), target = 100000, planet = "fulgora", belt = { name = "turbo-transport-belt", speed = 2 },
    }),
  }
end

TestBlock["test TC#202 동쪽 정거장 띠는 남쪽 적재 띠를 (x, y) → (y, L − x) 로 돌린 자리이고 펌프는 서향이며 분기 끝점은 안쪽 선로 위다"] = function()
  for _, planet in ipairs({ "nauvis", "fulgora" }) do
    local south_src = assert(block.generate(F.fluid({ recipe = F.lubricant(), planet = planet }))).blocks[1].entities
    local input = F.fluid({ recipe = F.explosives(), planet = planet })
    local entities = assert(block.generate(input)).blocks[1].entities
    local L = input.pitch - grid.CONST.B
    local C = grid.CONST.C
    local kinds = {
      [input.rail] = true, [input.signal] = true, [input.stop] = true, [input.pump.name] = true,
      ["curved-rail-a"] = true, ["half-diagonal-rail"] = true,
    }
    local want, got = {}, {}
    for _, e in ipairs(south_src) do
      if kinds[e.name] and e.y >= L - 4 and e.x >= C - 2 then
        local t = turned(e, L)
        if e.name == input.pump.name then t = t:gsub(" east$", " west") end
        want[#want + 1] = t
      end
    end
    for _, e in ipairs(entities) do
      if kinds[e.name] and e.x >= L - 4 then
        got[#got + 1] = table.concat({ e.name, e.x, e.y, e.w, e.h, e.direction }, " ")
      end
    end
    table.sort(want)
    table.sort(got)
    lu.assertTrue(#want > 20)
    lu.assertEquals(got, want)
    local outer = {}
    for _, t in ipairs(assert(block.generate(input)).blocks[1].tracks) do
      if t.branch and t.east then outer[#outer + 1] = t.outer.x end
    end
    lu.assertEquals(outer, { L + 3, L + 3 })
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
end

TestBlock["test TC#203 동쪽 유체 블록은 유체 생산 블록 배치이고 서쪽 끝 지하 배관 없이 모든 기계 입력 모서리가 동쪽 펌프와 한 망이다"] = function()
  for _, input in ipairs(explosives_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local per_row = math.floor((L - 2 * C - 2 - 1) / w)
    local rows = {}
    for _, e in ipairs(entities) do
      if e.name == input.machine.name then
        rows[e.y] = rows[e.y] or {}
        table.insert(rows[e.y], e.x)
      end
    end
    local full = 0
    for y, xs in pairs(rows) do
      table.sort(xs)
      lu.assertTrue(#xs <= per_row, "row " .. y)
      for i, x in ipairs(xs) do lu.assertEquals(x, C + 2 + w * (i - 1), "row " .. y) end
      if #xs == per_row then full = full + 1 end
    end
    if input.target == 100000 then lu.assertTrue(full > 0) end
    assert_fluid_rows_east(input, entities)
    local nodes = fluid_network(input, entities)
    local east
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name and n.e.direction == "west" then east = east or i end
    end
    lu.assertNotNil(east)
    local reach = fluid_reach(nodes, east)
    local machines = 0
    for i, n in ipairs(nodes) do
      if n.e.name == input.machine.name and n.side == "in" then
        lu.assertTrue(reach[i] or false, "machine at " .. n.e.x .. "," .. n.e.y)
        machines = machines + 1
      end
      if n.e.name == input.pump.name then
        lu.assertEquals(n.e.direction, "west")
        lu.assertTrue(reach[i] or false, "pump at " .. n.e.x .. "," .. n.e.y)
      end
    end
    lu.assertTrue(machines > 0)
    assert_powered(input)
    assert_inside_frame(input, true)
  end
end

TestBlock["test TC#204 동쪽 유체 블록은 고체 재료마다 북쪽·서쪽, 유체는 동쪽 하역 정거장을 두고 재료 한도는 고체마다 P ÷ 2, 유체 제약은 유체 생산 블록과 같다"] = function()
  local both = { F.fluid({ recipe = F.explosives() }), F.fluid({ recipe = F.explosives(), planet = "fulgora" }) }
  for _, input in ipairs(both) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C = fluid_frame(input)
    local stops = {}
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then
        local side = e.x >= L - 6 and "east" or e.x < C and "west" or e.y < C and "north" or "south"
        stops[#stops + 1] = side .. " " .. e.tags.station .. " " .. e.tags.limit
      end
    end
    table.sort(stops)
    lu.assertEquals(stops, {
      "east 하역 [fluid=water] 1", "north 하역 [item=coal] 1", "south 적재 1", "west 하역 [item=sulfur] 1",
    })
    local filters = { north = {}, west = {} }
    for _, e in ipairs(entities) do
      if e.name == input.inserter and e.y == 2 and e.x >= C then filters.north[tostring(e.filter)] = true end
      if e.name == input.inserter and e.x == 2 and e.y >= C then filters.west[tostring(e.filter)] = true end
    end
    lu.assertEquals(filters, { north = { coal = true }, west = { sulfur = true } })
  end
  local input = F.fluid({ recipe = F.explosives() })
  local plan = assert(block.generate(input))
  local P = input.belt.speed * 480 * 60
  lu.assertEquals(plan.limits.input, P / 2 * 2 / 1)
  lu.assertEquals(plan.limits.fluid, 12 * 1200 * 60 * 2 / 10)
  local per = 2 / 2.5 * 60
  lu.assertEquals(plan.limits.output, 2 * math.floor(P / 2 / per) * per)
  local locks = {
    { "pump", "tech-pump" }, { "pipe", "tech-pipe" }, { "pipe-to-ground", "tech-pipe-to-ground" },
    { "underground-belt", "tech-underground-belt" },
  }
  for _, c in ipairs(locks) do
    local _, err = block.generate(F.fluid(with_locked({ c[1] }, { recipe = F.explosives() })))
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end

local TURBO = { name = "turbo-transport-belt", speed = 0.5 }

local function acid_inputs()
  return {
    F.fluid({ recipe = F.sulfuric_acid(), target = 100000, belt = TURBO }),
    F.fluid({ recipe = F.sulfuric_acid(), target = 300 }),
    F.fluid({ recipe = F.sulfuric_acid(), target = 100000, belt = TURBO, planet = "fulgora" }),
  }
end

TestBlock["test TC#206 동쪽 유체 결과 블록은 넣는 쪽이 동쪽 유체 블록, 빼는 쪽이 유체 결과 블록 무늬이고 입력·출력 모서리가 동쪽·남쪽 펌프와 다른 망이다"] = function()
  for _, input in ipairs(acid_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local per_row = math.floor((L - 2 * C - 4) / w)
    local rows = {}
    for _, e in ipairs(entities) do
      if e.name == input.machine.name then
        rows[e.y] = rows[e.y] or {}
        table.insert(rows[e.y], e.x)
      end
    end
    local full = 0
    for y, xs in pairs(rows) do
      table.sort(xs)
      lu.assertTrue(#xs <= per_row, "row " .. y)
      for i, x in ipairs(xs) do lu.assertEquals(x, C + 2 + w * (i - 1), "row " .. y) end
      if #xs == per_row then full = full + 1 end
    end
    if input.target == 100000 then lu.assertTrue(full > 0) end
    assert_fluid_rows_east(input, entities)
    local ptg, pipe, pole = input.pipe_to_ground.name, input.pipe, input.pole.name
    for y, xs in pairs(out_rows(input, entities)) do
      table.sort(xs)
      local function name_at(x)
        local e = covering(entities, x, y)
        if not e then return "none" end
        if e.name == ptg then return ptg .. " " .. e.direction end
        return e.name
      end
      for j = 1, #xs, 2 do
        local x0 = xs[j]
        local want = { pole, ptg .. " east", pipe }
        if xs[j + 1] then
          for _, n in ipairs({ pipe, ptg .. " west", pole }) do want[#want + 1] = n end
        end
        local got = {}
        for i = 1, #want do got[i] = name_at(x0 + i - 1) end
        lu.assertEquals(got, want, "out row " .. y .. " pair x " .. x0)
      end
      lu.assertEquals(name_at(L - C - 1), pipe, "out row " .. y)
    end
    for y in pairs(out_rows(input, entities)) do
      for x = C + 1, L - C - 1 do
        local e = covering(entities, x, y)
        local bad = e and (e.name == input.inserter or e.name == input.belt.name)
        lu.assertFalse(bad or false, "out row " .. y .. " x " .. x)
      end
    end
    local nodes = fluid_network(input, entities)
    local east, south
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name then
        if n.e.direction == "west" then east = east or i else south = south or i end
      end
    end
    lu.assertNotNil(east)
    lu.assertNotNil(south)
    local inn, out = fluid_reach(nodes, east), fluid_reach(nodes, south)
    local machines = 0
    for i, n in ipairs(nodes) do
      local at = n.e.name .. " " .. tostring(n.side) .. " at " .. n.e.x .. "," .. n.e.y
      lu.assertFalse(inn[i] and out[i] or false, at .. " joins input and output")
      if n.e.name == input.machine.name then
        if n.side == "in" then lu.assertTrue(inn[i] or false, at); machines = machines + 1 end
        if n.side == "out" then lu.assertTrue(out[i] or false, at) end
      end
      if n.e.name == input.pump.name then
        lu.assertTrue((n.e.direction == "west" and inn[i]) or (n.e.direction == "south" and out[i]) or false, at)
      end
    end
    lu.assertTrue(machines > 0)
    assert_powered(input)
    assert_inside_frame(input, true)
  end
end

TestBlock["test TC#207 동쪽 유체 결과 블록은 고체 북쪽·서쪽, 유체 동쪽 하역과 남쪽 유체 적재 정거장을 두고 결과 제약은 남쪽 펌프, 인서터 한도는 집기 처리량만이다"] = function()
  local both = { F.fluid({ recipe = F.sulfuric_acid() }), F.fluid({ recipe = F.sulfuric_acid(), planet = "fulgora" }) }
  for _, input in ipairs(both) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C = fluid_frame(input)
    local stops = {}
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then
        local side = e.x >= L - 6 and "east" or e.x < C and "west" or e.y < C and "north" or "south"
        stops[#stops + 1] = side .. " " .. e.tags.station .. " " .. e.tags.limit
      end
    end
    table.sort(stops)
    lu.assertEquals(stops, {
      "east 하역 [fluid=water] 1", "north 하역 [item=sulfur] 1", "south 유체 적재 1", "west 하역 [item=iron-plate] 1",
    })
    local filters = { north = {}, west = {} }
    for _, e in ipairs(entities) do
      if e.name == input.inserter and e.y == 2 and e.x >= C then filters.north[tostring(e.filter)] = true end
      if e.name == input.inserter and e.x == 2 and e.y >= C then filters.west[tostring(e.filter)] = true end
    end
    lu.assertEquals(filters, { north = { sulfur = true }, west = { ["iron-plate"] = true } })
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
  local input = F.fluid({ recipe = F.sulfuric_acid(), inserter_rotation = 0.04, inserter_hand = 1 })
  local plan = assert(block.generate(input))
  local P = input.belt.speed * 480 * 60
  local pump_rate = 12 * 1200 * 60
  lu.assertEquals(plan.limits.input, P / 2 * 50 / 5)
  lu.assertEquals(plan.limits.output, pump_rate)
  lu.assertEquals(plan.limits.fluid, pump_rate * 50 / 100)
  local machines = plan.limits.machine / plan.per_machine
  lu.assertAlmostEquals(plan.limits.inserter, machines * 2.73 * 50 / 6 * 60, 1e-6)
  local stacked = F.fluid({
    recipe = F.sulfuric_acid(), inserter_rotation = 0.04, inserter_hand = 1, inserter_belt_stack = true,
  })
  lu.assertAlmostEquals(assert(block.generate(stacked)).limits.inserter, machines * 2.73 * 50 / 6 * 60, 1e-6)
  local locks = {
    { "pump", "tech-pump" }, { "pipe", "tech-pipe" }, { "pipe-to-ground", "tech-pipe-to-ground" },
    { "underground-belt", "tech-underground-belt" },
  }
  for _, c in ipairs(locks) do
    local _, err = block.generate(F.fluid(with_locked({ c[1] }, { recipe = F.sulfuric_acid() })))
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end

TestBlock["test TC#209 유체 변 판정은 홀수 칸이고 입력 유체 연결이 모두 한 변 안쪽 열에서 바깥 방향이며 그 변에 출력이 없는 기계만 참이다"] = function()
  local function m(w, ins, outs) return { name = "m", w = w, fluid_inputs = ins, fluid_outputs = outs or {} } end
  lu.assertTrue(block.fluid_side(F.foundry()))
  lu.assertTrue(block.fluid_side(m(3, { { x = 0, y = -1, dir = 0 } }, { { x = 0, y = 1, dir = 8 } })))
  lu.assertFalse(block.fluid_side(F.chem()))
  lu.assertFalse(block.fluid_side(m(5, { { x = 0, y = 2, dir = 8 } }, { { x = -2, y = 0, dir = 12 } })))
  lu.assertFalse(block.fluid_side(m(3, { { x = 1, y = -1, dir = 0 } })))
  local cryo = { { x = -2, y = 2, dir = 8 }, { x = 0, y = 2, dir = 8 }, { x = 2, y = 2, dir = 8 } }
  lu.assertFalse(block.fluid_side(m(5, cryo)))
  lu.assertFalse(block.fluid_side(m(5, { { x = -1, y = 2, dir = 8 }, { x = 1, y = -2, dir = 0 } })))
  lu.assertFalse(block.fluid_side(m(5, { { x = -1, y = 2, dir = 0 } })))
  lu.assertFalse(block.fluid_side(m(5, { { x = -1, y = 2, dir = 8 }, { x = 1, y = 0, dir = 8 } })))
  lu.assertFalse(block.fluid_side(m(5, { { x = -1, y = 1, dir = 8 } })))
  lu.assertFalse(block.fluid_side(m(5, { { x = -1, y = 2, dir = 8 } }, { { x = 1, y = 2, dir = 8 } })))
  lu.assertFalse(block.fluid_side(m(4, { { x = -0.5, y = 1.5, dir = 8 } })))
  lu.assertFalse(block.fluid_side(m(5, {})))
  lu.assertFalse(block.fluid_side(m(5, nil)))
end

local function casting_inputs()
  local turbo = { name = "turbo-transport-belt", speed = 2 }
  local assembler = {
    name = "assembling-machine-3", w = 3, speed = 1.25, base_productivity = 0,
    fluid_inputs = { { x = 0, y = -1, dir = 0 } }, fluid_outputs = { { x = 0, y = 1, dir = 8 } },
  }
  return {
    F.fluid({ recipe = F.casting_iron(), machine = F.foundry(), target = 100000, belt = turbo }),
    F.fluid({ recipe = F.casting_iron(), machine = F.foundry(), target = 700 }),
    F.fluid({ recipe = F.casting_iron(), machine = F.foundry(), target = 100000, belt = turbo, planet = "fulgora" }),
    F.fluid({ recipe = F.casting_iron(), machine = assembler, target = 100000, belt = turbo }),
  }
end

TestBlock["test TC#211 유체 변 블록은 입력 변이 넣는 행을 향하고 넣는 행이 지하 배관 짝과 배관 한 줄이며 모든 입력 연결이 서쪽 펌프와 한 망이다"] = function()
  for _, input in ipairs(casting_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local per_row = math.floor((L - 2 * C - 3) / w)
    local south_in = input.machine.fluid_inputs[1].y > 0
    local rows = {}
    for _, e in ipairs(entities) do
      if e.name == input.machine.name then
        local extra = input.planet == "fulgora" and 1 or 0
        local top = (e.y - C - extra) % (2 * w + 7 + extra) < w
        local want = (top == south_in) and "north" or "south"
        lu.assertEquals(e.direction, want, "machine at " .. e.x .. "," .. e.y)
        local in_y = e.direction == "south" and (south_in and e.y - 1 or e.y + w) or (south_in and e.y + w or e.y - 1)
        rows[in_y] = rows[in_y] or {}
        table.insert(rows[in_y], e.x)
      end
    end
    local full = 0
    local ptg, pipe = input.pipe_to_ground.name, input.pipe
    for y, xs in pairs(rows) do
      table.sort(xs)
      lu.assertTrue(#xs <= per_row, "row " .. y)
      for i, x in ipairs(xs) do lu.assertEquals(x, C + 2 + w * (i - 1), "row " .. y) end
      if #xs == per_row then full = full + 1 end
      local function at(x)
        local e = covering(entities, x, y)
        return e and (e.name == ptg and ptg .. " " .. e.direction or e.name) or "none"
      end
      lu.assertEquals(at(C - 1), ptg .. " west", "row " .. y)
      lu.assertEquals(at(C + 2), ptg .. " east", "row " .. y)
      for x = C + 3, xs[#xs] + w - 2 do lu.assertEquals(at(x), pipe, "row " .. y .. " x " .. x) end
      lu.assertEquals(at(xs[#xs] + w - 1), "none", "row " .. y)
      for x = C - 1, xs[#xs] + w - 1 do lu.assertNotEquals(at(x), input.inserter, "row " .. y .. " x " .. x) end
    end
    if input.target == 100000 then lu.assertTrue(full > 0) end
    local nodes = fluid_network(input, entities)
    local west
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name then west = west or i end
    end
    lu.assertNotNil(west)
    local reach = fluid_reach(nodes, west)
    local machines = 0
    for i, n in ipairs(nodes) do
      local at = n.e.name .. " " .. tostring(n.side) .. " at " .. n.e.x .. "," .. n.e.y
      if n.e.name == input.machine.name then
        if n.side == "in" then lu.assertTrue(reach[i] or false, at); machines = machines + 1 end
        if n.side == "out" then lu.assertFalse(reach[i] or false, at) end
      end
    end
    lu.assertTrue(machines > 0)
    assert_powered(input)
    assert_inside_frame(input)
  end
end

TestBlock["test TC#212 유체 변 블록은 서쪽 유체 하역·남쪽 적재만 두고 재료 간선 제약이 없으며 해금 검사에 지하 벨트가 없다"] = function()
  for _, input in ipairs(casting_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local stops = {}
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then stops[#stops + 1] = e.tags.station end
      lu.assertNotEquals(e.name, input.underground.name)
      lu.assertNotEquals(e.name, input.splitter)
    end
    table.sort(stops)
    lu.assertEquals(stops, { "적재", "하역 [fluid=molten-iron]" })
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
  local input = F.fluid({
    recipe = F.casting_iron(), machine = F.foundry(), inserter_rotation = 0.04, inserter_hand = 1,
  })
  local plan = assert(block.generate(input))
  local machines = plan.limits.machine / plan.per_machine
  lu.assertNil(plan.limits.input)
  lu.assertAlmostEquals(plan.limits.inserter, machines * 2.5 * 60, 1e-6)
  lu.assertEquals(plan.limits.fluid, 12 * 1200 * 60 * 2 * 1.5 / 20)
  lu.assertNotNil(block.generate(F.fluid(with_locked({ "underground-belt" }, {
    recipe = F.casting_iron(), machine = F.foundry(),
  }))))
  local techs = { { "pump", "tech-pump" }, { "pipe", "tech-pipe" }, { "pipe-to-ground", "tech-pipe-to-ground" } }
  for _, c in ipairs(techs) do
    local _, err = block.generate(F.fluid(with_locked({ c[1] }, { recipe = F.casting_iron(), machine = F.foundry() })))
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end


TestBlock["test TC#214 유체 변 출력 판정은 홀수 칸이고 출력 유체 연결이 모두 한 변 안쪽 열에서 바깥 방향이며 그 변에 입력이 없는 기계만 참이다"] = function()
  local function m(w, ins, outs) return { name = "m", w = w, fluid_inputs = ins or {}, fluid_outputs = outs } end
  lu.assertTrue(block.fluid_side_out(F.foundry()))
  lu.assertTrue(block.fluid_side_out(m(3, {}, { { x = 0, y = 1, dir = 8 } })))
  lu.assertFalse(block.fluid_side_out(F.chem()))
  lu.assertFalse(block.fluid_side_out(m(5, {}, { { x = -1, y = -2, dir = 0 }, { x = 1, y = 2, dir = 8 } })))
  lu.assertFalse(block.fluid_side_out(m(5, {}, { { x = -1, y = -2, dir = 0 }, { x = 1, y = 0, dir = 0 } })))
  lu.assertFalse(block.fluid_side_out(m(5, {}, { { x = -1, y = -2, dir = 8 } })))
  lu.assertFalse(block.fluid_side_out(m(5, {}, { { x = -2, y = -2, dir = 0 } })))
  lu.assertFalse(block.fluid_side_out(m(5, { { x = 0, y = -2, dir = 0 } }, { { x = -1, y = -2, dir = 0 } })))
  lu.assertFalse(block.fluid_side_out(m(5, { { x = 2, y = 0, dir = 4 } }, { { x = -1, y = -2, dir = 0 } })))
  lu.assertFalse(block.fluid_side_out(m(4, {}, { { x = -0.5, y = -1.5, dir = 0 } })))
  lu.assertFalse(block.fluid_side_out(m(5, {}, {})))
  lu.assertFalse(block.fluid_side_out(m(5, {}, nil)))
end

local function melting_inputs()
  local turbo = { name = "turbo-transport-belt", speed = 0.5 }
  local one = {
    name = "ore-melting", energy = 32,
    ingredients = { { type = "item", name = "iron-ore", amount = 50 } },
    results = { { type = "fluid", name = "molten-iron", amount = 500 } },
  }
  local south_out = F.foundry()
  south_out.fluid_inputs = { { x = -1, y = -2, dir = 0 }, { x = 1, y = -2, dir = 0 } }
  south_out.fluid_outputs = { { x = -1, y = 2, dir = 8 }, { x = 1, y = 2, dir = 8 } }
  local melt = F.iron_ore_melting()
  local ice = {
    name = "ice-melting", energy = 1,
    ingredients = { { type = "item", name = "ice", amount = 1 } },
    results = { { type = "fluid", name = "water", amount = 20 } },
  }
  return {
    F.fluid({ recipe = melt, machine = F.foundry(), target = 1000000, belt = turbo }),
    F.fluid({ recipe = melt, machine = F.foundry(), target = 20000 }),
    F.fluid({ recipe = melt, machine = F.foundry(), target = 1000000, belt = turbo, planet = "fulgora" }),
    F.fluid({ recipe = one, machine = F.foundry(), target = 1000000, belt = turbo }),
    F.fluid({ recipe = melt, machine = south_out, target = 1000000, belt = turbo }),
    F.fluid({ recipe = ice, machine = F.chem(), target = 1000000, belt = turbo }),
    F.fluid({ recipe = ice, machine = F.chem(), target = 1000000, belt = turbo, planet = "fulgora" }),
  }
end

TestBlock["test TC#215 용해 블록은 출력 변이 빼는 행을 향하고 빼는 행이 배관 한 줄이며 모든 출력 연결이 남쪽 펌프와 한 망이다"] = function()
  for _, input in ipairs(melting_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local per_row = math.floor((L - 2 * C - 2) / w)
    local north_out = input.machine.fluid_outputs[1].y < 0
    local outs, ins = {}, {}
    for _, e in ipairs(entities) do
      lu.assertNotEquals(e.name, input.pipe_to_ground.name)
      if e.name == input.machine.name then
        local extra = input.planet == "fulgora" and 1 or 0
        local top = (e.y - C - extra) % (2 * w + 7 + extra) < w
        lu.assertEquals(e.direction, (top == north_out) and "north" or "south", "machine at " .. e.x .. "," .. e.y)
        local out_y, in_y = top and e.y - 1 or e.y + w, top and e.y + w or e.y - 1
        outs[out_y] = outs[out_y] or {}
        table.insert(outs[out_y], e.x)
        ins[in_y] = ins[in_y] or {}
        table.insert(ins[in_y], e.x)
      end
    end
    local function at(x, y)
      local e = covering(entities, x, y)
      return e and e.name or "none"
    end
    local full = 0
    for y, xs in pairs(outs) do
      table.sort(xs)
      lu.assertTrue(#xs <= per_row, "row " .. y)
      for i, x in ipairs(xs) do lu.assertEquals(x, C + 1 + w * (i - 1), "row " .. y) end
      if #xs == per_row then full = full + 1 end
      for x = C + 2, L - C - 1 do lu.assertEquals(at(x, y), input.pipe, "row " .. y .. " x " .. x) end
      for x = C + 1, L - C - 1 do lu.assertNotEquals(at(x, y), input.inserter, "row " .. y .. " x " .. x) end
    end
    for y, xs in pairs(ins) do
      local material = outs[y - w - 1] and y + 1 or y - 1
      for _, x in ipairs(xs) do
        lu.assertEquals(at(x + math.floor(w / 2), y), input.inserter, "in row " .. y)
        lu.assertEquals(at(x + math.floor(w / 2), material), input.belt.name, "material row " .. material)
      end
    end
    if input.target == 1000000 then lu.assertTrue(full > 0) end
    local nodes = fluid_network(input, entities)
    local south
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name then
        lu.assertEquals(n.e.direction, "south")
        lu.assertTrue(n.e.y > 2)
        south = south or i
      end
    end
    lu.assertNotNil(south)
    local reach = fluid_reach(nodes, south)
    local machines = 0
    for i, n in ipairs(nodes) do
      local here = n.e.name .. " " .. tostring(n.side) .. " at " .. n.e.x .. "," .. n.e.y
      if n.e.name == input.machine.name then
        if n.side == "out" then lu.assertTrue(reach[i] or false, here); machines = machines + 1 end
        if n.side == "in" then lu.assertFalse(reach[i] or false, here) end
      elseif n.e.name == input.pipe then
        lu.assertTrue(reach[i] or false, here)
      end
    end
    lu.assertTrue(machines > 0)
    local top = C + (input.planet == "fulgora" and 1 or 0)
    lu.assertEquals(at(C - 1, top + 1), input.pole.name)
    assert_powered(input)
    assert_inside_frame(input)
  end
end

TestBlock["test TC#216 용해 블록은 북쪽·서쪽 하역과 남쪽 유체 적재만 두고 결과 제약은 남쪽 펌프, 인서터 한도는 집기 처리량만이며 해금 검사는 펌프·배관이다"] = function()
  for _, input in ipairs(melting_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local _, C = fluid_frame(input)
    local stops = {}
    for _, e in ipairs(entities) do
      lu.assertNotEquals(e.name, input.underground.name)
      if e.tags and e.tags.station then
        local side = e.x < C and "west" or e.y < C and "north" or "south"
        stops[#stops + 1] = side .. " " .. e.tags.station
      end
    end
    table.sort(stops)
    local ings = input.recipe.ingredients
    lu.assertEquals(stops, {
      "north 하역 [item=" .. ings[1].name .. "]", "south 유체 적재", "west 하역 [item=" .. ings[#ings].name .. "]",
    })
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
  local input = F.fluid({
    recipe = F.iron_ore_melting(), machine = F.foundry(), inserter_rotation = 0.04, inserter_hand = 1,
  })
  local plan = assert(block.generate(input))
  local P = input.belt.speed * 480 * 60
  local per_output = 500 * 1.5
  lu.assertEquals(plan.limits.input, P / 2 * per_output / 50)
  lu.assertEquals(plan.limits.output, 12 * 1200 * 60)
  lu.assertNil(plan.limits.fluid)
  local machines = plan.limits.machine / plan.per_machine
  local L, C, w = fluid_frame(input)
  lu.assertEquals(machines, math.floor((L - 2 * C) / (2 * w + 7)) * 2 * math.floor((L - 2 * C - 2) / w))
  lu.assertAlmostEquals(plan.limits.inserter, machines * 2.73 * per_output / 51 * 60, 1e-6)
  local one = melting_inputs()[4]
  one.inserter_rotation, one.inserter_hand, one.belt = 0.04, 16, { name = "transport-belt", speed = 0.03125 }
  local lane = one.belt.speed * 240
  plan = assert(block.generate(one))
  machines = plan.limits.machine / plan.per_machine
  lu.assertAlmostEquals(plan.limits.inserter, machines * math.min(19.73, 2 * lane) * per_output / 50 * 60, 1e-6)
  for _, name in ipairs({ "underground-belt", "pipe-to-ground" }) do
    lu.assertNotNil(block.generate(F.fluid(with_locked({ name }, {
      recipe = F.iron_ore_melting(), machine = F.foundry(),
    }))))
  end
  for _, c in ipairs({ { "pump", "tech-pump" }, { "pipe", "tech-pipe" } }) do
    local _, err = block.generate(F.fluid(with_locked({ c[1] }, {
      recipe = F.iron_ore_melting(), machine = F.foundry(),
    })))
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end

TestBlock["test TC#218 용해 레시피는 유체 변 출력 기계 후보 중 가장 빠른 기계를 고르고, 후보가 없으면 전체에서 고른다"] = function()
  local fast = { name = "fast", w = 3, speed = 9, fluid_inputs = {}, fluid_outputs = { { x = 1, y = 1, dir = 8 } } }
  local melt = F.iron_ore_melting()
  lu.assertEquals(block.choose_machine({ fast, F.foundry() }, melt).name, "foundry")
  lu.assertEquals(block.choose_machine({ fast }, melt).name, "fast")
  lu.assertEquals(block.choose_machine({ fast, F.foundry() }, F.gear()).name, "fast")
  lu.assertEquals(#block.machine_candidates({ fast, F.foundry() }, melt), 1)
end

TestBlock["test TC#251 유체 모서리 출력 기계도 고체 재료 1·2종 → 유체 결과 레시피를 용해 블록으로 만들고 기계 후보에 든다"] = function()
  local function melt_of(n)
    local list = {}
    for i = 1, n do list[i] = { type = "item", name = "s" .. i, amount = 1 } end
    local water = { { type = "fluid", name = "water", amount = 20 } }
    return { name = "ice-melting", energy = 1, ingredients = list, results = water }
  end
  for n = 1, 2 do
    local input = F.fluid({ recipe = melt_of(n), machine = F.chem() })
    local plan = assert(block.generate(input))
    local seen = false
    for _, e in ipairs(plan.blocks[1].entities) do
      if e.name == "chemical-plant" then seen = true end
      lu.assertNotEquals(e.name, input.pipe_to_ground.name)
    end
    lu.assertTrue(seen)
  end
  local fast = { name = "fast", w = 3, speed = 9, fluid_inputs = {}, fluid_outputs = {} }
  local candidates = block.machine_candidates({ fast, F.chem() }, melt_of(1))
  lu.assertEquals(#candidates, 1)
  lu.assertEquals(candidates[1].name, "chemical-plant")
  lu.assertEquals(block.choose_machine({ fast, F.chem() }, melt_of(1)).name, "chemical-plant")
  local no_out = F.chem()
  no_out.fluid_outputs = { { x = 0, y = 1, dir = 8 } }
  local _, err = block.generate(F.fluid({ recipe = melt_of(1), machine = no_out }))
  lu.assertEquals(err, { code = "does_not_fit", reason = "fluid" })
end

local function tungsten_inputs()
  local turbo = { name = "turbo-transport-belt", speed = 0.5 }
  local w = F.tungsten_plate()
  return {
    F.fluid({ recipe = w, machine = F.foundry(), target = 1000000, belt = turbo }),
    F.fluid({ recipe = w, machine = F.foundry(), target = 300 }),
    F.fluid({ recipe = w, machine = F.foundry(), target = 1000000, belt = turbo, planet = "fulgora" }),
  }
end

TestBlock["test TC#219 유체 변 고체 블록은 넣는 행이 기계마다 지하 배관 짝·배관·넣는 인서터·전주이고 모든 입력 연결이 서쪽 펌프와 한 망이다"] = function()
  local function m(w, ins) return { name = "m", w = w, fluid_inputs = ins, fluid_outputs = {} } end
  lu.assertTrue(block.fluid_side_feed(F.foundry()))
  lu.assertFalse(block.fluid_side_feed(m(3, { { x = 0, y = -1, dir = 0 } })))
  lu.assertFalse(block.fluid_side_feed(m(5, { { x = -1, y = 2, dir = 8 } })))
  lu.assertFalse(block.fluid_side_feed(m(5, { { x = 1, y = 2, dir = 8 } })))
  lu.assertFalse(block.fluid_side_feed(m(5, { { x = -1, y = 2, dir = 8 }, { x = 1, y = -2, dir = 0 } })))
  lu.assertFalse(block.fluid_side_feed(m(7, { { x = -2, y = 3, dir = 8 }, { x = 2, y = 3, dir = 8 } })))
  lu.assertFalse(block.fluid_side_feed(m(7, { { x = -1, y = 3, dir = 8 }, { x = 1, y = 3, dir = 8 } })))
  for _, input in ipairs(tungsten_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local per_row = math.floor((L - 2 * C - 3) / w)
    local south_in = input.machine.fluid_inputs[1].y > 0
    local rows = {}
    for _, e in ipairs(entities) do
      if e.name == input.machine.name then
        local extra = input.planet == "fulgora" and 1 or 0
        local top = (e.y - C - extra) % (2 * w + 7 + extra) < w
        lu.assertEquals(e.direction, (top == south_in) and "north" or "south", "machine at " .. e.x .. "," .. e.y)
        local in_y = top and e.y + w or e.y - 1
        rows[in_y] = rows[in_y] or { top = top }
        table.insert(rows[in_y], e.x)
      end
    end
    local ptg, pipe = input.pipe_to_ground.name, input.pipe
    local function at(x, y)
      local e = covering(entities, x, y)
      return e and (e.name == ptg and ptg .. " " .. e.direction or e.name) or "none"
    end
    local full = 0
    for y, xs in pairs(rows) do
      table.sort(xs)
      lu.assertTrue(#xs <= per_row, "row " .. y)
      if #xs == per_row then full = full + 1 end
      lu.assertEquals(at(C - 1, y), ptg .. " west", "row " .. y)
      local material = xs.top and y + 1 or y - 1
      for i, x0 in ipairs(xs) do
        lu.assertEquals(x0, C + 2 + w * (i - 1), "row " .. y)
        lu.assertEquals(at(x0, y), ptg .. " east", "row " .. y)
        lu.assertEquals(at(x0 + 1, y), pipe, "row " .. y)
        lu.assertEquals(at(x0 + 2, y), ptg .. " west", "row " .. y)
        lu.assertEquals(at(x0 + 3, y), input.inserter, "row " .. y)
        lu.assertEquals(at(x0 + 4, y), input.pole.name, "row " .. y)
      end
      for x = C + 1, L - C - 3 do
        lu.assertEquals(at(x, material), input.belt.name, "material " .. x .. "," .. material)
      end
    end
    if input.target == 1000000 then lu.assertTrue(full > 0) end
    local nodes = fluid_network(input, entities)
    local west
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name then west = west or i end
    end
    lu.assertNotNil(west)
    local reach = fluid_reach(nodes, west)
    local machines = 0
    for i, n in ipairs(nodes) do
      local here = n.e.name .. " " .. tostring(n.side) .. " at " .. n.e.x .. "," .. n.e.y
      if n.e.name == input.machine.name then
        if n.side == "in" then lu.assertTrue(reach[i] or false, here); machines = machines + 1 end
        if n.side == "out" then lu.assertFalse(reach[i] or false, here) end
      end
    end
    lu.assertTrue(machines > 0)
    assert_powered(input)
    assert_inside_frame(input)
  end
end

TestBlock["test TC#220 유체 변 고체 블록은 북쪽 고체·서쪽 유체 하역과 남쪽 적재만 두고 용량은 유체 생산 블록과 같으며 해금 검사에 지하 벨트가 없다"] = function()
  for _, input in ipairs(tungsten_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local _, C = fluid_frame(input)
    local stops = {}
    for _, e in ipairs(entities) do
      lu.assertNotEquals(e.name, input.underground.name)
      if e.tags and e.tags.station then
        local side = e.x < C and "west" or e.y < C and "north" or "south"
        stops[#stops + 1] = side .. " " .. e.tags.station
      end
    end
    table.sort(stops)
    lu.assertEquals(stops, { "north 하역 [item=tungsten-ore]", "south 적재", "west 하역 [fluid=molten-iron]" })
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
  local input = F.fluid({
    recipe = F.tungsten_plate(), machine = F.foundry(), inserter_rotation = 0.04, inserter_hand = 1,
  })
  local plan = assert(block.generate(input))
  local P = input.belt.speed * 480 * 60
  local per_output = 1.5
  lu.assertEquals(plan.limits.input, P / 2 * per_output / 4)
  lu.assertEquals(plan.limits.fluid, 12 * 1200 * 60 * per_output / 10)
  local machines = plan.limits.machine / plan.per_machine
  lu.assertAlmostEquals(plan.limits.inserter, machines * math.min(2.5, 2.73 * per_output / 4) * 60, 1e-6)
  lu.assertNotNil(block.generate(F.fluid(with_locked({ "underground-belt" }, {
    recipe = F.tungsten_plate(), machine = F.foundry(),
  }))))
  local techs = { { "pump", "tech-pump" }, { "pipe", "tech-pipe" }, { "pipe-to-ground", "tech-pipe-to-ground" } }
  for _, c in ipairs(techs) do
    local locked = F.fluid(with_locked({ c[1] }, { recipe = F.tungsten_plate(), machine = F.foundry() }))
    local _, err = block.generate(locked)
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end

local function concrete_inputs()
  local turbo = { name = "turbo-transport-belt", speed = 0.5 }
  local r = F.concrete()
  return {
    F.fluid({ recipe = r, machine = F.foundry(), target = 1000000, belt = turbo }),
    F.fluid({ recipe = r, machine = F.foundry(), target = 300 }),
    F.fluid({ recipe = r, machine = F.foundry(), target = 1000000, belt = turbo, planet = "fulgora" }),
  }
end

TestBlock["test TC#233 유체 변 두 유체 블록은 기계를 한 행씩 두고 넣는 행의 두 배관이 서쪽·동쪽 펌프와 따로 한 망이다"] = function()
  for _, input in ipairs(concrete_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local extra = input.planet == "fulgora" and 1 or 0
    local unit = w + 5 + extra
    local per_row = math.floor((L - 2 * C - 4) / w)
    local rows = {}
    for _, e in ipairs(entities) do
      if e.name == input.machine.name then
        lu.assertEquals(e.direction, "north", "machine at " .. e.x .. "," .. e.y)
        lu.assertEquals((e.y - C - extra) % unit, 2, "machine at " .. e.x .. "," .. e.y)
        local in_y = e.y + w
        rows[in_y] = rows[in_y] or {}
        table.insert(rows[in_y], e.x)
      end
    end
    local ptg, pipe, ug = input.pipe_to_ground.name, input.pipe, input.underground.name
    local function at(x, y)
      local e = covering(entities, x, y)
      if not e then return "none" end
      if e.name == ptg then return ptg .. " " .. e.direction end
      if e.name == ug then return ug .. " " .. e.direction .. " " .. tostring(e.type) end
      if e.name == input.belt.name then return e.name .. " " .. e.direction end
      return e.name
    end
    local full = 0
    for y, xs in pairs(rows) do
      table.sort(xs)
      lu.assertTrue(#xs <= per_row, "row " .. y)
      if #xs == per_row then full = full + 1 end
      lu.assertEquals(at(C - 1, y), ptg .. " west", "row " .. y)
      local material, second = y + 1, y + 2
      local special = {}
      for i, x0 in ipairs(xs) do
        lu.assertEquals(x0, C + 2 + w * (i - 1), "row " .. y)
        lu.assertEquals(at(x0, y), ptg .. " east", "row " .. y)
        lu.assertEquals(at(x0 + 1, y), pipe, "row " .. y)
        lu.assertEquals(at(x0 + 2, y), ptg .. " west", "row " .. y)
        lu.assertEquals(at(x0 + 3, y), pipe, "row " .. y)
        lu.assertEquals(at(x0 + 4, y), input.inserter, "row " .. y)
        lu.assertEquals(at(x0 + 1, material), ug .. " east input", "material " .. y)
        lu.assertEquals(at(x0 + 2, material), input.pole.name, "material " .. y)
        lu.assertEquals(at(x0 + 3, material), pipe, "material " .. y)
        lu.assertEquals(at(x0 + 4, material), ug .. " east output", "material " .. y)
        for x = x0 + 1, x0 + 4 do special[x] = true end
      end
      for x = C + 1, L - C - 3 do
        if not special[x] then
          lu.assertEquals(at(x, material), input.belt.name .. " east", "material " .. x .. "," .. material)
        end
      end
      for x = xs[1] + 3, L - C - 3 do lu.assertEquals(at(x, second), pipe, "second " .. x .. "," .. second) end
      lu.assertEquals(at(L - C - 2, second), ptg .. " west", "second " .. second)
      lu.assertEquals(at(L - C, second), ptg .. " east", "second " .. second)
    end
    if input.target == 1000000 then lu.assertTrue(full > 0) end
    local nodes = fluid_network(input, entities, true)
    local west, east
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name and n.e.x < C then west = west or i end
      if n.e.name == input.pump.name and n.e.x >= L - C then east = east or i end
    end
    lu.assertNotNil(west)
    lu.assertNotNil(east)
    local from_west, from_east = fluid_reach(nodes, west), fluid_reach(nodes, east)
    local machines = 0
    for i, n in ipairs(nodes) do
      local here = n.e.name .. " " .. tostring(n.side) .. " at " .. n.e.x .. "," .. n.e.y
      if n.e.name == input.pump.name then
        lu.assertTrue((n.e.x < C and from_west[i] or from_east[i]) or false, here)
      end
      if n.e.name == input.machine.name then
        lu.assertEquals(from_west[i] or false, n.side == "f1", here)
        lu.assertEquals(from_east[i] or false, n.side == "f2", here)
        if n.side == "f1" then machines = machines + 1 end
      end
    end
    lu.assertTrue(machines > 0)
    assert_powered(input)
    assert_inside_frame(input, true)
    if input.planet == "fulgora" then
      local east_rod = false
      for _, e in ipairs(entities) do
        if e.name == input.rod.name and e.x == L - 7 then east_rod = true end
      end
      lu.assertTrue(east_rod)
    end
  end
end

TestBlock["test TC#234 유체 변 두 유체 블록은 북쪽 고체·서쪽·동쪽 유체 하역과 남쪽 적재만 두고 용량은 한 행 배치와 두 유체 제약이며 지하 벨트를 해금 검사한다"] = function()
  for _, input in ipairs(concrete_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C = fluid_frame(input)
    local stops = {}
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then
        local side = e.x < C and "west" or e.x >= L - C and "east" or e.y < C and "north" or "south"
        stops[#stops + 1] = side .. " " .. e.tags.station
      end
    end
    table.sort(stops)
    lu.assertEquals(stops, {
      "east 하역 [fluid=water]", "north 하역 [item=stone-brick]", "south 적재", "west 하역 [fluid=molten-iron]",
    })
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
  local input = F.fluid({ recipe = F.concrete(), machine = F.foundry(), inserter_rotation = 0.04, inserter_hand = 1 })
  local plan = assert(block.generate(input))
  local L, C, w = fluid_frame(input)
  local P = input.belt.speed * 480 * 60
  local per_output = 10 * 1.5
  lu.assertEquals(plan.limits.input, P / 2 * per_output / 5)
  lu.assertEquals(plan.limits.fluid, 12 * 1200 * 60 * per_output / 100)
  local rows, per_row = math.floor((L - 2 * C) / (w + 5)), math.floor((L - 2 * C - 4) / w)
  lu.assertAlmostEquals(plan.limits.machine, rows * per_row * plan.per_machine, 1e-6)
  local per_inserter = math.min(2.5, 2.73 * per_output / 5) * 60
  lu.assertAlmostEquals(plan.limits.inserter, rows * per_row * per_inserter, 1e-6)
  local e = math.min(plan.per_machine, per_inserter, P / 2)
  local k = math.max(1, math.floor(P / 2 / e))
  local head = math.min(math.min(per_row, k) * e, P / 2)
  local tail = math.min(math.min(rows * per_row - per_row, k) * e, P / 2)
  lu.assertAlmostEquals(plan.limits.output, head + tail, 1e-6)
  local techs = {
    { { "pump", "pipe" }, "tech-pump" }, { { "pipe", "pipe-to-ground" }, "tech-pipe" },
    { { "pipe-to-ground", "underground-belt" }, "tech-pipe-to-ground" },
    { { "underground-belt" }, "tech-underground-belt" },
  }
  for _, c in ipairs(techs) do
    local locked = F.fluid(with_locked(c[1], { recipe = F.concrete(), machine = F.foundry() }))
    local _, err = block.generate(locked)
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end

local function metallurgic_inputs()
  local turbo = { name = "turbo-transport-belt", speed = 0.5 }
  local r = F.metallurgic()
  return {
    F.fluid({ recipe = r, machine = F.foundry(), target = 1000000, belt = turbo }),
    F.fluid({ recipe = r, machine = F.foundry(), target = 300 }),
    F.fluid({ recipe = r, machine = F.foundry(), target = 1000000, belt = turbo, planet = "fulgora" }),
  }
end

TestBlock["test TC#236 동쪽 유체 변 고체 블록은 넣는 행 지하 배관 사슬을 동쪽 끝에서 결과 간선 밑으로 받고 모든 입력 연결이 동쪽 펌프와 한 망이다"] = function()
  local partial, direct = 0, 0
  for _, input in ipairs(metallurgic_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local per_row = math.floor((L - 2 * C - 3) / w)
    local rows = {}
    for _, e in ipairs(entities) do
      if e.name == input.machine.name then
        local extra = input.planet == "fulgora" and 1 or 0
        local top = (e.y - C - extra) % (2 * w + 7 + extra) < w
        lu.assertEquals(e.direction, top and "north" or "south", "machine at " .. e.x .. "," .. e.y)
        local in_y = top and e.y + w or e.y - 1
        rows[in_y] = rows[in_y] or {}
        table.insert(rows[in_y], e.x)
      end
    end
    local ptg, pipe, max = input.pipe_to_ground.name, input.pipe, input.pipe_to_ground.max
    local function at(x, y)
      local e = covering(entities, x, y)
      return e and (e.name == ptg and ptg .. " " .. e.direction or e.name) or "none"
    end
    for y, xs in pairs(rows) do
      table.sort(xs)
      lu.assertTrue(#xs <= per_row, "row " .. y)
      lu.assertNotEquals(at(C - 1, y), ptg .. " west", "row " .. y)
      for i, x0 in ipairs(xs) do
        lu.assertEquals(x0, C + 2 + w * (i - 1), "row " .. y)
        lu.assertEquals(at(x0, y), ptg .. " east", "row " .. y)
        lu.assertEquals(at(x0 + 1, y), pipe, "row " .. y)
        lu.assertEquals(at(x0 + 2, y), ptg .. " west", "row " .. y)
        lu.assertEquals(at(x0 + 3, y), input.inserter, "row " .. y)
        lu.assertEquals(at(x0 + 4, y), input.pole.name, "row " .. y)
      end
      local last = xs[#xs]
      lu.assertEquals(at(L - C, y), ptg .. " east", "row " .. y)
      if L - C - (last + 2) <= max then
        direct = direct + 1
        for x = last + 5, L - C - 1 do lu.assertNotEquals(at(x, y), pipe, "row " .. y) end
      else
        partial = partial + 1
        lu.assertEquals(at(last + 5, y), ptg .. " east", "row " .. y)
        for x = last + 6, L - C - 3 do lu.assertEquals(at(x, y), pipe, "row " .. x .. "," .. y) end
        lu.assertEquals(at(L - C - 2, y), ptg .. " west", "row " .. y)
      end
    end
    local nodes = fluid_network(input, entities)
    local east
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name and n.e.x >= L - C then east = east or i end
    end
    lu.assertNotNil(east)
    local reach = fluid_reach(nodes, east)
    local machines = 0
    for i, n in ipairs(nodes) do
      local here = n.e.name .. " " .. tostring(n.side) .. " at " .. n.e.x .. "," .. n.e.y
      if n.e.name == input.machine.name then
        if n.side == "in" then lu.assertTrue(reach[i] or false, here); machines = machines + 1 end
        if n.side == "out" then lu.assertFalse(reach[i] or false, here) end
      end
    end
    lu.assertTrue(machines > 0)
    assert_powered(input)
    assert_inside_frame(input, true)
    if input.planet == "fulgora" then
      local east_rod = false
      for _, e in ipairs(entities) do
        if e.name == input.rod.name and e.x == L - 7 then east_rod = true end
      end
      lu.assertTrue(east_rod)
    end
  end
  lu.assertTrue(partial > 0)
  lu.assertTrue(direct > 0)
end

TestBlock["test TC#237 동쪽 유체 변 고체 블록은 북쪽·서쪽 고체와 동쪽 유체 하역, 남쪽 적재만 두고 용량은 동쪽 유체 블록과 같다"] = function()
  for _, input in ipairs(metallurgic_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C = fluid_frame(input)
    local stops = {}
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then
        local side = e.x < C and "west" or e.x >= L - C and "east" or e.y < C and "north" or "south"
        stops[#stops + 1] = side .. " " .. e.tags.station
      end
    end
    table.sort(stops)
    lu.assertEquals(stops, {
      "east 하역 [fluid=molten-copper]", "north 하역 [item=tungsten-carbide]", "south 적재",
      "west 하역 [item=tungsten-plate]",
    })
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
  local input = F.fluid({
    recipe = F.metallurgic(), machine = F.foundry(), inserter_rotation = 0.04, inserter_hand = 1,
  })
  local plan = assert(block.generate(input))
  local L, C, w = fluid_frame(input)
  local P = input.belt.speed * 480 * 60
  local per_output = 1.5
  lu.assertEquals(plan.limits.input, P / 2 * per_output / 3)
  lu.assertEquals(plan.limits.fluid, 12 * 1200 * 60 * per_output / 200)
  local machines = math.floor((L - 2 * C) / (2 * w + 7)) * 2 * math.floor((L - 2 * C - 3) / w)
  lu.assertAlmostEquals(plan.limits.inserter, machines * math.min(2.5, 2.73 * per_output / 5) * 60, 1e-6)
  lu.assertNotNil(block.generate(F.fluid(with_locked({ "underground-belt" }, {
    recipe = F.metallurgic(), machine = F.foundry(),
  }))))
  local techs = { { "pump", "tech-pump" }, { "pipe", "tech-pipe" }, { "pipe-to-ground", "tech-pipe-to-ground" } }
  for _, c in ipairs(techs) do
    local locked = F.fluid(with_locked({ c[1] }, { recipe = F.metallurgic(), machine = F.foundry() }))
    local _, err = block.generate(locked)
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end

TestBlock["test TC#253 유체 변 넣고 빼는 판정은 5칸이고 입력이 한 변 x = ±1 에 모두 있으며 출력이 모두 맞은편 변에서 바깥을 향하는 기계만 참이다"] = function()
  local function m(w, ins, outs) return { name = "m", w = w, fluid_inputs = ins, fluid_outputs = outs } end
  local south = { { x = -1, y = 2, dir = 8 }, { x = 1, y = 2, dir = 8 } }
  lu.assertTrue(block.fluid_side_feed_out(F.refinery()))
  lu.assertTrue(block.fluid_side_feed_out(F.foundry()))
  lu.assertTrue(block.fluid_side_feed_out(m(5, south, { { x = 2, y = -2, dir = 0 } })))
  lu.assertTrue(block.fluid_side_feed_out(m(5, {
    { x = -1, y = -2, dir = 0 }, { x = 1, y = -2, dir = 0 } }, { { x = 0, y = 2, dir = 8 } })))
  lu.assertFalse(block.fluid_side_feed_out(F.chem()))
  lu.assertFalse(block.fluid_side_feed_out(F.am3()))
  lu.assertFalse(block.fluid_side_feed_out(m(5, south, {})))
  lu.assertFalse(block.fluid_side_feed_out(m(5, south, nil)))
  lu.assertFalse(block.fluid_side_feed_out(m(5, south, { { x = 2, y = 2, dir = 8 } })))
  lu.assertFalse(block.fluid_side_feed_out(m(5, south, { { x = 2, y = -2, dir = 8 } })))
  lu.assertFalse(block.fluid_side_feed_out(m(5, south, { { x = -2, y = 0, dir = 12 } })))
  lu.assertFalse(block.fluid_side_feed_out(m(5, { { x = -1, y = 2, dir = 8 } }, { { x = 0, y = -2, dir = 0 } })))
  lu.assertFalse(block.fluid_side_feed_out(m(3, { { x = -1, y = 1, dir = 8 }, { x = 1, y = 1, dir = 8 } },
    { { x = 0, y = -1, dir = 0 } })))
end

local function liquefaction_inputs()
  local turbo = { name = "turbo-transport-belt", speed = 0.5 }
  local r = F.coal_liquefaction()
  return {
    F.fluid({ recipe = r, machine = F.refinery(), target = 1000000, belt = turbo }),
    F.fluid({ recipe = r, machine = F.refinery(), target = 300 }),
    F.fluid({ recipe = r, machine = F.refinery(), target = 1000000, belt = turbo, planet = "fulgora" }),
  }
end

TestBlock["test TC#254 동쪽 유체 변 결과 블록은 넣는 쪽이 동쪽 유체 변 고체 블록, 빼는 행이 배관 한 줄이고 입력·출력 연결이 동쪽·남쪽 펌프와 다른 망이다"] = function()
  for _, input in ipairs(liquefaction_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local per_row = math.floor((L - 2 * C - 4) / w)
    local ins, outs = {}, {}
    for _, e in ipairs(entities) do
      if e.name == input.machine.name then
        local extra = input.planet == "fulgora" and 1 or 0
        local top = (e.y - C - extra) % (2 * w + 7 + extra) < w
        lu.assertEquals(e.direction, top and "north" or "south", "machine at " .. e.x .. "," .. e.y)
        local in_y, out_y = top and e.y + w or e.y - 1, top and e.y - 1 or e.y + w
        ins[in_y] = ins[in_y] or {}
        table.insert(ins[in_y], e.x)
        outs[out_y] = true
      end
    end
    local ptg, pipe = input.pipe_to_ground.name, input.pipe
    local function at(x, y)
      local e = covering(entities, x, y)
      return e and (e.name == ptg and ptg .. " " .. e.direction or e.name) or "none"
    end
    for y, xs in pairs(ins) do
      table.sort(xs)
      lu.assertTrue(#xs <= per_row, "row " .. y)
      for i, x0 in ipairs(xs) do
        lu.assertEquals(x0, C + 2 + w * (i - 1), "row " .. y)
        lu.assertEquals(at(x0, y), ptg .. " east", "row " .. y)
        lu.assertEquals(at(x0 + 1, y), pipe, "row " .. y)
        lu.assertEquals(at(x0 + 2, y), ptg .. " west", "row " .. y)
        lu.assertEquals(at(x0 + 3, y), input.inserter, "row " .. y)
        lu.assertEquals(at(x0 + 4, y), input.pole.name, "row " .. y)
      end
      lu.assertEquals(at(L - C, y), ptg .. " east", "row " .. y)
    end
    for y in pairs(outs) do
      for x = C + 2, L - C - 1 do lu.assertEquals(at(x, y), pipe, "out row " .. y .. " x " .. x) end
    end
    local stops = {}
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then
        local side = e.x >= L - 6 and "east" or e.x < C and "west" or e.y < C and "north" or "south"
        stops[#stops + 1] = side .. " " .. e.tags.station
      end
    end
    table.sort(stops)
    lu.assertEquals(stops, {
      "east 하역 [fluid=sulfuric-acid]", "north 하역 [item=coal]", "south 유체 적재", "west 하역 [item=calcite]",
    })
    local nodes = fluid_network(input, entities)
    local east, south
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name and n.e.x >= L - C then east = east or i end
      if n.e.name == input.pump.name and n.e.y > L - C then south = south or i end
    end
    lu.assertNotNil(east)
    lu.assertNotNil(south)
    local from_east, from_south = fluid_reach(nodes, east), fluid_reach(nodes, south)
    local machines = 0
    for i, n in ipairs(nodes) do
      local here = n.e.name .. " " .. tostring(n.side) .. " at " .. n.e.x .. "," .. n.e.y
      if n.e.name == input.machine.name then
        machines = machines + 1
        lu.assertEquals(from_east[i] or false, n.side == "in", here)
        lu.assertEquals(from_south[i] or false, n.side == "out", here)
      end
    end
    lu.assertTrue(machines > 0)
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
    assert_powered(input)
    assert_inside_frame(input, true)
  end
end

TestBlock["test TC#255 동쪽 유체 변 결과 블록의 용량은 동쪽 유체 결과 블록과 같고 해금 검사는 펌프·배관·지하 배관이다"] = function()
  local input = F.fluid({
    recipe = F.coal_liquefaction(), machine = F.refinery(), inserter_rotation = 0.04, inserter_hand = 1,
  })
  local plan = assert(block.generate(input))
  local P = input.belt.speed * 480 * 60
  local pump_rate = 12 * 1200 * 60
  lu.assertEquals(plan.limits.input, P / 2 * 50 / 10)
  lu.assertEquals(plan.limits.output, pump_rate)
  lu.assertEquals(plan.limits.fluid, pump_rate * 50 / 25)
  local machines = plan.limits.machine / plan.per_machine
  local L, C, w = fluid_frame(input)
  lu.assertEquals(machines, math.floor((L - 2 * C) / (2 * w + 7)) * 2 * math.floor((L - 2 * C - 4) / w))
  lu.assertAlmostEquals(plan.limits.inserter, machines * 2.73 * 50 / 12 * 60, 1e-6)
  lu.assertNotNil(block.generate(F.fluid(with_locked({ "underground-belt" }, {
    recipe = F.coal_liquefaction(), machine = F.refinery(),
  }))))
  local techs = { { "pump", "tech-pump" }, { "pipe", "tech-pipe" }, { "pipe-to-ground", "tech-pipe-to-ground" } }
  for _, c in ipairs(techs) do
    local locked = F.fluid(with_locked({ c[1] }, { recipe = F.coal_liquefaction(), machine = F.refinery() }))
    local _, err = block.generate(locked)
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end

local function assembler_inputs()
  local turbo = { name = "turbo-transport-belt", speed = 0.5 }
  return {
    F.fluid({ recipe = F.rocket_fuel(), machine = F.am3(), target = 100000, belt = turbo }),
    F.fluid({ recipe = F.rocket_fuel(), machine = F.am3(), target = 30 }),
    F.fluid({ recipe = F.rocket_fuel(), machine = F.am3(), target = 100000, belt = turbo, planet = "fulgora" }),
    F.fluid({ recipe = F.electric_engine(), machine = F.am3(), target = 100000, belt = turbo }),
  }
end

TestBlock["test TC#239 3칸 유체 변 고체 블록은 기계를 한 행씩 두고 넣는 행·재료 벨트 행 배관이 아래 유체 행으로 동쪽 펌프와 한 망이다"] = function()
  lu.assertTrue(block.fluid_side_three(F.am3()))
  lu.assertFalse(block.fluid_side_three(F.foundry()))
  lu.assertFalse(block.fluid_side_three(F.chem()))
  lu.assertFalse(block.fluid_side_three(F.am2()))
  for _, input in ipairs(assembler_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C, w = fluid_frame(input)
    local extra = input.planet == "fulgora" and 1 or 0
    local unit = w + 5 + extra
    local per_row = math.floor((L - 2 * C - 4) / w)
    local rows = {}
    for _, e in ipairs(entities) do
      if e.name == input.machine.name then
        lu.assertEquals(e.direction, "south", "machine at " .. e.x .. "," .. e.y)
        lu.assertEquals((e.y - C - extra) % unit, 2, "machine at " .. e.x .. "," .. e.y)
        local in_y = e.y + w
        rows[in_y] = rows[in_y] or {}
        table.insert(rows[in_y], e.x)
      end
    end
    local ptg, pipe, ug = input.pipe_to_ground.name, input.pipe, input.underground.name
    local function at(x, y)
      local e = covering(entities, x, y)
      if not e then return "none" end
      if e.name == ptg then return ptg .. " " .. e.direction end
      if e.name == ug then return ug .. " " .. e.direction .. " " .. tostring(e.type) end
      if e.name == input.belt.name then return e.name .. " " .. e.direction end
      return e.name
    end
    local full = 0
    for y, xs in pairs(rows) do
      table.sort(xs)
      lu.assertTrue(#xs <= per_row, "row " .. y)
      if #xs == per_row then full = full + 1 end
      lu.assertNotEquals(at(C - 1, y), ptg .. " west", "row " .. y)
      local material, fluid_y = y + 1, y + 2
      local special = {}
      for i, x0 in ipairs(xs) do
        lu.assertEquals(x0, C + 2 + w * (i - 1), "row " .. y)
        lu.assertEquals(at(x0, y), input.inserter, "row " .. y)
        lu.assertEquals(at(x0 + 1, y), pipe, "row " .. y)
        lu.assertEquals(at(x0 + 2, y), input.pole.name, "row " .. y)
        lu.assertEquals(at(x0, material), ug .. " east input", "material " .. y)
        lu.assertEquals(at(x0 + 1, material), pipe, "material " .. y)
        lu.assertEquals(at(x0 + 2, material), ug .. " east output", "material " .. y)
        for x = x0, x0 + 2 do special[x] = true end
      end
      for x = C + 1, L - C - 3 do
        if not special[x] then
          lu.assertEquals(at(x, material), input.belt.name .. " east", "material " .. x .. "," .. material)
        end
      end
      for x = xs[1] + 1, L - C - 3 do lu.assertEquals(at(x, fluid_y), pipe, "fluid " .. x .. "," .. fluid_y) end
      lu.assertEquals(at(L - C - 2, fluid_y), ptg .. " west", "fluid " .. fluid_y)
      lu.assertEquals(at(L - C, fluid_y), ptg .. " east", "fluid " .. fluid_y)
    end
    if input.target == 1000000 then lu.assertTrue(full > 0) end
    local nodes = fluid_network(input, entities)
    local east
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name and n.e.x >= L - C then east = east or i end
    end
    lu.assertNotNil(east)
    local reach = fluid_reach(nodes, east)
    local machines = 0
    for i, n in ipairs(nodes) do
      local here = n.e.name .. " " .. tostring(n.side) .. " at " .. n.e.x .. "," .. n.e.y
      if n.e.name == input.machine.name then
        if n.side == "in" then lu.assertTrue(reach[i] or false, here); machines = machines + 1 end
        if n.side == "out" then lu.assertFalse(reach[i] or false, here) end
      end
    end
    lu.assertTrue(machines > 0)
    assert_powered(input)
    assert_inside_frame(input, true)
    if input.planet == "fulgora" then
      local east_rod = false
      for _, e in ipairs(entities) do
        if e.name == input.rod.name and e.x == L - 7 then east_rod = true end
      end
      lu.assertTrue(east_rod)
    end
  end
end

TestBlock["test TC#240 3칸 유체 변 고체 블록은 북쪽·서쪽 고체와 동쪽 유체 하역, 남쪽 적재만 두고 용량은 고체 블록 재료 줄과 동쪽 펌프로 센다"] = function()
  local expect = {
    ["rocket-fuel"] = {
      stops = { "east 하역 [fluid=light-oil]", "north 하역 [item=solid-fuel]", "south 적재", "west 하역 [item=solid-fuel]" },
      north = "nil", west = "nil",
    },
    ["electric-engine-unit"] = {
      stops = {
        "east 하역 [fluid=lubricant]", "north 하역 [item=engine-unit]", "south 적재",
        "west 하역 [item=electronic-circuit]",
      },
      north = "engine-unit", west = "electronic-circuit",
    },
  }
  for _, input in ipairs(assembler_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L, C = fluid_frame(input)
    local want = expect[input.recipe.name]
    local stops, filters = {}, { north = {}, west = {} }
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then
        local side = e.x < C and "west" or e.x >= L - C and "east" or e.y < C and "north" or "south"
        stops[#stops + 1] = side .. " " .. e.tags.station
      end
      if e.name == input.inserter and e.y < C and e.x >= C then filters.north[tostring(e.filter)] = true end
      if e.name == input.inserter and e.x < C and e.y >= C then filters.west[tostring(e.filter)] = true end
    end
    table.sort(stops)
    lu.assertEquals(stops, want.stops)
    lu.assertEquals(filters.north, { [want.north] = true })
    lu.assertEquals(filters.west, { [want.west] = true })
    local used = {}
    for _, e in ipairs(entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = x .. "," .. y
          lu.assertNil(used[k], e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
  local function limits(recipe)
    local input = F.fluid({ recipe = recipe, machine = F.am3(), inserter_rotation = 0.04, inserter_hand = 16 })
    local plan = assert(block.generate(input))
    local L, C, w = fluid_frame(input)
    local machines = math.floor((L - 2 * C) / (w + 5)) * math.floor((L - 2 * C - 4) / w)
    return plan, input.belt.speed * 480 * 60, input.belt.speed * 240, machines
  end
  local plan, P, lane, machines = limits(F.rocket_fuel())
  lu.assertEquals(plan.limits.input, P / 10)
  lu.assertEquals(plan.limits.fluid, 12 * 1200 * 60 / 10)
  lu.assertAlmostEquals(plan.limits.machine, machines * plan.per_machine, 1e-6)
  lu.assertAlmostEquals(plan.limits.inserter, machines * math.min(7.07, 2 * lane / 10) * 60, 1e-6)
  plan, P, lane, machines = limits(F.electric_engine())
  lu.assertEquals(plan.limits.input, P / 2 / 2)
  lu.assertEquals(plan.limits.fluid, 12 * 1200 * 60 / 15)
  lu.assertAlmostEquals(plan.limits.inserter, machines * math.min(7.07, lane / 3) * 60, 1e-6)
  local techs = {
    { { "pump", "pipe" }, "tech-pump" }, { { "pipe", "pipe-to-ground" }, "tech-pipe" },
    { { "pipe-to-ground", "underground-belt" }, "tech-pipe-to-ground" },
    { { "underground-belt" }, "tech-underground-belt" },
  }
  for _, c in ipairs(techs) do
    local locked = F.fluid(with_locked(c[1], { recipe = F.rocket_fuel(), machine = F.am3() }))
    local _, err = block.generate(locked)
    lu.assertEquals(err, { code = "locked", tech = c[2] })
  end
end

local function em_plant() return { name = "electromagnetic-plant", w = 4, speed = 2, base_productivity = 0.5 } end

local function three_belt_rows(input, entities)
  local L, C = input.pitch - grid.CONST.B, grid.CONST.C
  local west_rows, a_rows = {}, {}
  for _, e in ipairs(entities) do
    if e.name == input.belt.name and e.direction == "west" and e.x == C + 5 and e.y > C then
      west_rows[#west_rows + 1] = e.y
    end
  end
  table.sort(west_rows)
  for _, y in ipairs(west_rows) do
    local a = covering(entities, C + 5, y - 1)
    lu.assertTrue(a and a.name == input.belt.name and a.direction == "east", "A 행 " .. (y - 1))
    a_rows[y - 1] = true
  end
  return west_rows, a_rows, L, C
end

local function long_x(input, entities, x0, in_y)
  local w = input.machine.w
  local at = covering(entities, x0, in_y)
  if at and at.name == input.splitter then return x0 + w - 1 end
  return w == 3 and x0 + 2 or x0 + 1
end

local function three_machine_feeds(input, entities)
  local w = input.machine.w
  local b_rows, a_rows = three_belt_rows(input, entities)
  local is_b = {}
  for _, y in ipairs(b_rows) do is_b[y] = true end
  local feeds = {}
  for _, m in ipairs(entities) do
    if m.name == input.machine.name then
      local upper = a_rows[m.y + w + 1] == true
      local lower = is_b[m.y - 2] == true
      lu.assertTrue(upper ~= lower, "기계 " .. m.x .. "," .. m.y .. " 위치")
      local in_y = upper and m.y + w or m.y - 1
      local dir = upper and "south" or "north"
      local near = upper and m.y + w + 1 or m.y - 2
      local far = upper and m.y + w + 2 or m.y - 3
      feeds[#feeds + 1] = { m = m, in_y = in_y, dir = dir, near = near, far = far, upper = upper }
    end
  end
  return feeds, b_rows
end

TestBlock["test TC#222 재료 3종 블록은 열 쌍마다 재료 벨트 A·B 를 두고 기계마다 넣는 인서터는 가까운 벨트, 롱 인서터는 먼 벨트에서 집어 그 기계에 놓는다"] = function()
  for _, machine in ipairs({ F.am2(), em_plant() }) do
    local input = F.three({ machine = machine, belt = { name = "turbo-transport-belt", speed = 0.125 } })
    local entities = assert(block.generate(input)).blocks[1].entities
    local w = machine.w
    local feeds, b_rows = three_machine_feeds(input, entities)
    lu.assertTrue(#feeds > 0)
    lu.assertTrue(#b_rows > 1)
    for k = 2, #b_rows do lu.assertEquals(b_rows[k] - b_rows[k - 1], 2 * w + 8, "열 쌍 높이") end
    local longs = 0
    for _, e in ipairs(entities) do if e.name == input.long_inserter.name then longs = longs + 1 end end
    lu.assertEquals(longs, #feeds)
    for _, f in ipairs(feeds) do
      local x0 = f.m.x
      local d = PICK[f.dir]
      local tag = machine.name .. " " .. x0 .. "," .. f.m.y
      local pole = covering(entities, x0, f.in_y)
      lu.assertTrue(pole and (pole.name == input.pole.name or pole.name == input.splitter), "전주 " .. tag)
      local ins = covering(entities, x0 + math.floor(w / 2), f.in_y)
      lu.assertEquals(ins and ins.name, input.inserter, "넣는 인서터 " .. tag)
      lu.assertEquals(ins.direction, f.dir, "넣는 인서터 방향 " .. tag)
      local long = covering(entities, long_x(input, entities, x0, f.in_y), f.in_y)
      lu.assertEquals(long and long.name, input.long_inserter.name, "롱 인서터 " .. tag)
      lu.assertEquals(long.direction, f.dir, "롱 인서터 방향 " .. tag)
      local take = covering(entities, ins.x + d[1], ins.y + d[2])
      lu.assertTrue(take and take.name == input.belt.name and take.y == f.near, "넣는 인서터 집는 칸 " .. tag)
      lu.assertEquals(covering(entities, ins.x - d[1], ins.y - d[2]), f.m, "넣는 인서터 놓는 칸 " .. tag)
      local far = covering(entities, long.x + 2 * d[1], long.y + 2 * d[2])
      lu.assertTrue(far and far.name == input.belt.name and far.y == f.far, "롱 인서터 집는 칸 " .. tag)
      lu.assertEquals(covering(entities, long.x - 2 * d[1], long.y - 2 * d[2]), f.m, "롱 인서터 놓는 칸 " .. tag)
    end
  end
end

TestBlock["test TC#222 고체 재료 5종 레시피는 too_many_inputs, 롱 인서터가 없으면 too_many_ingredients 로 실패한다"] = function()
  local four = F.flying_robot_frame()
  four.ingredients[5] = { type = "item", name = "iron-plate", amount = 1 }
  local plan, err = block.generate(F.three({ recipe = four }))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_inputs" })
  local no_long = F.three()
  no_long.long_inserter = nil
  plan, err = block.generate(no_long)
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_ingredients" })
end

-- 지하 벨트 입구는 뒤에서 받은 줄을 출구로 그대로 넘긴다.
local function lane_flow_ug(input, entities, drops)
  local ug = input.underground.name
  local at = {}
  for _, e in ipairs(entities) do
    if e.name == input.belt.name or e.name == input.splitter or e.name == ug then
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do at[cell_key(x, y)] = { e = e, x = x, y = y, d = STEP[e.direction] } end
      end
    end
  end
  local function points_into(c, n) return c and c.x + c.d[1] == n.x and c.y + c.d[2] == n.y end
  local function enters(c, n)
    if n.e.name == input.splitter or (n.d[1] == c.d[1] and n.d[2] == c.d[2]) then return "keep" end
    lu.assertNotEquals(n.e.name, ug, "지하 벨트 옆 넣기 " .. cell_key(n.x, n.y))
    local back = at[cell_key(n.x - n.d[1], n.y - n.d[2])]
    local sides = 0
    for _, v in ipairs({ left_of(n.d), { -left_of(n.d)[1], -left_of(n.d)[2] } }) do
      if points_into(at[cell_key(n.x + v[1], n.y + v[2])], n) then sides = sides + 1 end
    end
    if not points_into(back, n) and sides == 1 then return "keep" end
    return lane_of(n.d, { c.x - n.x, c.y - n.y })
  end
  local seen, queue = {}, {}
  local function push(c, lane)
    local k = cell_key(c.x, c.y) .. lane
    if not seen[k] then seen[k] = true; queue[#queue + 1] = { c = c, lane = lane } end
  end
  for _, d in ipairs(drops) do
    local b = at[cell_key(d.to[1], d.to[2])]
    if b then push(b, lane_of(b.d, { d.to[1] - d.from[1], d.to[2] - d.from[2] })) end
  end
  local i = 1
  while queue[i] do
    local q = queue[i]
    i = i + 1
    local c = q.c
    if c.e.name == ug and c.e.type == "input" then
      for k = 1, input.underground.max + 1 do
        local o = at[cell_key(c.x + c.d[1] * k, c.y + c.d[2] * k)]
        if o and o.e.name == ug and o.e.direction == c.e.direction and o.e.type == "output" then
          lu.assertTrue(k <= input.underground.max, "지하 벨트 거리 " .. k)
          push(o, q.lane)
          break
        end
      end
    else
      local outs = {}
      if c.e.name == input.splitter then
        for x = c.e.x, c.e.x + c.e.w - 1 do
          for y = c.e.y, c.e.y + c.e.h - 1 do outs[#outs + 1] = at[cell_key(x, y)] end
        end
      else
        outs[1] = c
      end
      for _, o in ipairs(outs) do
        local n = at[cell_key(o.x + o.d[1], o.y + o.d[2])]
        if n then push(n, enters(o, n) == "keep" and q.lane or enters(o, n)) end
      end
    end
  end
  return seen
end

local function three_unload_drops(input, entities)
  local drops = {}
  for _, e in ipairs(entities) do
    if e.name == input.inserter then
      local d = PICK[e.direction]
      local from = covering(entities, e.x + d[1], e.y + d[2])
      if from and from.name == input.rail then
        lu.assertNotNil(e.filter, "하역 인서터 필터 " .. e.x .. "," .. e.y)
        drops[e.filter] = drops[e.filter] or {}
        local list = drops[e.filter]
        list[#list + 1] = { from = { e.x, e.y }, to = { e.x - d[1], e.y - d[2] }, at = e }
      end
    end
  end
  return drops
end

local function lanes_at(seen, k) return (seen[k .. "L"] and "L" or "") .. (seen[k .. "R"] and "R" or "") end

TestBlock["test TC#223 재료 3종 블록은 첫째·둘째 재료가 A 집는 칸마다 서로 다른 한 줄로, 셋째 재료가 B 집는 칸에 오고 섞이지 않는다"] = function()
  for _, input in ipairs({ F.three(), F.three({ target = 60 }), F.three({ machine = em_plant() }) }) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local drops = three_unload_drops(input, entities)
    local names = { "engine-unit", "advanced-circuit", "sulfur" }
    local seen = {}
    for _, n in ipairs(names) do
      lu.assertTrue(drops[n] and #drops[n] > 0, "하역 " .. n)
      seen[n] = lane_flow_ug(input, entities, drops[n])
    end
    local feeds = three_machine_feeds(input, entities)
    for _, f in ipairs(feeds) do
      local cells = {}
      local mid = f.m.x + math.floor(input.machine.w / 2)
      local lx = long_x(input, entities, f.m.x, f.in_y)
      cells[#cells + 1] = { mid, f.near }
      cells[#cells + 1] = { lx, f.far }
      for _, c in ipairs(cells) do
        local k = cell_key(c[1], c[2])
        local belt = covering(entities, c[1], c[2])
        local e_l, a_l, s_l = lanes_at(seen["engine-unit"], k), lanes_at(seen["advanced-circuit"], k),
          lanes_at(seen.sulfur, k)
        if belt.direction == "east" then
          lu.assertTrue(#e_l == 1 and #a_l == 1 and e_l ~= a_l, k .. " engine " .. e_l .. " circuit " .. a_l)
          lu.assertEquals(s_l, "", "A 에 섞인 셋째 재료 " .. k)
        else
          lu.assertEquals(belt.direction, "west", k)
          lu.assertTrue(#s_l >= 1, "B 에 오지 않는 셋째 재료 " .. k)
          lu.assertEquals(e_l .. a_l, "", "B 에 섞인 첫째·둘째 재료 " .. k)
        end
      end
    end
    local ends = inserter_ends(input, entities)
    lu.assertTrue(#ends.give > 0 and #ends.load > 0)
    for _, c in ipairs(ends.give) do
      local k = cell_key(c[1], c[2])
      for _, n in ipairs(names) do lu.assertEquals(lanes_at(seen[n], k), "", n .. " 이 섞이는 결과 벨트 " .. k) end
    end
    for _, c in ipairs(ends.load) do
      local k = cell_key(c[1], c[2])
      for _, n in ipairs(names) do lu.assertEquals(lanes_at(seen[n], k), "", n .. " 이 섞이는 적재 벨트 " .. k) end
    end
    assert_reaches(fluid_belt_flow(input, entities, ends.give), ends.load, "결과가 닿지 않는 적재 인서터")
  end
end

TestBlock["test TC#224 재료 3종 블록은 셋째 재료 하역 정거장을 동쪽 띠에 두고 건물이 겹치지 않으며 틀·전력·피뢰 범위 안이다"] = function()
  local input = F.three()
  local L = input.pitch - grid.CONST.B
  local entities = assert(block.generate(input)).blocks[1].entities
  local stops = stops_of(entities)
  for _, n in ipairs({ "하역 [item=engine-unit]", "하역 [item=advanced-circuit]", "하역 [item=sulfur]", "적재" }) do
    lu.assertNotNil(stops[n], n)
  end
  local n = 0
  for _ in pairs(stops) do n = n + 1 end
  lu.assertEquals(n, 4)
  lu.assertTrue(stops["하역 [item=sulfur]"].e.x >= L - grid.CONST.D)
  local drops = three_unload_drops(input, entities)
  for _, d in ipairs(drops.sulfur) do
    lu.assertEquals(d.at.x, L - 3)
    lu.assertEquals(d.at.direction, "east")
  end
  for _, d in ipairs(drops["engine-unit"]) do lu.assertEquals(d.at.y, 2) end
  for _, d in ipairs(drops["advanced-circuit"]) do lu.assertEquals(d.at.x, 2) end
  local used = {}
  for _, e in ipairs(entities) do
    if not BAND[e.name] then
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = cell_key(x, y)
          lu.assertNil(used[k], "겹침 " .. k .. " " .. e.name .. " / " .. tostring(used[k]))
          used[k] = e.name
        end
      end
    end
  end
  for _, i in ipairs({ F.three(), F.three({ target = 60 }), F.three({ machine = em_plant() }),
    F.three({ planet = "fulgora" }), F.three({ pole = { name = "medium-electric-pole", supply = 3.5, wire = 9 } }) }) do
    assert_inside_frame(i, true)
    assert_powered(i)
  end
  covered_by_rods(F.three({ planet = "fulgora" }))
  covered_by_rods(F.three({ planet = "fulgora", target = 60 }))
end

local function two_belt_sides(input)
  local L, C, D = input.pitch - grid.CONST.B, grid.CONST.C, grid.CONST.D
  local entities = assert(block.generate(input)).blocks[1].entities
  local stations, filters, long = {}, {}, 0
  for _, e in ipairs(entities) do
    if e.tags and e.tags.station then
      local side = e.y == 2 and "north" or e.x == 2 and "west" or e.x >= L - D and "east" or "other"
      stations[#stations + 1] = e.tags.station .. " " .. side
    end
    if e.name == input.inserter and e.filter then
      local side = (e.y == 2 and e.x >= C) and "north" or e.x == 2 and "west" or e.x == L - 3 and "east" or "other"
      filters[side .. " " .. e.filter] = true
    end
    if input.long_inserter and e.name == input.long_inserter.name then long = long + 1 end
  end
  table.sort(stations)
  return stations, filters, long
end

TestBlock["test TC#312 수량이 다른 재료 2종 레시피는 재료 두 벨트 틀이 크면 많이 드는 재료를 북쪽·서쪽, 적게 드는 재료를 동쪽에서 받는다"] = function()
  local input = F.three({ recipe = circuit() })
  local plan = assert(block.generate(input))
  lu.assertEquals(plan.limits.input, math.min(900 * 1 / 3, 900 / 2 * 1 / 1))
  local stations, filters, long = two_belt_sides(input)
  lu.assertEquals(stations, {
    "적재 other", "하역 [item=copper-cable] north", "하역 [item=copper-cable] west", "하역 [item=iron-plate] east",
  })
  lu.assertEquals(filters, {
    ["north copper-cable"] = true, ["west copper-cable"] = true, ["east iron-plate"] = true,
  })
  lu.assertTrue(long > 0)
  assert_inside_frame(input, true)
  assert_powered(input)
end

TestBlock["test TC#313 재료 2종 레시피는 롱 인서터·지하 벨트가 잠겼거나 재료 두 벨트 틀 용량이 크지 않으면 재료 벨트 하나 틀이다"] = function()
  local even = circuit()
  even.ingredients[2].amount = 1
  local slow = circuit()
  slow.energy = 1000
  local function locked(name)
    return setmetatable({}, { __index = function(_, k) return k ~= name end })
  end
  local cases = {
    F.three({ recipe = even }),
    F.three({ recipe = circuit(), enabled = locked("long-handed-inserter") }),
    F.three({ recipe = circuit(), enabled = locked("underground-belt") }),
    F.three({ recipe = slow }),
  }
  for i, input in ipairs(cases) do
    local stations, _, long = two_belt_sides(input)
    lu.assertEquals(stations, { "적재 other", "하역 [item=copper-cable] west", "하역 [item=iron-plate] north" }, "case " .. i)
    lu.assertEquals(long, 0, "case " .. i)
  end
end

local function three_turbo(overrides)
  local input = F.three({
    machine = { name = "assembling-machine-3", w = 3, speed = 1.25, base_productivity = 0 },
    belt = { name = "turbo-transport-belt", speed = 0.125 },
    inserter = "bulk-inserter", inserter_rotation = 0.04, inserter_hand = 1,
  })
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

TestBlock["test TC#225 재료 3종 블록 용량은 재료마다 한 줄이고 인서터 한도는 위·아래 기계 한도 식대로다"] = function()
  local plan = assert(block.generate(three_turbo()))
  local per_row = math.floor((90 - 2 * 14 - 2) / 3) - 1
  local pairs_ = math.floor((90 - 2 * 14) / (2 * 3 + 8))
  lu.assertEquals(plan.limits.input, 1200)
  lu.assertAlmostEquals(plan.limits.machine, pairs_ * 2 * per_row * 6.25, 1e-6)
  local pm = 6.25 / 60
  local upper = math.min(pm, 2.5, 2.73 * 2 / 5, 1.2 * 2 / 1) * 60
  local lower = math.min(pm, 2.5, 2.73 * 2 / 1, 1.2 * 2 / 5) * 60
  lu.assertAlmostEquals(plan.limits.inserter, pairs_ * per_row * (upper + lower), 1e-6)
  local l = plan.limits
  lu.assertEquals(plan.capacity, math.min(l.machine, l.output, l.input, l.inserter))

  plan = assert(block.generate(three_turbo({
    long_inserter = { name = "long-handed-inserter", rotation = 0.02, hand = 3 },
  })))
  upper = math.min(pm, 2.5, 2.73 * 2 / 5, 3.4 * 2 / 1) * 60
  lower = math.min(pm, 2.5, 2.73 * 2 / 1, 3.4 * 2 / 5) * 60
  lu.assertAlmostEquals(plan.limits.inserter, pairs_ * per_row * (upper + lower), 1e-6)

  plan = assert(block.generate(three_turbo({
    long_inserter = { name = "long-handed-inserter", rotation = 0.03, hand = 1 },
  })))
  upper = math.min(pm, 2.5, 2.73 * 2 / 5) * 60
  lower = math.min(pm, 2.5, 2.73 * 2 / 1) * 60
  lu.assertAlmostEquals(plan.limits.inserter, pairs_ * per_row * (upper + lower), 1e-6)

  plan = assert(block.generate(three_turbo({
    inserter_rotation = 0.05,
    long_inserter = { name = "long-handed-inserter", rotation = 0.03, hand = 1 },
  })))
  lu.assertNil(plan.limits.inserter)
end

TestBlock["test TC#226 재료 3종 블록은 롱 인서터·지하 벨트가 해금되지 않았으면 해금 기술과 함께 거부된다"] = function()
  for _, name in ipairs({ "long-handed-inserter", "underground-belt" }) do
    local plan, err = block.generate(F.three(with_locked({ name })))
    lu.assertNil(plan, name)
    lu.assertEquals(err, { code = "locked", tech = "tech-" .. name })
  end
  lu.assertNotNil(block.generate(F.production(with_locked({ "long-handed-inserter" }))))
end

TestBlock["test TC#327 고체 재료 4종 레시피는 재료 4종 최소 피치 이상이면 블록을 만들고 모자라면 그 피치를 알린다"] = function()
  lu.assertNotNil(block.generate(F.four()))
  local plan, err = block.generate(F.four({ pitch = 164 }))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "inputs_pitch", min = 166 })
  plan, err = block.generate(F.four({ cars = 4 }))
  lu.assertNotNil(plan, err and err.reason)
  plan, err = block.generate(F.four({ cars = 4, pitch = 148 }))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "inputs_pitch", min = 150 })
  local no_long = F.four()
  no_long.long_inserter = nil
  plan, err = block.generate(no_long)
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_ingredients" })
  no_long.pitch = 120
  plan, err = block.generate(no_long)
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_ingredients" }, "피치를 키워도 받을 수 없는 레시피")
  for _, name in ipairs({ "long-handed-inserter", "underground-belt" }) do
    plan, err = block.generate(F.four(with_locked({ name })))
    lu.assertNil(plan, name)
    lu.assertEquals(err, { code = "locked", tech = "tech-" .. name })
  end
  local five = F.flying_robot_frame()
  five.ingredients[5] = { type = "item", name = "iron-plate", amount = 1 }
  local fluid = F.flying_robot_frame()
  fluid.ingredients[4] = { type = "fluid", name = "lubricant", amount = 10 }
  for _, recipe in ipairs({ five, fluid }) do
    for _, pitch in ipairs({ 100, 166, 300 }) do
      plan, err = block.generate(F.four({ recipe = recipe, pitch = pitch }))
      lu.assertNil(plan)
      lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_inputs" })
    end
  end
end

TestBlock["test TC#328 재료 4종 블록은 많이 드는 두 재료가 A, 적게 드는 두 재료가 B 집는 칸마다 서로 다른 한 줄로 오고 섞이지 않는다"] = function()
  for _, input in ipairs({ F.four(), F.four({ target = 30 }), F.four({ machine = em_plant() }),
    F.four({ planet = "fulgora" }) }) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local drops = three_unload_drops(input, entities)
    local a = { "electronic-circuit", "battery" }
    local b = { "electric-engine-unit", "steel-plate" }
    local names = { a[1], a[2], b[1], b[2] }
    local seen = {}
    for _, n in ipairs(names) do
      lu.assertTrue(drops[n] and #drops[n] > 0, "하역 " .. n)
      seen[n] = lane_flow_ug(input, entities, drops[n])
    end
    local feeds = three_machine_feeds(input, entities)
    lu.assertTrue(#feeds > 0)
    for _, f in ipairs(feeds) do
      local mid = f.m.x + math.floor(input.machine.w / 2)
      for _, c in ipairs({ { mid, f.near }, { long_x(input, entities, f.m.x, f.in_y), f.far } }) do
        local k = cell_key(c[1], c[2])
        local belt = covering(entities, c[1], c[2])
        local here, other = a, b
        if belt.direction == "west" then here, other = b, a end
        local l1, l2 = lanes_at(seen[here[1]], k), lanes_at(seen[here[2]], k)
        local tag = k .. " " .. here[1] .. " " .. l1 .. " " .. here[2] .. " " .. l2
        lu.assertTrue(#l1 == 1 and #l2 == 1 and l1 ~= l2, tag)
        lu.assertEquals(lanes_at(seen[other[1]], k) .. lanes_at(seen[other[2]], k), "", "섞인 재료 " .. k)
      end
    end
    local ends = inserter_ends(input, entities)
    lu.assertTrue(#ends.give > 0 and #ends.load > 0)
    for _, list in ipairs({ ends.give, ends.load }) do
      for _, c in ipairs(list) do
        local k = cell_key(c[1], c[2])
        for _, n in ipairs(names) do lu.assertEquals(lanes_at(seen[n], k), "", n .. " 이 섞이는 결과 벨트 " .. k) end
      end
    end
    assert_reaches(fluid_belt_flow(input, entities, ends.give), ends.load, "결과가 닿지 않는 적재 인서터")
  end
end

TestBlock["test TC#329 재료 4종 블록은 동쪽 띠에 셋째·넷째 재료 하역 정거장을 두고 선로·건물이 겹치지 않으며 틀·전력·피뢰 범위 안이다"] = function()
  local input = F.four()
  local L, C, D = input.pitch - grid.CONST.B, grid.CONST.C, grid.CONST.D
  local plan = assert(block.generate(input))
  local entities = plan.blocks[1].entities
  local stops = stops_of(entities)
  local stop_n = 0
  for _ in pairs(stops) do stop_n = stop_n + 1 end
  lu.assertEquals(stop_n, 5)
  lu.assertEquals(stops["하역 [item=electronic-circuit]"].e.y, 2)
  lu.assertEquals(stops["하역 [item=battery]"].e.x, 2)
  local third, fourth = stops["하역 [item=electric-engine-unit]"].e, stops["하역 [item=steel-plate]"].e
  lu.assertTrue(third.x >= L - D and fourth.x >= L - D)
  lu.assertTrue(third.y < fourth.y, "셋째 재료 정거장이 북쪽")
  local drops = three_unload_drops(input, entities)
  for _, n in ipairs({ "electric-engine-unit", "steel-plate" }) do
    for _, d in ipairs(drops[n]) do
      lu.assertEquals(d.at.x, L - 3, n)
      lu.assertEquals(d.at.direction, "east", n)
    end
  end
  local S, run = grid.CONST.S, 36
  local outers, lines = {}, {}
  for _, t in ipairs(plan.blocks[1].tracks) do
    if t.branch and t.east then
      lu.assertEquals(t.outer.x, L + rails.TRACK_OFFSETS[1])
      outers[#outers + 1] = t.outer.y
    elseif t.east then
      lines[#lines + 1] = math.max(t.a.y, t.b.y)
    end
  end
  table.sort(outers)
  table.sort(lines)
  local shift = 2 * S + run
  lu.assertEquals(outers, { L - C - 2 * shift, L - C - shift, L - C - shift, L - C })
  lu.assertEquals(lines, { L - C - S - shift, L - C - S })
  lu.assertTrue(outers[1] >= C, "모서리 예약 밖 분기")
  local signals = {}
  for _, e in ipairs(entities) do
    if e.name == input.signal and e.x >= L - D then signals[#signals + 1] = e.y .. e.direction end
  end
  local expected = {}
  for _, e in ipairs(assert(block.generate(F.three({ pitch = 166 }))).blocks[1].entities) do
    if e.name == input.signal and e.x >= L - D then
      expected[#expected + 1] = e.y .. e.direction
      expected[#expected + 1] = (e.y - shift) .. e.direction
    end
  end
  table.sort(signals)
  table.sort(expected)
  lu.assertTrue(#expected > 0)
  lu.assertEquals(signals, expected, "남쪽 정거장 신호와 그 신호를 2S + run 북쪽으로 옮긴 신호")
  for _, i in ipairs({ F.four(), F.four({ target = 30 }), F.four({ machine = em_plant() }),
    F.four({ planet = "fulgora" }), F.four({ planet = "fulgora", target = 30 }),
    F.four({ cars = 6, pitch = 178 }), F.four({ pitch = 230 }), F.four({ machine = em_plant(), pitch = 230 }),
    F.four({ pole = { name = "medium-electric-pole", supply = 3.5, wire = 9 } }) }) do
    local used = {}
    for _, e in ipairs(assert(block.generate(i)).blocks[1].entities) do
      if not BAND[e.name] then
        for x = e.x, e.x + e.w - 1 do
          for y = e.y, e.y + e.h - 1 do
            local k = cell_key(x, y)
            lu.assertNil(used[k], i.pitch .. " 겹침 " .. k .. " " .. e.name .. " / " .. tostring(used[k]))
            used[k] = e.name
          end
        end
      end
    end
    assert_inside_frame(i, true)
    assert_powered(i)
  end
  covered_by_rods(F.four({ planet = "fulgora" }))
  covered_by_rods(F.four({ planet = "fulgora", target = 30 }))
end

TestBlock["test TC#330 재료 4종 블록 용량은 재료마다 한 줄이고 인서터 한도는 B 재료 수량을 셋째 + 넷째로 쓴다"] = function()
  local plan = assert(block.generate(F.four({
    machine = { name = "assembling-machine-3", w = 3, speed = 1.25, base_productivity = 0 },
    belt = { name = "turbo-transport-belt", speed = 0.125 },
    inserter = "bulk-inserter", inserter_rotation = 0.04, inserter_hand = 1, target = 100000,
  })))
  local L = 166 - 10
  local per_row = math.floor((L - 2 * 14 - 2) / 3) - 1
  local pairs_ = math.floor((L - 2 * 14) / (2 * 3 + 8))
  lu.assertEquals(plan.limits.input, 1800 / 3)
  local pm = 1.25 / 20
  local upper = math.min(pm, 2.5, 2.73 / 5, 1.2 / 2) * 60
  local lower = math.min(pm, 2.5, 2.73 / 2, 1.2 / 5) * 60
  lu.assertAlmostEquals(plan.limits.inserter, pairs_ * per_row * (upper + lower), 1e-6)
end

local function trunk_lanes(input, entities, drops)
  local by = { L = 0, R = 0 }
  for _, d in ipairs(drops) do
    local seen = lane_flow(input, entities, { d })
    local key = cell_key(90 - 14 - 1, 90 - 5)
    local lane = (seen[key .. "L"] and "L") or (seen[key .. "R"] and "R")
    lu.assertNotNil(lane, "결과가 간선에 닿지 않는 자리 " .. cell_key(d.from[1], d.from[2]))
    by[lane] = by[lane] + 1
    d.lane = lane
  end
  return by
end

local function output_drops(input, entities)
  local occ = {}
  for _, e in ipairs(entities) do
    if e.name == input.machine.name then
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do occ[cell_key(x, y)] = e end
      end
    end
  end
  local drops = {}
  for _, e in ipairs(entities) do
    if e.name == input.inserter then
      local d = STEP[e.direction]
      local m = occ[cell_key(e.x + d[1], e.y + d[2])]
      local to = { e.x - d[1], e.y - d[2] }
      if m and not occ[cell_key(to[1], to[2])] then
        drops[#drops + 1] = { from = { e.x, e.y }, to = to, machine = m }
      end
    end
  end
  return drops
end

local function one_to_one(energy)
  return {
    name = "x-plate", energy = energy,
    ingredients = { { type = "item", name = "x-ore", amount = 1 } },
    results = { { type = "item", name = "x-plate", amount = 1 } },
  }
end

TestBlock["test TC#228 생산 블록 결과 간선 한도는 간선 줄마다 min(줄 기계 수 × e, P ÷ 2) 의 합이다"] = function()
  local input = F.production({ recipe = one_to_one(0.5), target = 900 })
  local plan = assert(block.generate(input))
  lu.assertEquals(plan.limits.output, 900)
  lu.assertEquals(plan.capacity, 900)
  local drops = output_drops(input, plan.blocks[1].entities)
  lu.assertEquals(#drops, 10)
  local by = trunk_lanes(input, plan.blocks[1].entities, drops)
  lu.assertEquals(by, { L = 5, R = 5 })
  local head_y
  for _, d in ipairs(drops) do head_y = math.min(head_y or math.huge, d.machine.y) end
  for _, d in ipairs(drops) do
    lu.assertEquals(d.lane == "L", d.machine.y == head_y, "간선 동쪽 줄은 머리 행 기계만 " .. cell_key(d.from[1], d.from[2]))
  end
end

TestBlock["test TC#228 기계당 생산량이 P ÷ 2 를 넘으면 줄마다 한 대씩 놓인다"] = function()
  local input = F.production({ recipe = one_to_one(0.05), target = 900 })
  local plan = assert(block.generate(input))
  lu.assertEquals(plan.limits.output, 900)
  local drops = output_drops(input, plan.blocks[1].entities)
  lu.assertEquals(#drops, 2)
  lu.assertEquals(trunk_lanes(input, plan.blocks[1].entities, drops), { L = 1, R = 1 })
end

TestBlock["test TC#228 인서터 한도가 기계당 생산량보다 낮으면 기계 수와 줄 한도를 인서터 한도로 센다"] = function()
  local input = F.production({
    belt = { name = "turbo-transport-belt", speed = 0.125 }, inserter_rotation = 0.014, inserter_hand = 1,
    recipe = one_to_one(0.5), target = 2000,
  })
  local plan = assert(block.generate(input))
  local slots = plan.limits.machine / 90
  local e = math.min(90, plan.limits.inserter / slots, 1800)
  local k = math.max(1, math.floor(1800 / e))
  lu.assertTrue(e < 90)
  local per_row = 20
  local head = math.min(math.min(per_row, k) * e, 1800)
  lu.assertAlmostEquals(plan.limits.output, head + math.min(math.min(slots - per_row, k) * e, 1800), 1e-6)
  local drops = output_drops(input, plan.blocks[1].entities)
  lu.assertEquals(#drops, math.ceil(math.min(2000, plan.capacity) / e))
  local by = trunk_lanes(input, plan.blocks[1].entities, drops)
  lu.assertTrue(by.L <= k and by.R <= k)
end

TestBlock["test TC#228 2 × k × e 가 다른 최소 제약 이상인 블록은 용량·기계 수가 그대로다"] = function()
  local input = F.production({ target = 450 })
  local plan = assert(block.generate(input))
  lu.assertEquals(plan.capacity, 450)
  lu.assertEquals(#output_drops(input, plan.blocks[1].entities), 5)
end

local function drill_drops(input, entities)
  local drops = {}
  for _, e in ipairs(entities) do
    if e.name == input.drill.name then
      local d = STEP[e.direction]
      local w = input.drill.w
      local mid = e.x + math.floor(w / 2)
      local to = d[2] > 0 and { mid, e.y + w } or { mid, e.y - 1 }
      drops[#drops + 1] = { from = { mid, to[2] + d[2] }, to = to, machine = e }
    end
  end
  return drops
end

TestBlock["test TC#229 채굴 블록 용량은 간선 줄마다 min(채굴기 수 × e, P ÷ 2) 의 합이고 줄마다 k 대 이하다"] = function()
  local input = F.mining({ target = 900 })
  local plan = assert(block.generate(input))
  lu.assertEquals(plan.capacity, 900)
  local drops = drill_drops(input, plan.blocks[1].entities)
  lu.assertEquals(#drops, 30)
  lu.assertEquals(trunk_lanes(input, plan.blocks[1].entities, drops), { L = 15, R = 15 })
  local full = {}
  for x = 0, 89 do
    for y = 0, 89 do full[#full + 1] = { x = x, y = y } end
  end
  local big = F.mining({ target = 100000, resource = { name = "iron-ore", mining_time = 1, tiles = full } })
  local ents = assert(block.generate(big)).blocks[1].entities
  lu.assertEquals(count(ents, big.stop), 2)
  local west = math.huge
  for _, e in ipairs(ents) do
    if e.name == big.inserter and e.y < 10 then west = math.min(west, e.x) end
  end
  local ends = { cell_key(west, 3), cell_key(90 - 14 - 1, 90 - 5) }
  local by = {}
  for _, d in ipairs(drill_drops(big, ents)) do
    local seen, hit = lane_flow(big, ents, { d }), 0
    for _, key in ipairs(ends) do
      for _, ln in ipairs({ "L", "R" }) do
        if seen[key .. ln] then by[key .. ln], hit = (by[key .. ln] or 0) + 1, hit + 1 end
      end
    end
    lu.assertEquals(hit, 1)
  end
  for key, n in pairs(by) do lu.assertTrue(n <= 15, key .. " " .. n) end
end

TestBlock["test TC#229 자원이 첫 열 쌍 위쪽 행에만 있으면 용량이 P ÷ 2 다"] = function()
  local tiles = {}
  for x = 14, 75 do tiles[#tiles + 1] = { x = x, y = 14 } end
  local input = F.mining({ target = 2000, resource = { name = "iron-ore", mining_time = 1, tiles = tiles } })
  local plan = assert(block.generate(input))
  lu.assertEquals(plan.capacity, 450)
  local drops = drill_drops(input, plan.blocks[1].entities)
  lu.assertEquals(#drops, 15)
  lu.assertEquals(trunk_lanes(input, plan.blocks[1].entities, drops), { L = 15, R = 0 })
end

TestBlock["test TC#228 재료 3종 블록은 줄 기계 수 k 에 위·아래 기계 한도 중 큰 값, 줄 합에 평균을 쓴다"] = function()
  local recipe = F.chemical_science()
  recipe.energy = 0.5
  local plan = assert(block.generate(three_turbo({ recipe = recipe, target = 100000 })))
  local upper = math.min(2.5, 2.73 * 2 / 5, 1.2 * 2 / 1) * 60
  local lower = math.min(2.5, 2.73 * 2 / 1, 1.2 * 2 / 5) * 60
  local e = (upper + lower) / 2
  local k = math.floor(1800 / upper)
  local per_row = math.floor((90 - 2 * 14 - 2) / 3) - 1
  local slots = plan.limits.machine / plan.per_machine
  local expected = math.min(math.min(per_row, k) * e, 1800) + math.min(math.min(slots - per_row, k) * e, 1800)
  lu.assertAlmostEquals(plan.limits.output, expected, 1e-6)
  local k_avg = math.floor(1800 / e)
  local by_avg = math.min(math.min(per_row, k_avg) * e, 1800) + math.min(math.min(slots - per_row, k_avg) * e, 1800)
  lu.assertNotAlmostEquals(by_avg, expected, 1e-6)
end

TestBlock["test TC#228 벨트 쌓아 놓기에서도 줄 한도는 P ÷ 2 다"] = function()
  local input = F.production({ recipe = one_to_one(0.05), target = 900, inserter_belt_stack = true })
  local plan = assert(block.generate(input))
  lu.assertEquals(plan.limits.output, 900)
  lu.assertEquals(#output_drops(input, plan.blocks[1].entities), 2)
end

TestBlock["test TC#228 블록이 여럿이면 앞 블록 기계 수는 ceil(용량 ÷ e) 다"] = function()
  local input = F.production({
    belt = { name = "turbo-transport-belt", speed = 0.125 }, inserter_rotation = 0.014, inserter_hand = 1,
    recipe = one_to_one(0.5), target = 100000,
  })
  local plan = assert(block.generate(input))
  lu.assertTrue(#plan.blocks >= 2)
  local slots = plan.limits.machine / 90
  local e = math.min(90, plan.limits.inserter / slots, 1800)
  lu.assertEquals(#output_drops(input, plan.blocks[1].entities), math.ceil(plan.capacity / e))
  local total = 0
  for _, b in ipairs(plan.blocks) do total = total + #output_drops(input, b.entities) end
  lu.assertEquals(plan.machines, total)
  lu.assertTrue(plan.machines > math.ceil(100000 / 90))
end

local function oil_inputs()
  return {
    F.oil(),
    F.oil({ target = 3000 }),
    F.oil({ pitch = 102 }),
    F.oil({ planet = "fulgora" }),
  }
end

local function oil_cracking(extra)
  local list = { { recipe = F.light_cracking(), machine = F.chem() }, { recipe = F.cracking(), machine = F.chem() } }
  for _, c in ipairs(extra or {}) do list[#list + 1] = c end
  return list
end

-- 띠 건물(분기 선로·신호)은 블록 밖 철도 띠에 있어 칸 색인에서 뺀다.
local function oil_cells(entities)
  local at = {}
  for _, e in ipairs(entities) do
    if not e.band then
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = cell_key(x, y)
          lu.assertNil(at[k], e.name .. " overlaps " .. (at[k] and at[k].name or "") .. " at " .. k)
          at[k] = e
        end
      end
    end
  end
  return at
end

-- 정유 기계는 유체 상자마다, 분해 기계는 입력 모서리마다와 출력 모서리 묶음을 노드로 둔다.
local function oil_network(input, entities)
  local at = oil_cells(entities)
  local chem = input.cracking[1].machine.name
  local nodes, port_at = {}, {}
  local function add(e, side, ports)
    nodes[#nodes + 1] = { e = e, side = side, ports = ports, links = {} }
    for _, p in ipairs(ports) do port_at[cell_key(p[1], p[2]) .. ">" .. cell_key(p[3], p[4])] = #nodes end
  end
  local function edge(px, py, dir)
    local s = FSTEP[dir]
    return { px, py, px + s[1], py + s[2] }
  end
  for _, e in ipairs(entities) do
    if e.name == input.machine.name then
      local cx, cy = e.x + 2, e.y + 2
      local t = e.direction == "south" and -1 or 1
      local function port(c)
        return edge(cx + t * c.x, cy + t * c.y, ((c.dir == 8) == (t == 1)) and "south" or "north")
      end
      for i, c in ipairs(input.machine.fluid_inputs) do add(e, "in" .. i, { port(c) }) end
      for i, c in ipairs(input.machine.fluid_outputs) do add(e, "out" .. i, { port(c) }) end
    elseif e.name == chem then
      lu.assertEquals(e.direction, "north")
      add(e, "in1", { edge(e.x, e.y, "north") })
      add(e, "in2", { edge(e.x + 2, e.y, "north") })
      add(e, "out", { edge(e.x, e.y + 2, "south"), edge(e.x + 2, e.y + 2, "south") })
    elseif e.name == input.pipe or e.name == input.pipe_to_ground.name or e.name == input.pump.name then
      add(e, "pipe", fluid_ports(input, e))
    end
  end
  for _, n in ipairs(nodes) do
    for _, p in ipairs(n.ports) do
      local j = port_at[cell_key(p[3], p[4]) .. ">" .. cell_key(p[1], p[2])]
      if j then n.links[#n.links + 1] = j end
    end
    if n.e.name == input.pipe_to_ground.name then
      local back = FSTEP[OPPOSITE[n.e.direction]]
      for k = 1, input.pipe_to_ground.max + 1 do
        local c = at[cell_key(n.e.x + back[1] * k, n.e.y + back[2] * k)]
        if c and c.name == input.pipe_to_ground.name then
          if c.direction == OPPOSITE[n.e.direction] then
            lu.assertTrue(k <= input.pipe_to_ground.max, "지하 배관 거리 " .. k)
            for j, m in ipairs(nodes) do if m.e == c then n.links[#n.links + 1] = j end end
          end
          break
        end
      end
    end
  end
  return nodes
end

TestBlock["test TC#242 정유 기계 판정은 5칸·입력 (−1, 2)·(1, 2) 남향·출력 (−2, −2)·(0, −2)·(2, −2) 북향 순서인 기계만 참이다"] = function()
  lu.assertTrue(block.refinery_machine(F.refinery()))
  lu.assertFalse(block.refinery_machine(F.foundry()))
  lu.assertFalse(block.refinery_machine(F.chem()))
  lu.assertFalse(block.refinery_machine(F.am2()))
  local swapped = F.refinery()
  swapped.fluid_outputs[1], swapped.fluid_outputs[3] = swapped.fluid_outputs[3], swapped.fluid_outputs[1]
  lu.assertFalse(block.refinery_machine(swapped))
end

TestBlock["test TC#242 분해 사슬 판정은 정유 결과를 차례로 분해하는 두 레시피와 물·원유를 고른다"] = function()
  local chain = block.refinery_chain(F.advanced_oil(), oil_cracking({ { recipe = F.sulfur(), machine = F.chem() } }))
  lu.assertNotNil(chain)
  lu.assertEquals(
    { chain.x, chain.y, chain.z, chain.water, chain.crude, chain.x_crack.recipe.name, chain.y_crack.recipe.name },
    { "heavy-oil", "light-oil", "petroleum-gas", "water", "crude-oil", "heavy-oil-cracking", "light-oil-cracking" })
  lu.assertNil(block.refinery_chain(F.advanced_oil(), { { recipe = F.cracking(), machine = F.chem() } }))
  lu.assertNil(block.refinery_chain(F.advanced_oil(), {}))
  local steam = F.light_cracking()
  steam.ingredients[1].name = "steam"
  lu.assertNil(block.refinery_chain(F.advanced_oil(), { { recipe = steam, machine = F.chem() },
    { recipe = F.cracking(), machine = F.chem() } }))
  local second = F.light_cracking()
  second.ingredients[1], second.ingredients[2] = second.ingredients[2], second.ingredients[1]
  lu.assertNil(block.refinery_chain(F.advanced_oil(), { { recipe = second, machine = F.chem() },
    { recipe = F.cracking(), machine = F.chem() } }))
  local boxed = F.advanced_oil()
  boxed.results[1].box = 2
  lu.assertNil(block.refinery_chain(boxed, oil_cracking()))
  local same = F.advanced_oil()
  same.results[1].box = 1
  lu.assertNotNil(block.refinery_chain(same, oil_cracking()))
end

TestBlock["test TC#243 정유 블록은 서쪽 원유·동쪽 물 하역·남쪽 유체 적재만 두고 정유소 행과 분해 행을 규칙대로 쌓는다"] = function()
  for _, input in ipairs(oil_inputs()) do
    local plan = assert(block.generate(input))
    local entities = plan.blocks[1].entities
    local L, C = input.pitch - grid.CONST.B, grid.CONST.C
    oil_cells(entities)
    local stops = {}
    for name, s in pairs(stops_of(entities)) do stops[#stops + 1] = name .. " " .. s.e.direction end
    table.sort(stops)
    lu.assertEquals(stops, { "유체 적재 west", "하역 [fluid=crude-oil] north", "하역 [fluid=water] south" })
    for _, e in ipairs(entities) do
      for _, bad in ipairs({ input.inserter, input.belt.name, input.splitter, input.underground.name }) do
        lu.assertNotEquals(e.name, bad, e.name .. " at " .. e.x .. "," .. e.y)
      end
    end
    local refs, chems = {}, {}
    for _, e in ipairs(entities) do
      if e.name == input.machine.name then
        lu.assertEquals(e.recipe, input.recipe.name)
        refs[e.y] = refs[e.y] or {}
        table.insert(refs[e.y], e)
      elseif e.name == input.cracking[1].machine.name then
        chems[e.y] = chems[e.y] or {}
        table.insert(chems[e.y], e)
      end
    end
    local ys = {}
    for y in pairs(refs) do ys[#ys + 1] = y end
    table.sort(ys)
    lu.assertTrue(#ys > 0)
    local last_line
    for i, y in ipairs(ys) do
      local k, south = math.floor((i - 1) / 2), i % 2 == 0
      lu.assertEquals(y, C + 7 + 22 * k + (south and 10 or 0))
      local x0 = C + 2 + k % 5 + (south and 2 or 0)
      table.sort(refs[y], function(a, b) return a.x < b.x end)
      for j, e in ipairs(refs[y]) do
        lu.assertEquals({ e.x, e.direction }, { x0 + 5 * (j - 1), south and "south" or "north" }, "row " .. y)
        lu.assertTrue(e.x + 4 <= L - C - 7)
      end
      if input.target == 100000 and i < #ys then
        lu.assertEquals(#refs[y], math.floor((L - C - 7 - x0 - 4) / 5) + 1, "row " .. y)
      end
      last_line = south and y + 10 or y + 8
    end
    local cys = {}
    for y in pairs(chems) do cys[#cys + 1] = y end
    table.sort(cys)
    lu.assertTrue(#cys > 0)
    local seen_light = false
    for i, y in ipairs(cys) do
      lu.assertEquals(y, last_line + 6 + 9 * (i - 1), "cracking row " .. i)
      table.sort(chems[y], function(a, b) return a.x < b.x end)
      local recipe = chems[y][1].recipe
      if recipe == "light-oil-cracking" then seen_light = true else
        lu.assertEquals(recipe, "heavy-oil-cracking")
        lu.assertFalse(seen_light)
      end
      for j, e in ipairs(chems[y]) do
        lu.assertEquals({ e.x, e.direction, e.recipe }, { C + 2 + 4 * (j - 1), "north", recipe })
        lu.assertTrue(e.x + 2 <= L - C - 7)
      end
    end
    lu.assertTrue(seen_light)
    assert_inside_frame(input, true)
    assert_powered(input)
    if input.planet == "fulgora" then covered_by_rods(input) end
  end
end

TestBlock["test TC#244 정유 블록의 원유·물·X·Y·Z 망은 서로 다르고 기계 연결마다 맞는 망에 닿는다"] = function()
  for _, input in ipairs(oil_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local nodes = oil_network(input, entities)
    local pump_net = { east = "crude", west = "water", south = "z" }
    local start = {}
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name then
        local net = pump_net[n.e.direction]
        lu.assertNotNil(net, "pump " .. n.e.direction)
        start[net] = start[net] or i
      elseif n.e.name == input.machine.name and (n.side == "out1" or n.side == "out2") then
        local net = n.side == "out1" and "x" or "y"
        start[net] = start[net] or i
      end
    end
    local nets = {}
    for _, name in ipairs({ "crude", "water", "x", "y", "z" }) do
      lu.assertNotNil(start[name], name)
      nets[name] = fluid_reach(nodes, start[name])
    end
    local refinery = { in1 = "water", in2 = "crude", out1 = "x", out2 = "y", out3 = "z" }
    local crack = {
      ["heavy-oil-cracking"] = { in1 = "water", in2 = "x", out = "y" },
      ["light-oil-cracking"] = { in1 = "water", in2 = "y", out = "z" },
    }
    local checked = 0
    for i, n in ipairs(nodes) do
      local at = n.e.name .. " " .. n.side .. " at " .. n.e.x .. "," .. n.e.y
      local hits = {}
      for _, name in ipairs({ "crude", "water", "x", "y", "z" }) do
        if nets[name][i] then hits[#hits + 1] = name end
      end
      lu.assertTrue(#hits <= 1, at .. " joins " .. table.concat(hits, ","))
      local want
      if n.e.name == input.machine.name then want = refinery[n.side]
      elseif n.e.name == input.cracking[1].machine.name then want = crack[n.e.recipe][n.side]
      elseif n.e.name == input.pump.name then want = pump_net[n.e.direction] end
      if want then
        lu.assertEquals(hits[1], want, at)
        checked = checked + 1
      end
    end
    lu.assertTrue(checked > 0)
  end
end

TestBlock["test TC#245 정유 블록 용량·분해 기계 수·재료 줄은 정유소당 석유 가스와 펌프 양으로 센다"] = function()
  for _, input in ipairs({ F.oil(), F.oil({ target = 3000 }), F.oil({ research_prod = 0.1 }) }) do
    local plan = assert(block.generate(input))
    local c = 60 * input.machine.speed / input.recipe.energy
    local prod = 1 + (input.research_prod or 0)
    local X, Y, Z = 25 * prod, 45 * prod, 55 * prod
    local cc = 60 * 1 / 2
    local per = c * (Z + (Y + X * 30 / 40) * 20 / 30)
    lu.assertAlmostEquals(plan.per_machine, per, 1e-6)
    local pump = 3 * (35 / 7 - 1) * 1200 * 60
    local crude, water = c * 100, c * 50 + c * X / 40 * 30 + (c * Y + c * X * 30 / 40) / 30 * 30
    lu.assertAlmostEquals(plan.limits.machine, 20 * per, 1e-6)
    lu.assertAlmostEquals(plan.limits.input, pump / crude * per, 1e-6)
    lu.assertAlmostEquals(plan.limits.fluid, pump / water * per, 1e-6)
    lu.assertAlmostEquals(plan.limits.output, pump, 1e-6)
    lu.assertAlmostEquals(plan.capacity, 20 * per, 1e-6)
    lu.assertEquals(plan.blocks_needed, math.ceil(input.target / plan.capacity))
    local total = 0
    for i, b in ipairs(plan.blocks) do
      local block_target = i < #plan.blocks and plan.capacity or input.target - (#plan.blocks - 1) * plan.capacity
      local R = math.ceil(block_target / per - 1e-9)
      local n, xc, yc = 0, 0, 0
      for _, e in ipairs(b.entities) do
        if e.name == input.machine.name then n = n + 1 end
        if e.recipe == "heavy-oil-cracking" then xc = xc + 1 end
        if e.recipe == "light-oil-cracking" then yc = yc + 1 end
      end
      lu.assertEquals(n, R, "block " .. i)
      local xs = R * c * X
      lu.assertEquals(xc, math.ceil(xs / (cc * 40) - 1e-9), "block " .. i)
      lu.assertEquals(yc, math.ceil((R * c * Y + xs * 30 / 40) / (cc * 30) - 1e-9), "block " .. i)
      total = total + n
    end
    lu.assertEquals(plan.machines, total)
    local lines = {}
    for _, l in ipairs(plan.ingredients) do lines[#lines + 1] = l.icon end
    lu.assertEquals(lines, { "[fluid=crude-oil]", "[fluid=water]" })
    lu.assertAlmostEquals(plan.ingredients[1].rate, input.target / per * crude, 1e-6)
    lu.assertAlmostEquals(plan.ingredients[2].rate, input.target / per * water, 1e-6)
  end
end

TestBlock["test TC#246 정유 블록은 분해 레시피·분해 기계 잠금을 알리고 벨트·인서터 잠금과 무관하다"] = function()
  local cases = {
    { { "heavy-oil-cracking" }, "tech-heavy-oil-cracking" },
    { { "light-oil-cracking" }, "tech-light-oil-cracking" },
    { { "chemical-plant" }, "tech-chemical-plant" },
    { { "oil-refinery", "chemical-plant" }, "tech-oil-refinery" },
  }
  for _, case in ipairs(cases) do
    local plan, err = block.generate(F.oil(with_locked(case[1])))
    lu.assertNil(plan)
    lu.assertEquals(err, { code = "locked", tech = case[2] })
  end
  lu.assertNotNil(block.generate(F.oil(with_locked({ "transport-belt", "inserter", "splitter", "underground-belt" }))))
end

TestBlock["test TC#247 분해 사슬이 없는 고급 원유 처리와 기본 원유 처리는 유체 모양으로 거부된다"] = function()
  local cases = {
    F.oil({ cracking = {} }),
    F.oil({ cracking = { { recipe = F.cracking(), machine = F.chem() } } }),
    F.oil({ recipe = F.basic_oil() }),
  }
  for _, input in ipairs(cases) do
    local plan, err = block.generate(input)
    lu.assertNil(plan)
    lu.assertEquals(err, { code = "does_not_fit", reason = "fluid" })
  end
end

TestBlock["test TC#250 재료가 4종 이상인 레시피는 기계와 무관하게 재료 정거장 수 초과로 거부된다"] = function()
  local function recipe(ings, res)
    local list = {}
    for _, i in ipairs(ings) do list[#list + 1] = { type = i[1], name = i[2], amount = 1 } end
    local out = {}
    for _, r in ipairs(res) do out[#out + 1] = { type = r[1], name = r[2], amount = 1 } end
    return { name = "superconductor", energy = 5, ingredients = list, results = out }
  end
  local a, b, c, d = { "item", "a" }, { "item", "b" }, { "item", "c" }, { "item", "d" }
  local oil, water, x = { "fluid", "light-oil" }, { "fluid", "water" }, { "fluid", "x" }
  local em = {
    name = "electromagnetic-plant", w = 4, speed = 2, base_productivity = 0.5,
    fluid_inputs = { { x = -1.5, y = 0.5, dir = 12 }, { x = 1.5, y = -0.5, dir = 4 } },
    fluid_outputs = { { x = 0.5, y = 1.5, dir = 8 }, { x = -0.5, y = -1.5, dir = 0 } },
  }
  local long = { name = "long-handed-inserter", rotation = 0.02, hand = 1 }
  local shapes = {
    recipe({ a, b, c, oil }, { a }),
    recipe({ a, b, c, d, oil }, { a }),
    recipe({ a, b, water, oil }, { a }),
    recipe({ a, b, c, oil }, { x }),
    recipe({ oil, a, b, c }, { a }),
  }
  for i, r in ipairs(shapes) do
    for _, m in ipairs({ em, F.chem(), F.foundry(), F.am3() }) do
      local plan, err = block.generate(F.fluid({ recipe = r, machine = m, long_inserter = long }))
      lu.assertNil(plan, "shape " .. i .. " " .. m.name)
      lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_inputs" }, "shape " .. i .. " " .. m.name)
    end
  end
  local spoiling = recipe({ a, b, c, oil }, { a })
  spoiling.ingredients[1].spoils = true
  local _, err = block.generate(F.fluid({ recipe = spoiling, machine = em }))
  lu.assertEquals(err, { code = "does_not_fit", reason = "spoils" })
  _, err = block.generate(F.three({ recipe = recipe({ a, b, c, d, { "item", "e" } }, { a }) }))
  lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_inputs" })
end

local function middle(recipe, overrides)
  local m = { recipe = recipe, research_prod = 0, enabled = true, machine_ok = true }
  for k, v in pairs(overrides or {}) do m[k] = v end
  return m
end

local function staged(overrides)
  local input = F.production({
    recipe = circuit(), target = 2000, intermediates = { ["copper-cable"] = middle(cable()) },
  })
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

local function stations_of(input)
  local stations = two_belt_sides(input)
  return stations
end

TestBlock["test TC#348 중간재가 있으면 기계 행에 중간재 기계와 결과 기계를 짝으로 두고 원재료만 하역한다"] = function()
  local input = staged()
  local plan = assert(block.generate(input))
  local entities = plan.blocks[1].entities
  local w = input.machine.w
  local at = {}
  for _, e in ipairs(entities) do at[e.x .. "," .. e.y] = e end
  local cables, circuits = 0, 0
  for _, e in ipairs(entities) do
    if e.name == input.machine.name then
      local mid = e.x + math.floor(w / 2)
      local feeds = 0
      for _, y in ipairs({ e.y - 1, e.y + w }) do
        local i = at[mid .. "," .. y]
        if i and i.name == input.inserter then feeds = feeds + 1 end
      end
      if e.recipe == "copper-cable" then
        cables = cables + 1
        lu.assertEquals(feeds, 1, "중간재 기계는 넣는 인서터만")
        local partner = at[(e.x + w + 1) .. "," .. e.y]
        lu.assertTrue(partner and partner.recipe == "electronic-circuit", "중간재 기계 동쪽 짝")
        local between = at[(e.x + w) .. "," .. (e.y + math.floor(w / 2))]
        lu.assertTrue(between and between.name == input.inserter and between.direction == "west", "사이 인서터")
      else
        circuits = circuits + 1
        lu.assertEquals(e.recipe, "electronic-circuit")
        lu.assertEquals(feeds, 2, "결과 기계는 넣는·빼는 인서터")
        local partner = at[(e.x - w - 1) .. "," .. e.y]
        lu.assertTrue(partner and partner.recipe == "copper-cable", "결과 기계 서쪽 짝")
      end
    end
  end
  lu.assertTrue(circuits > 0)
  lu.assertEquals(cables, circuits)
  local used = {}
  local kinds = {
    [input.machine.name] = true, [input.inserter] = true, [input.pole.name] = true, [input.belt.name] = true,
  }
  for _, e in ipairs(entities) do
    if kinds[e.name] then
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          lu.assertNil(used[x .. "," .. y], "겹침 " .. e.name .. " at " .. x .. "," .. y)
          used[x .. "," .. y] = true
        end
      end
    end
  end
  lu.assertEquals(stations_of(input), { "적재 other", "하역 [item=copper-plate] west", "하역 [item=iron-plate] north" })
  lu.assertEquals(plan.stage, { item = "copper-cable", machines = plan.machines })
  lu.assertEquals(plan.ingredients, {
    { icon = "[item=copper-plate]", rate = 3000 }, { icon = "[item=iron-plate]", rate = 2000 },
  })
  assert_inside_frame(input)
  assert_powered(input)
end

TestBlock["test TC#349 2단 블록의 기계당 생산량·재료 간선·인서터 한도는 중간재 기계와 사이 인서터를 반영한다"] = function()
  local plan = assert(block.generate(staged({ inserter_rotation = 0.014, inserter_hand = 1 })))
  lu.assertEquals(plan.per_machine, 60)
  lu.assertEquals(plan.limits.input, 300)
  local machines = plan.limits.machine / plan.per_machine
  lu.assertAlmostEquals(plan.limits.inserter, machines * (1 * 0.014 * 60) / 3 * 60, 1e-9)
  lu.assertEquals(plan.capacity, 300)
  local prod = assert(block.generate(staged({
    intermediates = { ["copper-cable"] = middle(cable(), { research_prod = 0.5 }) },
  })))
  lu.assertEquals(prod.per_machine, 90)
  lu.assertEquals(prod.limits.input, 450)
end

TestBlock["test TC#350 중간재 조건을 만족하지 않으면 2단 블록이 아니고 두 재료가 중간재면 많이 드는 쪽을 고른다"] = function()
  local two = cable()
  two.ingredients[2] = { type = "item", name = "tin", amount = 1 }
  local wet = cable()
  wet.ingredients[2] = { type = "fluid", name = "water", amount = 1 }
  local double = cable()
  double.results[2] = { type = "item", name = "scrap", amount = 1 }
  local cases = {
    { ["copper-cable"] = middle(cable(), { enabled = false }) },
    { ["copper-cable"] = middle(two) },
    { ["copper-cable"] = middle(wet) },
    { ["copper-cable"] = middle(double) },
    { ["copper-cable"] = middle(cable(), { machine_ok = false }) },
  }
  for i, m in ipairs(cases) do
    local input = staged({ intermediates = m })
    local plan = assert(block.generate(input))
    lu.assertNil(plan.stage, "case " .. i)
    lu.assertEquals(stations_of(input), { "적재 other", "하역 [item=copper-cable] west", "하역 [item=iron-plate] north" })
  end
  local one = { name = "x", energy = 1, ingredients = { { type = "item", name = "copper-cable", amount = 3 } },
    results = { { type = "item", name = "x", amount = 1 } } }
  lu.assertNil(assert(block.generate(staged({ recipe = one }))).stage)
  local three = F.three({ intermediates = { ["copper-cable"] = middle(cable()) } })
  three.recipe.ingredients[1] = { type = "item", name = "copper-cable", amount = 3 }
  lu.assertNil(assert(block.generate(three)).stage)

  local gear = F.gear()
  local both = circuit()
  both.ingredients[1] = { type = "item", name = "iron-gear-wheel", amount = 1 }
  local input = staged({ recipe = both, intermediates = {
    ["copper-cable"] = middle(cable()), ["iron-gear-wheel"] = middle(gear),
  } })
  local plan = assert(block.generate(input))
  lu.assertEquals(plan.stage.item, "copper-cable")
  lu.assertEquals(stations_of(input), { "적재 other", "하역 [item=copper-plate] west", "하역 [item=iron-gear-wheel] north" })
end

TestBlock["test TC#351 원재료가 다른 재료와 같으면 한 재료로 합쳐 북쪽·서쪽 하역이 모두 그 재료다"] = function()
  local recipe = {
    name = "pair", energy = 0.5,
    ingredients = {
      { type = "item", name = "iron-plate", amount = 1 }, { type = "item", name = "iron-gear-wheel", amount = 1 },
    },
    results = { { type = "item", name = "pair", amount = 1 } },
  }
  local input = staged({ recipe = recipe, intermediates = { ["iron-gear-wheel"] = middle(F.gear()) } })
  local plan = assert(block.generate(input))
  lu.assertEquals(plan.stage.item, "iron-gear-wheel")
  lu.assertEquals(plan.limits.input, 900 / 3)
  lu.assertEquals(stations_of(input), { "적재 other", "하역 [item=iron-plate] north", "하역 [item=iron-plate] west" })
end

local function beacon()
  return {
    name = "beacon", w = 3, slots = 2, effectivity = 1.5, profile = { 1, 0.7071 },
    module = { name = "speed-module-3", speed = 0.5 },
  }
end

local function slow_gear()
  local r = F.gear()
  r.energy = 100
  return r
end

TestBlock["test TC#354 비컨 틀 용량이 크면 기계 행에 비컨과 기계를 번갈아 두고 모듈을 요청한다"] = function()
  local input = F.production({ recipe = slow_gear(), target = 50, beacon = beacon() })
  local plan = assert(block.generate(input))
  local entities = plan.blocks[1].entities
  local at, beacons, machines = {}, 0, 0
  for _, e in ipairs(entities) do at[e.x .. "," .. e.y] = e end
  for _, e in ipairs(entities) do
    if e.name == "beacon" then
      beacons = beacons + 1
      lu.assertEquals(e.modules, { name = "speed-module-3", count = 2 })
      lu.assertEquals({ e.w, e.h }, { 3, 3 })
    elseif e.name == input.machine.name then
      machines = machines + 1
      local west, east = at[(e.x - 3) .. "," .. e.y], at[(e.x + e.w) .. "," .. e.y]
      lu.assertTrue(west and west.name == "beacon", "서쪽 비컨")
      lu.assertTrue(east and east.name == "beacon", "동쪽 비컨")
    end
  end
  lu.assertTrue(machines > 0)
  local rows = {}
  for _, e in ipairs(entities) do
    if e.name == input.machine.name then rows[e.y] = true end
  end
  local row_count = 0
  for _ in pairs(rows) do row_count = row_count + 1 end
  lu.assertEquals(beacons, machines + row_count)
  local bonus = 2 * 2 * 0.5 * 1.5 * 0.7071
  lu.assertAlmostEquals(plan.per_machine, 60 * 0.75 * (1 + bonus) / 100, 1e-9)
  lu.assertEquals(plan.beacon, { name = "beacon", module = "speed-module-3", count = beacons })
  local plain = assert(block.generate(F.production({ recipe = slow_gear(), target = 50 })))
  lu.assertTrue(plan.capacity > plain.capacity)
  assert_inside_frame(input)
  assert_powered(input)
end

TestBlock["test TC#355 비컨 틀 용량이 크지 않거나 비컨이 없거나 다른 틀이면 비컨을 두지 않는다"] = function()
  local three = F.three({ beacon = beacon() })
  three.recipe.energy = 1000
  local stage = staged({ beacon = beacon() })
  stage.recipe.energy = 1000
  local cases = {
    F.production({ beacon = beacon() }),
    F.production({ recipe = slow_gear(), target = 50 }),
    three,
    stage,
  }
  for i, input in ipairs(cases) do
    local plan = assert(block.generate(input))
    lu.assertNil(plan.beacon, "case " .. i)
    lu.assertEquals(count(plan.blocks[1].entities, "beacon"), 0, "case " .. i)
  end
end

TestBlock["test TC#368 마지막 블록 기계 수가 꽉 찬 블록과 같으면 그 건물 목록을 함께 쓰고, 다르면 따로 만든다"] = function()
  local capacity = assert(block.generate(F.production({ target = 1000 }))).capacity
  local even = assert(block.generate(F.production({ target = 2 * capacity })))
  lu.assertEquals(even.blocks_needed, 2)
  lu.assertIs(even.blocks[2], even.blocks[1])
  local odd = assert(block.generate(F.production({ target = 2 * capacity - capacity / 2 })))
  lu.assertEquals(odd.blocks_needed, 2)
  lu.assertNotIs(odd.blocks[2], odd.blocks[1])
  lu.assertTrue(#odd.blocks[2].entities < #odd.blocks[1].entities)
end

local function heavy_inputs()
  local out = {}
  for _, input in ipairs(oil_inputs()) do
    input.product = "heavy-oil"
    out[#out + 1] = input
  end
  return out
end

TestBlock["test TC#381 중유 정유 블록은 중유 분해 없이 북쪽·남쪽 유체 적재 정거장을 두고 정유소 행 규칙은 그대로다"] = function()
  for _, input in ipairs(heavy_inputs()) do
    local plan = assert(block.generate(input))
    local entities = plan.blocks[1].entities
    local L, C = input.pitch - grid.CONST.B, grid.CONST.C
    oil_cells(entities)
    local stops, north_pumps = {}, 0
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station then stops[#stops + 1] = e.tags.station .. " " .. e.direction end
      if e.name == input.pump.name and e.y == 2 then
        lu.assertEquals(e.direction, "north")
        north_pumps = north_pumps + 1
      end
      for _, bad in ipairs({ input.inserter, input.belt.name, input.splitter, input.underground.name }) do
        lu.assertNotEquals(e.name, bad)
      end
      lu.assertNotEquals(e.recipe, "heavy-oil-cracking")
    end
    table.sort(stops)
    lu.assertEquals(stops,
      { "유체 적재 east", "유체 적재 west", "하역 [fluid=crude-oil] north", "하역 [fluid=water] south" })
    lu.assertTrue(north_pumps > 0)
    local refs, chems = {}, {}
    for _, e in ipairs(entities) do
      if e.name == input.machine.name then
        refs[e.y] = refs[e.y] or {}
        table.insert(refs[e.y], e)
      elseif e.name == input.cracking[1].machine.name then
        chems[e.y] = chems[e.y] or {}
        table.insert(chems[e.y], e)
      end
    end
    local ys = {}
    for y in pairs(refs) do ys[#ys + 1] = y end
    table.sort(ys)
    lu.assertTrue(#ys > 0)
    local last_line
    for i, y in ipairs(ys) do
      local k, south = math.floor((i - 1) / 2), i % 2 == 0
      lu.assertEquals(y, C + 7 + 22 * k + (south and 10 or 0))
      local x0 = C + 2 + k % 5 + (south and 2 or 0)
      table.sort(refs[y], function(a, b) return a.x < b.x end)
      for j, e in ipairs(refs[y]) do
        lu.assertEquals({ e.x, e.direction }, { x0 + 5 * (j - 1), south and "south" or "north" }, "row " .. y)
        lu.assertTrue(e.x + 4 <= L - C - 7)
      end
      last_line = south and y + 10 or y + 8
    end
    local cys = {}
    for y in pairs(chems) do cys[#cys + 1] = y end
    table.sort(cys)
    lu.assertTrue(#cys > 0)
    for i, y in ipairs(cys) do
      lu.assertEquals(y, last_line + 6 + 9 * (i - 1), "cracking row " .. i)
      table.sort(chems[y], function(a, b) return a.x < b.x end)
      for j, e in ipairs(chems[y]) do
        lu.assertEquals({ e.x, e.direction, e.recipe }, { C + 2 + 4 * (j - 1), "north", "light-oil-cracking" })
      end
    end
    assert_inside_frame(input, true)
    assert_powered(input)
    if input.planet == "fulgora" then covered_by_rods(input) end
  end
  -- 북쪽 띠의 선로·신호·정거장·펌프 자리와 철도 연결 끝점은 북쪽 펌프 하역 정거장(두 유체 블록)과 같아야 한다.
  local function north_band(plan)
    local out = {}
    for _, e in ipairs(plan.blocks[1].entities) do
      if e.y <= 3 then
        local dir = (e.tags and e.tags.station or e.w == 1 and e.h == 2) and "" or e.direction
        out[#out + 1] = table.concat({ e.name, e.x, e.y, e.w, e.h, dir }, " ")
      end
    end
    for _, t in ipairs(plan.blocks[1].tracks) do
      local p = t.a or t.inner
      if p.y == 1 then
        local q = t.b or t.outer
        out[#out + 1] = table.concat({ "track", tostring(t.branch), p.x, p.y, q.x, q.y }, " ")
      end
    end
    table.sort(out)
    return out
  end
  local heavy = assert(block.generate(F.oil({ product = "heavy-oil" })))
  local two = assert(block.generate(F.fluid({ recipe = F.sulfur() })))
  local got = north_band(heavy)
  lu.assertTrue(#got > 10)
  lu.assertEquals(got, north_band(two))
end

TestBlock["test TC#382 중유 정유 블록의 X 망은 북쪽 펌프와 정유소 출력 1 이고 다섯 망이 서로 다르다"] = function()
  for _, input in ipairs(heavy_inputs()) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local nodes = oil_network(input, entities)
    local pump_net = { east = "crude", west = "water", south = "z", north = "x" }
    local start = {}
    for i, n in ipairs(nodes) do
      if n.e.name == input.pump.name then
        local net = pump_net[n.e.direction]
        lu.assertNotNil(net, "pump " .. n.e.direction)
        start[net] = start[net] or i
      elseif n.e.name == input.machine.name and n.side == "out2" then
        start.y = start.y or i
      end
    end
    local nets = {}
    for _, name in ipairs({ "crude", "water", "x", "y", "z" }) do
      lu.assertNotNil(start[name], name)
      nets[name] = fluid_reach(nodes, start[name])
    end
    local refinery = { in1 = "water", in2 = "crude", out1 = "x", out2 = "y", out3 = "z" }
    local crack = { in1 = "water", in2 = "y", out = "z" }
    local checked = 0
    for i, n in ipairs(nodes) do
      local at = n.e.name .. " " .. n.side .. " at " .. n.e.x .. "," .. n.e.y
      local hits = {}
      for _, name in ipairs({ "crude", "water", "x", "y", "z" }) do
        if nets[name][i] then hits[#hits + 1] = name end
      end
      lu.assertTrue(#hits <= 1, at .. " joins " .. table.concat(hits, ","))
      local want
      if n.e.name == input.machine.name then want = refinery[n.side]
      elseif n.e.name == input.cracking[1].machine.name then want = crack[n.side]
      elseif n.e.name == input.pump.name then want = pump_net[n.e.direction] end
      if want then
        lu.assertEquals(hits[1], want, at)
        checked = checked + 1
      end
    end
    lu.assertTrue(checked > 0)
  end
end

TestBlock["test TC#383 중유 정유 블록 용량·경유 분해 기계 수·재료 줄은 정유소당 중유와 펌프 양으로 센다"] = function()
  for _, over in ipairs({ {}, { target = 3000 }, { research_prod = 0.1 } }) do
    over.product = "heavy-oil"
    local input = F.oil(over)
    local plan = assert(block.generate(input))
    local c = 60 * input.machine.speed / input.recipe.energy
    local prod = 1 + (input.research_prod or 0)
    local X, Y, Z = 25 * prod, 45 * prod, 55 * prod
    local cc = 60 * 1 / 2
    local per = c * X
    local zper = c * (Z + Y * 20 / 30)
    lu.assertAlmostEquals(plan.per_machine, per, 1e-6)
    local pump = 3 * (35 / 7 - 1) * 1200 * 60
    local crude, water = c * 100, c * 50 + c * Y / 30 * 30
    lu.assertAlmostEquals(plan.limits.input, pump / crude * per, 1e-6)
    lu.assertAlmostEquals(plan.limits.fluid, pump / water * per, 1e-6)
    lu.assertAlmostEquals(plan.limits.output, math.min(pump, pump / zper * per), 1e-6)
    lu.assertEquals(plan.limits.machine % per < 1e-6 or per - plan.limits.machine % per < 1e-6, true)
    lu.assertAlmostEquals(plan.capacity,
      math.min(plan.limits.machine, plan.limits.input, plan.limits.fluid, plan.limits.output), 1e-6)
    lu.assertEquals(plan.blocks_needed, math.ceil(input.target / plan.capacity))
    local total = 0
    for i, b in ipairs(plan.blocks) do
      local block_target = i < #plan.blocks and plan.capacity or input.target - (#plan.blocks - 1) * plan.capacity
      local R = math.ceil(block_target / per - 1e-9)
      local n, xc, yc = 0, 0, 0
      for _, e in ipairs(b.entities) do
        if e.name == input.machine.name then n = n + 1 end
        if e.recipe == "heavy-oil-cracking" then xc = xc + 1 end
        if e.recipe == "light-oil-cracking" then yc = yc + 1 end
      end
      lu.assertEquals(n, R, "block " .. i)
      lu.assertEquals(xc, 0)
      lu.assertEquals(yc, math.ceil(R * c * Y / (cc * 30) - 1e-9), "block " .. i)
      if i < #plan.blocks then lu.assertAlmostEquals(plan.limits.machine, n * per, 1e-6) end
      total = total + n
    end
    lu.assertEquals(plan.machines, total)
    lu.assertAlmostEquals(plan.ingredients[1].rate, input.target / per * crude, 1e-6)
    lu.assertAlmostEquals(plan.ingredients[2].rate, input.target / per * water, 1e-6)
    lu.assertEquals(plan.byproduct.icon, "[fluid=petroleum-gas]")
    lu.assertAlmostEquals(plan.byproduct.rate, input.target / per * zper, 1e-6)
  end
  lu.assertNil(assert(block.generate(F.oil())).byproduct)
end

TestBlock["test TC#384 싣는 유체가 없거나 석유 가스면 기존 정유 블록이고 그 밖의 유체는 bad_product 다"] = function()
  local base = assert(block.generate(F.oil()))
  local gas = assert(block.generate(F.oil({ product = "petroleum-gas" })))
  lu.assertEquals(gas.capacity, base.capacity)
  lu.assertEquals(gas.blocks[1].entities, base.blocks[1].entities)
  for _, name in ipairs({ "light-oil", "water", "crude-oil", "lubricant" }) do
    local plan, err = block.generate(F.oil({ product = name }))
    lu.assertFalse(plan ~= nil, name)
    lu.assertEquals(err, { code = "bad_product", x = "[fluid=heavy-oil]", z = "[fluid=petroleum-gas]" }, name)
  end
  local plain = assert(block.generate(F.production({ target = 2000 })))
  local with = assert(block.generate(F.production({ target = 2000, product = "water" })))
  lu.assertEquals(with.capacity, plain.capacity)
  lu.assertEquals(with.blocks[1].entities, plain.blocks[1].entities)
  lu.assertNotNil(block.generate(F.oil(with_locked({ "heavy-oil-cracking" }, { product = "heavy-oil" }))))
  local plan, err = block.generate(F.oil(with_locked({ "light-oil-cracking" }, { product = "heavy-oil" })))
  lu.assertFalse(plan ~= nil)
  lu.assertEquals(err, { code = "locked", tech = "tech-light-oil-cracking" })
  plan, err = block.generate(F.oil(with_locked({ "light-oil-cracking" }, { product = "light-oil" })))
  lu.assertFalse(plan ~= nil)
  lu.assertEquals(err, { code = "bad_product", x = "[fluid=heavy-oil]", z = "[fluid=petroleum-gas]" })
  for _, lang in ipairs({ "en", "ko" }) do
    local text = io.open("mod/locale/" .. lang .. "/locale.cfg"):read("*a")
    lu.assertNotNil(text:find("\nbad_product=", 1, true), lang .. " bad_product")
    lu.assertNotNil(text:find("\nproduct=", 1, true), lang .. " product")
    lu.assertNotNil(text:find("\nbyproduct=", 1, true), lang .. " byproduct")
  end
end

local CRUDE_OUT = {
  north = function(e) return e.x + 2, e.y - 1 end,
  east = function(e) return e.x + 3, e.y + 2 end,
  south = function(e) return e.x, e.y + 3 end,
  west = function(e) return e.x - 1, e.y end,
}

local function crude_parts(input, entities)
  local jacks, pumps, pipes = {}, {}, {}
  for _, e in ipairs(entities) do
    if e.name == input.drill.name then jacks[#jacks + 1] = e end
    if e.name == input.pump.name then pumps[#pumps + 1] = e end
    if e.name == input.pipe then pipes[cell_key(e.x, e.y)] = true end
  end
  return jacks, pumps, pipes
end

local function well_set(jacks)
  local out = {}
  for _, e in ipairs(jacks) do out[#out + 1] = cell_key(e.x + 1, e.y + 1) end
  table.sort(out)
  return out
end

TestBlock["test TC#388 유체 자원 블록은 우물 가운데 펌프잭·r 큰 순·겹침과 틀 밖 우물 건너뛰기·남쪽 유체 적재만 둔다"] = function()
  for _, pitch in ipairs({ 100, 102 }) do
    local tiles = F.wells({ { 20, 20, 600000 }, { 40, 30 }, { 41, 31, 200000 }, { 60, 50, 150000 }, { 13, 40 } })
    local input = F.crude_mining({ pitch = pitch })
    input.resource.tiles = tiles
    local plan = assert_inside_frame(input)
    local entities = plan.blocks[1].entities
    local jacks = crude_parts(input, entities)
    lu.assertEquals(well_set(jacks), { cell_key(20, 20), cell_key(40, 30), cell_key(60, 50) })
    local used = {}
    local stops = {}
    for _, e in ipairs(entities) do
      lu.assertFalse(e.name == input.belt.name or e.name == input.inserter or e.name == input.splitter, e.name)
      if e.name == input.stop then stops[#stops + 1] = e.tags.station end
      if not BAND[e.name] then
        for x = e.x, e.x + e.w - 1 do
          for y = e.y, e.y + e.h - 1 do
            lu.assertNil(used[cell_key(x, y)], e.name .. " overlaps at " .. x .. "," .. y)
            used[cell_key(x, y)] = e.name
          end
        end
      end
    end
    lu.assertEquals(stops, { station.name("load", "crude-oil", "fluid") })
  end
end

TestBlock["test TC#388 목표가 작으면 r 큰 우물부터 합이 목표 이상이 될 때까지만 펌프잭을 놓는다"] = function()
  local plan = assert(block.generate(F.crude_mining({ target = 1000 })))
  local input = F.crude_mining()
  local jacks = crude_parts(input, plan.blocks[1].entities)
  lu.assertEquals(well_set(jacks), { cell_key(20, 20) })
end

TestBlock["test TC#389 유체 채굴 블록은 펌프잭 출력 칸·펌프 입력 칸이 배관 한 망이고 전력이 닿는다"] = function()
  local input = F.crude_mining()
  local plan = assert(block.generate(input))
  local jacks, pumps, pipes = crude_parts(input, plan.blocks[1].entities)
  lu.assertEquals(#jacks, 4)
  local starts = {}
  for _, j in ipairs(jacks) do
    local x, y = CRUDE_OUT[j.direction](j)
    lu.assertTrue(pipes[cell_key(x, y)], "jack " .. j.x .. "," .. j.y .. " output " .. x .. "," .. y)
    starts[#starts + 1] = cell_key(x, y)
  end
  lu.assertTrue(#pumps > 0)
  for _, p in ipairs(pumps) do
    lu.assertEquals(p.direction, "south")
    starts[#starts + 1] = cell_key(p.x, p.y - 1)
    lu.assertTrue(pipes[cell_key(p.x, p.y - 1)], "pump input " .. p.x)
  end
  local seen, stack = { [starts[1]] = true }, { starts[1] }
  while #stack > 0 do
    local k = table.remove(stack)
    local x, y = k:match("(-?%d+),(-?%d+)")
    x, y = tonumber(x), tonumber(y)
    for _, d in pairs(FSTEP) do
      local n = cell_key(x + d[1], y + d[2])
      if pipes[n] and not seen[n] then seen[n] = true stack[#stack + 1] = n end
    end
  end
  for _, k in ipairs(starts) do lu.assertTrue(seen[k], "not connected " .. k) end
  assert_powered(input)
  assert_powered(F.crude_mining({ pole = F.MEDIUM_POLE }))
end

TestBlock["test TC#388 전주를 기존 망에 이을 수 없는 우물은 펌프잭·배관·전주를 놓지 않는다"] = function()
  local input = F.crude_mining({ pole = { name = "small-electric-pole", supply = 2.5, wire = 0.5 } })
  local plan, err = block.generate(input)
  lu.assertNil(plan)
  lu.assertEquals(err.reason, "no_resource")
end

TestBlock["test TC#389 우물이 빽빽해도 놓인 펌프잭은 모두 배관에 닿고 전주는 한 망이다"] = function()
  local list = {}
  for x = 16, 64, 4 do
    for y = 16, 76, 4 do list[#list + 1] = { x, y, 300000 + x * 1000 + y } end
  end
  local input = F.crude_mining({ target = 1e9 })
  input.resource.tiles = F.wells(list)
  local plan = assert(block.generate(input))
  local jacks, _, pipes = crude_parts(input, plan.blocks[1].entities)
  lu.assertTrue(#jacks > 3)
  for _, j in ipairs(jacks) do
    local x, y = CRUDE_OUT[j.direction](j)
    lu.assertTrue(pipes[cell_key(x, y)], "jack " .. j.x .. "," .. j.y)
  end
  local poles = {}
  for _, e in ipairs(plan.blocks[1].entities) do
    if e.name == input.pole.name then poles[#poles + 1] = e end
  end
  local reach, queue, head = { [1] = true }, { 1 }, 1
  while head <= #queue do
    local a = poles[queue[head]]
    head = head + 1
    for i, b in ipairs(poles) do
      if not reach[i] and math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) <= input.pole.wire then
        reach[i], queue[#queue + 1] = true, i
      end
    end
  end
  lu.assertEquals(#queue, #poles)
  assert_powered(input)
end

TestBlock["test TC#390 유체 채굴 우물당 r 은 수율·생산성 식이고 용량은 min(r 합, 펌프 양)이다"] = function()
  local input = F.crude_mining({ mining_prod = 0.1 })
  lu.assertAlmostEquals(block.drill_rate(input, 300000), 660, 1e-9)
  lu.assertAlmostEquals(block.drill_rate(input, 600000), 1320, 1e-9)
  lu.assertAlmostEquals(block.drill_rate(input, 30000), 132, 1e-9)
  local finite = F.crude_mining()
  finite.resource.infinite = false
  lu.assertAlmostEquals(block.drill_rate(finite, 30000), 600, 1e-9)
  local plan = assert(block.generate(F.crude_mining({ target = 5000 })))
  lu.assertAlmostEquals(plan.capacity, 600 * (2 + 1 + 0.5 + 0.2), 1e-9)
  lu.assertAlmostEquals(plan.per_machine, 600, 1e-9)
  lu.assertEquals(plan.blocks_needed, 3)
  local pump = 3 * (35 / 7 - 1) * 1200 * 60
  local small = F.crude_mining({ target = 5000, pump = { name = "pump", speed = 1200 * 2000 / pump } })
  plan = assert(block.generate(small))
  lu.assertAlmostEquals(plan.capacity, 2000, 1e-6)
  lu.assertAlmostEquals(plan.limits.output, 2000, 1e-6)
  local none = F.crude_mining()
  none.resource.tiles = {}
  local p, err = block.generate(none)
  lu.assertFalse(p ~= nil)
  lu.assertEquals(err, { code = "does_not_fit", reason = "no_resource" })
end

TestBlock["test TC#391 유체 채굴 해금 검사는 채굴기·전주·선로·정거장·신호·펌프·배관 순이고 벨트·인서터는 보지 않는다"] = function()
  local cases = {
    { { "pumpjack", "small-electric-pole" }, "tech-pumpjack" },
    { { "small-electric-pole", "straight-rail" }, "tech-small-electric-pole" },
    { { "rail-signal", "pump" }, "tech-rail-signal" },
    { { "pump", "pipe" }, "tech-pump" },
    { { "pipe" }, "tech-pipe" },
  }
  for i, c in ipairs(cases) do
    local plan, err = block.generate(F.crude_mining(with_locked(c[1])))
    lu.assertFalse(plan ~= nil, "case " .. i)
    lu.assertEquals(err, { code = "locked", tech = c[2] }, "case " .. i)
  end
  lu.assertNotNil(block.generate(F.crude_mining(with_locked({ "transport-belt", "splitter", "inserter" }))))
end

local function pump_station_inputs(cars)
  local list = {
    { "plastic", F.fluid() },
    { "lubricant", F.fluid({ recipe = F.lubricant() }) },
    { "sulfur", F.fluid({ recipe = F.sulfur() }) },
    { "sulfuric-acid", F.fluid({ recipe = F.sulfuric_acid() }) },
    { "oil", F.oil() },
    { "heavy-oil", F.oil({ product = "heavy-oil" }) },
    { "crude", F.crude_mining() },
    { "nuclear", F.nuclear() },
    { "offshore", F.offshore() },
  }
  for _, c in ipairs(list) do c[2].cars = cars end
  return list
end

TestBlock["test TC#393 펌프 정거장 블록은 차량 수가 짝수여도 건물이 겹치지 않는다"] = function()
  for cars = 2, 5 do
    for _, c in ipairs(pump_station_inputs(cars)) do
      local name, input = c[1], c[2]
      local plan, err = block.generate(input)
      lu.assertNotNil(plan, name .. " cars " .. cars .. " " .. tostring(err and (err.reason or err.code)))
      local used = {}
      for _, e in ipairs(plan.blocks[1].entities) do
        for x = e.x, e.x + e.w - 1 do
          for y = e.y, e.y + e.h - 1 do
            local k = cell_key(x, y)
            local where = name .. " cars " .. cars .. " " .. e.name
            lu.assertNil(used[k], where .. " overlaps " .. tostring(used[k]) .. " at " .. k)
            used[k] = e.name
          end
        end
      end
    end
  end
end

TestBlock["test TC#394 짝수 차량 수 정거장은 정거장 선로 밖 펌프 자리를 빼고 펌프 양은 놓인 펌프 수로 센다"] = function()
  for cars = 2, 5 do
    local input = F.crude_mining({ target = 1e9, cars = cars })
    local plan = assert(block.generate(input))
    local pumps = count(plan.blocks[1].entities, "pump")
    lu.assertEquals(pumps, 3 * (cars - 1) - (cars % 2 == 0 and 1 or 0), "cars " .. cars)
    lu.assertAlmostEquals(plan.limits.output, pumps * input.pump.speed * 60, 1e-6, "cars " .. cars)
  end
end

TestBlock["test TC#394 유체 결과 블록·정유 블록·해양 펌프 블록의 펌프 양도 놓인 펌프 수로 센다"] = function()
  local function per_station(cars) return 3 * (cars - 1) - (cars % 2 == 0 and 1 or 0) end
  local base = assert(block.generate(F.oil({ cars = 5 })))
  for cars = 2, 5 do
    local lub = F.fluid({ recipe = F.lubricant(), cars = cars })
    local plan = assert(block.generate(lub))
    local want = per_station(cars) * lub.pump.speed * 60
    lu.assertAlmostEquals(plan.limits.output, want, 1e-6, "lubricant cars " .. cars)
    local oil = assert(block.generate(F.oil({ cars = cars })))
    local ratio = per_station(cars) / per_station(5)
    lu.assertAlmostEquals(oil.limits.input / base.limits.input, ratio, 1e-9, "oil cars " .. cars)
    local sea = F.offshore({ cars = cars, target = 1e7 })
    lu.assertAlmostEquals(assert(block.generate(sea)).limits.output, per_station(cars) * sea.pump.speed * 60, 1e-6,
      "offshore cars " .. cars)
  end
end

local OFFSHORE_FRONT = {
  north = function(x, y) return x - 1, x + 1, y - 2, y - 1, x, y + 1 end,
  east = function(x, y) return x + 1, x + 2, y - 1, y + 1, x - 1, y end,
  south = function(x, y) return x - 1, x + 1, y + 1, y + 2, x, y - 1 end,
  west = function(x, y) return x - 2, x - 1, y - 1, y + 1, x + 1, y end,
}

local function offshore_parts(input, entities)
  local fluid = {}
  for _, t in ipairs(input.resource.tiles) do fluid[cell_key(t.x, t.y)] = t.fluid end
  local pumps, loads, pipes, poles = {}, {}, {}, {}
  for _, e in ipairs(entities) do
    if e.name == "offshore-pump" then pumps[#pumps + 1] = e
    elseif e.name == "pump" then loads[#loads + 1] = e
    elseif e.name == "pipe" then pipes[cell_key(e.x, e.y)] = true
    elseif e.name == input.pole.name then poles[#poles + 1] = e end
  end
  return pumps, loads, pipes, fluid, poles
end

TestBlock["test TC#395 해양 펌프는 땅 칸에 앞 3×2 가 유체 타일이고 서로 둘레 칸에 없으며 출력 칸이 남쪽 펌프 입력과 한 배관 망이다"] = function()
  local input = F.offshore()
  local plan = assert(block.generate(input))
  local entities = plan.blocks[1].entities
  local pumps, loads, pipes, fluid = offshore_parts(input, entities)
  lu.assertTrue(#pumps >= 2)
  for i = 1, #pumps do
    for j = i + 1, #pumps do
      local a, c = pumps[i], pumps[j]
      lu.assertTrue(math.max(math.abs(a.x - c.x), math.abs(a.y - c.y)) >= 2, "adjacent " .. a.x .. "," .. a.y)
    end
  end
  local starts = {}
  for _, p in ipairs(pumps) do
    lu.assertNil(fluid[cell_key(p.x, p.y)], "pump on fluid " .. p.x .. "," .. p.y)
    local x1, x2, y1, y2, ox, oy = OFFSHORE_FRONT[p.direction](p.x, p.y)
    for x = x1, x2 do
      for y = y1, y2 do lu.assertEquals(fluid[cell_key(x, y)], "water", "front " .. x .. "," .. y) end
    end
    lu.assertTrue(pipes[cell_key(ox, oy)], "output " .. ox .. "," .. oy)
    starts[#starts + 1] = cell_key(ox, oy)
  end
  for _, p in ipairs(loads) do starts[#starts + 1] = cell_key(p.x, p.y - 1) end
  local seen, stack = { [starts[1]] = true }, { starts[1] }
  while #stack > 0 do
    local k = table.remove(stack)
    local x, y = k:match("(-?%d+),(-?%d+)")
    for _, d in pairs(FSTEP) do
      local n = cell_key(tonumber(x) + d[1], tonumber(y) + d[2])
      if pipes[n] and not seen[n] then seen[n] = true stack[#stack + 1] = n end
    end
  end
  for _, k in ipairs(starts) do lu.assertTrue(seen[k], "not connected " .. k) end
  for _, e in ipairs(entities) do
    for x = e.x, e.x + e.w - 1 do
      for y = e.y, e.y + e.h - 1 do lu.assertNil(fluid[cell_key(x, y)], e.name .. " on fluid " .. x .. "," .. y) end
    end
  end
  local names = {}
  for name in pairs(stops_of(entities)) do names[#names + 1] = name end
  lu.assertEquals(names, { "유체 적재" })
  lu.assertEquals(count(entities, input.belt.name), 0)
  lu.assertEquals(count(entities, input.inserter), 0)
end

TestBlock["test TC#395 해양 펌프 블록은 경로 전주를 두지 않고 다른 유체가 섞인 앞 칸 후보를 건너뛴다"] = function()
  local base = assert(block.generate(F.offshore()))
  local _, _, _, _, base_poles = offshore_parts(F.offshore(), base.blocks[1].entities)
  local tiles = F.lake(40, 30, 60, 50)
  for _, t in ipairs(tiles) do
    if t.y == 50 and t.x == 45 then t.fluid = "lava" end
  end
  local input = F.offshore({}, tiles)
  local plan = assert(block.generate(input))
  local pumps, _, _, fluid, poles = offshore_parts(input, plan.blocks[1].entities)
  for _, p in ipairs(pumps) do
    local x1, x2, y1, y2 = OFFSHORE_FRONT[p.direction](p.x, p.y)
    for x = x1, x2 do
      for y = y1, y2 do lu.assertEquals(fluid[cell_key(x, y)], "water") end
    end
  end
  for _, p in ipairs(poles) do lu.assertTrue(p.y >= 70, "path pole " .. p.x .. "," .. p.y) end
  lu.assertEquals(#poles, #base_poles)
end

TestBlock["test TC#396 해양 펌프 블록 펌프당 양·용량·놓는 수·블록 수, 생산성 무시, 후보 없으면 no_resource"] = function()
  local input = F.offshore({ mining_prod = 0.5 })
  lu.assertAlmostEquals(block.drill_rate(input), 72000, 1e-9)
  local plan = assert(block.generate(F.offshore({ target = 100000 })))
  local pumps = count(plan.blocks[1].entities, "offshore-pump")
  lu.assertEquals(pumps, 2)
  lu.assertAlmostEquals(plan.per_machine, 72000, 1e-9)
  local loads = count(plan.blocks[1].entities, "pump")
  lu.assertAlmostEquals(plan.limits.output, loads * 1200 * 60, 1e-6)
  lu.assertTrue(plan.limits.machine >= plan.limits.output)
  lu.assertAlmostEquals(plan.capacity, plan.limits.output, 1e-6)
  lu.assertEquals(plan.blocks_needed, math.ceil(100000 / plan.capacity))
  local small = assert(block.generate(F.offshore({ target = 1000 })))
  lu.assertEquals(count(small.blocks[1].entities, "offshore-pump"), 1)
  local dry, err = block.generate(F.offshore({}, {}))
  lu.assertNil(dry)
  lu.assertEquals(err.reason, "no_resource")
end

TestBlock["test TC#397 해양 펌프 블록 해금 검사는 해양 펌프·전주·선로·정거장·신호·펌프·배관 순이고 벨트·인서터는 보지 않는다"] = function()
  local cases = {
    { { "offshore-pump", "small-electric-pole" }, "tech-offshore-pump" },
    { { "small-electric-pole", "straight-rail" }, "tech-small-electric-pole" },
    { { "rail-signal", "pump" }, "tech-rail-signal" },
    { { "pump", "pipe" }, "tech-pump" },
    { { "pipe" }, "tech-pipe" },
  }
  for i, c in ipairs(cases) do
    local plan, err = block.generate(F.offshore(with_locked(c[1])))
    lu.assertFalse(plan ~= nil, "case " .. i)
    lu.assertEquals(err, { code = "locked", tech = c[2] }, "case " .. i)
  end
  lu.assertNotNil(block.generate(F.offshore(with_locked({ "transport-belt", "splitter", "inserter" }))))
end

local function depot_stops(entities)
  local out = {}
  for _, e in ipairs(entities) do
    if e.name == "train-stop" then out[#out + 1] = e end
  end
  return out
end

TestBlock["test TC#400 대기·연료 블록은 북쪽 띠 연료와 남·서·동 띠 대기 측선만 두고 건물이 겹치지 않는다"] = function()
  for cars = 2, 5 do
    local input = F.depot({ cars = cars })
    local plan, err = block.generate(input)
    lu.assertNotNil(plan, "cars " .. cars .. " " .. tostring(err and (err.reason or err.code)))
    local b = plan.blocks[1]
    local L = input.pitch - grid.CONST.B
    local stops = depot_stops(b.entities)
    lu.assertEquals(#stops, 4, "cars " .. cars)
    local sides = {}
    for _, s in ipairs(stops) do
      lu.assertEquals(s.tags.limit, 1)
      local side = s.y < grid.CONST.D and "north" or s.y >= L - grid.CONST.D and "south"
        or s.x < grid.CONST.D and "west" or "east"
      sides[side] = s.tags.station
    end
    lu.assertEquals(sides, { north = station.FUEL, south = station.WAIT, west = station.WAIT, east = station.WAIT })
    lu.assertEquals(#b.tracks, 12)
    lu.assertEquals(count(b.entities, input.signal), 12)
    for _, name in ipairs({ input.inserter, input.belt.name, input.pole.name, input.splitter, "pump" }) do
      lu.assertEquals(count(b.entities, name), 0, name)
    end
    local used = {}
    for _, e in ipairs(b.entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = cell_key(x, y)
          lu.assertNil(used[k], "cars " .. cars .. " " .. e.name .. " overlaps " .. tostring(used[k]) .. " at " .. k)
          used[k] = e.name
        end
      end
    end
  end
end

TestBlock["test TC#401 연료 측선은 기관차 칸 첫 두 칸에 남향 연료 인서터와 그 남쪽 상자를 둔다"] = function()
  for cars = 2, 5 do
    local input = F.depot({ cars = cars })
    local plan = block.generate(input)
    local c = grid.CONST
    local run = math.ceil(cars * input.car_gap / 2) * 2
    local loco = c.C + c.S + run - input.car_gap
    local ins, chests = {}, {}
    for _, e in ipairs(plan.blocks[1].entities) do
      if e.name == input.fuel_inserter then ins[#ins + 1] = { e.x, e.y, e.direction } end
      if e.name == input.chest then chests[#chests + 1] = { e.x, e.y } end
    end
    table.sort(ins, function(a, b) return a[1] < b[1] end)
    table.sort(chests, function(a, b) return a[1] < b[1] end)
    lu.assertEquals(ins, { { loco, 2, "south" }, { loco + 1, 2, "south" } }, "cars " .. cars)
    lu.assertEquals(chests, { { loco, 3 }, { loco + 1, 3 } }, "cars " .. cars)
  end
end

TestBlock["test TC#402 대기·연료 블록 수는 목표를 3으로 나눠 올림하고 모든 블록이 같은 목록이다"] = function()
  local plan = block.generate(F.depot({ target = 7 }))
  lu.assertEquals(plan.blocks_needed, 3)
  lu.assertEquals(#plan.blocks, 3)
  lu.assertIs(plan.blocks[1], plan.blocks[3])
  lu.assertEquals(plan.per_block, 3)
  local _, err = block.generate(F.depot({ target = 3 * grid.MAX_BLOCKS + 1 }))
  lu.assertEquals(err.code, "too_many_blocks")
  for _, planet in ipairs({ "aquilo", "fulgora" }) do
    _, err = block.generate(F.depot({ planet = planet }))
    lu.assertEquals(err, { code = "unsupported_planet", planet = planet })
  end
end

TestBlock["test TC#403 대기·연료 블록 해금 검사는 선로·정거장·신호·상자·연료 인서터 순이다"] = function()
  local order = { "straight-rail", "train-stop", "rail-signal", "iron-chest", "burner-inserter" }
  for i = 1, #order do
    local locked = {}
    for k = i, #order do locked[#locked + 1] = order[k] end
    local _, err = block.generate(F.depot(with_locked(locked)))
    lu.assertEquals(err, { code = "locked", tech = "tech-" .. order[i] }, "case " .. i)
  end
  lu.assertNotNil(block.generate(F.depot(with_locked({ "transport-belt", "inserter", "small-electric-pole" }))))
end

TestBlock["test TC#413 중유 정유 재료 비에 목표를 곱하면 중유 정유 블록 생성 결과의 원유·물 분당 양과 같다"] = function()
  for _, prod in ipairs({ 0, 0.3 }) do
    local input = F.oil({ research_prod = prod, target = 12345, product = "heavy-oil" })
    local plan = assert(block.generate(input))
    local chain = block.refinery_chain(input.recipe, input.cracking)
    chain.heavy = true
    local feed = block.refinery_feed(input, chain)
    local rates = {}
    for _, l in ipairs(plan.ingredients) do rates[l.icon] = l.rate end
    lu.assertAlmostEquals(feed["crude-oil"] * input.target, rates["[fluid=crude-oil]"], 1e-6)
    lu.assertAlmostEquals(feed.water * input.target, rates["[fluid=water]"], 1e-6)
    local gas = block.refinery_feed(F.oil({ research_prod = prod }), block.refinery_chain(input.recipe, input.cracking))
    lu.assertTrue(feed["crude-oil"] > gas["crude-oil"])
  end
end

TestBlock["test TC#410 정유 재료 비에 목표를 곱하면 정유 블록 생성 결과의 원유·물 분당 양과 같다"] = function()
  for _, prod in ipairs({ 0, 0.3 }) do
    local input = F.oil({ research_prod = prod, target = 12345 })
    local plan = assert(block.generate(input))
    local chain = block.refinery_chain(input.recipe, input.cracking)
    local feed = block.refinery_feed(input, chain)
    local rates = {}
    for _, l in ipairs(plan.ingredients) do rates[l.icon] = l.rate end
    lu.assertAlmostEquals(feed["crude-oil"] * input.target, rates["[fluid=crude-oil]"], 1e-6)
    lu.assertAlmostEquals(feed.water * input.target, rates["[fluid=water]"], 1e-6)
  end
end

TestBlock["test TC#538 블록 용량 한도는 값이 가장 작은 키이고 같으면 정한 순서로 앞의 것이다"] = function()
  lu.assertEquals(block.limiting({ machine = 1980, output = 900, input = 700, inserter = 600 }), "inserter")
  lu.assertEquals(block.limiting({ machine = 500, output = 500, input = 500, inserter = 500, fluid = 500 }), "machine")
  lu.assertEquals(block.limiting({ machine = 900, output = 450, input = 450 }), "input")
  lu.assertEquals(block.limiting({ machine = 900, output = 450 }), "output")
  lu.assertEquals(block.limiting({ machine = 900, output = 900, fluid = 100 }), "fluid")
  lu.assertEquals(block.limiting({ machine = 900, inserter = 600.0000000001, input = 600 }), "inserter")
  lu.assertEquals(block.limiting({ machine = 900, fluid = 500, station = 500 }), "fluid")
  lu.assertEquals(block.limiting({ machine = 900, fluid = 600, station = 500 }), "station")
end

TestBlock["test TC#615 채굴 블록 용량은 적재 인서터 한도를 넘지 않고 채굴기 공급도 그 한도 안이다"] = function()
  local express = { name = "express-transport-belt", speed = 0.09375 }
  local tiles = {}
  for x = 14, 75 do
    for y = 14, 28 do tiles[#tiles + 1] = { x = x, y = y } end
  end
  local ore = { name = "iron-ore", mining_time = 1, tiles = tiles }
  local input = F.mining({
    target = 100000, belt = express, inserter_rotation = 0.014, inserter_hand = 1, resource = ore,
  })
  local plan = assert(block.generate(input))
  local load = (input.cars - 1) * 6 * 0.869 * 60
  lu.assertAlmostEquals(plan.limits.inserter, load, 1e-6)
  lu.assertTrue(plan.limits.output > load)
  lu.assertAlmostEquals(plan.capacity, load, 1e-6)
  lu.assertEquals(block.limiting(plan.limits), "inserter")
  local n = 0
  for _, e in ipairs(plan.blocks[1].entities) do
    if e.name == "electric-mining-drill" then n = n + 1 end
  end
  lu.assertEquals(n, math.floor(load / 30 + 1e-9))
  lu.assertTrue(n * 30 <= load)
  local function with(rotation, hand)
    return assert(block.generate(F.mining({
      target = 100000, belt = express, inserter_rotation = rotation, inserter_hand = hand, resource = ore,
    })))
  end
  local hand2 = with(0.014, 2)
  lu.assertAlmostEquals(hand2.limits.inserter, (input.cars - 1) * 6 * 1.733 * 60, 1e-6)
  local fast = with(0.04, 1)
  lu.assertAlmostEquals(fast.limits.inserter, (input.cars - 1) * 6 * 2.608 * 60, 1e-6)
  lu.assertAlmostEquals(with(0.04, 3).limits.inserter, (input.cars - 1) * 6 * 5.025 * 60, 1e-6)
  lu.assertAlmostEquals(with(0.014, 4).limits.inserter, (input.cars - 1) * 6 * 3.2 * 60, 1e-6)
  lu.assertAlmostEquals(with(0.04, 12).limits.inserter, (input.cars - 1) * 6 * 17.2 * 60, 1e-6)
  local unknown = with(0.5, 1)
  lu.assertNil(unknown.limits.inserter)
  lu.assertAlmostEquals(unknown.capacity, unknown.limits.output, 1e-6)
  local full = {}
  for x = 0, 89 do
    for y = 0, 89 do full[#full + 1] = { x = x, y = y } end
  end
  local big = assert(block.generate(F.mining({
    target = 100000, belt = express, inserter_rotation = 0.014, inserter_hand = 1,
    resource = { name = "iron-ore", mining_time = 1, tiles = full },
  })))
  lu.assertAlmostEquals(big.limits.inserter, 2 * load, 1e-6)
  lu.assertTrue(big.capacity <= big.limits.inserter + 1e-6)
  lu.assertTrue(count(big.blocks[1].entities, "electric-mining-drill") * 30 <= big.limits.inserter)
end

TestBlock["test TC#618 광석이 가득 찬 채굴 블록의 최대 계획은 북쪽·남쪽 적재 정거장을 두고 정거장마다 공급이 적재 한도 안이다"] = function()
  local express = { name = "express-transport-belt", speed = 0.09375 }
  local tiles = {}
  for x = 0, 89 do
    for y = 0, 89 do tiles[#tiles + 1] = { x = x, y = y } end
  end
  local ore = { name = "iron-ore", mining_time = 1, tiles = tiles }
  local input = F.mining({
    target = 100000, belt = express, inserter_rotation = 0.014, inserter_hand = 1, resource = ore,
  })
  local plan = assert(block.generate(input))
  local ents = plan.blocks[1].entities
  local stops, ins, west = 0, { north = 0, south = 0 }, math.huge
  for _, e in ipairs(ents) do
    if e.name == input.stop then stops = stops + 1 end
    if e.name == input.inserter then
      if e.y < 10 then
        lu.assertEquals(e.direction, "south")
        ins.north = ins.north + 1
        west = math.min(west, e.x)
      else
        lu.assertEquals(e.direction, "north")
        ins.south = ins.south + 1
      end
    end
  end
  lu.assertEquals(stops, 2)
  lu.assertEquals(ins.north, ins.south)
  local load = (input.cars - 1) * 6 * 0.869 * 60
  lu.assertAlmostEquals(plan.limits.inserter, 2 * load, 1e-6)
  lu.assertTrue(plan.limits.output > 2700)
  local drops = drill_drops(input, ents)
  local at = { north = 0, south = 0 }
  for _, d in ipairs(drops) do
    local seen = lane_flow(input, ents, { d })
    local n = seen[cell_key(west, 3) .. "L"] or seen[cell_key(west, 3) .. "R"]
    local s = seen[cell_key(90 - 14 - 1, 90 - 5) .. "L"] or seen[cell_key(90 - 14 - 1, 90 - 5) .. "R"]
    lu.assertTrue(n ~= s, "결과가 정거장 하나에만 닿아야 하는 자리 " .. cell_key(d.from[1], d.from[2]))
    if n then at.north = at.north + 1 else at.south = at.south + 1 end
  end
  local most = math.floor(load / 30 + 1e-9)
  lu.assertEquals(at, { north = most, south = most })
  lu.assertAlmostEquals(plan.capacity, 2 * load, 1e-6)
  local small = assert(block.generate(F.mining({ target = 120, resource = ore })))
  lu.assertEquals(count(small.blocks[1].entities, input.stop), 1)
end

TestBlock["test TC#620 품목 결과 생산 블록 용량은 결과 적재 정거장과 재료 하역 정거장 한도 안이다"] = function()
  local function recipe(amount, out)
    return {
      name = "x", energy = 0.5, category = "crafting",
      ingredients = { { type = "item", name = "copper-plate", amount = amount } },
      results = { { type = "item", name = "x", amount = out } },
    }
  end
  local fast = { name = "fast-transport-belt", speed = 0.0625 }
  local express = { name = "express-transport-belt", speed = 0.09375 }
  local function gen(o)
    o.target = o.target or 100000
    o.inserter_rotation = o.inserter_rotation or 0.014
    o.inserter_hand = o.inserter_hand or 1
    return assert(block.generate(F.production(o)))
  end
  local cars = F.production().cars
  local load = (cars - 1) * 6 * 0.869 * 60
  local wire = gen({ belt = fast, recipe = recipe(1, 2) })
  lu.assertAlmostEquals(wire.limits.station, load, 1e-6)
  lu.assertEquals(block.limiting(wire.limits), "station")
  lu.assertTrue(wire.capacity <= load + 1e-6)
  lu.assertTrue(wire.capacity > load - wire.per_machine)
  local mine = assert(block.generate(F.mining({
    target = 100000, belt = fast, inserter_rotation = 0.014, inserter_hand = 1,
  })))
  local stops = count(mine.blocks[1].entities, "train-stop")
  lu.assertAlmostEquals(mine.limits.inserter, stops * load, 1e-6)
  local unload = 2 * (cars - 1) * 6 * 0.85 * 60
  local heavy = gen({ belt = express, recipe = recipe(4, 1) })
  lu.assertAlmostEquals(heavy.limits.station, unload / 4, 1e-6)
  lu.assertTrue(heavy.limits.input > heavy.limits.station)
  lu.assertEquals(block.limiting(heavy.limits), "station")
  local function unload_of(o)
    o.belt, o.recipe = express, recipe(4, 1)
    return gen(o).limits.station
  end
  local per = 2 * (cars - 1) * 6 * 60 / 4
  lu.assertAlmostEquals(unload_of({ inserter_hand = 2 }), per * 1.7, 1e-6)
  lu.assertAlmostEquals(unload_of({ inserter_hand = 4 }), per * 3.2, 1e-6)
  lu.assertAlmostEquals(unload_of({ inserter_rotation = 0.04 }), per * 2.5, 1e-6)
  lu.assertAlmostEquals(unload_of({ inserter_belt_stack = true }), (cars - 1) * 6 * 0.869 * 60, 1e-6)
  lu.assertNil(gen({ belt = fast, recipe = recipe(1, 2), inserter_rotation = 0.5 }).limits.station)
  local slow = gen({ recipe = recipe(1, 2) })
  lu.assertNotEquals(block.limiting(slow.limits), "station")
end

local function acid_mining(o)
  local tiles = {}
  for x = 14, 75 do
    for y = 14, 75 do
      if not (o and o.hole and x >= 30 and x <= 45) then tiles[#tiles + 1] = { x = x, y = y } end
    end
  end
  return F.mining({
    target = o and o.target or 600,
    resource = {
      name = "uranium-ore", mining_time = 2, tiles = tiles, fluid_input = { name = "sulfuric-acid", amount = 10 },
    },
    pump = { name = "pump", speed = 1200 },
    pipe = "pipe",
    pipe_to_ground = { name = "pipe-to-ground", max = 10 },
    enabled = o and o.enabled,
    unlocked_by = o and o.unlocked_by,
  })
end

local function fed_drills(input, entities)
  local used, pipes, pumps, drills = {}, {}, {}, {}
  for _, e in ipairs(entities) do
    for i = e.x, e.x + e.w - 1 do
      for j = e.y, e.y + e.h - 1 do
        lu.assertNil(used[cell_key(i, j)], "overlap " .. e.name .. " " .. i .. "," .. j)
        used[cell_key(i, j)] = true
      end
    end
    if e.name == input.pipe then pipes[cell_key(e.x, e.y)] = true end
    if e.name == input.pump.name then pumps[#pumps + 1] = e end
    if e.name == input.drill.name then drills[#drills + 1] = e end
  end
  local seen, queue = {}, {}
  for _, p in ipairs(pumps) do
    for i = p.x - 1, p.x + p.w do
      for j = p.y - 1, p.y + p.h do
        if pipes[cell_key(i, j)] and not seen[cell_key(i, j)] then
          seen[cell_key(i, j)] = true
          queue[#queue + 1] = { i, j }
        end
      end
    end
  end
  local w = input.drill.w
  local fed, n, head = {}, 0, 1
  local function reach(x, y)
    local k = cell_key(x, y)
    if pipes[k] and not seen[k] then
      seen[k] = true
      queue[#queue + 1] = { x, y }
    end
  end
  local changed = true
  while changed do
    while head <= #queue do
      local c = queue[head]
      head = head + 1
      for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do reach(c[1] + d[1], c[2] + d[2]) end
    end
    changed = false
    for _, d in ipairs(drills) do
      local k = cell_key(d.x, d.y)
      local mid = d.y + 1
      if not fed[k] and (seen[cell_key(d.x - 1, mid)] or seen[cell_key(d.x + w, mid)]
        or fed[cell_key(d.x - w, d.y)] or fed[cell_key(d.x + w, d.y)]) then
        fed[k], n, changed = true, n + 1, true
        reach(d.x - 1, mid)
        reach(d.x + w, mid)
      end
    end
  end
  return n, #drills, #pumps
end

TestBlock["test TC#622 채굴에 유체가 필요한 자원 블록은 서쪽 유체 하역 펌프에서 배관과 채굴기 좌우 연결로 모든 채굴기에 닿는다"] = function()
  for i, o in ipairs({ {}, { hole = true }, { target = 100000 }, { target = 100000, hole = true } }) do
    local input = acid_mining(o)
    local plan = assert(block.generate(input))
    local entities = plan.blocks[1].entities
    local fed, total, pumps = fed_drills(input, entities)
    lu.assertTrue(total > 0, "case " .. i)
    lu.assertTrue(pumps > 0, "case " .. i)
    lu.assertEquals(fed, total, "case " .. i)
    assert_powered(input)
    local stops = stops_of(entities)
    lu.assertNotNil(stops[station.name("unload", "sulfuric-acid", "fluid")], "case " .. i)
    lu.assertEquals(stops[station.name("unload", "sulfuric-acid", "fluid")].e.x, 2, "case " .. i)
  end
  local plain = F.mining({ target = 100000, pump = { name = "pump", speed = 1200 }, pipe = "pipe" })
  local entities = assert(block.generate(plain)).blocks[1].entities
  lu.assertEquals(count(entities, "pump"), 0)
  lu.assertEquals(count(entities, "pipe"), 0)
end

TestBlock["test TC#623 채굴에 유체가 필요한 자원 블록은 펌프·배관이 잠겨 있으면 잠금 안내를 낸다"] = function()
  for _, name in ipairs({ "pump", "pipe" }) do
    local input = acid_mining(with_locked({ name }))
    local plan, err = block.generate(input)
    lu.assertNil(plan, name)
    lu.assertEquals(err, { code = "locked", tech = "tech-" .. name }, name)
    lu.assertEquals(block.unlock_error(input), err, name)
  end
  lu.assertNil(block.unlock_error(acid_mining()))
end

TestBlock["test TC#625 고체 결과 3종 레시피는 too_many_results 로 거부하고 상하는 결과는 spoils 가 먼저다"] = function()
  local function two(extra)
    local results = {
      { type = "item", name = "iron-gear-wheel", amount = 0.2 }, { type = "item", name = "copper-cable", amount = 0.1 },
      { type = "item", name = "iron-plate", amount = 0.05 },
    }
    for k, v in pairs(extra or {}) do results[2][k] = v end
    return F.production({ recipe = {
      name = "scrap-recycling", energy = 0.2, enabled = true,
      ingredients = { { type = "item", name = "scrap", amount = 1 } }, results = results,
    } })
  end
  local plan, err = block.generate(two())
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_results" })
  plan, err = block.generate(two({ spoils = true }))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "spoils" })
  local liquefy = F.production({ recipe = {
    name = "coal-liquefaction", energy = 5, enabled = true,
    ingredients = {
      { type = "item", name = "coal", amount = 10 }, { type = "fluid", name = "heavy-oil", amount = 25 },
      { type = "fluid", name = "steam", amount = 50 },
    },
    results = {
      { type = "fluid", name = "heavy-oil", amount = 90 }, { type = "fluid", name = "light-oil", amount = 20 },
      { type = "fluid", name = "petroleum-gas", amount = 10 },
    },
  } })
  plan, err = block.generate(liquefy)
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "fluid" })
end

local function uranium(o)
  o = o or {}
  return F.production({
    target = o.target or 6,
    inserter_rotation = 0.014,
    inserter_hand = 1,
    recipe = {
      name = "uranium-processing", energy = 12, enabled = true,
      ingredients = o.ingredients or { { type = "item", name = "uranium-ore", amount = 10 } },
      results = o.results or {
        { type = "item", name = "uranium-235", amount = 0.007 },
        { type = "item", name = "uranium-238", amount = 0.993 },
      },
    },
  })
end

TestBlock["test TC#626 우라늄 처리는 블록을 만들고 결과가 재료에도 있거나 재료 3종 이상인 결과 2종 레시피는 too_many_results 다"] = function()
  lu.assertNotNil(block.generate(uranium()))
  local kovarex = uranium({
    ingredients = {
      { type = "item", name = "uranium-235", amount = 40 }, { type = "item", name = "uranium-238", amount = 5 },
    },
    results = {
      { type = "item", name = "uranium-235", amount = 41 }, { type = "item", name = "uranium-238", amount = 2 },
    },
  })
  local plan, err = block.generate(kovarex)
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_results" })
  local three = uranium({ ingredients = {
    { type = "item", name = "uranium-ore", amount = 10 }, { type = "item", name = "iron-plate", amount = 1 },
    { type = "item", name = "coal", amount = 1 },
  } })
  plan, err = block.generate(three)
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_results" })
end

-- 거르는 분배기는 거른 품목을 우선 쪽으로만, 다른 품목을 다른 쪽으로만 넘긴다.
local function item_flow(input, entities, starts, item)
  local at = {}
  for _, e in ipairs(entities) do
    if e.name == input.belt.name or e.name == input.splitter then
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do at[cell_key(x, y)] = { e = e, x = x, y = y } end
      end
    end
  end
  local LEFT_OF = { south = "east", north = "west", east = "north", west = "south" }
  local seen, queue = {}, {}
  local function push(x, y)
    local k = cell_key(x, y)
    if at[k] and not seen[k] then seen[k] = true; queue[#queue + 1] = at[k] end
  end
  for _, c in ipairs(starts) do push(c[1], c[2]) end
  local i = 1
  while queue[i] do
    local c = queue[i]
    i = i + 1
    local e = c.e
    local d = STEP[e.direction]
    if e.name == input.splitter and e.split_filter then
      local side = (item == e.split_filter) == (e.output_priority == "left") and "left" or "right"
      local l = STEP[LEFT_OF[e.direction]]
      local cells = { { e.x, e.y }, { e.x + e.w - 1, e.y + e.h - 1 } }
      table.sort(cells, function(p, q) return p[1] * l[1] + p[2] * l[2] > q[1] * l[1] + q[2] * l[2] end)
      local t = side == "left" and cells[1] or cells[2]
      push(t[1] + d[1], t[2] + d[2])
    else
      push(c.x + d[1], c.y + d[2])
    end
  end
  return seen
end

TestBlock["test TC#627 결과 2종 블록은 둘째 결과를 거르는 분배기로 동쪽 띠 적재 정거장에 따로 싣는다"] = function()
  for _, input in ipairs({ uranium(), uranium({ target = 60 }) }) do
    local entities = assert(block.generate(input)).blocks[1].entities
    local L = input.pitch - grid.CONST.B
    local C = grid.CONST.C
    local split
    for _, e in ipairs(entities) do
      if e.name == input.splitter and e.split_filter then split = e end
    end
    lu.assertNotNil(split)
    lu.assertEquals({ split.x, split.y, split.direction, split.split_filter, split.output_priority },
      { L - C - 1, L - 7, "south", "uranium-238", "left" })
    local ends = inserter_ends(input, entities)
    local south, east = {}, {}
    for _, c in ipairs(ends.load) do
      if c[1] == L - 4 then east[#east + 1] = c else south[#south + 1] = c end
    end
    lu.assertTrue(#south > 0 and #east > 0)
    local a = item_flow(input, entities, ends.give, "uranium-235")
    assert_reaches(a, south, "A 가 닿지 않는 남쪽 적재")
    assert_misses(a, east, "A 가 섞이는 동쪽 적재")
    local b = item_flow(input, entities, ends.give, "uranium-238")
    assert_reaches(b, east, "B 가 닿지 않는 동쪽 적재")
    assert_misses(b, south, "B 가 섞이는 남쪽 적재")
    local loads = 0
    for _, e in ipairs(entities) do
      if e.tags and e.tags.station == station.name("load") then
        loads = loads + 1
        if e.x > L - 4 then lu.assertEquals(e.tags.unload, station.name("unload", "uranium-238")) end
      end
    end
    lu.assertEquals(loads, 2)
    local used = {}
    for _, e in ipairs(entities) do
      for i = e.x, e.x + e.w - 1 do
        for j = e.y, e.y + e.h - 1 do
          lu.assertNil(used[cell_key(i, j)], "overlap " .. e.name .. " " .. i .. "," .. j)
          used[cell_key(i, j)] = true
        end
      end
    end
    assert_powered(input)
  end
end

TestBlock["test TC#628 결과 2종 블록 용량은 수량 A + B 결과 1종 블록 값에 A ÷ (A + B) 를 곱하고 둘째 결과 줄이 있다"] = function()
  local two = assert(block.generate(uranium({ target = 6 })))
  local one = assert(block.generate(uranium({ target = 6 / 0.007,
    results = { { type = "item", name = "uranium-235", amount = 1 } } })))
  local share = 0.007
  for _, k in ipairs({ "machine", "output", "input", "inserter" }) do
    if one.limits[k] then lu.assertAlmostEquals(two.limits[k], one.limits[k] * share, 1e-6, k) end
  end
  lu.assertAlmostEquals(two.per_machine, one.per_machine * share, 1e-9)
  lu.assertTrue(two.limits.station <= one.limits.station * share + 1e-9)
  lu.assertEquals(two.byproduct_east.icon, "[item=uranium-238]")
  lu.assertAlmostEquals(two.byproduct_east.rate, 6 * 0.993 / 0.007, 1e-6)
end

TestBlock["test TC#629 거르는 분배기의 필터·출력 우선이 청사진 항목과 유령 항목에 실린다"] = function()
  local export = require("core.export")
  local input = uranium()
  local entities = assert(block.generate(input)).blocks[1].entities
  local function find(list)
    for _, e in ipairs(list) do
      if e.split_filter then return e end
    end
  end
  local bp = find(export.blueprint_entities(entities))
  lu.assertEquals({ bp.split_filter, bp.output_priority }, { "uranium-238", "left" })
  local ghost = find(export.ghosts(entities, { x = 0, y = 0 }))
  lu.assertEquals({ ghost.split_filter, ghost.output_priority }, { "uranium-238", "left" })
  for _, lang in ipairs({ "en", "ko" }) do
    local text = io.open("mod/locale/" .. lang .. "/locale.cfg"):read("*a")
    lu.assertNotNil(text:find("\nbyproduct_east=", 1, true), lang .. " byproduct_east")
  end
end

TestBlock["test TC#632 격자 저장 안내는 피치가 재료 4종 최소 피치보다 작으면 grid_saved_four 다"] = function()
  lu.assertEquals(block.saved_notice({ pitch = 100, cars = 5, car_gap = 7 }), { code = "grid_saved_four", min = 166 })
  lu.assertEquals(block.saved_notice({ pitch = 164, cars = 5, car_gap = 7 }), { code = "grid_saved_four", min = 166 })
  lu.assertEquals(block.saved_notice({ pitch = 166, cars = 5, car_gap = 7 }), { code = "grid_saved" })
  lu.assertEquals(block.saved_notice({ pitch = 200, cars = 5, car_gap = 7 }), { code = "grid_saved" })
  for _, lang in ipairs({ "en", "ko" }) do
    local text = io.open("mod/locale/" .. lang .. "/locale.cfg"):read("*a")
    lu.assertNotNil(text:find("\ngrid_saved_four=[^\n]*__1__"), lang .. " grid_saved_four")
  end
end

local function production_pack(target)
  return F.three({
    target = target,
    recipe = {
      name = "production-science-pack", energy = 21, enabled = true,
      ingredients = {
        { type = "item", name = "rail", amount = 30 },
        { type = "item", name = "electric-furnace", amount = 1 },
        { type = "item", name = "productivity-module", amount = 1 },
      },
      results = { { type = "item", name = "production-science-pack", amount = 3 } },
    },
    inserter_rotation = 0.014, inserter_hand = 1,
  })
end

-- 위 행 기계는 넣는 쪽(롱 인서터가 있는 행)이 기계 바로 아래이고, 아래 행 기계는 바로 위다.
local function row_rates(input, entities, upper, lower)
  local long = {}
  for _, e in ipairs(entities) do
    if e.name == input.long_inserter.name then long[e.y] = long[e.y] or {}; long[e.y][e.x] = true end
  end
  local function near(y, x0, w)
    for x = x0, x0 + w - 1 do
      if long[y] and long[y][x] then return true end
    end
    return false
  end
  local sum, ups, downs = 0, 0, 0
  for _, e in ipairs(entities) do
    if e.name == input.machine.name then
      if near(e.y + e.h, e.x, e.w) then
        sum, ups = sum + upper, ups + 1
      else
        sum, downs = sum + lower, downs + 1
      end
    end
  end
  return sum, ups, downs
end

TestBlock["test TC#633 재료 3종 블록은 위·아래 행 속도를 제작 속도로 자른 뒤 놓인 기계의 합이 목표 이상이 되게 기계를 센다"] = function()
  local pm = 0.75 / 21 * 3 * 60
  local upper = math.min(pm, 0.93 * 3 / 31 * 60, 1.2 * 3 / 1 * 60)
  local lower = math.min(pm, 0.93 * 3 / 1 * 60, 1.2 * 3 / 31 * 60)
  for _, target in ipairs({ 30, 90, 150, 400 }) do
    local input = production_pack(target)
    local plan = assert(block.generate(input))
    local made = 0
    local ups_all = 0
    for _, b in ipairs(plan.blocks) do
      local sum, ups = row_rates(input, b.entities, upper, lower)
      made = made + sum
      ups_all = ups_all + ups
    end
    lu.assertTrue(ups_all > 0, "target " .. target)
    lu.assertTrue(made >= target - 1e-6, "target " .. target .. " made " .. made)
    local full = row_rates(input, plan.blocks[1].entities, upper, lower)
    if plan.blocks_needed > 1 then lu.assertTrue(plan.capacity <= full + 1e-6, "capacity " .. target) end
  end
end

TestBlock["test TC#633 재료 3종 블록의 계획 기계 수는 놓인 기계 수와 같고 줄 기계 수 k 가 열당 기계 수보다 작아도 그렇다"] = function()
  local fast = function(target)
    return F.three({
      target = target,
      belt = { name = "transport-belt", speed = 0.03125 },
      inserter_rotation = 0.014, inserter_hand = 1,
      long_inserter = { name = "long-handed-inserter", rotation = 0.02, hand = 1 },
      machine = { name = "assembling-machine-3", w = 3, speed = 1.25, base_productivity = 0 },
      recipe = {
        name = "fast-three", energy = 0.5, enabled = true,
        ingredients = {
          { type = "item", name = "iron-plate", amount = 1 }, { type = "item", name = "copper-plate", amount = 1 },
          { type = "item", name = "coal", amount = 1 },
        },
        results = { { type = "item", name = "iron-gear-wheel", amount = 1 } },
      },
    })
  end
  for _, input in ipairs({ fast(100), fast(400), fast(5000), production_pack(30), production_pack(400) }) do
    local plan = assert(block.generate(input))
    local placed = 0
    for _, b in ipairs(plan.blocks) do
      for _, e in ipairs(b.entities) do
        if e.name == input.machine.name then placed = placed + 1 end
      end
    end
    lu.assertEquals(placed, plan.machines, input.recipe.name .. " " .. input.target)
  end
end

TestBlock["test TC#633 기계 수는 머리 행을 위 기계 한도로, 나머지를 남은 몫 속도로 세고 전제가 서지 않으면 평균으로 센다"] = function()
  local s = { per_row = 10, k = 12, e = 6, head_e = 5, rest_e = 7 }
  lu.assertEquals(block.production_machines(50, s), 10)
  lu.assertEquals(block.production_machines(51, s), 11)
  lu.assertEquals(block.production_machines(64, s), 12)
  lu.assertEquals(block.production_machines(64, { per_row = 10, k = 9, e = 6, head_e = 5, rest_e = 7 }), 11)
  lu.assertEquals(block.production_machines(64, { per_row = 10, k = 12, e = 6, head_e = 5, rest_e = 0 }), 11)
  lu.assertEquals(block.production_machines(64, { per_row = 10, k = 12, e = 6 }), 11)
end

TestBlock["test TC#635 고체 재료가 있는 유체 결과 블록은 기계 하나의 인서터 한도로 기계 수를 센다"] = function()
  for _, target in ipairs({ 1000, 4000, 9000 }) do
    local input = F.fluid({
      recipe = F.sulfuric_acid(), target = target, inserter_rotation = 0.014, inserter_hand = 1,
      belt = { name = "fast-transport-belt", speed = 0.0625 },
    })
    local plan = assert(block.generate(input))
    local per_machine = 50 / 1 * 60
    local full = plan.limits.machine / per_machine
    local per_inserter = plan.limits.inserter / full
    lu.assertTrue(per_inserter < per_machine)
    local e = math.min(per_machine, per_inserter)
    lu.assertEquals(#plan.blocks, 1)
    lu.assertEquals(plan.machines, math.ceil(target / e - 1e-9), "target " .. target)
  end
end

TestBlock["test TC#636 2단 블록의 사이 인서터는 한 바퀴에 손 크기만큼 옮긴다"] = function()
  for _, c in ipairs({ { 0.014, 1 }, { 0.014, 3 }, { 0.02, 1 }, { 0.04, 2 } }) do
    local plan = assert(block.generate(staged({ inserter_rotation = c[1], inserter_hand = c[2] })))
    local machines = plan.limits.machine / plan.per_machine
    local transfer = c[2] * c[1] * 60 / 3 * 60
    lu.assertAlmostEquals(plan.limits.inserter, machines * transfer, 1e-6, "rotation " .. c[1] .. " hand " .. c[2])
  end
  local bulk = assert(block.generate(staged({ inserter_rotation = 0.04, inserter_hand = 2 })))
  lu.assertTrue(bulk.per_machine < 2 * 0.04 * 60 / 3 * 60)
end
