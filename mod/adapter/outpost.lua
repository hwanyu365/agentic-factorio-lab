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
  c.inlets, c.ptg, c.subs, c.busy = oilfield.inlets(pumps, tanks), ptg, subs, busy
  return c
end

local function taken_cells(surface, range, cliffs, ghosts)
  local out = {}
  for _, e in ipairs(surface.find_entities_filtered({ area = range })) do
    if not outpost.clearable(e.type, cliffs) or (ghosts and e.type == "entity-ghost") then
      local b = e.bounding_box
      cells_of({ b.left_top.x, b.left_top.y, b.right_bottom.x, b.right_bottom.y }, out)
    end
  end
  return out
end

local function ghost(player, surface, name, x, y, dir, cliffs, kind)
  local proto = prototypes.entity[name]
  local cb = proto.collision_box
  local area = { { x + cb.left_top.x, y + cb.left_top.y }, { x + cb.right_bottom.x, y + cb.right_bottom.y } }
  for _, t in ipairs(surface.find_entities_filtered({ area = area })) do
    if outpost.removable(t.type, cliffs) then t.order_deconstruction(player.force, player) end
  end
  return surface.create_entity({
    name = "entity-ghost", inner_name = name, position = { x, y }, direction = dir,
    force = player.force, player = player, type = kind,
  })
end

local function place_oil(player, surface, area, wells)
  local inv = game.create_inventory(1)
  local stack = inv[1]
  local on = enabled(player.force)
  local blocked_tiles = blocked(surface, area, not on["cliff-explosives"])
  local lt, rb = area.left_top, area.right_bottom
  local cliffs = on["cliff-explosives"] == true
  for k in pairs(taken_cells(surface, { { lt.x - REACH, lt.y - REACH }, { rb.x + REACH, rb.y + REACH } }, cliffs)) do
    blocked_tiles[k] = true
  end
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
  local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
  for k in pairs(free) do
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    x, y = tonumber(x), tonumber(y)
    x1, y1, x2, y2 = math.min(x1, x), math.min(y1, y), math.max(x2, x), math.max(y2, y)
  end
  for k in pairs(taken_cells(surface, { { x1, y1 }, { x2 + 1, y2 + 1 } }, cliffs)) do free[k] = nil end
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
    ghost(player, surface, "pipe", tonumber(x) + 0.5, tonumber(y) + 0.5, 0, cliffs)
    feed = feed + 1
  end
  local laid = oilfield.pipes(wells, free, inlets, ptg)
  for _, j in ipairs(laid.jacks) do
    ghost(player, surface, "pumpjack", j.x, j.y, j.dir, cliffs)
    for dx = -1, 1 do
      for dy = -1, 1 do free[key(j.x + dx, j.y + dy)] = nil end
    end
  end
  for _, e in ipairs(laid.ents) do
    ghost(player, surface, e.name, e.x + 0.5, e.y + 0.5, e.dir or 0, cliffs)
    free[key(e.x, e.y)] = nil
  end
  local subs = {}
  for i, s in ipairs(best.subs) do subs[i] = outpost.place(r, best.center, s) end
  local added = oilfield.power(laid.jacks, free, subs)
  for _, s in ipairs(added) do ghost(player, surface, "substation", s.x, s.y, 0, cliffs) end
  return {
    ore = "crude-oil", covered = #laid.jacks, total = #wells, pipes = #laid.ents + feed, subs = #added,
    lowered = lowered, at = r, cand = best,
  }
end

local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local STEP = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }
local PUMPS = 2
local NEAREST = 60
local MARGIN = 20
local FAR = 200

local function water_of(surface, range)
  local water = {}
  for _, t in ipairs(surface.find_tiles_filtered({ area = range, collision_mask = "water_tile" })) do
    water[key(t.position.x, t.position.y)] = true
  end
  return water
end

local function shore_of(water)
  local out = {}
  for k in pairs(water) do
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    x, y = tonumber(x), tonumber(y)
    for _, s in ipairs(SIDES) do
      local n = key(x + s[1], y + s[2])
      if not water[n] and not out[n] then out[n] = { x = x + s[1], y = y + s[2] } end
    end
  end
  local list = {}
  for _, p in pairs(out) do list[#list + 1] = p end
  return list
end

local function offshore_sources(player, surface, free, water, inlets)
  local goals = {}
  for k in pairs(inlets) do
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    goals[#goals + 1] = { tonumber(x), tonumber(y) }
  end
  local cands = {}
  for k in pairs(free) do
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    x, y = tonumber(x), tonumber(y)
    local wet = false
    for _, s in ipairs(SIDES) do
      if water[key(x + s[1], y + s[2])] then wet = true end
    end
    if wet then
      local d = math.huge
      for _, g in ipairs(goals) do d = math.min(d, math.abs(g[1] - x) + math.abs(g[2] - y)) end
      cands[#cands + 1] = { x = x, y = y, d = d }
    end
  end
  table.sort(cands, function(a, b)
    if a.d ~= b.d then return a.d < b.d end
    if a.y ~= b.y then return a.y < b.y end
    return a.x < b.x
  end)
  local out = {}
  for i = 1, math.min(#cands, NEAREST) do
    local c = cands[i]
    for _, dir in ipairs({ 0, 4, 8, 12 }) do
      local f = STEP[dir]
      if water[key(c.x + f[1], c.y + f[2])] and water[key(c.x + 2 * f[1], c.y + 2 * f[2])]
        and surface.can_place_entity({
          name = "offshore-pump", position = { c.x + 0.5, c.y + 0.5 }, direction = dir, force = player.force,
          build_check_type = defines.build_check_type.manual_ghost, forced = true,
        }) then
        local back = (dir + 8) % 16
        out[#out + 1] = {
          cells = { key(c.x, c.y) },
          outs = { { x = c.x + STEP[back][1], y = c.y + STEP[back][2], dir = back } },
          pump = { x = c.x + 0.5, y = c.y + 0.5, dir = dir },
        }
      end
    end
  end
  return out
end

local function place_water(player, surface, area)
  local on = enabled(player.force)
  local lt, rb = area.left_top, area.right_bottom
  local wide = { { lt.x - FAR, lt.y - FAR }, { rb.x + FAR, rb.y + FAR } }
  local cliffs = on["cliff-explosives"] == true
  local blocked_tiles = water_of(surface, wide)
  for k in pairs(taken_cells(surface, wide, cliffs)) do blocked_tiles[k] = true end
  local shore = shore_of(water_of(surface, { { lt.x, lt.y }, { rb.x, rb.y } }))
  local inv = game.create_inventory(1)
  local stack = inv[1]
  local best, r, list
  for _, entry in ipairs(catalog.list("waterfield")) do
    if stack.import_stack(entry.string) == 0 then
      local ents = stack.get_blueprint_entities()
      local c = oil_cand(entry, ents)
      local at = { x = (lt.x + rb.x) / 2, y = (lt.y + rb.y) / 2 }
      local fit = c and oilfield.fit_shore(c, shore, blocked_tiles, MARGIN, at)
      if fit and (not r or fit.covered > r.covered) then best, r, list = c, fit, ents end
    end
  end
  if not best then
    inv.destroy()
    return nil, { code = "outpost_no_room" }
  end
  local busy = oilfield.world(best, r, best.busy)
  local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
  for k in pairs(busy) do
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    x, y = tonumber(x), tonumber(y)
    x1, y1, x2, y2 = math.min(x1, x), math.min(y1, y), math.max(x2, x), math.max(y2, y)
  end
  x1, y1, x2, y2 = x1 - MARGIN, y1 - MARGIN, x2 + MARGIN, y2 + MARGIN
  local water = water_of(surface, { { x1, y1 }, { x2 + 1, y2 + 1 } })
  local taken = taken_cells(surface, { { x1, y1 }, { x2 + 1, y2 + 1 } }, cliffs)
  local free = {}
  for x = x1, x2 do
    for y = y1, y2 do
      local k = key(x, y)
      if not busy[k] and not water[k] and not taken[k] then free[k] = true end
    end
  end
  local ptg = {}
  for i, e in ipairs(best.ptg) do
    local w = outpost.place(r, best.center, { x = e.x + 0.5, y = e.y + 0.5 })
    ptg[i] = { x = math.floor(w.x), y = math.floor(w.y), dir = (e.dir + r.dir) % 16 }
  end
  local inlets = oilfield.world(best, r, best.inlets)
  for k in pairs(inlets) do free[k] = nil end
  local sources = offshore_sources(player, surface, free, water, inlets)
  local laid, err = oilfield.shore_plan(sources, free, inlets, ptg, PUMPS)
  if not laid then
    inv.destroy()
    return nil, { code = err }
  end
  stack.import_stack(best.entry.string)
  local lowered = lower(stack, list, on)
  stack.build_blueprint({
    surface = surface, force = player.force, position = { r.x, r.y }, direction = r.dir,
    build_mode = defines.build_mode.forced, by_player = player,
  })
  inv.destroy()
  local feed = 0
  for k in pairs(inlets) do
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    ghost(player, surface, "pipe", tonumber(x) + 0.5, tonumber(y) + 0.5, 0, cliffs)
    feed = feed + 1
  end
  for _, u in ipairs(laid.used) do
    local p = u.source.pump
    ghost(player, surface, "offshore-pump", p.x, p.y, p.dir, cliffs)
  end
  for _, e in ipairs(laid.ents) do ghost(player, surface, e.name, e.x + 0.5, e.y + 0.5, e.dir or 0, cliffs) end
  return {
    ore = "water", covered = #laid.used, pipes = #laid.ents + feed, lowered = lowered, at = r, cand = best,
  }
end

function M.place(player, surface, area)
  local ore, tiles = dominant(surface, area)
  if not ore then
    local wells = {}
    for i, e in ipairs(surface.find_entities_filtered({ area = area, type = "resource", name = "crude-oil" })) do
      wells[i] = { x = e.position.x, y = e.position.y }
    end
    if #wells > 0 then return place_oil(player, surface, area, wells) end
    local lt, rb = area.left_top, area.right_bottom
    local range = { { lt.x, lt.y }, { rb.x, rb.y } }
    if surface.count_tiles_filtered({ area = range, collision_mask = "water_tile" }) > 0 then
      return place_water(player, surface, area)
    end
    return nil, { code = "outpost_no_ore" }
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

M.taken_cells = taken_cells
M.ghost = ghost
M.water_of = water_of

function M.cliffs(force)
  return enabled(force)["cliff-explosives"] == true
end

return M
