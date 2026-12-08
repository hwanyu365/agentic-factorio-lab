local export = require("core.export")

local M = {}

M.DEFAULT_PER_TICK = 20
M.GC_STEP = 20

function M.new(items, per_tick)
  return { items = items, next = 1, per_tick = per_tick or M.DEFAULT_PER_TICK }
end

function M.step(job, fn)
  local last = math.min(job.next + job.per_tick - 1, #job.items)
  for i = job.next, last do fn(job.items[i]) end
  job.next = last + 1
  return job.next > #job.items
end

local function skipped(parts)
  local n = 0
  for _, part in ipairs(parts) do
    for _ in pairs(part.skip) do n = n + 1 end
  end
  return n
end

function M.from_parts(parts, tick, per_tick)
  local total = -skipped(parts)
  for _, part in ipairs(parts) do total = total + #part.entities end
  return {
    parts = parts, made = tick, part = 1, at = 1, placed = 0, total = total, per_tick = per_tick or M.DEFAULT_PER_TICK,
  }
end

function M.progress(job)
  if job.parts then
    if job.total == 0 then return 1 end
    return job.placed / job.total
  end
  if #job.items == 0 then return 1 end
  return (job.next - 1) / #job.items
end

local function world(e, o)
  local g = export.ghost(e, o)
  g.w, g.h = e.w, e.h
  return g
end

local function step_parts(job, fn)
  local n = 0
  while n < job.per_tick and job.part <= #job.parts do
    local part = job.parts[job.part]
    local e = part.entities[job.at]
    if not e then
      job.part, job.at = job.part + 1, 1
    else
      if not part.skip[job.at] then
        fn(world(e, part.origin))
        n = n + 1
      end
      job.at = job.at + 1
    end
  end
  job.placed = job.placed + n
  return job.part > #job.parts
end

function M.covers(list, surface_index, b)
  for _, job in ipairs(list) do
    if job.surface_index == surface_index then
      for _, c in ipairs(job.cells) do
        if c.bx == b.bx and c.by == b.by then return true end
      end
    end
  end
  return false
end

function M.on_surface(list, surface_index)
  for _, job in ipairs(list) do
    if job.surface_index == surface_index then return true end
  end
  return false
end

function M.advance(list, tick, on_item)
  local job = list[1]
  if not job or (job.made and job.made >= tick) then return nil end
  local done
  if job.parts then done = step_parts(job, on_item) else done = M.step(job, on_item) end
  if done then table.remove(list, 1) end
  return job, done
end

-- GC 일을 작업 틱마다 조금씩 나눠, 쌓인 할당의 GC 단계가 한 작업 틱에 몰리지 않게 한다.
function M.gc_step(list, collect)
  if list[1] then collect("step", M.GC_STEP) end
end

return M
