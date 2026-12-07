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

local function proto(name, kind, group, size, score)
  return { name = name, type = kind, group = group, w = size, h = size, score = score }
end

local CANDIDATES = {
  proto("assembling-machine-3", "assembling-machine", "assembling-machine", 3, 1.25),
  proto("chem-lookalike", "furnace", "assembling-machine", 3, 5),
  proto("electromagnetic-plant", "assembling-machine", "electromagnetic-plant", 4, 2),
  proto("assembling-machine-1", "assembling-machine", "assembling-machine", 3, 0.5),
  proto("big-assembler", "assembling-machine", "assembling-machine", 5, 3),
  proto("assembling-machine-2", "assembling-machine", "assembling-machine", 3, 0.75),
  proto("lone-machine", "assembling-machine", nil, 3, 9),
}

TestUnlock["test TC#81 등급 목록은 type·그룹·칸 크기가 같은 건물만 성능 값 오름차순으로 담는다"] = function()
  lu.assertEquals(unlock.tier(CANDIDATES, "assembling-machine-2"),
    { "assembling-machine-1", "assembling-machine-2", "assembling-machine-3" })
end

TestUnlock["test TC#81 성능 값이 현재 건물과 같은 다른 건물은 빼고 같은 값끼리는 이름이 앞선 것을 높은 등급으로 둔다"] = function()
  local list = {
    { name = "bulk-inserter", type = "inserter", group = "inserter", w = 1, h = 1, score = 0.04 },
    { name = "stack-inserter", type = "inserter", group = "inserter", w = 1, h = 1, score = 0.04 },
    { name = "fast-inserter", type = "inserter", group = "inserter", w = 1, h = 1, score = 0.04 },
    { name = "inserter", type = "inserter", group = "inserter", w = 1, h = 1, score = 0.014 },
    { name = "zz-inserter", type = "inserter", group = "inserter", w = 1, h = 1, score = 0.08 },
    { name = "aa-inserter", type = "inserter", group = "inserter", w = 1, h = 1, score = 0.08 },
  }
  lu.assertEquals(unlock.tier(list, "bulk-inserter"), { "inserter", "bulk-inserter", "zz-inserter", "aa-inserter" })
end

TestUnlock["test TC#86 승인은 후보가 없으면 no_upgrade, 진행 중 작업 블록이면 job_running 으로 거부한다"] = function()
  lu.assertEquals(unlock.refusal({}, false), { code = "no_upgrade" })
  lu.assertEquals(unlock.refusal({}, true), { code = "no_upgrade" })
  lu.assertEquals(unlock.refusal({ { role = "machine" } }, true), { code = "job_running" })
  lu.assertNil(unlock.refusal({ { role = "machine" } }, false))
end

TestUnlock["test TC#81 그룹이 없는 현재 건물은 자기 하나만 담는다"] = function()
  lu.assertEquals(unlock.tier(CANDIDATES, "lone-machine"), { "lone-machine" })
end

TestUnlock["test TC#82 연구가 해금한 건물이 후보 상위 건물인 블록만 센다"] = function()
  local rows = {
    { bx = 0, by = 0, candidates = { { role = "machine", to = "assembling-machine-3" } } },
    { bx = 1, by = 0, candidates = { { role = "belt", to = "fast-transport-belt" } } },
    { bx = 2, by = 0, candidates = {
      { role = "belt", to = "fast-transport-belt" }, { role = "machine", to = "assembling-machine-3" },
    } },
  }
  lu.assertEquals(unlock.newly_upgradable(rows, { ["assembling-machine-3"] = true }), 2)
  lu.assertEquals(unlock.newly_upgradable(rows, { ["bulk-inserter"] = true }), 0)
end

TestUnlock["test TC#83 업그레이드 목록은 플레이어 세력의 후보 있는 블록만 좌표 순으로 담는다"] = function()
  local map = {
    [2] = { [0] = { force = "player", id = "a" }, [1] = { force = "player", id = "b" } },
    [0] = { [1] = { force = "player", id = "c" }, [0] = { force = "enemy", id = "d" } },
    [1] = { [0] = { force = "player", id = "e" } },
  }
  local has = { a = true, b = true, c = true, d = true }
  local function candidates_of(entry)
    return has[entry.id] and { { role = "machine", to = "x" } } or {}
  end
  local rows = unlock.rows(map, "player", candidates_of)
  local got = {}
  for i, r in ipairs(rows) do got[i] = r.bx .. "," .. r.by end
  lu.assertEquals(got, { "2,0", "0,1", "2,1" })
  lu.assertEquals(rows[1].candidates, { { role = "machine", to = "x" } })
end

TestUnlock["test TC#153 등급 목록 캐시 키는 해금 수준의 모든 역할과 이름을 담아 분배기 유무가 다른 블록을 가른다"] = function()
  local base = { machine = "assembling-machine-3", belt = "express-transport-belt", inserter = "bulk-inserter",
    pole = "medium-electric-pole" }
  local with = { splitter = "express-splitter" }
  for k, v in pairs(base) do with[k] = v end
  lu.assertNotEquals(unlock.level_key("production:x", base), unlock.level_key("production:x", with))
  lu.assertEquals(unlock.level_key("production:x", with), unlock.level_key("production:x", with))
  lu.assertNotEquals(unlock.level_key("production:x", base), unlock.level_key("production:y", base))
end

TestUnlock["test TC#158 해금 판정은 해금된 제작 레시피만 센다"] = function()
  lu.assertTrue(unlock.crafts({ enabled = true, categories = { "crafting" } }))
  lu.assertFalse(unlock.crafts({ enabled = false, categories = { "crafting" } }))
  lu.assertFalse(unlock.crafts({ enabled = true, categories = { "recycling" } }))
  lu.assertFalse(unlock.crafts({ enabled = true, categories = { "crafting", "recycling" } }))
  lu.assertFalse(unlock.crafts({ enabled = true, categories = { "crafting" }, hidden = true }))
  lu.assertFalse(unlock.crafts({ enabled = true, categories = { "parameters" }, parameter = true }))
end

TestUnlock["test TC#180 업그레이드 승인 표시는 계획 건물의 지하 벨트 입구·출구 종류를 담는다"] = function()
  local rec = {
    level = { underground = "underground-belt" }, rates = {}, machines = 0, origin = { x = 0, y = 0 },
    entities = {
      { name = "underground-belt", x = 0, y = 0, w = 1, h = 1, direction = "east", type = "input" },
      { name = "underground-belt", x = 3, y = 0, w = 1, h = 1, direction = "east", type = "output" },
    },
  }
  local candidates = { { role = "underground", from = "underground-belt", to = "fast-underground-belt" } }
  local marks = unlock.approve(rec, candidates, function() return false end)
  lu.assertEquals({ marks[1].type, marks[2].type }, { "input", "output" })
end
