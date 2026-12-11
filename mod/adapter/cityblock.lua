local catalog = require("core.bp_catalog")
local cityblock = require("core.cityblock")
local bp = require("adapter.bp")
local outposts = require("adapter.outpost")
local walls = require("adapter.citywall")

local M = {}

M.EMPTY = "mixed_empty"
M.STATIONS = { city_st6 = "mixed_6car_1st", city_st3 = "mixed_3car_3st" }

local shapes = {}

local function shape(key)
  local s = shapes[key]
  if s then return s end
  local entry = catalog.get(key)
  local inv = game.create_inventory(1)
  inv[1].import_stack(entry.string)
  local ents = inv[1].get_blueprint_entities()
  inv.destroy()
  local rails = {}
  for _, e in ipairs(ents) do if bp.STRAIGHT[e.name] then rails[#rails + 1] = e.position end end
  s = {
    entry = entry, ents = ents, rails = rails, center = outposts.center_of(ents),
    size = entry.info.snap.w, min = entry.info.min, max = entry.info.max,
  }
  shapes[key] = s
  return s
end

local function field(surface, area, sh)
  local margin = math.max(-sh.min.x, -sh.min.y, sh.max.x - sh.size, sh.max.y - sh.size) + sh.size
  local box = { { area.x1 - margin, area.y1 - margin }, { area.x2 + margin, area.y2 + margin } }
  local water, ore = {}, {}
  for _, t in ipairs(surface.find_tiles_filtered({ area = box, collision_mask = "water_tile" })) do
    water[t.position.x .. "," .. t.position.y] = true
  end
  for _, e in ipairs(surface.find_entities_filtered({ area = box, type = "resource" })) do
    ore[math.floor(e.position.x) .. "," .. math.floor(e.position.y)] = true
  end
  return { water = water, ore = ore }
end

local function build(player, surface, key, cell)
  local sh = shape(key)
  local inv = game.create_inventory(1)
  inv[1].import_stack(sh.entry.string)
  inv[1].blueprint_snap_to_grid = nil
  local at = { x = sh.center.x + cell.x, y = sh.center.y + cell.y, dir = 0 }
  local ok = bp.put(inv[1], surface, player, at, bp.world_rails(sh.rails, function(e)
    return { x = e.x + cell.x, y = e.y + cell.y }
  end))
  inv.destroy()
  return ok
end

local function grids()
  storage.cityblock = storage.cityblock or {}
  return storage.cityblock
end

local function mark(surface, ports, grid)
  for _, id in ipairs(grid.marks or {}) do
    local r = rendering.get_object_by_id(id)
    if r then r.destroy() end
  end
  grid.marks = {}
  for _, p in ipairs(ports) do
    local r = rendering.draw_circle({
      color = { 0.2, 0.9, 0.3 }, radius = 2, width = 4, filled = false, target = { p.x, p.y }, surface = surface,
    })
    grid.marks[#grid.marks + 1] = r.id
  end
end

function M.unlocked(force)
  return force.recipes["rail-ramp"] ~= nil and force.recipes["rail-ramp"].enabled
end

function M.lay(player, surface, area)
  if not M.unlocked(player.force) then return nil, { code = "city_needs_elevated" } end
  local sh = shape(M.EMPTY)
  local a = { x1 = math.floor(area.left_top.x), y1 = math.floor(area.left_top.y),
    x2 = math.floor(area.right_bottom.x), y2 = math.floor(area.right_bottom.y) }
  local grid, err = cityblock.layout(a, sh, field(surface, a, sh))
  if not grid then return nil, err end
  local old = grids()[surface.index]
  local unwalled = old and walls.teardown(player, surface, old) or 0
  local placed, blocked, skipped = 0, 0, 0
  for _, c in ipairs(grid.cells) do
    if c.skip then
      skipped = skipped + 1
    else
      c.key = M.EMPTY
      placed = placed + 1
      if not build(player, surface, M.EMPTY, c) then blocked = blocked + 1 end
    end
  end
  local ports = cityblock.edge_ports(grid, sh.entry.info.ends)
  grids()[surface.index] = grid
  mark(surface, ports, grid)
  return { cells = placed, skipped = skipped, blocked = blocked, ports = #ports, unwalled = unwalled }
end

local function key_of(e)
  return e.name .. "@" .. e.x .. "," .. e.y .. "/" .. (e.direction or 0)
end

local function world_set(key, cell)
  local out = {}
  for _, e in ipairs(shape(key).ents) do
    local w = { name = e.name, x = e.position.x + cell.x, y = e.position.y + cell.y, direction = e.direction }
    out[key_of(w)] = w
  end
  return out
end

function M.cell(surface, area)
  local grid = grids()[surface.index]
  if not grid then return nil, { code = "city_no_grid" } end
  local sh = shape(M.EMPTY)
  local q = cityblock.square(sh)
  local mid = { x = (area.left_top.x + area.right_bottom.x) / 2, y = (area.left_top.y + area.right_bottom.y) / 2 }
  local cell = cityblock.cell_at(grid, sh.size, q, mid)
  if not cell then return nil, { code = "city_no_cell" } end
  return cell, grid
end

function M.station(player, surface, area, purpose)
  local cell, err = M.cell(surface, area)
  if not cell then return nil, err end
  local key = M.STATIONS[purpose]
  local new = world_set(key, cell)
  for k, e in pairs(world_set(cell.key or M.EMPTY, cell)) do
    if not new[k] then
      for _, found in ipairs(surface.find_entities_filtered({ position = { e.x, e.y }, radius = 0.1 })) do
        local name = found.name == "entity-ghost" and found.ghost_name or found.name
        if name == e.name and found.direction == (e.direction or 0) then
          if found.name == "entity-ghost" then found.destroy() else found.order_deconstruction(player.force, player) end
        end
      end
    end
  end
  cell.key = key
  cell.plate = nil
  local ok = build(player, surface, key, cell)
  return { blocked = ok and 0 or 1, stops = #catalog.get(key).info.stops }
end

return M
