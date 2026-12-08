local lu = require("luaunit")
local grid = require("core.grid")

TestGrid = {}

TestGrid["test TC#1 격자 설정이 표면 인덱스별로 저장되고 다른 표면은 바뀌지 않는다"] = function()
  local store = {}
  assert(grid.set(store, 1, { origin = { x = 0, y = 0 }, pitch = 100, cars = 5, car_gap = 7 }))
  assert(grid.set(store, 2, { origin = { x = 10, y = -20 }, pitch = 120, cars = 5, car_gap = 7 }))
  assert(grid.set(store, 1, { origin = { x = 2, y = 2 }, pitch = 104, cars = 5, car_gap = 7 }))
  lu.assertEquals(store[1].pitch, 104)
  lu.assertEquals(store[1].origin, { x = 2, y = 2 })
  lu.assertEquals(store[2].pitch, 120)
  lu.assertEquals(store[2].origin, { x = 10, y = -20 })
end

TestGrid["test TC#2 2칸 단위가 아니거나 최소 피치보다 작은 피치는 거부되고 최소 피치 100 은 받아들여진다"] = function()
  lu.assertEquals(grid.min_pitch(5, 7), 100)
  local store = {}
  local ok, err = grid.set(store, 1, { origin = { x = 0, y = 0 }, pitch = 101, cars = 5, car_gap = 7 })
  lu.assertNil(ok)
  lu.assertEquals(err.code, "invalid_pitch")
  lu.assertEquals(err.min, 100)
  ok, err = grid.set(store, 1, { origin = { x = 0, y = 0 }, pitch = 98, cars = 5, car_gap = 7 })
  lu.assertNil(ok)
  lu.assertEquals(err.code, "invalid_pitch")
  ok, err = grid.set(store, 1, { origin = { x = 1, y = 0 }, pitch = 100, cars = 5, car_gap = 7 })
  lu.assertNil(ok)
  lu.assertEquals(err.code, "invalid_origin")
  lu.assertNil(store[1])
  lu.assertTrue(grid.set(store, 1, { origin = { x = 0, y = 0 }, pitch = 100, cars = 5, car_gap = 7 }))
end

TestGrid["test TC#1 블록 좌표는 원점과 피치로 내림 계산한다"] = function()
  local cfg = { origin = { x = 10, y = 10 }, pitch = 100 }
  lu.assertEquals({ grid.block_of(cfg, 10, 10) }, { 0, 0 })
  lu.assertEquals({ grid.block_of(cfg, 109.5, 9.5) }, { 0, -1 })
end

TestGrid["test TC#3 계획·실제 건물 대조로 빈 블록 → 계획 → 건설 중 → 완료가 되고 완료 뒤 철거하면 건설 중이 된다"] = function()
  local planned = {
    { name = "assembling-machine-2", x = 0, y = 0, w = 3, h = 3 },
    { name = "inserter", x = 1, y = 3, w = 1, h = 1 },
  }
  local o = { x = 10, y = 20 }
  local built = {}
  local function is_built(name, pos) return built[name .. "@" .. pos.x .. "," .. pos.y] == true end
  lu.assertEquals(grid.block_state({}, o, is_built), "empty")
  lu.assertEquals({ grid.block_state(planned, o, is_built) }, { "planned", 0 })
  built["inserter@11.5,23.5"] = true
  lu.assertEquals({ grid.block_state(planned, o, is_built) }, { "building", 1 })
  built["assembling-machine-2@11.5,21.5"] = true
  lu.assertEquals({ grid.block_state(planned, o, is_built) }, { "done", 2 })
  built["inserter@11.5,23.5"] = nil
  lu.assertEquals(grid.block_state(planned, o, is_built), "building")
  lu.assertEquals(grid.state_of(0, 0), "empty")
  lu.assertEquals(grid.state_of(2, 0), "planned")
  lu.assertEquals(grid.state_of(2, 1), "building")
  lu.assertEquals(grid.state_of(2, 2), "done")
end

TestGrid["test TC#3 계획 밖 건물과 이름이 다른 건물은 지어진 것으로 세지 않는다"] = function()
  local planned = { { name = "assembling-machine-2", x = 0, y = 0, w = 3, h = 3 } }
  local function is_built(name, pos)
    return name == "assembling-machine-3" and pos.x == 1.5 and pos.y == 1.5
  end
  lu.assertEquals(grid.block_state(planned, { x = 0, y = 0 }, is_built), "planned")
end

local CFG = { origin = { x = 0, y = 0 }, pitch = 100, cars = 5, car_gap = 7 }

TestGrid["test TC#58 선택 영역 왼쪽 위를 축마다 2칸 단위로 내린 값이 원점이다"] = function()
  local function area(x, y) return { left_top = { x = x, y = y }, right_bottom = { x = 9, y = 9 } } end
  lu.assertEquals(grid.origin_from_area(area(-3.4, 5.9)), { x = -4, y = 4 })
  lu.assertEquals(grid.origin_from_area(area(6, -2)), { x = 6, y = -2 })
  lu.assertEquals(grid.origin_from_area(area(7.99, -0.01)), { x = 6, y = -2 })
end

TestGrid["test TC#60 격자선은 원점 기준 블록 -16 ~ 16 범위의 세로·가로선 34개씩이다"] = function()
  local cfg = { origin = { x = 10, y = -20 }, pitch = 100 }
  local lines = grid.lines(cfg)
  local vertical, horizontal = {}, {}
  for _, l in ipairs(lines) do
    if l.from.x == l.to.x then
      vertical[#vertical + 1] = l
      lu.assertEquals(l.from.y, -20 - 1600)
      lu.assertEquals(l.to.y, -20 + 1700)
    else
      horizontal[#horizontal + 1] = l
      lu.assertEquals(l.from.y, l.to.y)
      lu.assertEquals(l.from.x, 10 - 1600)
      lu.assertEquals(l.to.x, 10 + 1700)
    end
  end
  lu.assertEquals(#vertical, 34)
  lu.assertEquals(#horizontal, 34)
  lu.assertEquals(vertical[1].from.x, 10 - 1600)
  lu.assertEquals(vertical[34].from.x, 10 + 1700)
end

TestGrid["test TC#62 선택 영역에 걸친 블록 목록이 (by, bx) 순으로 나온다"] = function()
  local list = grid.blocks_in_area(CFG, { left_top = { x = 150, y = -50 }, right_bottom = { x = 250, y = 50 } })
  lu.assertEquals(list, { { bx = 1, by = -1 }, { bx = 2, by = -1 }, { bx = 1, by = 0 }, { bx = 2, by = 0 } })
end

TestGrid["test TC#62 블록 경계에 딱 맞춘 영역은 이웃 블록을 넣지 않는다"] = function()
  local list = grid.blocks_in_area(CFG, { left_top = { x = 100, y = 0 }, right_bottom = { x = 200, y = 100 } })
  lu.assertEquals(list, { { bx = 1, by = 0 } })
end

TestGrid["test TC#62 블록 경계 위의 너비 0 영역은 빈 목록이다"] = function()
  local list = grid.blocks_in_area(CFG, { left_top = { x = 100, y = 50 }, right_bottom = { x = 100, y = 50 } })
  lu.assertEquals(list, {})
  list = grid.blocks_in_area(CFG, { left_top = { x = 150, y = 50 }, right_bottom = { x = 150, y = 50 } })
  lu.assertEquals(list, { { bx = 1, by = 0 } })
end

TestGrid["test TC#69 블록 항목이 있는 표면의 격자 재저장은 설정을 바꾸지 않고 거부된다"] = function()
  local store = {}
  assert(grid.set(store, 1, CFG, {}))
  local blocks = { [0] = { [0] = { kind = "production" } } }
  local ok, err = grid.set(store, 1, { origin = { x = 2, y = 2 }, pitch = 100, cars = 5, car_gap = 7 }, blocks)
  lu.assertNil(ok)
  lu.assertEquals(err.code, "blocks_exist")
  lu.assertEquals(store[1].origin, { x = 0, y = 0 })
end

TestGrid["test TC#69 블록 항목이 없으면 격자 재저장이 된다"] = function()
  local store = {}
  assert(grid.set(store, 1, CFG, {}))
  assert(grid.set(store, 1, { origin = { x = 2, y = 2 }, pitch = 100, cars = 5, car_gap = 7 }, { [0] = {} }))
  lu.assertEquals(store[1].origin, { x = 2, y = 2 })
end

TestGrid["test TC#63 배치 블록의 내부 원점은 철도 띠 다음 칸이다"] = function()
  lu.assertEquals(grid.interior_origin({ origin = { x = 10, y = -20 }, pitch = 100 }, 2, -1), { x = 220, y = -110 })
end

TestGrid["test TC#69 진행 중 작업이 있으면 블록 항목 유무와 관계없이 격자 재저장이 작업 중으로 거부된다"] = function()
  local store = {}
  assert(grid.set(store, 1, CFG, {}))
  local moved = { origin = { x = 2, y = 2 }, pitch = 100, cars = 5, car_gap = 7 }
  local ok, err = grid.set(store, 1, moved, {}, true)
  lu.assertNil(ok)
  lu.assertEquals(err.code, "job_running")
  ok, err = grid.set(store, 1, moved, { [0] = { [0] = { kind = "production" } } }, true)
  lu.assertNil(ok)
  lu.assertEquals(err.code, "job_running")
  lu.assertEquals(store[1].origin, { x = 0, y = 0 })
end

TestGrid["test TC#165 블록 조회 영역은 블록 안과 위·아래·서쪽·동쪽 철도 띠를 덮고, 블록 건물은 모두 그 안에 있다"] = function()
  local cfg = { origin = { x = 0, y = 0 }, pitch = 100 }
  local area, o = grid.block_area(cfg, 1, 2)
  lu.assertEquals(o, { x = 110, y = 210 })
  lu.assertEquals(area, { left_top = { x = 100, y = 200 }, right_bottom = { x = 210, y = 310 } })
  local block = require("core.block")
  local F = dofile("test/fixtures.lua")
  local input = F.production({ target = 2000, recipe = {
    name = "electronic-circuit", energy = 0.5,
    ingredients = {
      { type = "item", name = "iron-plate", amount = 1 }, { type = "item", name = "copper-cable", amount = 3 },
    },
    results = { { type = "item", name = "electronic-circuit", amount = 1 } },
  } })
  local blocks = {
    input, F.production(), F.fluid({ recipe = F.explosives() }), F.fluid({ recipe = F.sulfuric_acid() }),
  }
  for _, one in ipairs(blocks) do
    for _, e in ipairs(assert(block.generate(one)).blocks[1].entities) do
      local x1, y1 = o.x + e.x, o.y + e.y
      local inside = x1 >= area.left_top.x and y1 >= area.left_top.y
        and x1 + e.w <= area.right_bottom.x and y1 + e.h <= area.right_bottom.y
      lu.assertTrue(inside, e.name .. " at " .. e.x .. "," .. e.y)
    end
  end
end

TestGrid["test TC#437 블록 영역 상자 목록을 모두 덮는 상자 하나를 내고 목록이 비면 없다"] = function()
  local a = { left_top = { x = 0, y = -10 }, right_bottom = { x = 100, y = 90 } }
  local b = { left_top = { x = 200, y = 0 }, right_bottom = { x = 300, y = 100 } }
  lu.assertEquals(grid.cover({ a, b }), { left_top = { x = 0, y = -10 }, right_bottom = { x = 300, y = 100 } })
  lu.assertEquals(grid.cover({ b }), b)
  lu.assertNil(grid.cover({}))
end

TestGrid["test TC#439 격자 바뀜은 저장된 격자가 없거나 원점·피치가 다를 때만 참이다"] = function()
  local old = { origin = { x = 0, y = 0 }, pitch = 100, cars = 5, car_gap = 7 }
  lu.assertTrue(grid.changed(nil, old))
  lu.assertFalse(grid.changed(old, { origin = { x = 0, y = 0 }, pitch = 100, cars = 4, car_gap = 7 }))
  lu.assertTrue(grid.changed(old, { origin = { x = 2, y = 0 }, pitch = 100 }))
  lu.assertTrue(grid.changed(old, { origin = { x = 0, y = 2 }, pitch = 100 }))
  lu.assertTrue(grid.changed(old, { origin = { x = 0, y = 0 }, pitch = 110 }))
end

TestGrid["test TC#440 영역이 걸치는 청크 좌표를 모두 내고 오른쪽·아래 경계는 열린 구간이다"] = function()
  local area = { left_top = { x = -10, y = -300 }, right_bottom = { x = 64, y = -224 } }
  lu.assertEquals(grid.chunks(area), {
    { x = -1, y = -10 }, { x = 0, y = -10 }, { x = 1, y = -10 },
    { x = -1, y = -9 }, { x = 0, y = -9 }, { x = 1, y = -9 },
    { x = -1, y = -8 }, { x = 0, y = -8 }, { x = 1, y = -8 },
  })
  lu.assertEquals(grid.chunks({ left_top = { x = 0, y = 0 }, right_bottom = { x = 1, y = 1 } }), { { x = 0, y = 0 } })
end
