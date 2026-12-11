local catalog = require("core.bp_catalog")
local smelt = require("core.smelt")
local outposts = require("adapter.outpost")
local outpost = require("core.outpost")

local M = {}

local centers = {}

local function center(entry)
  local c = centers[entry.key]
  if c then return c end
  local inv = game.create_inventory(1)
  inv[1].import_stack(entry.string)
  c = outposts.center_of(inv[1].get_blueprint_entities())
  inv.destroy()
  centers[entry.key] = c
  return c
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

-- 칸 가장자리 건물은 옆 하역 칸과 같은 자리에 겹친다 → 같은 이름이 이미 있으면 놓인 것으로 센다.
local function present(surface, name, w)
  return surface.count_entities_filtered({ position = w, radius = 0.3, name = name }) > 0
    or surface.count_entities_filtered({ position = w, radius = 0.3, ghost_name = name }) > 0
end

local function build(player, surface, entry, at)
  local inv = game.create_inventory(1)
  inv[1].import_stack(entry.string)
  inv[1].blueprint_snap_to_grid = nil
  local ents = inv[1].get_blueprint_entities()
  inv[1].build_blueprint({
    surface = surface, force = player.force, position = { at.x, at.y }, direction = at.dir,
    build_mode = defines.build_mode.forced, by_player = player,
  })
  inv.destroy()
  local c, n = center(entry), 0
  for _, e in ipairs(ents) do
    if present(surface, e.name, outpost.place(at, c, e.position)) then n = n + 1 end
  end
  return n, #ents
end

function M.attach(player, surface, area)
  local found = stops(surface, area)
  if #found == 0 then return nil, { code = "smelt_no_unload" } end
  local list = {}
  for i, e in ipairs(found) do
    list[i] = { name = e.backer_name, x = e.position.x, y = e.position.y, dir = e.direction }
  end
  local jobs, none = smelt.jobs(list, catalog.list("smelt"), catalog.list("unload"), center)
  local placed, failed = 0, 0
  for _, j in ipairs(jobs) do
    local n, total = build(player, surface, j.smelt, j.at)
    placed = placed + n
    failed = failed + (total - n)
  end
  return { cells = #jobs, placed = placed, failed = failed, none = none }
end

return M
