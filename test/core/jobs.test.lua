local lu = require("luaunit")
local jobs = require("core.jobs")

TestJobs = {}

TestJobs["test TC#27 큰 작업이 틱당 작업 단위 수(초기 50)를 넘지 않게 나뉜다"] = function()
  lu.assertEquals(jobs.DEFAULT_PER_TICK, 50)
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
  lu.assertEquals(per_tick, { 50, 50, 20 })
  lu.assertEquals(done_items, items)
  lu.assertEquals(jobs.progress(job), 1)
end
