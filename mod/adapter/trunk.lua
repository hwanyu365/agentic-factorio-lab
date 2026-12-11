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
  -- 건물은 경로가 지나는 칸만 처음 물을 때 찾는다 → 넓은 상자의 건물을 모두 읽으면 성 하나가 통째로 들어온다.
  return setmetatable(out, { __index = function(t, k)
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    local hit = false
    for _, e in ipairs(surface.find_entities_filtered({ area = { { x + 0.1, y + 0.1 }, { x + 0.9, y + 0.9 } } })) do
      if trunk.solid(e.type, e.type == "entity-ghost" and e.ghost_type or nil) then hit = true break end
    end
    t[k] = hit
    return hit
  end })
end

local SUPPLY = "Mining Base Supply"


local function mine_of(stop)
  local name = stop_name(stop)
  for _, entry in ipairs(outpost.bases(catalog.list)) do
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

function M.connect(player, surface, mine_stop)
  local mine, mine_bp = mine_of(mine_stop)
  if not mine then return nil, { code = "trunk_no_outpost" } end
  local unload, unload_bp = outpost.unload_for(mine_bp.name, catalog.list("unload"))
  if not unload then return nil, { code = "trunk_no_unload" } end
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
  return M.lay(player, surface, best)
end

-- 하역 칸 출입구 앞 두 선로 자리에 선로가 있으면 다른 간선이 쓰는 출입구다.
local RAILS = { "straight-rail", "curved-rail-a", "curved-rail-b", "half-diagonal-rail" }

local function taken(surface, port)
  local f = trunk.front(port)
  local across = (port.dir == 0 or port.dir == 8) and { 3.5, 0.5 } or { 0.5, 3.5 }
  local area = { { f.x - across[1], f.y - across[2] }, { f.x + across[1], f.y + across[2] } }
  return surface.count_entities_filtered({ area = area, type = RAILS, limit = 1 }) > 0
    or surface.count_entities_filtered({ area = area, ghost_type = RAILS, limit = 1 }) > 0
end

-- 같은 끝을 다시 끌면 지난번 출입구로 잇는다 → 자기 간선이 그 출입구를 쓰고 있어 건너뛰면 간선이 둘이 된다.
function M.plan_port(surface, start, again, plates)
  if again then
    local r = trunk.route(start, again, pieces(), blocked(surface, start, again))
    if not r then return nil, { code = "trunk_no_route" } end
    return { route = r, goal = again }
  end
  local unload, loads, used = {}, {}, {}
  local function add(list, g)
    list[#list + 1] = g
    if taken(surface, g) then
      local f = trunk.front(g)
      used[f.x .. "," .. f.y] = true
    end
  end
  for _, entry in ipairs(catalog.list("unload")) do
    local s = shape(entry)
    for _, stop_bp in ipairs(entry.info.stops) do
      for _, stop in ipairs(find_stops(surface, nil, stop_bp.name)) do
        for _, g in ipairs(world_ports(s, stop_bp, stop)) do add(unload, g) end
      end
    end
  end
  for _, g in ipairs(plates and storage.plate_ports and storage.plate_ports[surface.index] or {}) do add(loads, g) end
  local goals = trunk.goals(unload, loads, used)
  if #goals == 0 then return nil, { code = "trunk_no_unload" } end
  if #trunk.free(goals, used) == 0 then return nil, { code = "trunk_unload_full" } end
  local r, goal = trunk.pick(start, goals, used, pieces(), function(g) return blocked(surface, start, g) end)
  if not r then return nil, { code = "trunk_no_route" } end
  return { route = r, goal = goal }
end

function M.line_ports(at)
  local s = shape(catalog.get("trunk_straight"))
  local out = {}
  for _, p in ipairs(s.ports) do
    local w = outpost.place(at, s.center, p)
    out[#out + 1] = { x = w.x, y = w.y, dir = (p.dir + at.dir) % 16 }
  end
  return out
end

function M.lay(player, surface, best)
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
  for _, entry in ipairs(outpost.bases(catalog.list)) do
    for _, s in ipairs(entry.info.stops) do
      if s.name ~= "Mining Base Supply" then
        local found = find_stops(surface, area, s.name)
        if found[1] then return found[1] end
      end
    end
  end
end

return M
