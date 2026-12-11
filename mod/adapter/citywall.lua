local catalog = require("core.bp_catalog")
local cityblock = require("core.cityblock")
local citywall = require("core.citywall")
local outpost = require("core.outpost")

local M = {}

M.EXTRA = 10
local KEYS = citywall.KEYS
local RAILWAY = { ["straight-rail"] = true, ["rail-signal"] = true, ["rail-chain-signal"] = true }

local cache = {}

local function ents_of(key)
  if cache[key] then return cache[key] end
  local inv = game.create_inventory(1)
  inv[1].import_stack(catalog.get(key).string)
  local ents = {}
  -- 고가 선로 유령이 먼저 자리를 차지하면 받침 유령을 놓을 수 없다.
  for _, first in ipairs({ true, false }) do
    for _, e in ipairs(inv[1].get_blueprint_entities() or {}) do
      if (e.name == "rail-support") == first then ents[#ents + 1] = e end
    end
  end
  cache[key] = ents
  inv.destroy()
  return cache[key]
end

local function world(at, e)
  local x, y = outpost.rotate(e.position.x, e.position.y, at.dir)
  return { x = at.x + x, y = at.y + y }
end

local function footprint(name, pos, dir)
  local box = prototypes.entity[name].collision_box
  local w, h = box.right_bottom.x - box.left_top.x, box.right_bottom.y - box.left_top.y
  if dir % 8 == 4 then w, h = h, w end
  return { { pos.x - w / 2 + 0.01, pos.y - h / 2 + 0.01 }, { pos.x + w / 2 - 0.01, pos.y + h / 2 - 0.01 } }
end

-- 나무·바위가 덮은 자리는 수동 유령 판정이 막으므로, 막는 것이 철거 표시 대상뿐이면 유령을 놓는다.
local function only_cleared(surface, name, pos, dir)
  local area = footprint(name, pos, dir)
  local mask = prototypes.entity[name].collision_mask.layers
  local wet = mask.water_tile and surface.count_tiles_filtered({ area = area, collision_mask = "water_tile" }) > 0
  local blockers = {}
  for _, e in ipairs(surface.find_entities_filtered({ area = area })) do blockers[#blockers + 1] = e.type end
  return citywall.placeable(name, blockers, wet)
end

local function ghost(surface, force, name, pos, dir, extra)
  local spec = {
    name = name, position = pos, direction = dir, force = force,
    build_check_type = defines.build_check_type.manual_ghost,
  }
  if not surface.can_place_entity(spec) then
    local same = surface.find_entity(name, pos)
      or surface.find_entity({ name = "entity-ghost", quality = "normal" }, pos)
    if same then return same.name == name or same.ghost_name == name end
    if not only_cleared(surface, name, pos, dir) then return false end
  end
  local g = { name = "entity-ghost", inner_name = name, position = pos, direction = dir, force = force }
  if extra and extra.type then g.type = extra.type end
  return surface.create_entity(g) ~= nil
end

local function clean(surface, force, key, at)
  local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
  for _, e in ipairs(ents_of(key)) do
    local w = world(at, e)
    l, t, r, b = math.min(l, w.x), math.min(t, w.y), math.max(r, w.x), math.max(b, w.y)
  end
  local box = { { l - 2, t - 2 }, { r + 2, b + 2 } }
  for _, e in ipairs(surface.find_entities_filtered({ area = box, type = { "tree", "simple-entity" } })) do
    e.order_deconstruction(force)
  end
end

local function put(surface, force, key, at, skip)
  clean(surface, force, key, at)
  local placed, failed = 0, 0
  for _, e in ipairs(ents_of(key)) do
    if not (skip and skip[e.name]) then
      if ghost(surface, force, e.name, world(at, e), ((e.direction or 0) + at.dir) % 16, e) then
        placed = placed + 1
      else
        failed = failed + 1
      end
    end
  end
  return placed, failed
end

local function clear(surface, player, key, at)
  for _, e in ipairs(ents_of(key)) do
    for _, found in ipairs(surface.find_entities_filtered({ position = world(at, e), radius = 0.3 })) do
      local name = found.name == "entity-ghost" and found.ghost_name or found.name
      if name == e.name then
        if found.name == "entity-ghost" then found.destroy() else found.order_deconstruction(player.force, player) end
      end
    end
  end
end

local function setup(surface)
  local grid = storage.cityblock and storage.cityblock[surface.index]
  if not grid then return nil end
  local empty = catalog.get("mixed_empty")
  local ports = cityblock.edge_ports(grid, empty.info.ends)
  grid.wall = grid.wall or citywall.ring(grid, { min = empty.info.min, max = empty.info.max }, ports)
  grid.gates = grid.gates or {}
  return grid, ports
end

local function arty_at(a)
  local min = catalog.get(KEYS.arty).info.min
  return { x = a.x + 4 - math.floor(min.x), y = a.y + 4 - math.floor(min.y), dir = 0 }
end

local function fill_of(port, r)
  local fx, fy = outpost.rotate(0, r.lead - citywall.STEP * r.length - 1, port.dir)
  return { x = port.x + fx, y = port.y + fy, dir = port.dir }
end

function M.teardown(player, surface, grid)
  if not grid.wall then return 0 end
  local spots = citywall.teardown(grid)
  for _, s in ipairs(spots) do clear(surface, player, s.key, s.square and arty_at(s) or s) end
  for _, l in ipairs(grid.lines or {}) do
    for _, found in ipairs(surface.find_entities_filtered({ position = { l.fill.x, l.fill.y }, radius = 0.3 })) do
      if (found.name == "entity-ghost" and found.ghost_name or found.name) == "straight-rail" then
        if found.name == "entity-ghost" then found.destroy() else found.order_deconstruction(player.force, player) end
      end
    end
  end
  return #spots
end

function M.wall(player, surface)
  local grid = setup(surface)
  if not grid then return nil, { code = "city_no_grid" } end
  local placed, failed = 0, 0
  for i, t in ipairs(grid.wall.tiles) do
    local key = citywall.tile_key(grid, i)
    local p, f = put(surface, player.force, key, t, key == KEYS.gate and RAILWAY or nil)
    placed, failed = placed + p, failed + f
  end
  for _, m in ipairs(grid.wall.maint) do
    local p, f = put(surface, player.force, KEYS.maint, m)
    placed, failed = placed + p, failed + f
  end
  local arty = 0
  if player.force.technologies["artillery"].researched then
    for _, a in ipairs(grid.wall.arty) do
      local p, f = put(surface, player.force, KEYS.arty, arty_at(a))
      placed, failed = placed + p, failed + f
      arty = arty + 1
    end
  end
  grid.walled = true
  return {
    tiles = #grid.wall.tiles, placed = placed, failed = failed, maint = #grid.wall.maint, arty = arty,
  }
end

function M.line(player, surface, area)
  local grid, ports = setup(surface)
  if not grid then return nil, { code = "city_no_grid" } end
  local lines, failed, last_err = 0, 0, nil
  for _, p in ipairs(ports) do
    local a, b = area.left_top, area.right_bottom
    if p.x >= a.x and p.x <= b.x and p.y >= a.y and p.y <= b.y then
      local r, err = citywall.line(p, grid.wall, M.EXTRA)
      if r then
        local swap = citywall.swap_gate(grid, r.gate)
        if swap then clear(surface, player, KEYS.wall, grid.wall.tiles[r.gate]) end
        for _, pc in ipairs(r.pieces) do
          local _, f = put(surface, player.force, pc.key, pc)
          failed = failed + f
        end
        r.fill = fill_of(p, r)
        ghost(surface, player.force, "straight-rail", r.fill, r.fill.dir)
        grid.lines = grid.lines or {}
        grid.lines[#grid.lines + 1] = r
        if r.gate then
          grid.gates[r.gate] = true
          if swap then put(surface, player.force, KEYS.gate, grid.wall.tiles[r.gate], RAILWAY) end
        end
        lines = lines + 1
      else
        last_err = err
      end
    end
  end
  if lines == 0 then return nil, last_err or { code = "wall_no_port" } end
  return { lines = lines, failed = failed }
end

return M
