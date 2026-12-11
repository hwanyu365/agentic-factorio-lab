local catalog = require("core.bp_catalog")
local smelt = require("core.smelt")
local bp = require("adapter.bp")

local M = {}

local function center(entry)
  return bp.shape(entry).center
end

local function unload_names()
  local names = {}
  for _, e in ipairs(catalog.list("unload")) do
    for _, s in ipairs(e.info.stops) do names[s.name] = true end
  end
  return names
end

local function stops(surface, area)
  local names, out = unload_names(), {}
  for _, f in ipairs({ { type = "train-stop", area = area }, { ghost_type = "train-stop", area = area } }) do
    for _, e in ipairs(surface.find_entities_filtered(f)) do
      if names[e.backer_name] then out[#out + 1] = e end
    end
  end
  return out
end

function M.jobs(surface, area)
  local found = stops(surface, area)
  if #found == 0 then return nil end
  local list = {}
  for i, e in ipairs(found) do
    list[i] = { name = e.backer_name, x = e.position.x, y = e.position.y, dir = e.direction }
  end
  local cells = {}
  for _, kind in ipairs({ "smelt", "refine" }) do
    for _, e in ipairs(catalog.list(kind)) do cells[#cells + 1] = e end
  end
  return smelt.jobs(list, cells, catalog.list("unload"), center)
end

function M.attach(player, surface, area)
  local jobs, none = M.jobs(surface, area)
  if not jobs then return nil, { code = "smelt_no_unload" } end
  local placed, failed = 0, 0
  for _, j in ipairs(jobs) do
    local n, total = bp.place_counted(j.smelt.string, surface, player, j.at, center(j.smelt))
    placed = placed + n
    failed = failed + (total - n)
  end
  return { cells = #jobs, placed = placed, failed = failed, none = none }
end

return M
