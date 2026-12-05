local M = {}

M.DEFAULT_PER_TICK = 50

function M.new(items, per_tick)
  return { items = items, next = 1, per_tick = per_tick or M.DEFAULT_PER_TICK }
end

function M.step(job, fn)
  local last = math.min(job.next + job.per_tick - 1, #job.items)
  for i = job.next, last do fn(job.items[i]) end
  job.next = last + 1
  return job.next > #job.items
end

function M.progress(job)
  if #job.items == 0 then return 1 end
  return (job.next - 1) / #job.items
end

return M
