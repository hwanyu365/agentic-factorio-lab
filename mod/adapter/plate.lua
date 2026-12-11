local catalog = require("core.bp_catalog")
local plate = require("core.plate")
local outpost = require("core.outpost")
local bp = require("adapter.bp")
local outposts = require("adapter.outpost")
local cities = require("adapter.cityblock")
local trunks = require("adapter.trunk")
local smelts = require("adapter.smelt")
local plateload = require("core.plateload")

local M = {}

-- 청사진 좌표는 가져올 때 옮겨질 수 있어, 묶음 정보가 아니라 가져온 건물에서 정거장을 읽는다.
local function stop_of(entry)
  for _, e in ipairs(bp.shape(entry).ents) do
    if e.name == "train-stop" then return { x = e.position.x, y = e.position.y, dir = e.direction or 0 } end
  end
end

local function key_of(item)
  for _, e in ipairs(catalog.list("plate_unload")) do
    if e.variant == item then return e end
  end
end

function M.unload(player, surface, area)
  local cell, grid = cities.cell(surface, area)
  if not cell then return nil, grid end
  if cell.key == cities.STATIONS.city_st3 then return nil, { code = "plate_unload_short" } end
  if cell.key ~= cities.STATIONS.city_st6 then return nil, { code = "plate_unload_no_station" } end
  local item = cell.plate or plate.next(plate.taken(grid.cells, cities.STATIONS.city_st6))
  local s = stop_of(catalog.get(cell.key))
  local stop = { x = cell.x + s.x, y = cell.y + s.y, dir = s.dir }
  local entry = key_of(item)
  local origin = plate.align(stop_of(entry), stop)
  local sh = bp.shape(entry)
  local cx, cy = outpost.rotate(sh.center.x, sh.center.y, origin.dir)
  local at = { x = origin.x + cx, y = origin.y + cy, dir = origin.dir }
  local want = {}
  for _, e in ipairs(sh.ents) do
    if bp.STRAIGHT[e.name] then want[#want + 1] = outpost.place(at, sh.center, e.position) end
  end
  local size = catalog.get(cities.EMPTY).info.snap.w
  local poles = {}
  for _, f in ipairs({ { type = "electric-pole" }, { ghost_type = "electric-pole" } }) do
    f.area = { { cell.x, cell.y }, { cell.x + size, cell.y + size } }
    for _, p in ipairs(surface.find_entities_filtered(f)) do
      local cb = prototypes.entity[p.name == "entity-ghost" and p.ghost_name or p.name].collision_box
      poles[#poles + 1] = { x = p.position.x, y = p.position.y, h = cb.right_bottom.x }
    end
  end
  local inv = game.create_inventory(1)
  inv[1].import_stack(entry.string)
  inv[1].blueprint_snap_to_grid = nil
  bp.put(inv[1], surface, player, at, want)
  inv.destroy()
  cell.plate = item
  local absent = bp.absent(surface, sh.ents, at, sh.center)
  return { item = item, icon = plate.icon(item), missing = plate.missing(absent, poles) }
end

-- 공개 Main Bus 칸은 제련 칸 지하 벨트 입구에서 7칸 뒤에 출구를 둔다.
local UNDER = 7
local SOUTH = 12
local NORTH = 4
local STEP = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }

local function exits_of(entry)
  local ins, outs = {}, {}
  for _, e in ipairs(bp.shape(entry).ents) do
    if e.name:find("underground%-belt") then
      local list = e.type == "output" and outs or ins
      list[#list + 1] = { x = e.position.x, y = e.position.y, dir = e.direction or 0 }
    end
  end
  local groups = {}
  for _, i in ipairs(ins) do
    local d, paired = STEP[i.dir], false
    for _, o in ipairs(outs) do
      if o.dir == i.dir then
        local k = (o.x - i.x) * d[1] + (o.y - i.y) * d[2]
        local side = (o.x - i.x) * d[2] - (o.y - i.y) * d[1]
        if k > 0 and k <= 10 and side == 0 then paired = true end
      end
    end
    if not paired then
      groups[i.dir] = groups[i.dir] or {}
      local g = groups[i.dir]
      g[#g + 1] = { x = i.x + d[1] * UNDER, y = i.y + d[2] * UNDER, dir = i.dir }
    end
  end
  local best
  for _, g in pairs(groups) do if not best or #g > #best then best = g end end
  return best or {}
end

local function rotated(list, dir)
  local out = {}
  for i, p in ipairs(list) do
    local x, y = outpost.rotate(p.x, p.y, dir)
    out[i] = { x = x, y = y }
  end
  return out
end

-- 공개 조각은 상자가 열차 왼쪽이라 우측 통행 복선의 두 차선 사이로 들어간다 → 적재부를 선로 축으로 뒤집어 오른쪽에 둔다.
-- 기관차 옆 회로는 뒤집으면 정거장 자리와 겹친다 → 화차 옆(정거장에서 기관차 한 량 뒤)부터만 뒤집는다.
local LOCO = 7

local function mirrored(entry)
  local ents = bp.shape(entry).ents
  local axis, stop
  for _, e in ipairs(ents) do
    if bp.STRAIGHT[e.name] then axis = e.position.y end
    if e.name == "train-stop" then stop = e.position.x end
  end
  local m = plateload.mirror(ents, axis, stop + LOCO)
  return { ents = m, center = outposts.center_of(m) }
end

local function provider_frame(sh)
  local maxx = -math.huge
  for _, e in ipairs(sh.ents) do
    if e.name:find("splitter") and e.direction == 12 then maxx = math.max(maxx, e.position.x) end
  end
  local inputs, track, rail = {}, nil, nil
  local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
  for _, e in ipairs(sh.ents) do
    local x, y = outpost.rotate(e.position.x, e.position.y, NORTH)
    l, t, r, b = math.min(l, x), math.min(t, y), math.max(r, x), math.max(b, y)
    if e.name:find("splitter") and e.direction == 12 and e.position.x == maxx then
      for _, dy in ipairs({ -0.5, 0.5 }) do
        local ix, iy = outpost.rotate(e.position.x + 1, e.position.y + dy, NORTH)
        inputs[#inputs + 1] = { x = ix, y = iy }
      end
    end
    if bp.STRAIGHT[e.name] then track, rail = x, y end
  end
  return { inputs = inputs, track = track, rail = rail, box = { l = l - 1, t = t - 1, r = r + 1, b = b + 1 } }
end

local function line_frame(entry)
  local lane, rail, top, bottom = -math.huge, nil, math.huge, -math.huge
  for _, e in ipairs(bp.shape(entry).ents) do
    if bp.STRAIGHT[e.name] then
      local x, y = outpost.rotate(e.position.x, e.position.y, SOUTH)
      lane, rail, top, bottom = math.max(lane, x), y, math.min(top, y - 1), math.max(bottom, y + 1)
    end
  end
  return { lane = lane, rail = rail, top = top, bottom = bottom }
end

-- 판이 서쪽으로 나가는 틀의 조각 원점을 실제 놓을 자리(청사진 가운데 기준)로 바꾼다.
local function pose(sh, origin, back, rot)
  local dir = (rot + back) % 16
  local ox, oy = outpost.rotate(origin.x, origin.y, back)
  local cx, cy = outpost.rotate(sh.center.x, sh.center.y, dir)
  return { x = ox + cx, y = oy + cy, dir = dir }
end

local function put_piece(player, surface, sh, at, string)
  local want = {}
  for _, e in ipairs(sh.ents) do
    if bp.STRAIGHT[e.name] then want[#want + 1] = outpost.place(at, sh.center, e.position) end
  end
  local inv = game.create_inventory(1)
  if string then
    inv[1].import_stack(string)
    inv[1].blueprint_snap_to_grid = nil
  else
    inv[1].set_stack({ name = "blueprint" })
    inv[1].set_blueprint_entities(sh.ents)
  end
  bp.put(inv[1], surface, player, at, want)
  inv.destroy()
  return #sh.ents - bp.count(surface, sh.ents, at, sh.center)
end

local function put_loose(player, surface, ents)
  local inv = game.create_inventory(1)
  inv[1].set_stack({ name = "blueprint" })
  inv[1].set_blueprint_entities(ents)
  local center = outposts.center_of(ents)
  local at = { x = center.x, y = center.y, dir = 0 }
  inv[1].build_blueprint({
    surface = surface, force = player.force, position = center, direction = 0,
    build_mode = defines.build_mode.forced, by_player = player,
  })
  inv.destroy()
  return #ents - bp.count(surface, ents, at, center)
end

local function provider_of(item)
  for _, e in ipairs(catalog.list("plate_load")) do
    if e.variant == item then return e end
  end
end

local function cells()
  storage.plate_cells = storage.plate_cells or {}
  storage.plate_ports = storage.plate_ports or {}
  return storage.plate_cells, storage.plate_ports
end

function M.load(player, surface, area)
  local jobs = smelts.jobs(surface, area)
  if not jobs or #jobs == 0 then return nil, { code = "plate_load_no_smelt" } end
  local j = jobs[1]
  local items = plate.products(j.smelt.key)
  local entries = items and { provider_of(items[1]), provider_of(items[2]) }
  if not entries or not entries[1] or not entries[2] then return nil, { code = "plate_load_no_smelt" } end
  local center = bp.shape(j.smelt).center
  local world = {}
  for i, e in ipairs(exits_of(j.smelt)) do
    local w = outpost.place(j.at, center, e)
    world[i] = { x = w.x, y = w.y, dir = (e.dir + j.at.dir) % 16 }
  end
  if #world == 0 then return nil, { code = "plate_load_no_smelt" } end
  local q = (12 - world[1].dir) % 16
  local back = (16 - q) % 16
  local provs = { mirrored(entries[1]), mirrored(entries[2]) }
  local canon = rotated(world, q)
  local plan = plateload.layout(canon, provider_frame(provs[1]), line_frame(catalog.get("trunk_straight")),
    items[1] ~= items[2])
  if not plan then return nil, { code = "plate_load_no_smelt" } end
  local order = {}
  for i in ipairs(canon) do order[i] = i end
  table.sort(order, function(a, b) return canon[a].y < canon[b].y end)
  local line = catalog.get("trunk_straight")
  local line_sh = bp.shape(line)
  local at_line = pose(line_sh, plan.line, back, SOUTH)
  local ports = trunks.line_ports(at_line)
  local key = j.at.x .. "," .. j.at.y
  local list, registered = cells()
  local mine = list[key]
  local best, other
  for i, p in ipairs(ports) do
    local r = trunks.plan_port(surface, p, mine and mine.goal)
    if r and (not best or r.route.length < best.route.length) then best, other = r, ports[3 - i] end
  end
  if not best then return nil, { code = "plate_load_no_route" } end
  local failed = put_piece(player, surface, line_sh, at_line, line.string)
  for i, origin in ipairs(plan.provs) do
    failed = failed + put_piece(player, surface, provs[i], pose(provs[i], origin, back, NORTH))
  end
  local ents = {}
  for _, u in ipairs(plan.used) do
    local w = world[order[u]]
    ents[#ents + 1] = {
      entity_number = #ents + 1, name = "express-underground-belt", position = { x = w.x, y = w.y },
      direction = w.dir, type = "output",
    }
  end
  for _, bl in ipairs(plan.belts) do
    local x, y = outpost.rotate(bl.x, bl.y, back)
    ents[#ents + 1] = {
      entity_number = #ents + 1, name = "express-transport-belt", position = { x = x, y = y },
      direction = (bl.dir + back) % 16,
    }
  end
  failed = failed + put_loose(player, surface, ents)
  local t, terr = trunks.lay(player, surface, best.route)
  list[key] = { goal = best.goal, port = other }
  registered[surface.index] = {}
  for _, c in pairs(list) do table.insert(registered[surface.index], c.port) end
  if not t then return nil, { code = terr.code, parts = terr.parts } end
  return plate.placed(items, failed, t.length)
end

return M
