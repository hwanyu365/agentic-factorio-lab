local catalog = require("core.bp_catalog")
local outpost = require("core.outpost")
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

function M.place(player, surface, area)
  local ore, tiles = dominant(surface, area)
  if not ore then return nil, { code = "outpost_no_ore" } end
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
  local list = ents[best]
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
  stack.build_blueprint({
    surface = surface, force = player.force, position = { r.x, r.y }, direction = r.dir,
    build_mode = defines.build_mode.forced, by_player = player,
  })
  inv.destroy()
  return { ore = ore, covered = r.covered, total = #best.drills, lowered = lowered, at = r, cand = best }
end

return M
