local M = {}

M.SCHEMA = "afl.consult/1"
M.MAX_ITEMS = 20
M.MAX_TECHS = 60

local function sorted_keys(set, except)
  local out = {}
  for name in pairs(set) do
    if not (except and except[name]) then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

local function head(list, n)
  local out = {}
  for i = 1, math.min(#list, n) do out[i] = list[i] end
  return out
end

local function research(a)
  local old = a.snapshot and a.snapshot.techs
  local new = sorted_keys(a.researched, old)
  local out = {
    new = head(new, M.MAX_TECHS), new_total = #new,
    reverted = head(old and sorted_keys(old, a.researched) or {}, M.MAX_TECHS),
    count = #sorted_keys(a.researched), current = a.current,
  }
  return out
end

local function production(produced)
  local list = {}
  for name, v in pairs(produced or {}) do
    local n = math.floor(v)
    if n >= 1 then list[#list + 1] = { name = name, per_minute = n } end
  end
  table.sort(list, function(x, y)
    if x.per_minute ~= y.per_minute then return x.per_minute > y.per_minute end
    return x.name < y.name
  end)
  return head(list, M.MAX_ITEMS)
end

local function progress(p)
  local goals = {}
  for i, g in ipairs(p.goals) do
    local c = {}
    for k, v in pairs(g) do c[k] = v end
    if c.current then c.current = math.floor(c.current) end
    goals[i] = c
  end
  return { index = p.index, stage = p.stage, count = p.count, complete = p.complete, goals = goals }
end

local function blocks(map, force, has_grid)
  local kinds = {}
  for _, column in pairs(map or {}) do
    for _, e in pairs(column) do
      if e.force == force then
        kinds[e.kind] = kinds[e.kind] or {}
        kinds[e.kind][e.state] = (kinds[e.kind][e.state] or 0) + 1
      end
    end
  end
  return { grid = has_grid == true, kinds = kinds }
end

function M.build(a)
  local data = {
    schema = M.SCHEMA, tick = a.tick, since = a.snapshot and a.snapshot.tick,
    progress = progress(a.progress), research = research(a),
    production = production(a.produced), blocks = blocks(a.blocks, a.force, a.has_grid),
  }
  local techs = {}
  for name in pairs(a.researched) do techs[name] = true end
  return data, { tick = a.tick, techs = techs }
end

return M
