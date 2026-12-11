local catalog = require("core.bp_catalog")
local outpost = require("core.outpost")
local oilfield = require("core.oilfield")
local tiers = require("core.tiers")

local M = {}

M.ORES = { "iron-ore", "copper-ore", "coal", "stone" }

local REACH = 90

local function key(x, y) return math.floor(x) .. "," .. math.floor(y) end

local function dominant(surface, area)
  local by = {}
  for _, e in ipairs(surface.find_entities_filtered({ area = area, type = "resource", name = M.ORES })) do
    by[e.name] = by[e.name] or {}
    by[e.name][key(e.position.x, e.position.y)] = true
  end
  local best, n = nil, 0
  for _, name in ipairs(M.ORES) do
    local c = by[name] and table_size(by[name]) or 0
    if c > n then best, n = name, c end
  end
  return best, best and by[best]
end

local function blocked(surface, area, cliffs)
  local lt, rb = area.left_top, area.right_bottom
  local big = { { lt.x - REACH, lt.y - REACH }, { rb.x + REACH, rb.y + REACH } }
  local out = {}
  for _, t in ipairs(surface.find_tiles_filtered({ area = big, collision_mask = "water_tile" })) do
    out[t.position.x .. "," .. t.position.y] = true
  end
  if not cliffs then return out end
  for _, c in ipairs(surface.find_entities_filtered({ area = big, type = "cliff" })) do
    for dx = -2, 1 do
      for dy = -2, 1 do out[key(c.position.x + dx, c.position.y + dy)] = true end
    end
  end
  return out
end

local function box(e)
  local p = prototypes.entity[e.name]
  local cb = p and p.collision_box or { left_top = { x = -0.5, y = -0.5 }, right_bottom = { x = 0.5, y = 0.5 } }
  local l, t, r, b = cb.left_top.x, cb.left_top.y, cb.right_bottom.x, cb.right_bottom.y
  local d = e.direction or 0
  if d == 4 or d == 12 then l, t, r, b = -b, l, -t, r end
  return { e.position.x + l, e.position.y + t, e.position.x + r, e.position.y + b }
end

M.box = box

function M.center_of(ents)
  local boxes = {}
  for i, e in ipairs(ents) do boxes[i] = box(e) end
  return outpost.center(boxes)
end

local function candidate(entry, ents)
  local boxes, list, rail = {}, {}, nil
  for i, e in ipairs(ents) do
    boxes[i] = box(e)
    list[i] = e.position
    local t = prototypes.entity[e.name] and prototypes.entity[e.name].type
    if not rail and (t == "straight-rail" or t == "legacy-straight-rail") then rail = e.position end
  end
  return { entry = entry, drills = entry.info.drills, ents = list, rail = rail, center = outpost.center(boxes) }
end

local function enabled(force)
  local out = {}
  for name, r in pairs(force.recipes) do
    if r.enabled then out[name] = true end
  end
  return out
end

local function lower(stack, list, on)
  local lowered, names = 0, {}
  local ug, at = {}, {}
  for i, e in ipairs(list) do
    if prototypes.entity[e.name] and prototypes.entity[e.name].type == "underground-belt" then
      ug[#ug + 1] = e
      at[#ug] = i
    end
  end
  for _, pair in ipairs(tiers.underground_pairs(ug)) do
    local name = tiers.pick(ug[pair.input].name, on, function(c)
      return pair.gap <= prototypes.entity[c].max_underground_distance
    end)
    names[at[pair.input]], names[at[pair.output]] = name, name
  end
  for i, e in ipairs(list) do
    local name = names[i] or (not (prototypes.entity[e.name] and prototypes.entity[e.name].type == "underground-belt")
      and tiers.pick(e.name, on)) or e.name
    if name ~= e.name then
      e.name = name
      lowered = lowered + 1
    end
  end
  if lowered > 0 then stack.set_blueprint_entities(list) end
  return lowered
end

local function cells_of(b, set)
  for x = math.floor(b[1] + 0.01), math.ceil(b[3] - 0.01) - 1 do
    for y = math.floor(b[2] + 0.01), math.ceil(b[4] - 0.01) - 1 do set[key(x, y)] = true end
  end
end

local CURVED = {
  ["legacy-curved-rail"] = true, ["curved-rail-a"] = true, ["curved-rail-b"] = true, ["half-diagonal-rail"] = true,
}

local function oil_cand(entry, list)
  local c = candidate(entry, list)
  local walls, busy, tanks, pumps, ptg, subs = {}, {}, {}, {}, {}, {}
  for _, e in ipairs(list) do
    local t = prototypes.entity[e.name] and prototypes.entity[e.name].type
    local b = box(e)
    if CURVED[t] then b = { e.position.x - 4, e.position.y - 4, e.position.x + 4, e.position.y + 4 } end
    cells_of(b, busy)
    if t == "wall" or t == "gate" then cells_of(b, walls) end
    if t == "storage-tank" then cells_of(b, tanks) end
    if t == "pump" then pumps[#pumps + 1] = { x = e.position.x, y = e.position.y, dir = e.direction or 0 } end
    if t == "pipe-to-ground" then
      ptg[#ptg + 1] = { x = math.floor(e.position.x), y = math.floor(e.position.y), dir = e.direction or 0 }
    end
    if e.name == "substation" then subs[#subs + 1] = e.position end
  end
  local inside = oilfield.interior(walls, c.center)
  if not inside or not c.rail then return nil end
  c.free = {}
  for k in pairs(inside) do
    if not busy[k] then c.free[k] = true end
  end
  c.inlets, c.ptg, c.subs = oilfield.inlets(pumps, tanks), ptg, subs
  return c
end

local function ghost(player, surface, name, x, y, dir)
  local proto = prototypes.entity[name]
  local cb = proto.collision_box
  local area = { { x + cb.left_top.x, y + cb.left_top.y }, { x + cb.right_bottom.x, y + cb.right_bottom.y } }
  for _, t in ipairs(surface.find_entities_filtered({ area = area, type = { "tree", "simple-entity" } })) do
    t.order_deconstruction(player.force, player)
  end
  return surface.create_entity({
    name = "entity-ghost", inner_name = name, position = { x, y }, direction = dir,
    force = player.force, player = player,
  })
end

local function place_oil(player, surface, area, wells)
  local inv = game.create_inventory(1)
  local stack = inv[1]
  local on = enabled(player.force)
  local blocked_tiles = blocked(surface, area, not on["cliff-explosives"])
  local best, r, list
  for _, entry in ipairs(catalog.list("oilfield")) do
    if stack.import_stack(entry.string) == 0 then
      local ents = stack.get_blueprint_entities()
      local c = oil_cand(entry, ents)
      local fit = c and oilfield.fit(c, wells, blocked_tiles)
      if fit and (not r or fit.covered > r.covered) then best, r, list = c, fit, ents end
    end
  end
  if not best then
    inv.destroy()
    return nil, { code = "outpost_no_room" }
  end
  stack.import_stack(best.entry.string)
  local lowered = lower(stack, list, on)
  stack.build_blueprint({
    surface = surface, force = player.force, position = { r.x, r.y }, direction = r.dir,
    build_mode = defines.build_mode.forced, by_player = player,
  })
  inv.destroy()
  local free = oilfield.world(best, r, best.free)
  for k in pairs(blocked_tiles) do free[k] = nil end
  local ptg = {}
  for i, e in ipairs(best.ptg) do
    local w = outpost.place(r, best.center, { x = e.x + 0.5, y = e.y + 0.5 })
    ptg[i] = { x = math.floor(w.x), y = math.floor(w.y), dir = (e.dir + r.dir) % 16 }
  end
  local inlets = oilfield.world(best, r, best.inlets)
  local feed = 0
  for k in pairs(inlets) do
    free[k] = nil
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    ghost(player, surface, "pipe", tonumber(x) + 0.5, tonumber(y) + 0.5, 0)
    feed = feed + 1
  end
  local laid = oilfield.pipes(wells, free, inlets, ptg)
  for _, j in ipairs(laid.jacks) do
    ghost(player, surface, "pumpjack", j.x, j.y, j.dir)
    for dx = -1, 1 do
      for dy = -1, 1 do free[key(j.x + dx, j.y + dy)] = nil end
    end
  end
  for _, e in ipairs(laid.ents) do
    ghost(player, surface, e.name, e.x + 0.5, e.y + 0.5, e.dir or 0)
    free[key(e.x, e.y)] = nil
  end
  local subs = {}
  for i, s in ipairs(best.subs) do subs[i] = outpost.place(r, best.center, s) end
  local added = oilfield.power(laid.jacks, free, subs)
  for _, s in ipairs(added) do ghost(player, surface, "substation", s.x, s.y, 0) end
  return {
    ore = "crude-oil", covered = #laid.jacks, total = #wells, pipes = #laid.ents + feed, subs = #added,
    lowered = lowered, at = r, cand = best,
  }
end

function M.place(player, surface, area)
  local ore, tiles = dominant(surface, area)
  if not ore then
    local wells = {}
    for i, e in ipairs(surface.find_entities_filtered({ area = area, type = "resource", name = "crude-oil" })) do
      wells[i] = { x = e.position.x, y = e.position.y }
    end
    if #wells == 0 then return nil, { code = "outpost_no_ore" } end
    return place_oil(player, surface, area, wells)
  end
  local inv = game.create_inventory(1)
  local stack = inv[1]
  local cands, ents = {}, {}
  for _, entry in ipairs(catalog.list("mining")) do
    if entry.variant == ore and stack.import_stack(entry.string) == 0 then
      local list = stack.get_blueprint_entities()
      local c = candidate(entry, list)
      if c.rail then
        cands[#cands + 1] = c
        ents[c] = list
      end
    end
  end
  local on = enabled(player.force)
  local best, r = outpost.choose(cands, { ore = tiles, blocked = blocked(surface, area, not on["cliff-explosives"]) })
  if not best then
    inv.destroy()
    return nil, { code = "outpost_no_room" }
  end
  stack.import_stack(best.entry.string)
  local lowered = lower(stack, ents[best], on)
  stack.build_blueprint({
    surface = surface, force = player.force, position = { r.x, r.y }, direction = r.dir,
    build_mode = defines.build_mode.forced, by_player = player,
  })
  inv.destroy()
  return { ore = ore, covered = r.covered, total = #best.drills, lowered = lowered, at = r, cand = best }
end

return M
