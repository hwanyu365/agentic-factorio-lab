local lu = require("luaunit")
local jobs = require("core.jobs")

TestJobs = {}

TestJobs["test TC#27 큰 작업이 틱당 작업 단위 수(20)를 넘지 않게 나뉜다"] = function()
  lu.assertEquals(jobs.DEFAULT_PER_TICK, 20)
  local items = {}
  for i = 1, 120 do items[i] = i end
  local job = jobs.new(items)
  local per_tick, done_items, ticks = {}, {}, 0
  repeat
    local n = 0
    local finished = jobs.step(job, function(item) n = n + 1; done_items[#done_items + 1] = item end)
    ticks = ticks + 1
    per_tick[ticks] = n
  until finished
  lu.assertEquals(per_tick, { 20, 20, 20, 20, 20, 20 })
  lu.assertEquals(done_items, items)
  lu.assertEquals(jobs.progress(job), 1)
end

local function ent(name, x, y, w)
  return { name = name, x = x, y = y, w = w, h = w, direction = "north" }
end

local PARTS = {
  {
    entities = { ent("a", 0, 0, 3), ent("b", 3, 0, 1), ent("d", 4, 0, 1) },
    origin = { x = 100, y = 10 }, skip = { [1] = true },
  },
  { entities = { ent("c", 1, 1, 1) }, origin = { x = 200, y = 10 }, skip = {} },
}

TestJobs["test TC#77 블록 배치 작업은 만든 틱에 놓지 않고 뒤 틱부터 큐 순서대로 놓는다"] = function()
  local rail = jobs.new({ { name = "r1" } })
  local placing = jobs.from_parts(PARTS, 10, 2)
  local list = { placing }
  local placed = {}
  local function on_item(item) placed[#placed + 1] = item.name end
  lu.assertNil(jobs.advance(list, 10, on_item))
  lu.assertEquals(placed, {})
  lu.assertEquals(jobs.progress(placing), 0)
  list = { rail, placing }
  lu.assertEquals(jobs.advance(list, 10, on_item), rail)
  lu.assertEquals(placed, { "r1" })
  lu.assertNil(jobs.advance(list, 10, on_item))
  lu.assertEquals(#list, 1)
end

TestJobs["test TC#77 블록 순서·목록 순서대로 건너뛸 유령을 빼고 틱마다 작업 단위 수까지 월드 좌표로 놓고 진행률은 놓은 수 나누기 놓을 수다"] = function()
  local placing = jobs.from_parts(PARTS, 10, 2)
  local list = { placing }
  local placed = {}
  local function on_item(item) placed[#placed + 1] = item end
  local job, done = jobs.advance(list, 11, on_item)
  lu.assertEquals(job, placing)
  lu.assertFalse(done)
  lu.assertEquals(#placed, 2)
  lu.assertEquals(placed[1].name, "b")
  lu.assertEquals(placed[1].position, { x = 103.5, y = 10.5 })
  lu.assertEquals({ placed[1].w, placed[1].h, placed[1].direction }, { 1, 1, "north" })
  lu.assertEquals(placed[2].name, "d")
  lu.assertAlmostEquals(jobs.progress(placing), 2 / 3, 1e-9)
  local _, finished = jobs.advance(list, 12, on_item)
  lu.assertTrue(finished)
  lu.assertEquals(placed[3].name, "c")
  lu.assertEquals(placed[3].position, { x = 201.5, y = 11.5 })
  lu.assertEquals(#placed, 3)
  lu.assertEquals(jobs.progress(placing), 1)
  lu.assertEquals(#list, 0)
end

TestJobs["test TC#77 큐에 든 작업은 첫 건물을 놓기 전에도 그 블록을 진행 중으로 본다"] = function()
  local placing = jobs.from_parts(PARTS, 10)
  placing.surface_index, placing.cells = 1, { { bx = 2, by = 3 } }
  local list = { placing }
  lu.assertTrue(jobs.covers(list, 1, { bx = 2, by = 3 }))
  lu.assertFalse(jobs.covers(list, 1, { bx = 2, by = 4 }))
  lu.assertFalse(jobs.covers(list, 2, { bx = 2, by = 3 }))
  lu.assertTrue(jobs.on_surface(list, 1))
  lu.assertFalse(jobs.on_surface(list, 2))
end

TestJobs["test TC#460 배치 작업 대기열이 비어 있지 않은 틱에만 GC 를 20 단계 진행한다"] = function()
  local calls = {}
  local function collect(...) calls[#calls + 1] = { ... } end
  jobs.gc_step({}, collect)
  lu.assertEquals(calls, {})
  jobs.gc_step({ jobs.new({ 1 }) }, collect)
  lu.assertEquals(calls, { { "step", 20 } })
end
