local lu = require("luaunit")
local block = require("core.block")
local rails = require("core.rails")
local grid = require("core.grid")
local F = dofile("test/fixtures.lua")

TestBlock = {}

local function count(entities, name)
  local n = 0
  for _, e in ipairs(entities) do if e.name == name then n = n + 1 end end
  return n
end

local function center(e) return e.x + e.w / 2, e.y + e.h / 2 end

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

TestBlock["test TC#9 고체 재료 3종과 유체 레시피와 틀보다 큰 기계는 사유와 함께 실패한다"] = function()
  local three = F.gear()
  three.ingredients = {
    { type = "item", name = "a", amount = 1 },
    { type = "item", name = "b", amount = 1 },
    { type = "item", name = "c", amount = 1 },
  }
  local plan, err = block.generate(F.production({ recipe = three }))
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "does_not_fit", reason = "too_many_ingredients" })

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
  covered_by_rods(F.mining({ planet = "fulgora" }))
end

TestBlock["test TC#20 풀고라가 아니면 피뢰침을 놓지 않는다"] = function()
  local plan = assert(block.generate(F.production()))
  lu.assertEquals(count(plan.blocks[1].entities, "lightning-rod"), 0)
end

TestBlock["test TC#45 채굴 블록은 자원 칸이 채굴 범위에 있는 자리에만 채굴기를 놓는다"] = function()
  local input = F.mining({ target = 100000 })
  local plan = assert(block.generate(input))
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
  lu.assertTrue(drills > 0)
  lu.assertEquals(plan.capacity, math.min(plan.limits.machine, 900))
  lu.assertEquals(drills, math.ceil(plan.capacity / 30))
  lu.assertTrue(plan.limits.machine >= plan.capacity)
end

TestBlock["test TC#45 채굴 생산성 연구가 용량에 반영되고 필요한 수만큼만 채굴기를 놓는다"] = function()
  local plan = assert(block.generate(F.mining({ target = 120, mining_prod = 0.5 })))
  lu.assertEquals(plan.per_machine, 45)
  lu.assertEquals(count(plan.blocks[1].entities, "electric-mining-drill"), 3)
end

local function assert_inside_frame(input)
  local plan = assert(block.generate(input))
  local L = input.pitch - grid.CONST.B
  local C = grid.CONST.C
  for _, b in ipairs(plan.blocks) do
    for _, e in ipairs(b.entities) do
      local msg = e.name .. " at " .. e.x .. "," .. e.y
      lu.assertTrue(e.x >= C and e.x + e.w <= L - C, msg)
      lu.assertTrue(e.y >= 0 and e.y + e.h <= L, msg)
    end
  end
  return plan, L
end

TestBlock["test TC#49 블록의 모든 건물이 모서리 예약 밖 기계 영역·정거장 띠·간선 안에 있다"] = function()
  assert_inside_frame(F.production({ target = 2000 }))
  assert_inside_frame(F.production({ target = 2000, planet = "fulgora" }))
  assert_inside_frame(F.mining({ target = 100000 }))
  assert_inside_frame(F.mining({ target = 100000, planet = "fulgora" }))
end

TestBlock["test TC#49 정거장 분기 선로의 바깥 끝점이 테두리 철도 안쪽 선로 위에 있다"] = function()
  local plan, L = assert_inside_frame(F.production())
  local B = grid.CONST.B
  local north_y = rails.TRACK_OFFSETS[2] - B
  local south_y = L + rails.TRACK_OFFSETS[1]
  local ends = { north = 0, south = 0 }
  for _, t in ipairs(plan.blocks[1].tracks) do
    if t.branch then
      local y = t.outer.y
      lu.assertTrue(y == north_y or y == south_y)
      lu.assertTrue(t.outer.x >= grid.CONST.C and t.outer.x <= L - grid.CONST.C)
      if y == north_y then ends.north = ends.north + 1 else ends.south = ends.south + 1 end
    end
  end
  lu.assertEquals(ends, { north = 2, south = 2 })
end

local function overlaps(e, px, py, r)
  return e.x < px + r and e.x + e.w > px - r and e.y < py + r and e.y + e.h > py - r
end

local function assert_powered(input)
  local plan = assert(block.generate(input))
  local consumers = F.consumers()
  for _, b in ipairs(plan.blocks) do
    local poles = {}
    for _, e in ipairs(b.entities) do if e.name == input.pole.name then poles[#poles + 1] = e end end
    lu.assertTrue(#poles > 0)
    for _, e in ipairs(b.entities) do
      if consumers[e.name] then
        local ok = false
        for _, p in ipairs(poles) do
          local px, py = center(p)
          if overlaps(e, px, py, input.pole.supply) then ok = true break end
        end
        lu.assertTrue(ok, e.name .. " at " .. e.x .. "," .. e.y .. " has no power")
      end
    end
    local seen, stack = { [1] = true }, { 1 }
    while #stack > 0 do
      local i = table.remove(stack)
      local ax, ay = center(poles[i])
      for j, q in ipairs(poles) do
        local bx, by = center(q)
        if not seen[j] and (ax - bx) ^ 2 + (ay - by) ^ 2 <= input.pole.wire ^ 2 then
          seen[j] = true
          stack[#stack + 1] = j
        end
      end
    end
    for j = 1, #poles do lu.assertTrue(seen[j], "pole " .. j .. " is not connected") end
  end
end

TestBlock["test TC#51 모든 전력 소비 건물이 전주 공급 범위 안에 있고 전주가 하나의 망을 이룬다"] = function()
  assert_powered(F.production({ target = 2000 }))
  assert_powered(F.production({ target = 2000, planet = "fulgora" }))
  assert_powered(F.mining({ target = 100000 }))
  assert_powered(F.production({ target = 2000, pole = { name = "medium-electric-pole", supply = 3.5, wire = 9 } }))
end

TestBlock["test TC#52 지원 행성이 아닌 표면에서는 unsupported_planet 으로 생성하지 않는다"] = function()
  for _, planet in ipairs({ "gleba", "aquilo" }) do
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
