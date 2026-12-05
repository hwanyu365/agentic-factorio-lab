local lu = require("luaunit")
local grid = require("core.grid")

TestGrid = {}

TestGrid["test TC#1 격자 설정이 표면 인덱스별로 저장되고 다른 표면은 바뀌지 않는다"] = function()
  local store = {}
  assert(grid.set(store, 1, { origin = { x = 0, y = 0 }, pitch = 100, cars = 5, car_gap = 7 }))
  assert(grid.set(store, 2, { origin = { x = 10, y = -20 }, pitch = 120, cars = 5, car_gap = 7 }))
  assert(grid.set(store, 1, { origin = { x = 2, y = 2 }, pitch = 96, cars = 5, car_gap = 7 }))
  lu.assertEquals(store[1].pitch, 96)
  lu.assertEquals(store[1].origin, { x = 2, y = 2 })
  lu.assertEquals(store[2].pitch, 120)
  lu.assertEquals(store[2].origin, { x = 10, y = -20 })
end

TestGrid["test TC#2 2칸 단위가 아니거나 최소 피치보다 작은 피치는 거부되고 최소 피치 90 은 받아들여진다"] = function()
  lu.assertEquals(grid.min_pitch(5, 7), 90)
  local store = {}
  local ok, err = grid.set(store, 1, { origin = { x = 0, y = 0 }, pitch = 101, cars = 5, car_gap = 7 })
  lu.assertNil(ok)
  lu.assertEquals(err.code, "invalid_pitch")
  lu.assertEquals(err.min, 90)
  ok, err = grid.set(store, 1, { origin = { x = 0, y = 0 }, pitch = 88, cars = 5, car_gap = 7 })
  lu.assertNil(ok)
  lu.assertEquals(err.code, "invalid_pitch")
  ok, err = grid.set(store, 1, { origin = { x = 1, y = 0 }, pitch = 100, cars = 5, car_gap = 7 })
  lu.assertNil(ok)
  lu.assertEquals(err.code, "invalid_origin")
  lu.assertNil(store[1])
  lu.assertTrue(grid.set(store, 1, { origin = { x = 0, y = 0 }, pitch = 90, cars = 5, car_gap = 7 }))
end

TestGrid["test TC#1 블록 좌표는 원점과 피치로 내림 계산한다"] = function()
  local cfg = { origin = { x = 10, y = 10 }, pitch = 100 }
  lu.assertEquals({ grid.block_of(cfg, 10, 10) }, { 0, 0 })
  lu.assertEquals({ grid.block_of(cfg, 109.5, 9.5) }, { 0, -1 })
end

TestGrid["test TC#3 계획·실제 건물 대조로 빈 블록 → 계획 → 건설 중 → 완료가 되고 완료 뒤 철거하면 건설 중이 된다"] = function()
  local planned = {
    { name = "assembling-machine-2", position = { x = 1.5, y = 1.5 } },
    { name = "inserter", position = { x = 1.5, y = 3.5 } },
  }
  local built = {}
  local function is_built(name, pos) return built[name .. "@" .. pos.x .. "," .. pos.y] == true end
  lu.assertEquals(grid.block_state({}, is_built), "empty")
  lu.assertEquals(grid.block_state(planned, is_built), "planned")
  built["inserter@1.5,3.5"] = true
  lu.assertEquals(grid.block_state(planned, is_built), "building")
  built["assembling-machine-2@1.5,1.5"] = true
  lu.assertEquals(grid.block_state(planned, is_built), "done")
  built["inserter@1.5,3.5"] = nil
  lu.assertEquals(grid.block_state(planned, is_built), "building")
end

TestGrid["test TC#3 계획 밖 건물과 이름이 다른 건물은 지어진 것으로 세지 않는다"] = function()
  local planned = { { name = "assembling-machine-2", position = { x = 1.5, y = 1.5 } } }
  local function is_built(name, pos)
    return name == "assembling-machine-3" and pos.x == 1.5 and pos.y == 1.5
  end
  lu.assertEquals(grid.block_state(planned, is_built), "planned")
end
