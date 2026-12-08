local lu = require("luaunit")
local materials = require("core.materials")

TestMaterials = {}

TestMaterials["test TC#15 재료 목록의 부족량은 max(필요량 − 보유량, 0) 이다"] = function()
  local rows = materials.shortage(
    { inserter = 10, ["assembling-machine-2"] = 3, ["transport-belt"] = 50 },
    { inserter = 4, ["transport-belt"] = 80 })
  lu.assertEquals(rows, {
    { name = "assembling-machine-2", required = 3, have = 0, short = 3 },
    { name = "inserter", required = 10, have = 4, short = 6 },
    { name = "transport-belt", required = 50, have = 80, short = 0 },
  })
end

TestMaterials["test TC#87 유령 건물 수를 놓는 아이템과 그 수로 바꾸고 놓는 아이템이 없는 건물은 뺀다"] = function()
  local place = {
    ["straight-rail"] = { name = "rail", count = 1 },
    ["assembling-machine-2"] = { name = "assembling-machine-2", count = 1 },
    ["half-rail"] = { name = "rail", count = 2 },
  }
  local counts = { ["straight-rail"] = 3, ["half-rail"] = 2, ["assembling-machine-2"] = 4, ["no-item"] = 5 }
  lu.assertEquals(materials.items(counts, place), { rail = 7, ["assembling-machine-2"] = 4 })
end

TestMaterials["test TC#90 블록 계획 건물 이름을 중복 없이 이름 순으로 낸다"] = function()
  local list = {
    { name = "transport-belt" }, { name = "inserter" }, { name = "transport-belt" }, { name = "assembling-machine-2" },
  }
  lu.assertEquals(materials.planned_names(list), { "assembling-machine-2", "inserter", "transport-belt" })
end

TestMaterials["test TC#90 띠 건물(분기 선로·신호)은 계획 이름에서 빠진다"] = function()
  local list = {
    { name = "straight-rail" }, { name = "curved-rail-a", band = true }, { name = "rail-signal", band = true },
    { name = "inserter" },
  }
  lu.assertEquals(materials.planned_names(list), { "inserter", "straight-rail" })
end

TestMaterials["test TC#91 재료 세기는 한 번에 정한 블록 수만 세어 합치고 다 세면 끝을 알린다"] = function()
  local job = materials.new_count({ { bx = 0, by = 0 }, { bx = 1, by = 0 }, { bx = 2, by = 0 } })
  local seen = {}
  local function count_block(cell)
    seen[#seen + 1] = cell.bx
    return { inserter = 2, ["transport-belt"] = cell.bx }
  end
  lu.assertFalse(materials.step_count(job, 2, count_block))
  lu.assertEquals(seen, { 0, 1 })
  lu.assertTrue(materials.step_count(job, 2, count_block))
  lu.assertEquals(seen, { 0, 1, 2 })
  lu.assertEquals(job.counts, { inserter = 6, ["transport-belt"] = 3 })
  lu.assertTrue(materials.step_count(materials.new_count({}), 2, count_block))
end

TestMaterials["test TC#436 블록을 다 센 뒤 철도 이름을 정한 수만 세고 철도 이름은 블록 세기 수를 대신한다"] = function()
  local job = materials.new_count({ { bx = 0, by = 0 } }, { "rail-signal", "straight-rail", "curved-rail-a" })
  local function count_block()
    return { ["straight-rail"] = 5, inserter = 2 }
  end
  local seen = {}
  local function count_rail(name)
    seen[#seen + 1] = name
    return name == "straight-rail" and 7 or 0
  end
  lu.assertFalse(materials.step_count(job, 2, count_block, 2, count_rail))
  lu.assertEquals(seen, {})
  lu.assertEquals(job.counts, { ["straight-rail"] = 5, inserter = 2 })
  lu.assertFalse(materials.step_count(job, 2, count_block, 2, count_rail))
  lu.assertEquals(seen, { "rail-signal", "straight-rail" })
  lu.assertTrue(materials.step_count(job, 2, count_block, 2, count_rail))
  lu.assertEquals(seen, { "rail-signal", "straight-rail", "curved-rail-a" })
  lu.assertEquals(job.counts, { ["straight-rail"] = 7, inserter = 2 })
  lu.assertTrue(materials.step_count(materials.new_count({}, {}), 2, count_block, 2, count_rail))
end

TestMaterials["test TC#357 모듈 필요량은 모듈이 있는 건물 이름마다 모듈과 칸 수이고 모듈은 그 아이템 하나씩 센다"] = function()
  local list = {
    { name = "beacon", modules = { name = "speed-module-3", count = 2 } },
    { name = "beacon", modules = { name = "speed-module-3", count = 2 } },
    { name = "inserter" },
  }
  lu.assertEquals(materials.module_needs(list), { beacon = { name = "speed-module-3", count = 2 } })
  local place = { beacon = { name = "beacon", count = 1 } }
  local counts = { beacon = 3, ["speed-module-3"] = 6, ["no-item"] = 1 }
  lu.assertEquals(materials.items(counts, place, { ["speed-module-3"] = true }), { beacon = 3, ["speed-module-3"] = 6 })
end
