local lu = require("luaunit")
local blocks = require("core.blocks")

TestBlocks = {}

local CFG = { origin = { x = 0, y = 0 }, pitch = 100 }

local ORIGIN = { x = 110, y = 10 }

local function entry(entities, state, built)
  entities = entities or {}
  return {
    kind = "production", state = state or "planned", force = "player", origin = ORIGIN,
    entities = entities, total = #entities, built = built or 0,
  }
end

local function list(...)
  local out = {}
  for _, p in ipairs({ ... }) do out[#out + 1] = { bx = p[1], by = p[2] } end
  return out
end

TestBlocks["test TC#63 생산 블록 배치 후보는 블록 항목이 없는 블록이고 (by, bx) 순으로 필요한 수만 고른다"] = function()
  local map = {}
  blocks.put(map, 1, 0, entry())
  local picked = blocks.pick_production(map, list({ 2, 0 }, { 0, 1 }, { 1, 0 }, { 0, 0 }), 2)
  lu.assertEquals(picked, list({ 0, 0 }, { 2, 0 }))
end

TestBlocks["test TC#63 후보가 필요 수보다 적으면 필요·후보 수와 함께 거부된다"] = function()
  local map = {}
  blocks.put(map, 0, 0, entry())
  local picked, err = blocks.pick_production(map, list({ 0, 0 }, { 1, 0 }, { 2, 0 }), 3)
  lu.assertNil(picked)
  lu.assertEquals(err, { code = "not_enough_blocks", needed = 3, candidates = 2 })
end

TestBlocks["test TC#63 배치 작업을 큐에 넣으면 그 블록 항목이 바로 생겨 다시 후보가 되지 않는다"] = function()
  local map = {}
  local targets = assert(blocks.pick_production(map, list({ 0, 0 }, { 1, 0 }), 1))
  blocks.reserve(map, targets, function() return entry() end)
  lu.assertNotNil(blocks.get(map, 0, 0))
  lu.assertEquals(blocks.pick_production(map, list({ 0, 0 }, { 1, 0 }), 1), list({ 1, 0 }))
end

TestBlocks["test TC#332 생산 배치는 붙일 블록이 배치 불가 칸에 걸린 후보를 건너뛰고 같은 블록을 다음 후보에 붙인다"] = function()
  local tried = {}
  local function fits(b, k)
    tried[#tried + 1] = { b.bx, b.by, k }
    return not (b.bx == 1 and b.by == 0)
  end
  local picked, skipped = blocks.pick_production({}, list({ 2, 0 }, { 1, 0 }, { 0, 0 }, { 0, 1 }), 2, fits)
  lu.assertEquals(picked, list({ 0, 0 }, { 2, 0 }))
  lu.assertEquals(skipped, 1)
  lu.assertEquals(tried, { { 0, 0, 1 }, { 1, 0, 2 }, { 2, 0, 2 } })
end

TestBlocks["test TC#332 생산 배치는 블록마다 자리가 달라 같은 후보도 붙일 블록에 따라 판정한다"] = function()
  local function fits(b, k) return not (b.bx == 0 and k == 1) end
  local picked, skipped = blocks.pick_production({}, list({ 0, 0 }, { 1, 0 }), 2, fits)
  lu.assertNil(picked)
  lu.assertEquals(skipped, { code = "not_enough_clear_blocks", needed = 2, candidates = 2, skipped = 1 })
end

TestBlocks["test TC#332 건너뛴 후보가 있어 필요 수를 못 채우면 필요·후보·건너뛴 수와 함께 거부된다"] = function()
  local map = {}
  blocks.put(map, 3, 0, entry())
  local function fits(b) return b.bx ~= 0 end
  local picked, err = blocks.pick_production(map, list({ 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }), 3, fits)
  lu.assertNil(picked)
  lu.assertEquals(err, { code = "not_enough_clear_blocks", needed = 3, candidates = 3, skipped = 1 })
end

TestBlocks["test TC#332 건너뛴 후보가 없으면 성공 때 건너뛴 수 0, 실패 때 not_enough_blocks 다"] = function()
  local function fits() return true end
  local picked, skipped = blocks.pick_production({}, list({ 0, 0 }, { 1, 0 }), 1, fits)
  lu.assertEquals(picked, list({ 0, 0 }))
  lu.assertEquals(skipped, 0)
  local _, err = blocks.pick_production({}, list({ 0, 0 }), 2, fits)
  lu.assertEquals(err, { code = "not_enough_blocks", needed = 2, candidates = 1 })
end

TestBlocks["test TC#332 채굴 배치도 성공 때 건너뛴 수를 돌려준다"] = function()
  local function generate(b, remaining)
    if b.bx == 0 then return nil, { code = "blocked_tiles", tiles = { "1,1" } } end
    return { capacity = 600, target = remaining }
  end
  local picked, skipped = blocks.pick_mining({}, list({ 0, 0 }, { 1, 0 }), 500, generate)
  lu.assertEquals(#picked, 1)
  lu.assertEquals(skipped, 1)
end

local function mining_gen(capacity_of)
  local calls = {}
  local function generate(b, remaining)
    calls[#calls + 1] = { bx = b.bx, by = b.by, target = remaining }
    local cap = capacity_of[b.bx .. "," .. b.by]
    if not cap then return nil, { code = "does_not_fit", reason = "no_resource" } end
    return { capacity = cap, target = remaining }
  end
  return generate, calls
end

TestBlocks["test TC#66 채굴 배치는 블록마다 생성해 자원 없는 블록을 건너뛰고 목표량에 닿으면 멈춘다"] = function()
  local generate, calls = mining_gen({ ["0,0"] = 600, ["2,0"] = 600, ["3,0"] = 600 })
  local picked = blocks.pick_mining({}, list({ 3, 0 }, { 1, 0 }, { 0, 0 }, { 2, 0 }), 1000, generate)
  lu.assertEquals(#picked, 2)
  lu.assertEquals({ picked[1].bx, picked[1].by }, { 0, 0 })
  lu.assertEquals({ picked[2].bx, picked[2].by }, { 2, 0 })
  lu.assertEquals(picked[1].plan.target, 1000)
  lu.assertEquals(picked[2].plan.target, 400)
  lu.assertEquals(#calls, 3)
end

TestBlocks["test TC#66 채굴 첫 블록 용량이 목표량 이상이면 한 블록에서 멈춘다"] = function()
  local generate = mining_gen({ ["0,0"] = 600, ["1,0"] = 600 })
  local picked = blocks.pick_mining({}, list({ 0, 0 }, { 1, 0 }), 500, generate)
  lu.assertEquals(#picked, 1)
end

TestBlocks["test TC#66 채굴 용량 합이 모자라면 목표량·가능 합계·건너뛴 수와 함께 전부 거부된다"] = function()
  local map = {}
  blocks.put(map, 3, 0, entry())
  local generate = mining_gen({ ["0,0"] = 300, ["2,0"] = 300, ["3,0"] = 900 })
  local picked, err = blocks.pick_mining(map, list({ 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }), 1000, generate)
  lu.assertNil(picked)
  lu.assertEquals(err, { code = "not_enough_capacity", target = 1000, total = 600, skipped = 1 })
end

TestBlocks["test TC#68 블록 비우기는 끈 영역의 블록 항목만 지우고 비운 블록은 배치 후보가 된다"] = function()
  local map = {}
  blocks.put(map, 0, 0, entry())
  blocks.put(map, 1, 0, entry())
  blocks.put(map, 5, 5, entry())
  local removed = blocks.clear(map, list({ 0, 0 }, { 1, 0 }, { 2, 0 }), function() return false end)
  lu.assertEquals(removed, list({ 0, 0 }, { 1, 0 }))
  lu.assertNil(blocks.get(map, 0, 0))
  lu.assertNil(blocks.get(map, 1, 0))
  lu.assertNotNil(blocks.get(map, 5, 5))
  lu.assertEquals(blocks.pick_production(map, list({ 0, 0 }), 1), list({ 0, 0 }))
end

TestBlocks["test TC#68 끈 영역에 진행 중 배치 작업의 블록이 있으면 아무것도 비우지 않는다"] = function()
  local map = {}
  blocks.put(map, 0, 0, entry())
  blocks.put(map, 1, 0, entry())
  local removed, err = blocks.clear(map, list({ 0, 0 }, { 1, 0 }), function(b) return b.bx == 1 end)
  lu.assertNil(removed)
  lu.assertEquals(err.code, "job_running")
  lu.assertNotNil(blocks.get(map, 0, 0))
  lu.assertNotNil(blocks.get(map, 1, 0))
end

TestBlocks["test TC#546 비울 블록 항목이 없으면 nothing_to_clear 로 거부한다"] = function()
  local map = {}
  blocks.put(map, 5, 5, entry())
  local removed, err = blocks.clear(map, list({ 0, 0 }, { 1, 0 }), function() return false end)
  lu.assertNil(removed)
  lu.assertEquals(err, { code = "nothing_to_clear" })
  lu.assertNotNil(blocks.get(map, 5, 5))
end

local PLANNED = {
  { name = "assembling-machine-2", x = 0, y = 0, w = 3, h = 3 },
  { name = "inserter", x = 1, y = 3, w = 1, h = 1 },
}

local INSERTER = { name = "inserter", type = "inserter", force = "player", position = { x = 111.5, y = 13.5 } }
local MACHINE = {
  name = "assembling-machine-2", type = "assembling-machine", force = "player", position = { x = 111.5, y = 11.5 },
}

local function gone(ev)
  return { name = ev.name, type = ev.type, force = ev.force, position = ev.position, removed = true }
end

local function world(built, calls)
  return function(name, pos)
    if calls then calls.n = calls.n + 1 end
    return built[name .. "@" .. pos.x .. "," .. pos.y] == true
  end
end

TestBlocks["test TC#61 지어진 위치가 속한 블록의 계획 건물이면 지어진 수를 늘려 상태가 바뀌면 알린다"] = function()
  local map = {}
  blocks.put(map, 1, 0, entry(PLANNED, "planned"))
  local built = { ["inserter@111.5,13.5"] = true }
  lu.assertEquals(blocks.refresh(map, CFG, INSERTER, world(built)), { bx = 1, by = 0, state = "building" })
  lu.assertEquals(blocks.get(map, 1, 0).state, "building")
  lu.assertEquals(blocks.get(map, 1, 0).built, 1)
  built["assembling-machine-2@111.5,11.5"] = true
  lu.assertEquals(blocks.refresh(map, CFG, MACHINE, world(built)), { bx = 1, by = 0, state = "done" })
  lu.assertEquals(blocks.get(map, 1, 0).built, 2)
end

TestBlocks["test TC#61 없어짐 이벤트의 건물은 세지 않아 완료 블록이 건설 중이 된다"] = function()
  local map = {}
  blocks.put(map, 1, 0, entry(PLANNED, "done", 2))
  local built = { ["inserter@111.5,13.5"] = true, ["assembling-machine-2@111.5,11.5"] = true }
  lu.assertEquals(blocks.refresh(map, CFG, gone(INSERTER), world(built)), { bx = 1, by = 0, state = "building" })
  lu.assertEquals(blocks.get(map, 1, 0).built, 1)
end

TestBlocks["test TC#61 블록 항목이 없는 블록과 유령과 계획 밖 건물은 무시한다"] = function()
  local map = {}
  blocks.put(map, 1, 0, entry(PLANNED, "planned"))
  local built = {
    ["inserter@111.5,13.5"] = true, ["inserter@115.5,13.5"] = true, ["fast-inserter@111.5,13.5"] = true,
  }
  local elsewhere = { name = "inserter", type = "inserter", position = { x = 250, y = 50 } }
  lu.assertNil(blocks.refresh(map, CFG, elsewhere, world(built)))
  lu.assertNil(blocks.refresh(map, CFG,
    { name = "entity-ghost", type = "entity-ghost", position = { x = 111.5, y = 13.5 } }, world(built)))
  local outside = { name = "inserter", type = "inserter", force = "player", position = { x = 115.5, y = 13.5 } }
  local enemy = { name = "inserter", type = "inserter", force = "enemy", position = { x = 111.5, y = 13.5 } }
  lu.assertNil(blocks.refresh(map, CFG, outside, world(built)))
  lu.assertNil(blocks.refresh(map, CFG, enemy, world(built)))
  lu.assertEquals(blocks.get(map, 1, 0).state, "planned")
  lu.assertEquals(blocks.get(map, 1, 0).built, 0)
end

local function belts(n)
  local out = {}
  for i = 1, n do out[i] = { name = "transport-belt", x = i - 1, y = 0, w = 1, h = 1 } end
  return out
end

local function belt_at(i)
  local at = { x = 110 + i - 0.5, y = 10.5 }
  return { name = "transport-belt", type = "transport-belt", force = "player", position = at }
end

local function belt_key(i) return "transport-belt@" .. (110 + i - 0.5) .. ",10.5" end

TestBlocks["test TC#61 배치 작업을 넣을 때 만든 블록 항목은 지어진 수 0 이고 해금 수준은 생성 입력의 역할별 건물 이름이다"] = function()
  local base = {
    kind = "production", machine = { name = "assembling-machine-3" }, belt = { name = "turbo-transport-belt" },
    inserter = "bulk-inserter", pole = { name = "medium-electric-pole" },
  }
  local e = blocks.new_entry(base, { recipe = "x" }, "player", ORIGIN, PLANNED)
  lu.assertEquals(e, {
    kind = "production", request = { recipe = "x" }, state = "planned", force = "player", origin = ORIGIN,
    entities = PLANNED, total = 2, built = 0, machines = 0, recipe_machines = {},
    level = {
      machine = "assembling-machine-3", belt = "turbo-transport-belt", inserter = "bulk-inserter",
      pole = "medium-electric-pole",
    },
  })
  local mining = { kind = "mining", drill = { name = "big-mining-drill" }, belt = base.belt, inserter = "inserter",
    pole = base.pole }
  lu.assertEquals(blocks.new_entry(mining, {}, "player", ORIGIN, PLANNED).level, {
    machine = "big-mining-drill", belt = "turbo-transport-belt", inserter = "inserter", pole = "medium-electric-pole",
  })
end

TestBlocks["test TC#151 블록에 분배기가 있으면 해금 수준에 분배기 역할이 있고 없으면 분배기 역할이 없다"] = function()
  local base = {
    kind = "production", machine = { name = "assembling-machine-2" }, belt = { name = "fast-transport-belt" },
    splitter = "fast-splitter", inserter = "inserter", pole = { name = "small-electric-pole" },
  }
  local with = { { name = "fast-splitter", x = 0, y = 0, w = 2, h = 1 } }
  lu.assertEquals(blocks.new_entry(base, { recipe = "x" }, "player", ORIGIN, with).level.splitter, "fast-splitter")
  lu.assertNil(blocks.new_entry(base, { recipe = "x" }, "player", ORIGIN, PLANNED).level.splitter)
end

TestBlocks["test TC#84 블록 항목은 기계 역할 건물 수를 담는다"] = function()
  local base = {
    kind = "production", machine = { name = "assembling-machine-2" }, belt = { name = "transport-belt" },
    inserter = "inserter", pole = { name = "small-electric-pole" },
  }
  local planned = {
    { name = "assembling-machine-2", x = 0, y = 0, w = 3, h = 3 },
    { name = "inserter", x = 1, y = 3, w = 1, h = 1 },
    { name = "assembling-machine-2", x = 3, y = 0, w = 3, h = 3 },
  }
  lu.assertEquals(blocks.new_entry(base, {}, "player", ORIGIN, planned).machines, 2)
  lu.assertEquals(blocks.machine_count(planned, "assembling-machine-2"), 2)
  lu.assertEquals(blocks.machine_count(planned, "assembling-machine-3"), 0)
end

TestBlocks["test TC#353 2단 블록 항목의 기계 수는 블록 레시피 기계만 센다"] = function()
  local base = {
    kind = "production", machine = { name = "assembling-machine-2" }, belt = { name = "transport-belt" },
    inserter = "inserter", pole = { name = "small-electric-pole" },
  }
  local planned = {
    { name = "assembling-machine-2", x = 0, y = 0, w = 3, h = 3, recipe = "copper-cable" },
    { name = "assembling-machine-2", x = 4, y = 0, w = 3, h = 3, recipe = "electronic-circuit" },
    { name = "assembling-machine-2", x = 7, y = 0, w = 3, h = 3, recipe = "copper-cable" },
    { name = "assembling-machine-2", x = 11, y = 0, w = 3, h = 3, recipe = "electronic-circuit" },
  }
  local e = blocks.new_entry(base, { recipe = "electronic-circuit" }, "player", ORIGIN, planned)
  lu.assertEquals(e.machines, 2)
  lu.assertEquals(blocks.machine_count(planned, "assembling-machine-2", "electronic-circuit"), 2)
  lu.assertEquals(blocks.machine_count(planned, "assembling-machine-2"), 4)
end

TestBlocks["test TC#78 다시 세는 계기가 아닌 이벤트는 블록 전체를 다시 세지 않는다"] = function()
  local map = {}
  blocks.put(map, 1, 0, entry(belts(4), "planned"))
  local built, calls = {}, { n = 0 }
  built[belt_key(1)] = true
  lu.assertEquals(blocks.refresh(map, CFG, belt_at(1), world(built, calls)), { bx = 1, by = 0, state = "building" })
  lu.assertEquals(calls.n, 4)
  built[belt_key(2)] = true
  lu.assertNil(blocks.refresh(map, CFG, belt_at(2), world(built, calls)))
  lu.assertEquals(calls.n, 4)
  lu.assertEquals(blocks.get(map, 1, 0).built, 2)
end

TestBlocks["test TC#78 이벤트 없이 지어진 건물이 있어도 나머지를 다 지으면 완료가 된다"] = function()
  local map = {}
  blocks.put(map, 1, 0, entry(belts(4), "planned"))
  local built = { [belt_key(1)] = true }
  blocks.refresh(map, CFG, belt_at(1), world(built))
  built[belt_key(2)] = true
  built[belt_key(3)] = true
  lu.assertNil(blocks.refresh(map, CFG, belt_at(3), world(built)))
  built[belt_key(4)] = true
  lu.assertEquals(blocks.refresh(map, CFG, belt_at(4), world(built)), { bx = 1, by = 0, state = "done" })
  lu.assertEquals(blocks.get(map, 1, 0).built, 4)
end

TestBlocks["test TC#78 잘린 수는 다시 세어 실제 수가 된다"] = function()
  local map = {}
  blocks.put(map, 1, 0, entry(belts(4), "building", 0))
  local built = { [belt_key(2)] = true, [belt_key(3)] = true }
  lu.assertNil(blocks.refresh(map, CFG, gone(belt_at(1)), world(built)))
  lu.assertEquals(blocks.get(map, 1, 0).built, 2)
  blocks.put(map, 1, 0, entry(belts(4), "done", 4))
  built = { [belt_key(1)] = true, [belt_key(2)] = true, [belt_key(3)] = true }
  lu.assertEquals(blocks.refresh(map, CFG, belt_at(4), world(built)), { bx = 1, by = 0, state = "building" })
  lu.assertEquals(blocks.get(map, 1, 0).built, 3)
end

TestBlocks["test TC#78 완료 블록의 계획 위치에 다른 이름 건물이 지어지면 건설 중이 된다"] = function()
  local map = {}
  blocks.put(map, 1, 0, entry(PLANNED, "done", 2))
  local built = { ["assembling-machine-2@111.5,11.5"] = true, ["fast-inserter@111.5,13.5"] = true }
  local replaced = { name = "fast-inserter", type = "inserter", force = "player", position = { x = 111.5, y = 13.5 } }
  lu.assertEquals(blocks.refresh(map, CFG, replaced, world(built)), { bx = 1, by = 0, state = "building" })
  lu.assertEquals(blocks.get(map, 1, 0).built, 1)
end

TestBlocks["test TC#60 상태 칸은 블록 항목이 있는 블록에만 화면 테두리·지도 반투명 채움으로 그려진다"] = function()
  local map = {}
  blocks.put(map, 0, 0, entry({}, "planned"))
  blocks.put(map, 40, -3, entry({}, "done"))
  local marks = blocks.marks(map, CFG)
  lu.assertEquals(#marks, 4)
  local seen = {}
  for _, m in ipairs(marks) do
    seen[m.bx .. "," .. m.by .. "," .. m.mode] = m
    lu.assertEquals(m.color, blocks.COLORS[m.state][m.mode])
  end
  local game, chart = seen["0,0,game"], seen["0,0,chart"]
  lu.assertFalse(game.filled)
  lu.assertTrue(chart.filled)
  lu.assertEquals(game.left_top, { x = 10, y = 10 })
  lu.assertEquals(game.right_bottom, { x = 100, y = 100 })
  lu.assertNotNil(seen["40,-3,chart"])
  local c = blocks.COLORS.planned.chart
  lu.assertEquals(c.a, 0.4)
  lu.assertEquals(c.r, blocks.COLORS.planned.game.r * 0.4)
end

TestBlocks["test TC#66 채굴 배치는 배치 불가 칸에 걸린 블록도 건너뛴다"] = function()
  local function generate(b, remaining)
    if b.bx == 0 then return nil, { code = "blocked_tiles", tiles = { "1,1" } } end
    return { capacity = 600, target = remaining }
  end
  local picked = assert(blocks.pick_mining({}, list({ 0, 0 }, { 1, 0 }), 500, generate))
  lu.assertEquals({ picked[1].bx, picked[1].by }, { 1, 0 })
end

TestBlocks["test TC#73 채굴 배치는 블록과 무관한 생성 오류를 그 오류로 바로 거부한다"] = function()
  local calls = 0
  local function generate()
    calls = calls + 1
    return nil, { code = "locked", tech = "railway" }
  end
  local picked, err = blocks.pick_mining({}, list({ 0, 0 }, { 1, 0 }), 500, generate)
  lu.assertNil(picked)
  lu.assertEquals(err, { code = "locked", tech = "railway" })
  lu.assertEquals(calls, 1)
end

local function at(origin, entities, state)
  return {
    kind = "production", state = state or "planned", force = "player", origin = origin,
    entities = entities, total = #entities, built = 0,
  }
end

TestBlocks["test TC#118 가로 띠에 지어진 건물은 자기 칸 다음 북쪽 이웃 블록의 계획 건물이면 그 블록을 갱신한다"] = function()
  local north = {
    { name = "rail-signal", x = 68, y = 91, w = 1, h = 1 },
    { name = "inserter", x = 68, y = 101, w = 1, h = 1 },
    { name = "inserter", x = 1, y = 3, w = 1, h = 1 },
  }
  local signal = { name = "rail-signal", type = "rail-signal", force = "player", position = { x = 178.5, y = 101.5 } }
  local built = { ["rail-signal@178.5,101.5"] = true }
  local map = {}
  blocks.put(map, 1, 0, at({ x = 110, y = 10 }, north))
  blocks.put(map, 1, 1, at({ x = 110, y = 110 }, { { name = "inserter", x = 5, y = 5, w = 1, h = 1 } }))
  lu.assertEquals(blocks.refresh(map, CFG, signal, world(built)), { bx = 1, by = 0, state = "building" })
  lu.assertEquals(blocks.get(map, 1, 0).built, 1)

  map = {}
  blocks.put(map, 1, 0, at({ x = 110, y = 10 }, north))
  blocks.put(map, 1, 1, at({ x = 110, y = 110 }, { { name = "rail-signal", x = 68, y = -9, w = 1, h = 1 } }))
  lu.assertEquals(blocks.refresh(map, CFG, signal, world(built)), { bx = 1, by = 1, state = "done" })
  lu.assertEquals(blocks.get(map, 1, 0).built, 0)

  map = {}
  blocks.put(map, 1, 0, at({ x = 110, y = 10 }, north))
  local inside = { name = "inserter", type = "inserter", force = "player", position = { x = 178.5, y = 111.5 } }
  lu.assertNil(blocks.refresh(map, CFG, inside, world({ ["inserter@178.5,111.5"] = true })))
  lu.assertEquals(blocks.get(map, 1, 0).built, 0)
end

TestBlocks["test TC#118 세로 띠의 서쪽 분기 건물은 자기 칸 블록의 계획 건물이라 그 블록을 갱신한다"] = function()
  local map = {}
  blocks.put(map, 1, 1, at({ x = 110, y = 110 }, {
    { name = "rail-signal", x = -2, y = 66, w = 1, h = 1 },
    { name = "inserter", x = 5, y = 5, w = 1, h = 1 },
  }))
  local signal = { name = "rail-signal", type = "rail-signal", force = "player", position = { x = 108.5, y = 176.5 } }
  local r = blocks.refresh(map, CFG, signal, world({ ["rail-signal@108.5,176.5"] = true }))
  lu.assertEquals(r, { bx = 1, by = 1, state = "building" })
  lu.assertEquals(blocks.get(map, 1, 1).built, 1)
end

TestBlocks["test TC#118 세로 띠의 동쪽 분기 건물은 자기 칸 다음 서쪽 이웃 블록의 계획 건물이면 그 블록을 갱신한다"] = function()
  local map = {}
  blocks.put(map, 1, 1, at({ x = 110, y = 110 }, {
    { name = "rail-signal", x = 91, y = 21, w = 1, h = 1 },
    { name = "inserter", x = 5, y = 5, w = 1, h = 1 },
  }))
  blocks.put(map, 2, 1, at({ x = 210, y = 110 }, { { name = "inserter", x = 5, y = 5, w = 1, h = 1 } }))
  local signal = { name = "rail-signal", type = "rail-signal", force = "player", position = { x = 201.5, y = 131.5 } }
  local r = blocks.refresh(map, CFG, signal, world({ ["rail-signal@201.5,131.5"] = true }))
  lu.assertEquals(r, { bx = 1, by = 1, state = "building" })
  lu.assertEquals(blocks.get(map, 1, 1).built, 1)
  lu.assertEquals(blocks.get(map, 2, 1).built, 0)
  local inside = { name = "inserter", type = "inserter", force = "player", position = { x = 215.5, y = 115.5 } }
  r = blocks.refresh(map, CFG, inside, world({ ["inserter@215.5,115.5"] = true }))
  lu.assertEquals(r, { bx = 2, by = 1, state = "done" })
  lu.assertEquals(blocks.get(map, 1, 1).built, 1)
end

local function inserter_at(x)
  return { name = "inserter", type = "inserter", force = "player", position = { x = x, y = 13.5 } }
end

local function machine_at(x)
  return {
    name = "assembling-machine-2", type = "assembling-machine", force = "player", position = { x = x, y = 11.5 },
  }
end

local function two_blocks()
  local map = {}
  blocks.put(map, 1, 0, entry(PLANNED, "planned"))
  local second = entry(PLANNED, "planned")
  second.origin = { x = 210, y = 10 }
  blocks.put(map, 2, 0, second)
  return map
end

TestBlocks["test TC#126 한 틱에 두 블록이 다시 세는 계기를 만나면 둘째 블록은 상태를 그대로 두고 대기열에 한 번만 들어간다"] = function()
  local map = two_blocks()
  local built = { ["inserter@111.5,13.5"] = true, ["inserter@211.5,13.5"] = true }
  local rq = blocks.new_queue()
  local ctx = { rq = rq, tick = 5, surface = 1 }
  lu.assertEquals(blocks.refresh(map, CFG, inserter_at(111.5), world(built), ctx),
    { bx = 1, by = 0, state = "building" })
  lu.assertNil(blocks.refresh(map, CFG, inserter_at(211.5), world(built), ctx))
  local second = blocks.get(map, 2, 0)
  lu.assertEquals(second.state, "planned")
  lu.assertEquals(second.built, 1)
  lu.assertEquals(rq.items, { { surface = 1, bx = 2, by = 0 } })
  built["assembling-machine-2@211.5,11.5"] = true
  lu.assertNil(blocks.refresh(map, CFG, machine_at(211.5), world(built), ctx))
  lu.assertEquals(second.built, 2)
  lu.assertEquals(#rq.items, 1)
end

TestBlocks["test TC#126 대기 중인 블록이 다음 틱에 계기를 만나면 바로 다시 세어 대기에서 빠진다"] = function()
  local map = two_blocks()
  local built = { ["inserter@111.5,13.5"] = true, ["inserter@211.5,13.5"] = true }
  local rq = blocks.new_queue()
  blocks.refresh(map, CFG, inserter_at(111.5), world(built), { rq = rq, tick = 5, surface = 1 })
  blocks.refresh(map, CFG, inserter_at(211.5), world(built), { rq = rq, tick = 5, surface = 1 })
  built["assembling-machine-2@211.5,11.5"] = true
  lu.assertEquals(blocks.refresh(map, CFG, machine_at(211.5), world(built), { rq = rq, tick = 6, surface = 1 }),
    { bx = 2, by = 0, state = "done" })
  local second = blocks.get(map, 2, 0)
  lu.assertEquals(second.built, 2)
  lu.assertNil(second.pending)
  lu.assertEquals(rq.tick, 6)
end

TestBlocks["test TC#127 대기열은 틱마다 하나만 다시 세고 이미 다시 센 틱에는 처리하지 않으며 없어진 블록은 건너뛴다"] = function()
  local map = two_blocks()
  local third = entry(PLANNED, "planned")
  third.origin = { x = 310, y = 10 }
  blocks.put(map, 3, 0, third)
  local built = { ["inserter@211.5,13.5"] = true, ["inserter@311.5,13.5"] = true }
  local rq = blocks.new_queue()
  rq.tick = 10
  blocks.get(map, 2, 0).pending = true
  blocks.get(map, 3, 0).pending = true
  rq.items = { { surface = 1, bx = 9, by = 9 }, { surface = 1, bx = 1, by = 0 }, { surface = 1, bx = 2, by = 0 },
    { surface = 1, bx = 3, by = 0 } }
  local changes = {}
  local function recount(item)
    local counted, change = blocks.recount(map, item.bx, item.by, world(built))
    if change then changes[#changes + 1] = change end
    return counted
  end
  blocks.drain(rq, 10, recount)
  lu.assertEquals(#rq.items, 4)
  blocks.drain(rq, 11, recount)
  lu.assertEquals(changes, { { bx = 2, by = 0, state = "building" } })
  lu.assertEquals(rq.items, { { surface = 1, bx = 3, by = 0 } })
  lu.assertEquals(rq.tick, 11)
  lu.assertNil(blocks.get(map, 2, 0).pending)
  lu.assertEquals(blocks.get(map, 3, 0).state, "planned")
  blocks.drain(rq, 11, recount)
  lu.assertEquals(#rq.items, 1)
  blocks.drain(rq, 12, recount)
  lu.assertEquals(#rq.items, 0)
  lu.assertEquals(blocks.get(map, 3, 0).state, "building")
end

TestBlocks["test TC#139 건설 대조는 블록 항목에 위치 색인을 남기지 않고, 계획 목록을 함께 쓰는 블록도 같은 결과를 낸다"] = function()
  local map = {}
  blocks.put(map, 1, 0, entry(PLANNED, "planned"))
  local second = entry(PLANNED, "planned")
  second.origin = { x = ORIGIN.x + CFG.pitch, y = ORIGIN.y }
  blocks.put(map, 2, 0, second)
  lu.assertIs(blocks.get(map, 1, 0).entities, blocks.get(map, 2, 0).entities)
  local built = { ["inserter@111.5,13.5"] = true }
  lu.assertEquals(blocks.refresh(map, CFG, INSERTER, world(built)), { bx = 1, by = 0, state = "building" })
  local other = { name = "inserter", type = "inserter", force = "player" }
  other.position = { x = 111.5 + CFG.pitch, y = 13.5 }
  built["inserter@" .. other.position.x .. ",13.5"] = true
  lu.assertEquals(blocks.refresh(map, CFG, other, world(built)), { bx = 2, by = 0, state = "building" })
  for _, bx in ipairs({ 1, 2 }) do
    lu.assertNil(blocks.get(map, bx, 0).index)
    lu.assertEquals(blocks.get(map, bx, 0).built, 1)
  end
end

TestBlocks["test TC#139 저장된 블록 항목의 위치 색인을 지운다"] = function()
  local all = { [1] = {}, [3] = {} }
  blocks.put(all[1], 1, 0, entry(PLANNED, "planned"))
  blocks.put(all[3], 0, 2, entry(PLANNED, "done"))
  blocks.get(all[1], 1, 0).index = { [1] = "inserter" }
  blocks.get(all[3], 0, 2).index = { [2] = "inserter" }
  blocks.drop_index(all)
  lu.assertNil(blocks.get(all[1], 1, 0).index)
  lu.assertNil(blocks.get(all[3], 0, 2).index)
  lu.assertEquals(blocks.get(all[3], 0, 2).state, "done")
end

TestBlocks["test TC#176 블록에 지하 벨트가 있으면 해금 수준에 지하 벨트 역할이 그 이름으로 있다"] = function()
  local base = {
    kind = "production", machine = { name = "chemical-plant" }, belt = { name = "transport-belt" },
    splitter = "splitter", underground = { name = "underground-belt", max = 5 }, inserter = "inserter",
    pole = { name = "small-electric-pole" },
  }
  local with = { { name = "underground-belt", x = 0, y = 0, w = 1, h = 1, type = "input" } }
  local made = blocks.new_entry(base, { recipe = "x" }, "player", ORIGIN, with)
  lu.assertEquals(made.level.underground, "underground-belt")
  lu.assertNil(blocks.new_entry(base, { recipe = "x" }, "player", ORIGIN, PLANNED).level.underground)
end

local function record(origin)
  local ents = {
    { name = "medium-electric-pole", x = 3, y = 4, w = 1, h = 1 }, { name = "x", x = 5, y = 5, w = 2, h = 2 },
  }
  local template = entry(ents)
  template.level = { machine = "assembling-machine-2" }
  return {
    grid = { origin = origin or { x = 0, y = 0 }, pitch = 100 },
    lists = { { template = template, marker = { x = 3.5, y = 4.5, direction = 0 }, check = "C" } },
  }
end

local function built(tags, x, y, force, direction)
  return { force = force or "player", tags = tags, position = { x = x, y = y }, direction = direction or 0 }
end

local function tag(plan, n, check) return { afl_plan = plan, afl_list = n, afl_check = check or "C" } end
local NOT_REGISTERED = { notice = { code = "block_not_registered" } }

TestBlocks["test TC#335 표지 건물 위치로 블록 칸을 구해 계획 상태 블록 항목을 만든다"] = function()
  local plans, map = {}, {}
  blocks.remember(plans, "player", 3, record({ x = -150, y = 40 }))
  local cfg = { origin = { x = -150, y = 40 }, pitch = 100 }
  local B = 10
  local x, y = -150 + 100 + B + 3.5, 40 - 100 + B + 4.5
  local r = blocks.claim(map, plans, cfg, built(tag(3, 1), x, y))
  lu.assertEquals({ r.bx, r.by }, { 1, -1 })
  local e = blocks.get(map, 1, -1)
  lu.assertEquals(e.state, "planned")
  lu.assertEquals(e.origin, { x = -150 + 100 + B, y = 40 - 100 + B })
  lu.assertEquals(e.total, 2)
  lu.assertEquals(e.plan_id, 3)
  lu.assertEquals(e.plan_list, 1)
  lu.assertTrue(e.pending)
  lu.assertNotIs(e, plans.player.by_id[3].lists[1].template)
end

TestBlocks["test TC#335 같은 틀로 등록한 블록마다 단계 표가 따로다"] = function()
  local plans, map = {}, {}
  blocks.remember(plans, "player", 3, record())
  blocks.claim(map, plans, CFG, built(tag(3, 1), 13.5, 14.5))
  blocks.claim(map, plans, CFG, built(tag(3, 1), 113.5, 14.5))
  local a, b = blocks.get(map, 0, 0), blocks.get(map, 1, 0)
  local before = b.level.machine
  a.level.machine = "upgraded"
  lu.assertEquals(b.level.machine, before)
  lu.assertEquals(plans.player.by_id[3].lists[1].template.level.machine, before)
end

TestBlocks["test TC#335 이미 항목이 있는 칸은 거부하고 같은 계획·같은 쪽이면 조용히 넘긴다"] = function()
  local plans, map = {}, {}
  blocks.remember(plans, "player", 3, record())
  local ev = built(tag(3, 1), 13.5, 14.5)
  lu.assertNotNil(blocks.claim(map, plans, CFG, ev).bx)
  lu.assertNil(blocks.claim(map, plans, CFG, ev))
  blocks.put(map, 1, 0, entry())
  lu.assertEquals(blocks.claim(map, plans, CFG, built(tag(3, 1), 113.5, 14.5)),
    { notice = { code = "block_occupied" } })
end

TestBlocks["test TC#335 모르는 계획·다른 세력·대조값 다름·격자 없음·다른 격자·칸에 맞지 않는 위치·돌린 표지는 등록하지 않고 안내를 돌려준다"] = function()
  local plans, map = {}, {}
  blocks.remember(plans, "player", 3, record())
  lu.assertEquals(blocks.claim(map, plans, CFG, built(tag(9, 1), 13.5, 14.5)), NOT_REGISTERED)
  lu.assertEquals(blocks.claim(map, plans, CFG, built(tag(3, 2), 13.5, 14.5)), NOT_REGISTERED)
  lu.assertEquals(blocks.claim(map, plans, CFG, built(tag(3, 1), 13.5, 14.5, "enemy")), NOT_REGISTERED)
  lu.assertEquals(blocks.claim(map, plans, CFG, built(tag(3, 1, "D"), 13.5, 14.5)), NOT_REGISTERED)
  lu.assertEquals(blocks.claim(map, plans, CFG, built({ afl_plan = 3, afl_list = 1 }, 13.5, 14.5)), NOT_REGISTERED)
  local moved = { origin = { x = 2, y = 0 }, pitch = 100 }
  lu.assertEquals(blocks.claim(map, plans, moved, built(tag(3, 1), 15.5, 14.5)), NOT_REGISTERED)
  local wider = { origin = { x = 0, y = 0 }, pitch = 120 }
  lu.assertEquals(blocks.claim(map, plans, wider, built(tag(3, 1), 13.5, 14.5)), NOT_REGISTERED)
  lu.assertEquals(blocks.claim(map, plans, CFG, built(tag(3, 1), 14.5, 14.5)), NOT_REGISTERED)
  lu.assertEquals(blocks.claim(map, plans, CFG, built(tag(3, 1), 13.5, 14.5, nil, 4)), NOT_REGISTERED)
  lu.assertEquals(blocks.claim(map, plans, nil, built(tag(3, 1), 13.5, 14.5)), NOT_REGISTERED)
  lu.assertNil(blocks.claim(map, plans, CFG, built(nil, 13.5, 14.5)))
  lu.assertEquals(map, {})
end

TestBlocks["test TC#335 틀은 세력마다 최근 20개만 남는다"] = function()
  local plans = {}
  for id = 1, 22 do blocks.remember(plans, "player", id, record()) end
  blocks.remember(plans, "other", 1, record())
  lu.assertNil(plans.player.by_id[1])
  lu.assertNil(plans.player.by_id[2])
  lu.assertNotNil(plans.player.by_id[3])
  lu.assertNotNil(plans.player.by_id[22])
  lu.assertEquals(#plans.player.order, 20)
  lu.assertNotNil(plans.other.by_id[1])
end

local function marked(plan, n, mark) return { afl_plan = plan, afl_list = n, afl_check = "C", afl_mark = mark } end

local function multi()
  local r = record()
  local item = r.lists[1]
  item.markers = { item.marker, { x = 60.5, y = 0.5, direction = 4 }, { x = 0.5, y = 70.5, direction = 8 } }
  item.marker = nil
  return r
end

TestBlocks["test TC#509 표지 번호의 위치로 칸을 구해 등록하고 같은 놓기의 다른 표지는 조용히 넘긴다"] = function()
  local plans, map = {}, {}
  blocks.remember(plans, "player", 3, multi())
  local r = blocks.claim(map, plans, CFG, built(marked(3, 1, 2), 100 + 10 + 60.5, 10 + 0.5, nil, 4))
  lu.assertEquals({ r.bx, r.by }, { 1, 0 })
  lu.assertEquals(blocks.get(map, 1, 0).origin, { x = 110, y = 10 })
  lu.assertNil(blocks.claim(map, plans, CFG, built(marked(3, 1, 3), 100 + 10 + 0.5, 10 + 70.5, nil, 8)))
  lu.assertNil(blocks.claim(map, plans, CFG, built(marked(3, 1, 1), 100 + 13.5, 14.5)))
  lu.assertNil(blocks.get(map, 0, 0))
end

TestBlocks["test TC#509 틀에 없는 표지 번호와 표지별 방향·경계가 다르면 등록하지 않는다"] = function()
  local plans, map = {}, {}
  blocks.remember(plans, "player", 3, multi())
  lu.assertEquals(blocks.claim(map, plans, CFG, built(marked(3, 1, 4), 13.5, 14.5)), NOT_REGISTERED)
  lu.assertEquals(blocks.claim(map, plans, CFG, built(marked(3, 1, 2), 70.5, 10.5, nil, 0)), NOT_REGISTERED)
  lu.assertEquals(blocks.claim(map, plans, CFG, built(marked(3, 1, 2), 71.5, 10.5, nil, 4)), NOT_REGISTERED)
  lu.assertEquals(map, {})
end

TestBlocks["test TC#509 표지 번호가 없는 태그는 1번으로, 표지 목록이 없는 틀은 그 하나의 표지로 등록한다"] = function()
  local plans, map = {}, {}
  blocks.remember(plans, "player", 3, multi())
  blocks.remember(plans, "player", 4, record())
  local r = blocks.claim(map, plans, CFG, built(tag(3, 1), 13.5, 14.5))
  lu.assertEquals({ r.bx, r.by }, { 0, 0 })
  r = blocks.claim(map, plans, CFG, built(marked(4, 1, 1), 113.5, 14.5))
  lu.assertEquals({ r.bx, r.by }, { 1, 0 })
  lu.assertEquals(blocks.claim(map, plans, CFG, built(marked(4, 1, 2), 213.5, 14.5)), NOT_REGISTERED)
end

local OCCUPIED = { code = "block_occupied" }

TestBlocks["test TC#510 안내는 플레이어·틱마다 하나로 모아 그 틱이 지난 뒤에 내보낸다"] = function()
  local notes = {}
  blocks.note_claim(notes, 1, 10, NOT_REGISTERED)
  blocks.note_claim(notes, 1, 10, { notice = OCCUPIED })
  blocks.note_claim(notes, 1, 10, NOT_REGISTERED)
  blocks.note_claim(notes, 2, 10, NOT_REGISTERED)
  lu.assertEquals(blocks.flush_claims(notes, 10), {})
  lu.assertEquals(blocks.flush_claims(notes, 11), {
    { player = 1, notice = OCCUPIED }, { player = 2, notice = { code = "block_not_registered" } },
  })
  lu.assertEquals(notes, {})
  lu.assertEquals(blocks.flush_claims(notes, 12), {})
end

TestBlocks["test TC#510 그 틱에 등록·넘어감이 하나라도 있으면 안내하지 않는다"] = function()
  local notes = {}
  blocks.note_claim(notes, 1, 10, NOT_REGISTERED)
  blocks.note_claim(notes, 1, 10, { bx = 0, by = 0 })
  blocks.note_claim(notes, 1, 10, { notice = OCCUPIED })
  blocks.note_claim(notes, 2, 10, { notice = OCCUPIED })
  blocks.note_claim(notes, 2, 10, nil)
  blocks.note_claim(notes, 3, 10, { notice = OCCUPIED })
  blocks.note_claim(notes, 3, 11, NOT_REGISTERED)
  lu.assertEquals(blocks.flush_claims(notes, 11), { { player = 3, notice = OCCUPIED } })
  lu.assertEquals(blocks.flush_claims(notes, 12), { { player = 3, notice = { code = "block_not_registered" } } })
  lu.assertEquals(notes, {})
end

TestBlocks["test TC#541 등록한 블록이 물 칸에 걸리면 등록이 있어도 blocked_tiles 를 안내한다"] = function()
  local notes = {}
  blocks.note_claim(notes, 1, 10, { bx = 0, by = 0, tiles = { "3,4", "5,6" } })
  blocks.note_claim(notes, 1, 10, nil)
  blocks.note_claim(notes, 2, 10, { bx = 1, by = 0 })
  lu.assertEquals(blocks.flush_claims(notes, 11), {
    { player = 1, notice = { code = "blocked_tiles", tiles = { "3,4", "5,6" } } },
  })
end

TestBlocks["test TC#542 같은 틱 물 칸은 합쳐 한 번 안내하고 거부 안내 규칙은 그대로다"] = function()
  local notes = {}
  blocks.note_claim(notes, 1, 10, { bx = 0, by = 0, tiles = { "5,6", "3,4" } })
  blocks.note_claim(notes, 1, 10, { bx = 1, by = 0, tiles = { "3,4", "1,2" } })
  blocks.note_claim(notes, 1, 10, { notice = OCCUPIED })
  blocks.note_claim(notes, 2, 10, NOT_REGISTERED)
  lu.assertEquals(blocks.flush_claims(notes, 11), {
    { player = 1, notice = { code = "blocked_tiles", tiles = { "1,2", "3,4", "5,6" } } },
    { player = 2, notice = { code = "block_not_registered" } },
  })
end

TestBlocks["test TC#404 대기·연료 블록 항목에는 해금 수준이 없다"] = function()
  local base = { kind = "depot", belt = { name = "transport-belt" }, inserter = "inserter",
    pole = { name = "small-electric-pole" }, splitter = "splitter" }
  lu.assertEquals(blocks.new_entry(base, { kind = "depot", target = 6 }, "player", ORIGIN, PLANNED).level, {})
end

TestBlocks["test TC#576 블록 요약은 그 세력 블록만 종류 → 상태 → 수로 센다"] = function()
  local map = {
    [1] = { [1] = { force = "player", kind = "production", state = "done" },
            [2] = { force = "player", kind = "production", state = "done" } },
    [2] = { [1] = { force = "player", kind = "mining", state = "planned" },
            [5] = { force = "enemy", kind = "mining", state = "done" } },
  }
  lu.assertEquals(blocks.summary(map, "player"), { production = { done = 2 }, mining = { planned = 1 } })
  lu.assertEquals(blocks.summary(nil, "player"), {})
end

TestBlocks["test TC#605 목표가 없으면 자원 있는 후보 블록을 모두 각 블록 용량으로 고른다"] = function()
  local generate, calls = mining_gen({ ["0,0"] = 1800, ["2,0"] = 900 })
  local picked, skipped = blocks.pick_mining({}, list({ 0, 0 }, { 1, 0 }, { 2, 0 }), nil, generate)
  lu.assertEquals(#picked, 2)
  lu.assertEquals({ picked[1].bx, picked[2].bx }, { 0, 2 })
  lu.assertEquals(skipped, 1)
  for _, c in ipairs(calls) do lu.assertNil(c.target) end
end

TestBlocks["test TC#605 목표가 없고 자원 있는 후보가 없으면 건너뛴 수와 함께 거부된다"] = function()
  local generate = mining_gen({})
  local picked, err = blocks.pick_mining({}, list({ 0, 0 }, { 1, 0 }), nil, generate)
  lu.assertNil(picked)
  lu.assertEquals(err, { code = "no_mining_capacity", skipped = 2 })
end

TestBlocks["test TC#608 빈 목표로 놓은 채굴 블록 항목의 목표는 그 블록 용량이다"] = function()
  local request = { kind = "mining", resource = "iron-ore" }
  lu.assertEquals(blocks.entry_request(request, 1800), { kind = "mining", resource = "iron-ore", target = 1800 })
  lu.assertNil(request.target)
  local fixed = { kind = "mining", resource = "iron-ore", target = 600 }
  lu.assertIs(blocks.entry_request(fixed, 1800), fixed)
end

TestBlocks["test TC#608 채굴 대상은 고른 블록의 건물 목록과 용량을 담고 항목 목표는 빈 목표일 때만 그 용량이다"] = function()
  local picked = {
    { bx = 0, by = 0, plan = { capacity = 1500, blocks = { { entities = { "a" } } } } },
    { bx = 2, by = 0, plan = { capacity = 900, blocks = { { entities = { "b" } } } } },
  }
  local targets = blocks.mining_targets(picked)
  lu.assertEquals(targets, {
    { bx = 0, by = 0, entities = { "a" }, capacity = 1500 },
    { bx = 2, by = 0, entities = { "b" }, capacity = 900 },
  })
  local empty = { kind = "mining", resource = "iron-ore" }
  lu.assertEquals(blocks.target_request(empty, targets[2]).target, 900)
  local fixed = { kind = "mining", resource = "iron-ore", target = 600 }
  lu.assertIs(blocks.target_request(fixed, targets[1]), fixed)
  local production = { kind = "production", recipe = "iron-gear-wheel", target = 60 }
  lu.assertIs(blocks.target_request(production, { bx = 0, by = 0, entities = {} }), production)
end

TestBlocks["test TC#612 블록 항목의 적재 정거장 목록은 unload 태그가 있는 정거장이다"] = function()
  local entities = {
    {
      name = "train-stop", x = 10, y = 20, w = 2, h = 2,
      tags = { station = "적재", limit = 1, unload = "하역 [item=iron-plate]" },
    },
    { name = "train-stop", x = 1, y = 2, w = 2, h = 2, tags = { station = "하역 [item=iron-ore]", limit = 1 } },
    { name = "train-stop", x = 5, y = 6, w = 2, h = 2, tags = { station = "대기", limit = 1 } },
    { name = "inserter", x = 0, y = 0, w = 1, h = 1 },
  }
  lu.assertEquals(blocks.load_stops(entities), {
    { name = "train-stop", position = { x = 11, y = 21 }, unload = "하역 [item=iron-plate]" },
  })
  lu.assertEquals(blocks.load_stops({}), {})
end
