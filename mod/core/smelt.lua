local trunk = require("core.trunk")

local M = {}

local CELL = 100

M.BOOK = {
  "unload_iron_cbb", "unload_iron_east_cbb", "unload_copper_cbb", "unload_coal_cbb", "unload_stone_cbb",
  "unload_oil_cbb",
  "smelt_iron_cbb", "smelt_steel_cbb", "smelt_copper_cbb", "smelt_stone_cbb", "refine_oil_cbb",
  "train_iron_cbb", "train_copper_cbb", "train_coal_cbb", "train_stone_cbb", "train_oil_cbb",
  "train_water_cbb",
}

function M.cell(label)
  local x, y = (label or ""):match("^%((x%-?%d+),(y%-?%d+)%)")
  if not x then return nil end
  return { x = tonumber(x:sub(2)), y = tonumber(y:sub(2)) }
end

local function stop_named(entry, name)
  for _, s in ipairs(entry.info.stops) do
    if s.name == name then return s end
  end
  return nil
end

function M.pair(stop_name, smelts, unloads)
  for _, s in ipairs(smelts) do
    local a = M.cell(s.label)
    for _, u in ipairs(unloads) do
      local b = M.cell(u.label)
      if a and b and a.y == b.y and math.abs(a.x - b.x) == 1 and stop_named(u, stop_name) then
        return { smelt = s, unload = u, stop = stop_named(u, stop_name) }
      end
    end
  end
  return nil
end

function M.plan(smelt_center, smelt_cell, unload_stop, unload_cell, stop_world)
  local center = { x = smelt_cell.x * CELL + smelt_center.x, y = smelt_cell.y * CELL + smelt_center.y }
  local stop = {
    x = unload_cell.x * CELL + unload_stop.x, y = unload_cell.y * CELL + unload_stop.y, dir = unload_stop.dir,
  }
  return trunk.locate(center, stop, stop_world)
end

function M.cells(list)
  local out = {}
  for _, kind in ipairs({ "smelt", "refine" }) do
    for _, e in ipairs(list(kind)) do out[#out + 1] = e end
  end
  return out
end

function M.jobs(stops, smelts, unloads, center_of)
  local jobs, none, seen = {}, 0, {}
  for _, s in ipairs(stops) do
    local p = M.pair(s.name, smelts, unloads)
    if p then
      local at = M.plan(center_of(p.smelt), M.cell(p.smelt.label), p.stop, M.cell(p.unload.label), s)
      local id = p.smelt.key .. "@" .. at.x .. "," .. at.y .. "," .. at.dir
      if not seen[id] then
        seen[id] = true
        jobs[#jobs + 1] = { smelt = p.smelt, at = at }
      end
    else
      none = none + 1
    end
  end
  return jobs, none
end

local function flip(c)
  return { x = c.x, y = -c.y }
end

function M.feeders(stops, refines, unloads, center_of)
  local out, seen = {}, {}
  for _, s in ipairs(stops) do
    local p = M.pair(s.name, refines, unloads)
    local u = p and M.cell(p.unload.label)
    for _, f in ipairs(u and unloads or {}) do
      local c = M.cell(f.label)
      if c and c.x == u.x and c.y == u.y - 1 then
        local at = M.plan(center_of(f), flip(c), p.stop, flip(u), s)
        local id = f.key .. "@" .. at.x .. "," .. at.y .. "," .. at.dir
        if not seen[id] then
          seen[id] = true
          out[#out + 1] = { smelt = f, at = at }
        end
      end
    end
  end
  return out
end

return M
