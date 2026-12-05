local lu = require("luaunit")
local unlock = require("core.unlock")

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
    state = "done", origin = { x = 100, y = 10 }, total = 3, built = 3,
    entities = {
      { name = "assembling-machine-2", x = 0, y = 0, w = 3, h = 3 },
      { name = "assembling-machine-2", x = 3, y = 0, w = 3, h = 3 },
      { name = "inserter", x = 1, y = 3, w = 1, h = 1 },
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

local function world(built)
  return function(name, pos) return built[name .. "@" .. pos.x .. "," .. pos.y] == true end
end

TestUnlock["test TC#17 승인하면 블록 항목의 계획 이름과 해금 수준이 바뀌고 다시 세어 다 바뀐 블록이 완료가 된다"] = function()
  local rec = block_record()
  local enabled = { ["assembling-machine-2"] = true, ["assembling-machine-3"] = true }
  local built = {
    ["assembling-machine-3@101.5,11.5"] = true,
    ["assembling-machine-2@104.5,11.5"] = true,
    ["inserter@101.5,13.5"] = true,
  }
  local marks = unlock.approve(rec, unlock.upgrade_candidates(rec, tiers, enabled), world(built))
  lu.assertEquals(#marks, 2)
  lu.assertEquals(marks[1], {
    position = { x = 1.5, y = 1.5 }, from = "assembling-machine-2", to = "assembling-machine-3",
  })
  lu.assertEquals(rec.level.machine, "assembling-machine-3")
  lu.assertEquals(rec.state, "building")
  lu.assertEquals(rec.built, 2)
  local again = block_record()
  built["assembling-machine-2@104.5,11.5"] = nil
  built["assembling-machine-3@104.5,11.5"] = true
  unlock.approve(again, unlock.upgrade_candidates(again, tiers, enabled), world(built))
  lu.assertEquals(again.state, "done")
  lu.assertEquals(again.built, 3)
end

TestUnlock["test TC#17 승인은 그 블록 몫의 계획 목록을 복사해 바꾸고 위치 색인을 지운다"] = function()
  local rec, other = block_record(), block_record()
  other.entities = rec.entities
  rec.index = { stale = true }
  local enabled = { ["assembling-machine-2"] = true, ["assembling-machine-3"] = true }
  unlock.approve(rec, unlock.upgrade_candidates(rec, tiers, enabled), world({}))
  lu.assertNil(rec.index)
  lu.assertEquals(rec.entities[1].name, "assembling-machine-3")
  lu.assertEquals(other.entities[1].name, "assembling-machine-2")
end

local poles = {
  { name = "substation", size = 2, supply = 9 },
  { name = "medium-electric-pole", size = 1, supply = 3.5 },
  { name = "big-electric-pole", size = 2, supply = 2 },
  { name = "small-electric-pole", size = 1, supply = 2.5 },
}

TestUnlock["test TC#51 전주는 목록 순서와 무관하게 해금된 1×1 전주 중 공급 범위가 가장 큰 것이다"] = function()
  local all = {
    ["small-electric-pole"] = true, ["medium-electric-pole"] = true, ["big-electric-pole"] = true, substation = true,
  }
  lu.assertEquals(unlock.best_pole(poles, all).name, "medium-electric-pole")
  lu.assertEquals(unlock.best_pole(poles, { ["small-electric-pole"] = true, substation = true }).name,
    "small-electric-pole")
  lu.assertNil(unlock.best_pole(poles, { substation = true }))
end

TestUnlock["test TC#17 전주 업그레이드 후보는 1×1 전주끼리만 비교한다"] = function()
  local rec = {
    level = { pole = "small-electric-pole" },
    machines = 1,
    rates = {},
    planned = {},
  }
  local function fits(role, name) return role ~= "pole" or (sizes[name] or 1) == 1 end
  local enabled = { ["small-electric-pole"] = true, ["big-electric-pole"] = true, substation = true }
  lu.assertEquals(unlock.upgrade_candidates(rec, tiers, enabled, fits), {})
  enabled["medium-electric-pole"] = true
  local c = unlock.upgrade_candidates(rec, tiers, enabled, fits)
  lu.assertEquals(#c, 1)
  lu.assertEquals(c[1].to, "medium-electric-pole")
end
