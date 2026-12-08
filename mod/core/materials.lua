local M = {}

function M.shortage(required, inventory)
  local rows = {}
  for name, n in pairs(required) do
    local have = inventory[name] or 0
    rows[#rows + 1] = { name = name, required = n, have = have, short = math.max(n - have, 0) }
  end
  table.sort(rows, function(a, b) return a.name < b.name end)
  return rows
end

function M.items(counts, place, modules)
  local out = {}
  for name, n in pairs(counts) do
    local it = place[name] or (modules and modules[name] and { name = name, count = 1 })
    if it then out[it.name] = (out[it.name] or 0) + n * it.count end
  end
  return out
end

function M.module_needs(entities)
  local out = {}
  for _, e in ipairs(entities) do
    if e.modules then out[e.name] = { name = e.modules.name, count = e.modules.count } end
  end
  return out
end

function M.planned_names(entities)
  local seen, out = {}, {}
  for _, e in ipairs(entities) do
    if not (seen[e.name] or e.band) then
      seen[e.name] = true
      out[#out + 1] = e.name
    end
  end
  table.sort(out)
  return out
end

function M.new_count(cells, rails)
  return { cells = cells, at = 1, counts = {}, rails = rails or {}, rail_at = 1 }
end

function M.step_count(job, budget, count_block, rail_budget, count_rail)
  if job.at <= #job.cells then
    local last = math.min(#job.cells, job.at + budget - 1)
    for i = job.at, last do
      for name, n in pairs(count_block(job.cells[i])) do job.counts[name] = (job.counts[name] or 0) + n end
    end
    job.at = last + 1
    return job.at > #job.cells and job.rail_at > #job.rails
  end
  if job.rail_at > #job.rails then return true end
  local last = math.min(#job.rails, job.rail_at + rail_budget - 1)
  for i = job.rail_at, last do
    local name = job.rails[i]
    local n = count_rail(name)
    job.counts[name] = n > 0 and n or nil
  end
  job.rail_at = last + 1
  return job.rail_at > #job.rails
end

return M
