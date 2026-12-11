local catalog = require("core.bp_catalog")
local cityblock = require("core.cityblock")
local citywall = require("core.citywall")
local outpost = require("core.outpost")
local trunks = require("adapter.trunk")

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
local function spot(name, pos, dir) return name .. "@" .. pos.x .. "," .. pos.y .. ":" .. dir end

local function blockers_at(surface, name, pos, dir, own)
  local area = footprint(name, pos, dir)
  local mask = prototypes.entity[name].collision_mask.layers
  local wet = mask.water_tile and surface.count_tiles_filtered({ area = area, collision_mask = "water_tile" }) > 0
  local blockers = {}
  for _, e in ipairs(surface.find_entities_filtered({ area = area })) do
    local ghosted = e.type == "entity-ghost"
    local t = ghosted and e.ghost_type or e.type
    local mine = own and own[spot(ghosted and e.ghost_name or e.name, e.position, e.direction)]
    blockers[#blockers + 1] = mine and { type = t, own = true } or t
  end
  return blockers, wet
end

local function ghost(surface, force, name, pos, dir, extra, own)
  local layer = extra and extra.rail_layer and defines.rail_layer[extra.rail_layer]
  local spec = {
    name = name, position = pos, direction = dir, force = force,
    build_check_type = defines.build_check_type.manual_ghost,
  }
  -- 자리 판정은 지상 층만 보므로, 고가 층 신호는 조각이 놓는 고가 선로를 믿고 바로 놓는다.
  if layer or not surface.can_place_entity(spec) then
    if surface.find_entity(name, pos) then return true end
    -- 갈래 선로 유령이 같은 자리를 덮고 있어도 같은 이름 유령이 따로 있으면 이미 놓인 것이다.
    local same = surface.find_entities_filtered({ ghost_name = name, position = pos, radius = 0.3, limit = 1 })[1]
      or surface.find_entity({ name = "entity-ghost", quality = "normal" }, pos)
    if same and same.ghost_name == name then return true end
    if layer then
      if same then return false end
    else
      local blockers, wet = blockers_at(surface, name, pos, dir, own)
      if not citywall.placeable(name, blockers, wet) then return false, citywall.overlapped(blockers, wet) end
    end
  end
  local g = {
    name = "entity-ghost", inner_name = name, position = pos, direction = dir, force = force, rail_layer = layer,
  }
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

local function put(surface, force, key, at, skip, own)
  clean(surface, force, key, at)
  local placed, failed = 0, 0
  for _, e in ipairs(ents_of(key)) do
    if not (skip and skip[e.name]) then
      local ok, overlapped = ghost(surface, force, e.name, world(at, e), ((e.direction or 0) + at.dir) % 16, e, own)
      if ok then
        placed = placed + 1
      elseif not overlapped then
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
    local fill = l.fill and surface.find_entities_filtered({ position = { l.fill.x, l.fill.y }, radius = 0.3 }) or {}
    for _, found in ipairs(fill) do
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

local function trunk_ends()
  return { exit = catalog.get("rails_exit_mr").info.ends, entry = catalog.get("rails_entry_lm").info.ends }
end

function M.trunk(player, surface, area)
  local grid, ports = setup(surface)
  if not grid then return nil, { code = "city_no_grid" } end
  local a, b = area.left_top, area.right_bottom
  local last_err
  for _, p in ipairs(ports) do
    if p.x >= a.x and p.x <= b.x and p.y >= a.y and p.y <= b.y then
      local r, err = citywall.trunk_line(p, grid.wall, trunk_ends(), M.EXTRA)
      if r then
        grid.lines = grid.lines or {}
        local again, old
        for i, l in ipairs(grid.lines) do
          if l.port and l.port.x == r.port.x and l.port.y == r.port.y then again, old = l.goal, i end
        end
        -- 이을 하역 칸 출입구를 먼저 정해, 못 이으면 성벽·조각을 건드리지 않고 알린다.
        local plan, perr = trunks.plan_port(surface, r.port, again, true)
        if not plan then return nil, perr end
        if old then table.remove(grid.lines, old) end
        local own = {}
        for _, pc in ipairs(r.pieces) do
          for _, e in ipairs(ents_of(pc.key)) do
            own[spot(e.name, world(pc, e), ((e.direction or 0) + pc.dir) % 16)] = true
          end
        end
        local swap = citywall.swap_gate(grid, r.gate)
        if swap then clear(surface, player, KEYS.wall, grid.wall.tiles[r.gate]) end
        local failed = 0
        for _, pc in ipairs(r.pieces) do
          local _, f = put(surface, player.force, pc.key, pc, nil, own)
          failed = failed + f
        end
        r.goal = plan.goal
        grid.lines[#grid.lines + 1] = r
        if r.gate then
          grid.gates[r.gate] = true
          if swap then put(surface, player.force, KEYS.gate, grid.wall.tiles[r.gate], RAILWAY) end
        end
        local t, terr = trunks.lay(player, surface, plan.route)
        if not t then return nil, { code = terr.code, parts = terr.parts } end
        return { failed = failed, length = t.length }
      end
      last_err = err
    end
  end
  return nil, last_err or { code = "wall_no_port" }
end

return M
