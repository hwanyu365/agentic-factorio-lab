local catalog = require("core.bp_catalog")
local outpost = require("core.outpost")
local trunk = require("core.trunk")
local outposts = require("adapter.outpost")
local bp = require("adapter.bp")

local M = {}

local MARGIN = 120
local shapes = {}

local function shape(entry)
  local s = shapes[entry.key]
  if s then return s end
  local inv = game.create_inventory(1)
  inv[1].import_stack(entry.string)
  local ents = inv[1].get_blueprint_entities()
  inv.destroy()
  local rails = {}
  for _, e in ipairs(ents) do if bp.STRAIGHT[e.name] then rails[#rails + 1] = e.position end end
  s = {
    key = entry.key, entry = entry, rails = rails,
    center = outposts.center_of(ents), ports = trunk.ports(entry.info.ends),
  }
  shapes[entry.key] = s
  return s
end

local function pieces()
  local P = {}
  for _, e in ipairs(catalog.list("trunk")) do P[e.variant] = shape(e) end
  return P
end

local function stop_name(stop)
  return stop.backer_name
end

local function world_ports(s, stop_bp, stop)
  local r = trunk.locate(s.center, stop_bp, { x = stop.position.x, y = stop.position.y, dir = stop.direction })
  local out = {}
  for _, p in ipairs(s.ports) do
    local w = outpost.place(r, s.center, p)
    out[#out + 1] = { x = w.x, y = w.y, dir = (p.dir + r.dir) % 16 }
  end
  return out
end

local function find_stops(surface, area, name)
  local out = {}
  for _, f in ipairs({ { type = "train-stop" }, { ghost_type = "train-stop" } }) do
    f.area = area
    for _, e in ipairs(surface.find_entities_filtered(f)) do
      if stop_name(e) == name then out[#out + 1] = e end
    end
  end
  return out
end

local function blocked(surface, a, b)
  local box = {
    { math.min(a.x, b.x) - MARGIN, math.min(a.y, b.y) - MARGIN },
    { math.max(a.x, b.x) + MARGIN, math.max(a.y, b.y) + MARGIN },
  }
  local out = {}
  for _, t in ipairs(surface.find_tiles_filtered({ area = box, collision_mask = "water_tile" })) do
    out[t.position.x .. "," .. t.position.y] = true
  end
  return out
end

local SUPPLY = "Mining Base Supply"

local function mine_of(stop)
  local name = stop_name(stop)
  for _, entry in ipairs(catalog.list("mining")) do
    for _, s in ipairs(entry.info.stops) do
      if s.name == name and s.name ~= SUPPLY then return entry, s end
    end
  end
end

function M.stop_names(kind)
  local out = {}
  for _, entry in ipairs(catalog.list(kind)) do
    for _, s in ipairs(entry.info.stops) do
      if s.name ~= SUPPLY then out[#out + 1] = s.name end
    end
  end
  return out
end

local function unload_of(variant)
  for _, entry in ipairs(catalog.list("unload")) do
    if entry.variant == variant then return entry, entry.info.stops[1] end
  end
end

function M.connect(player, surface, mine_stop)
  local mine, mine_bp = mine_of(mine_stop)
  if not mine then return nil, { code = "trunk_no_outpost" } end
  local unload, unload_bp = unload_of(mine.variant)
  local near = find_stops(surface, nil, unload_bp.name)
  if #near == 0 then return nil, { code = "trunk_no_unload" } end
  local start = world_ports(shape(mine), mine_bp, mine_stop)[1]
  local P = pieces()
  local best
  for _, stop in ipairs(near) do
    for _, goal in ipairs(world_ports(shape(unload), unload_bp, stop)) do
      local r = trunk.route(start, goal, P, blocked(surface, start, goal))
      if r and (not best or r.length < best.length) then best = r end
    end
  end
  if not best then return nil, { code = "trunk_no_route" } end
  local inv = game.create_inventory(1)
  local blocked_parts = 0
  for _, pc in ipairs(best.pieces) do
    local sh = shape(catalog.get(pc.key))
    inv[1].import_stack(sh.entry.string)
    local want = bp.world_rails(sh.rails, function(e) return outpost.place(pc, sh.center, e) end)
    if not bp.put(inv[1], surface, player, pc, want) then blocked_parts = blocked_parts + 1 end
  end
  if #best.rails > 0 then
    local ents = {}
    for i, rl in ipairs(best.rails) do
      ents[i] = { entity_number = i, name = "straight-rail", position = { x = rl.x, y = rl.y }, direction = rl.dir }
    end
    inv[1].set_stack({ name = "blueprint" })
    inv[1].set_blueprint_entities(ents)
    local at = { x = math.floor(best.rails[1].x / 2) * 2, y = math.floor(best.rails[1].y / 2) * 2, dir = 0 }
    if not bp.put(inv[1], surface, player, at, bp.world_rails(best.rails, function(e) return e end)) then
      blocked_parts = blocked_parts + 1
    end
  end
  inv.destroy()
  if blocked_parts > 0 then return nil, { code = "trunk_blocked", parts = blocked_parts } end
  return { length = best.length, pieces = #best.pieces, rails = #best.rails }
end

function M.outpost_stop(surface, area)
  for _, entry in ipairs(catalog.list("mining")) do
    for _, s in ipairs(entry.info.stops) do
      if s.name ~= "Mining Base Supply" then
        local found = find_stops(surface, area, s.name)
        if found[1] then return found[1] end
      end
    end
  end
end

return M
