local lu = require("luaunit")
local unlock = require("core.unlock")
local grid = require("core.grid")

TestUnlock = {}

local tiers = {
  machine = { "assembling-machine-1", "assembling-machine-2", "assembling-machine-3" },
  pole = { "small-electric-pole", "medium-electric-pole", "big-electric-pole", "substation" },
}
local sizes = { ["big-electric-pole"] = 2, substation = 2 }

TestUnlock["test TC#8 해금된 것 중 가장 높은 등급만 고르고 해금되지 않은 건물은 쓰지 않는다"] = function()
  local enabled = { ["assembling-machine-1"] = true, ["assembling-machine-2"] = true }
  lu.assertEquals(unlock.best(tiers.machine, enabled), "assembling-machine-2")
  lu.assertNil(unlock.best(tiers.machine, {}))
end

TestUnlock["test TC#51 전주는 해금된 1×1 전주 중 가장 높은 등급이다"] = function()
  local enabled = {
    ["small-electric-pole"] = true, ["medium-electric-pole"] = true, ["big-electric-pole"] = true, substation = true,
  }
  local function one_by_one(name) return (sizes[name] or 1) == 1 end
  lu.assertEquals(unlock.best(tiers.pole, enabled, one_by_one), "medium-electric-pole")
end

local function block_record()
  return {
    level = { machine = "assembling-machine-2" },
    machines = 4,
    rates = { ["assembling-machine-2"] = 90, ["assembling-machine-3"] = 150 },
    planned = {
      { role = "machine", name = "assembling-machine-2", position = { x = 1.5, y = 1.5 } },
      { role = "machine", name = "assembling-machine-2", position = { x = 4.5, y = 1.5 } },
      { role = "inserter", name = "inserter", position = { x = 1.5, y = 3.5 } },
    },
  }
end

TestUnlock["test TC#17 상위 건물 해금 시 후보와 바뀌는 생산량이 나오고 승인 전 표시 대상은 비어 있다"] = function()
  local rec = block_record()
  local enabled = { ["assembling-machine-2"] = true, ["assembling-machine-3"] = true }
  local candidates = unlock.upgrade_candidates(rec, tiers, enabled)
  lu.assertEquals(candidates, {
    {
      role = "machine", from = "assembling-machine-2", to = "assembling-machine-3",
      rate_before = 360, rate_after = 600,
    },
  })
  lu.assertEquals(unlock.marks(rec), {})
  lu.assertEquals(unlock.upgrade_candidates(rec, tiers, { ["assembling-machine-2"] = true }), {})
end

TestUnlock["test TC#17 승인하면 계획 이름이 바뀌어 상위 건물로 다 바뀐 블록이 완료가 된다"] = function()
  local rec = block_record()
  local enabled = { ["assembling-machine-2"] = true, ["assembling-machine-3"] = true }
  local marks = unlock.approve(rec, unlock.upgrade_candidates(rec, tiers, enabled))
  lu.assertEquals(#marks, 2)
  lu.assertEquals(marks[1], {
    position = { x = 1.5, y = 1.5 }, from = "assembling-machine-2", to = "assembling-machine-3",
  })
  lu.assertEquals(rec.level.machine, "assembling-machine-3")
  local built = {
    ["assembling-machine-3@1.5,1.5"] = true,
    ["assembling-machine-2@4.5,1.5"] = true,
    ["inserter@1.5,3.5"] = true,
  }
  local function is_built(name, pos) return built[name .. "@" .. pos.x .. "," .. pos.y] == true end
  lu.assertEquals(grid.block_state(rec.planned, is_built), "building")
  built["assembling-machine-2@4.5,1.5"] = nil
  built["assembling-machine-3@4.5,1.5"] = true
  lu.assertEquals(grid.block_state(rec.planned, is_built), "done")
end
