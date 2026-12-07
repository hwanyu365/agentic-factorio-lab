local lu = require("luaunit")
local consult = require("core.consult")

local PROGRESS = {
  index = 1, stage = "start", count = 8, complete = false,
  goals = {
    { kind = "tech", name = "steam-power", done = true },
    { kind = "item", name = "iron-plate", target = 30, current = 12.7, done = false },
  },
}

local function args(over)
  local a = {
    tick = 5000, progress = PROGRESS, force = "player", has_grid = false,
    researched = { automation = true, ["steam-power"] = true, electronics = true },
    produced = {}, blocks = nil,
  }
  for k, v in pairs(over or {}) do a[k] = v end
  return a
end

TestConsult = {}

TestConsult["test TC#277 스냅샷이 있으면 since, 그 뒤 연구만 이름순, 되돌린 연구, 수·현재 연구를 싣는다"] = function()
  local data = consult.build(args({
    snapshot = { tick = 1200, techs = { ["steam-power"] = true, railway = true } }, current = "logistics",
  }))
  lu.assertEquals(data.schema, "afl.consult/1")
  lu.assertEquals(data.tick, 5000)
  lu.assertEquals(data.since, 1200)
  lu.assertEquals(data.research, {
    new = { "automation", "electronics" }, new_total = 2, reverted = { "railway" }, count = 3, current = "logistics",
  })
end

TestConsult["test TC#278 첫 상담은 since 없이 연구 전체를 싣고 스냅샷을 지금으로 바꾼다"] = function()
  local data, snap = consult.build(args())
  lu.assertNil(data.since)
  lu.assertEquals(data.research.new, { "automation", "electronics", "steam-power" })
  lu.assertNil(data.research.current)
  lu.assertEquals(snap, { tick = 5000, techs = { automation = true, ["steam-power"] = true, electronics = true } })
  local again = consult.build(args({ snapshot = snap, tick = 6000 }))
  lu.assertEquals(again.since, 5000)
  lu.assertEquals(again.research.new, {})
  local none = consult.build(args({ researched = {} }))
  lu.assertEquals(none.research, { new = {}, new_total = 0, reverted = {}, count = 0 })
end

TestConsult["test TC#285 새 연구·되돌린 연구는 이름순 앞 60개만 싣고 new_total 은 전체 수다"] = function()
  local researched, old = {}, {}
  for i = 1, 75 do researched[string.format("t%03d", i)] = true end
  for i = 1, 70 do old[string.format("r%03d", i)] = true end
  local data = consult.build(args({ researched = researched, snapshot = { tick = 1, techs = old } }))
  lu.assertEquals(#data.research.new, 60)
  lu.assertEquals(data.research.new[1], "t001")
  lu.assertEquals(data.research.new[60], "t060")
  lu.assertEquals(data.research.new_total, 75)
  lu.assertEquals(#data.research.reverted, 60)
  lu.assertEquals(data.research.reverted[60], "r060")
  lu.assertEquals(data.research.count, 75)
end

TestConsult["test TC#279 생산은 내림 값 1 이상만 많은 순(같으면 이름순) 20개까지다"] = function()
  local produced = { tiny = 0.9, ["b-tie"] = 50.5, ["a-tie"] = 50.2 }
  for i = 1, 25 do produced["item-" .. string.format("%02d", i)] = i end
  local data = consult.build(args({ produced = produced }))
  lu.assertEquals(#data.production, 20)
  lu.assertEquals(data.production[1], { name = "a-tie", per_minute = 50 })
  lu.assertEquals(data.production[2], { name = "b-tie", per_minute = 50 })
  lu.assertEquals(data.production[3], { name = "item-25", per_minute = 25 })
  lu.assertEquals(data.production[20], { name = "item-08", per_minute = 8 })
  for _, p in ipairs(data.production) do lu.assertNotEquals(p.name, "tiny") end
  lu.assertEquals(consult.build(args({ produced = { tiny = 0.9 } })).production, {})
end

TestConsult["test TC#280 progress 는 판정 출력이고 생산 목표 current 는 내림이다"] = function()
  local data = consult.build(args())
  lu.assertEquals(data.progress, {
    index = 1, stage = "start", count = 8, complete = false,
    goals = {
      { kind = "tech", name = "steam-power", done = true },
      { kind = "item", name = "iron-plate", target = 30, current = 12, done = false },
    },
  })
  lu.assertEquals(PROGRESS.goals[2].current, 12.7)
end

TestConsult["test TC#281 블록 요약은 그 세력 블록만 종류 → 상태 → 수, 격자 유무를 싣는다"] = function()
  local blocks = {
    [1] = { [1] = { force = "player", kind = "production", state = "done" },
            [2] = { force = "player", kind = "production", state = "done" } },
    [2] = { [1] = { force = "player", kind = "mining", state = "planned" },
            [5] = { force = "enemy", kind = "mining", state = "planned" } },
  }
  local data = consult.build(args({ blocks = blocks, has_grid = true }))
  lu.assertEquals(data.blocks, { grid = true, kinds = { production = { done = 2 }, mining = { planned = 1 } } })
  lu.assertEquals(consult.build(args()).blocks, { grid = false, kinds = {} })
end

TestConsult["test TC#282 상담 모듈은 게임 전역을 쓰지 않는다"] = function()
  local text = io.open("mod/core/consult.lua"):read("*a")
  for _, name in ipairs({ "game", "defines", "prototypes", "storage", "helpers", "script" }) do
    lu.assertNil(text:find("%f[%w_]" .. name .. "%f[^%w_]"), name)
  end
  lu.assertTrue(#text > 0)
end
