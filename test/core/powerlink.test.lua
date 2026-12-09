local lu = require("luaunit")
local powerlink = require("core.powerlink")

local SMALL = { name = "medium-electric-pole", reach = 9 }
local BIG = { name = "big-electric-pole", reach = 30 }

local function side(x0, y0, poles, used)
  return { poles = poles, used = used or {}, rect = { x0 = x0, y0 = y0, x1 = x0 + 90, y1 = y0 + 90 } }
end

local function pole(x, y) return { x = x, y = y, reach = 9 } end

local function check_chain(a, b, chain)
  local seq = { a.poles }
  for _, p in ipairs(chain) do seq[#seq + 1] = { p } end
  seq[#seq + 1] = b.poles
  local function reach_of(p) return p.reach or (p.big and BIG.reach or SMALL.reach) end
  for i = 1, #seq - 1 do
    local ok = false
    for _, u in ipairs(seq[i]) do
      for _, v in ipairs(seq[i + 1]) do
        local r = math.min(reach_of(u), reach_of(v))
        if (u.x - v.x) ^ 2 + (u.y - v.y) ^ 2 <= r * r then ok = true end
      end
    end
    lu.assertTrue(ok, "link " .. i)
  end
end

local function tiles_of(p)
  local size = p.big and 2 or 1
  local x0, y0 = p.x - size / 2, p.y - size / 2
  local out = {}
  for x = x0, x0 + size - 1 do for y = y0, y0 + size - 1 do out[#out + 1] = powerlink.tile(x, y) end end
  return out
end

TestPowerlink = {}

TestPowerlink["test TC#599 가장자리 전주끼리는 대형 전주 쌍 둘로 잇는다"] = function()
  local a = side(10, 10, { pole(97.5, 40.5) })
  local b = side(110, 10, { pole(112.5, 40.5) })
  local chain = assert(powerlink.plan(a, b, "east", SMALL, BIG))
  lu.assertEquals(#chain, 2)
  lu.assertTrue(chain[1].big and chain[2].big)
  lu.assertTrue(chain[1].x < 100 and chain[2].x > 110)
  check_chain(a, b, chain)
end

TestPowerlink["test TC#599 블록 안쪽 전주까지 건물 자리를 피한 중형 사슬로 잇는다"] = function()
  local used = {}
  for y = 10, 99 do used[powerlink.tile(80, y)] = y ~= 70 end
  local a = side(10, 10, { pole(60.5, 40.5) }, used)
  local b_used = {}
  for x = 10, 99 do b_used[powerlink.tile(x, 125)] = x ~= 30 end
  local b = side(10, 110, { pole(40.5, 150.5) }, b_used)
  local chain = assert(powerlink.plan(a, b, "south", SMALL, BIG))
  local bigs = 0
  for _, p in ipairs(chain) do
    if p.big then bigs = bigs + 1 end
    lu.assertEquals(p.name, p.big and BIG.name or SMALL.name)
    for _, t in ipairs(tiles_of(p)) do
      lu.assertNil(a.used[t] and t or nil)
      lu.assertNil(b.used[t] and t or nil)
    end
  end
  lu.assertEquals(bigs, 2)
  check_chain(a, b, chain)
end

TestPowerlink["test TC#599 새 전주 수가 가장 적은 사슬이다"] = function()
  local a = side(10, 10, { pole(88.5, 40.5) })
  local b = side(110, 10, { pole(112.5, 40.5) })
  local chain = assert(powerlink.plan(a, b, "east", SMALL, BIG))
  lu.assertEquals(#chain, 2)
end

TestPowerlink["test TC#600 한쪽에 전주가 없거나 가장자리 대형 자리가 막히면 nil 이다"] = function()
  local a = side(10, 10, { pole(97.5, 40.5) })
  lu.assertNil(powerlink.plan(a, side(110, 10, {}), "east", SMALL, BIG))
  local used = {}
  for x = 110, 113 do for y = 10, 99 do used[powerlink.tile(x, y)] = true end end
  lu.assertNil(powerlink.plan(a, side(110, 10, { pole(130.5, 40.5) }, used), "east", SMALL, BIG))
end

TestPowerlink["test TC#600 같은 입력에 같은 결과다"] = function()
  local function run()
    return powerlink.plan(side(10, 10, { pole(60.5, 40.5) }), side(110, 10, { pole(150.5, 70.5) }), "east", SMALL, BIG)
  end
  lu.assertEquals(run(), run())
end

TestPowerlink["test TC#601 새 블록마다 이웃 블록 항목과의 쌍을 한 번씩 낸다"] = function()
  local existing = { ["0,0"] = true, ["5,5"] = true }
  local function has(bx, by) return existing[bx .. "," .. by] == true end
  local pairs_ = powerlink.pairs({ { bx = 1, by = 0 }, { bx = 1, by = 1 } }, has)
  lu.assertEquals(pairs_, {
    { a = { bx = 1, by = 0 }, b = { bx = 1, by = 1 }, side = "south" },
    { a = { bx = 1, by = 0 }, b = { bx = 0, by = 0 }, side = "west" },
  })
  lu.assertEquals(powerlink.pairs({ { bx = 3, by = 3 } }, has), {})
end

TestPowerlink["test TC#601 블록 항목 전주와 건물 자리는 절대 좌표다"] = function()
  local entry = {
    origin = { x = 110, y = 10 },
    entities = {
      { name = "assembling-machine-2", x = 5, y = 5, w = 3, h = 3 },
      { name = "medium-electric-pole", x = 9, y = 5, w = 1, h = 1 },
    },
  }
  local s = powerlink.side_of(entry, 90, function(name) return name == "medium-electric-pole" and 9 or nil end)
  lu.assertEquals(s.poles, { { x = 119.5, y = 15.5, reach = 9 } })
  lu.assertTrue(s.used[powerlink.tile(117, 17)])
  lu.assertTrue(s.used[powerlink.tile(119, 15)])
  lu.assertNil(s.used[powerlink.tile(118, 15)])
  lu.assertEquals(s.rect, { x0 = 110, y0 = 10, x1 = 200, y1 = 100 })
end

TestPowerlink["test TC#602 같은 세력 블록만 잇고 양쪽 가장자리에 대형 전주가 있으면 이은 쌍으로 본다"] = function()
  lu.assertTrue(powerlink.own({ force = "player" }, "player"))
  lu.assertFalse(powerlink.own({ force = "enemy" }, "player"))
  lu.assertFalse(powerlink.own(nil, "player"))
  lu.assertTrue(powerlink.linked_already(1, 2))
  lu.assertFalse(powerlink.linked_already(1, 0))
  lu.assertFalse(powerlink.linked_already(0, 1))
  local r = { x0 = 10, y0 = 10, x1 = 100, y1 = 100 }
  lu.assertEquals(powerlink.strip(r, "east"), { { 96, 10 }, { 100, 100 } })
  lu.assertEquals(powerlink.strip(r, "west"), { { 10, 10 }, { 14, 100 } })
  lu.assertEquals(powerlink.strip(r, "south"), { { 10, 96 }, { 100, 100 } })
  lu.assertEquals(powerlink.strip(r, "north"), { { 10, 10 }, { 100, 14 } })
end

TestPowerlink["test TC#602 안내는 못 이은 쌍이 있으면 실패 수와 이은 수, 아니면 이은 수, 둘 다 0 이면 없음이다"] = function()
  lu.assertEquals(powerlink.result(2, 1), { code = "power_link_failed", count = 1, linked = 2 })
  lu.assertEquals(powerlink.result(2, 0), { code = "power_linked", count = 2 })
  lu.assertNil(powerlink.result(0, 0))
end

TestPowerlink["test TC#599 앞 쌍이 놓은 전주 칸은 다음 쌍 후보에서 빠진다"] = function()
  local first = { { name = BIG.name, x = 97, y = 41, big = true }, { name = SMALL.name, x = 90.5, y = 40.5 } }
  local taken = {}
  for _, t in ipairs(powerlink.tiles(first)) do taken[t] = true end
  local T = powerlink.tile
  lu.assertEquals(taken, {
    [T(96, 40)] = true, [T(97, 40)] = true, [T(96, 41)] = true, [T(97, 41)] = true, [T(90, 40)] = true,
  })
  local entry = {
    origin = { x = 10, y = 10 }, entities = { { name = "medium-electric-pole", x = 87, y = 30, w = 1, h = 1 } },
  }
  local a = powerlink.side_of(entry, 90, function() return 9 end, taken)
  lu.assertTrue(a.used[powerlink.tile(96, 40)])
  lu.assertTrue(a.used[powerlink.tile(97, 40)])
  local b = side(110, 10, { pole(112.5, 40.5) })
  local chain = assert(powerlink.plan(a, b, "east", SMALL, BIG))
  for _, p in ipairs(chain) do
    for _, t in ipairs(tiles_of(p)) do lu.assertNil(taken[t] and t or nil) end
  end
end

TestPowerlink["test TC#604 작업은 한 걸음에 한 쌍을 처리해 결과를 세고 마지막 쌍 뒤 끝난다"] = function()
  local job = powerlink.new_job({ "p1", "p2", "p3" }, { player = 1 })
  lu.assertEquals(job.player, 1)
  local outcomes = { p1 = "linked", p2 = "skip", p3 = "failed" }
  local seen = {}
  local function run(pr, taken)
    seen[#seen + 1] = pr
    taken[pr] = true
    return outcomes[pr]
  end
  lu.assertFalse(powerlink.step(job, run))
  lu.assertFalse(powerlink.step(job, run))
  lu.assertTrue(powerlink.step(job, run))
  lu.assertEquals(seen, { "p1", "p2", "p3" })
  lu.assertEquals({ job.linked, job.failed }, { 1, 1 })
  lu.assertEquals(job.taken, { p1 = true, p2 = true, p3 = true })
  lu.assertTrue(powerlink.step(powerlink.new_job({}), run))
  local waiting = powerlink.new_job({ "p1" })
  lu.assertFalse(powerlink.step(waiting, function() return nil end))
  lu.assertEquals({ waiting.next, waiting.linked, waiting.failed }, { 1, 0, 0 })
end

local function work_io(entries, linked)
  return {
    L = 90, small = SMALL, big = BIG, taken = {},
    reach_of = function(name) return name:find("pole") and 9 or nil end,
    entry = function(c) return entries[c.bx .. "," .. c.by] end,
    linked = function() return linked end,
  }
end

local function pole_entry(ox, oy, px, py)
  return { origin = { x = ox, y = oy }, entities = { { name = "medium-electric-pole", x = px, y = py, w = 1, h = 1 } } }
end

local function run_work(cur, io)
  local calls, outcome, chain = 0
  repeat
    calls = calls + 1
    outcome, chain = powerlink.work(cur, io)
  until outcome or calls > 10000
  return outcome, chain, calls
end

TestPowerlink["test TC#604 쌍 작업은 여러 번에 나뉘어 plan 과 같은 사슬을 낸다"] = function()
  local entries = { ["0,0"] = pole_entry(10, 10, 50, 30), ["1,0"] = pole_entry(110, 10, 40, 60) }
  local io = work_io(entries, false)
  local pr = { a = { bx = 0, by = 0 }, b = { bx = 1, by = 0 }, side = "east" }
  local saved = powerlink.BUDGET
  powerlink.BUDGET = 5
  local outcome, chain, calls = run_work({ pr = pr }, io)
  powerlink.BUDGET = saved
  lu.assertEquals(outcome, "plan")
  lu.assertTrue(calls > 5)
  local a = powerlink.side_of(entries["0,0"], 90, io.reach_of)
  local b = powerlink.side_of(entries["1,0"], 90, io.reach_of)
  lu.assertEquals(chain, powerlink.plan(a, b, "east", SMALL, BIG))
end

TestPowerlink["test TC#604 쌍 작업은 항목이 없거나 이미 이었으면 건너뛰고 못 찾으면 실패다"] = function()
  local pr = { a = { bx = 0, by = 0 }, b = { bx = 1, by = 0 }, side = "east" }
  local both = { ["0,0"] = pole_entry(10, 10, 50, 30), ["1,0"] = pole_entry(110, 10, 40, 60) }
  lu.assertEquals(run_work({ pr = pr }, work_io({ ["0,0"] = both["0,0"] }, false)), "skip")
  lu.assertEquals(run_work({ pr = pr }, work_io(both, true)), "skip")
  local bare = { ["0,0"] = both["0,0"], ["1,0"] = { origin = { x = 110, y = 10 }, entities = {} } }
  lu.assertEquals(run_work({ pr = pr }, work_io(bare, false)), "failed")
end

TestPowerlink["test TC#601 칸 열쇠는 맵 좌표 범위에서 서로 다르다"] = function()
  local seen = {}
  local points = {
    { 0, 0 }, { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 }, { 3, 0 }, { 0, 3 },
    { -1000000, 1000000 }, { 1000000, -1000000 }, { 1000000, 1000000 }, { -1000000, -1000000 },
  }
  for _, xy in ipairs(points) do
    local k = powerlink.tile(xy[1], xy[2])
    lu.assertNil(seen[k])
    seen[k] = true
  end
end
