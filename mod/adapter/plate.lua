local catalog = require("core.bp_catalog")
local plate = require("core.plate")
local outpost = require("core.outpost")
local bp = require("adapter.bp")
local outposts = require("adapter.outpost")
local cities = require("adapter.cityblock")
local trunks = require("adapter.trunk")
local smelts = require("adapter.smelt")
local plateload = require("core.plateload")
local fluidnet = require("core.fluidnet")
local oilfield = require("core.oilfield")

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

local LOADS = { "sulfuric-acid", "lubricant" }
local STRIP = 8
local REACH = 12
local STEP4 = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }

local fluid_boxes = {}
local function boxes(name)
  if fluid_boxes[name] == nil then
    local out = {}
    local p = prototypes.entity[name]
    for _, fb in ipairs(p and p.fluidbox_prototypes or {}) do
      local cs = {}
      for _, c in ipairs(fb.pipe_connections) do
        cs[#cs + 1] = {
          positions = c.positions, direction = c.direction, type = c.connection_type, max = c.max_underground_distance,
        }
      end
      out[#out + 1] = { production = fb.production_type, connections = cs }
    end
    fluid_boxes[name] = out
  end
  return fluid_boxes[name]
end

local function products(recipe)
  local out = {}
  local r = prototypes.recipe[recipe]
  for _, p in ipairs(r and r.products or {}) do
    if p.type == "fluid" then out[#out + 1] = p.name end
  end
  return out
end

local function cell(x, y) return math.floor(x) .. "," .. math.floor(y) end

local function box_cells(b, set)
  for x = math.floor(b.left_top.x + 0.01), math.ceil(b.right_bottom.x - 0.01) - 1 do
    for y = math.floor(b.left_top.y + 0.01), math.ceil(b.right_bottom.y - 0.01) - 1 do set[x .. "," .. y] = true end
  end
end

local function fluid_entry(fluid)
  for _, e in ipairs(catalog.list("fluid_load")) do
    if e.variant == fluid then return e end
  end
end

local function fluid_geo(sh, far)
  local st, rail
  for _, e in ipairs(sh.ents) do
    if e.name == "train-stop" then st = e.position end
    if bp.STRAIGHT[e.name] then rail = e.position end
  end
  local sx, sy = outpost.rotate(st.x, st.y, SOUTH)
  local rx, ry = outpost.rotate(rail.x, rail.y, SOUTH)
  local out, seen = {}, {}
  for i, b in ipairs(sh.boxes) do
    if not bp.STRAIGHT[sh.ents[i].name] then
      local ax, ay = outpost.rotate(b[1], b[2], SOUTH)
      local bx, by = outpost.rotate(b[3], b[4], SOUTH)
      local x1, x2 = far - rx + math.min(ax, bx), far - rx + math.max(ax, bx)
      local y1, y2 = math.min(ay, by) - sy, math.max(ay, by) - sy
      for x = math.floor(x1 + 0.01), math.ceil(x2 - 0.01) - 1 do
        for y = math.floor(y1 + 0.01), math.ceil(y2 - 0.01) - 1 do
          if not seen[x .. "," .. y] then
            seen[x .. "," .. y] = true
            out[#out + 1] = { x, y }
          end
        end
      end
    end
  end
  return { sx = sx, sy = sy, rx = rx, ry = ry, cells = out }
end

local function lanes(line_sh, at_line, q)
  local far, near, top, bottom, ry = math.huge, -math.huge, math.huge, -math.huge, nil
  for _, e in ipairs(line_sh.ents) do
    if bp.STRAIGHT[e.name] then
      local w = outpost.place(at_line, line_sh.center, e.position)
      local x, y = outpost.rotate(w.x, w.y, q)
      far, near = math.min(far, x), math.max(near, x)
      top, bottom, ry = math.min(top, y - 1), math.max(bottom, y + 1), y
    end
  end
  return { far = far, near = near, top = top, bottom = bottom, rail = ry }
end

local function world_rect(x1, y1, x2, y2, back)
  local ax, ay = outpost.rotate(x1, y1, back)
  local bx, by = outpost.rotate(x2, y2, back)
  return { { math.min(ax, bx), math.min(ay, by) }, { math.max(ax, bx), math.max(ay, by) } }
end

local function busy_cells(surface, lane, back, q)
  local busy, set = {}, {}
  local area = world_rect(lane.far - STRIP, lane.top, lane.near + 1, lane.bottom, back)
  for _, e in ipairs(surface.find_entities_filtered({ area = area })) do
    if not outpost.clearable(e.type, false) or e.type == "entity-ghost" then box_cells(e.bounding_box, set) end
  end
  for k in pairs(set) do
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    local cx, cy = outpost.rotate(tonumber(x) + 0.5, tonumber(y) + 0.5, q)
    busy[math.floor(cx) .. "," .. math.floor(cy)] = true
  end
  return busy
end

-- 관이 지날 수 있는 칸: 빈 칸 가운데 `own` 밖 유체 건물(유령 포함)과 맞닿지 않는 칸 → 유체가 섞이지 않는다.
function M.space(surface, rect, cliffs, own, corridor)
  local x1, y1, x2, y2 = rect[1], rect[2], rect[3], rect[4]
  local range = { { x1, y1 }, { x2 + 1, y2 + 1 } }
  local taken = outposts.taken_cells(surface, range, cliffs, true)
  local water = outposts.water_of(surface, range)
  local others, ptg, ptgs = {}, {}, {}
  for _, e in ipairs(surface.find_entities_filtered({ area = range })) do
    local name = e.type == "entity-ghost" and e.ghost_name or e.name
    if #boxes(name) > 0 then
      local set = {}
      box_cells(e.bounding_box, set)
      for k in pairs(set) do
        if not own[k] then others[k] = true end
      end
    end
    if name == "pipe-to-ground" then
      ptg[#ptg + 1] = { x = math.floor(e.position.x), y = math.floor(e.position.y), dir = e.direction }
      ptgs[cell(e.position.x, e.position.y)] = true
    end
  end
  local free = {}
  for x = x1, x2 do
    for y = y1, y2 do
      local k = x .. "," .. y
      if not taken[k] and not water[k] and not (corridor and corridor[k]) then free[k] = true end
    end
  end
  return plateload.fluid_free(free, others), ptg, ptgs
end

M.boxes = boxes
M.box_cells = box_cells

local function route_fluid(player, surface, cliffs, srcs, piece, corridor)
  local goals, own, bounds = {}, {}, { math.huge, math.huge, -math.huge, -math.huge }
  local function grow(x, y)
    bounds = { math.min(bounds[1], x), math.min(bounds[2], y), math.max(bounds[3], x), math.max(bounds[4], y) }
  end
  for _, e in ipairs(piece.sh.ents) do
    local w = outpost.place(piece.at, piece.sh.center, e.position)
    local b = outposts.box({ name = e.name, position = w, direction = ((e.direction or 0) + piece.at.dir) % 16 })
    box_cells({ left_top = { x = b[1], y = b[2] }, right_bottom = { x = b[3], y = b[4] } }, own)
    if e.name == "pipe" then
      goals[cell(w.x, w.y)] = true
      grow(w.x, w.y)
    end
  end
  for _, s in ipairs(srcs) do
    own[cell(s.x, s.y)] = true
    grow(s.x, s.y)
  end
  local x1, y1 = math.floor(bounds[1]) - REACH, math.floor(bounds[2]) - REACH
  local x2, y2 = math.floor(bounds[3]) + REACH, math.floor(bounds[4]) + REACH
  local free, ptg, ptgs = M.space(surface, { x1, y1, x2, y2 }, cliffs, own, corridor)
  for k in pairs(goals) do free[k] = nil end
  local sources = {}
  for _, s in ipairs(srcs) do
    local u, ex, ey = STEP4[s.dir], math.floor(s.x), math.floor(s.y)
    local outs = {}
    for d = 1, 10 do
      local px, py = ex + u[1] * d, ey + u[2] * d
      local ox, oy = px + u[1], py + u[2]
      if free[px .. "," .. py] and free[ox .. "," .. oy] then
        outs[#outs + 1] = { x = ox, y = oy, dir = s.dir, partner = { x = px, y = py } }
      end
      if ptgs[px .. "," .. py] then break end
    end
    sources[#sources + 1] = { cells = {}, outs = outs }
  end
  local laid = oilfield.feed(sources, free, goals, ptg)
  for _, u in ipairs(laid.used) do
    local p = u.out.partner
    outposts.ghost(player, surface, "pipe-to-ground", p.x + 0.5, p.y + 0.5, u.out.dir, cliffs)
  end
  for _, e in ipairs(laid.ents) do
    outposts.ghost(player, surface, e.name, e.x + 0.5, e.y + 0.5, e.dir or 0, cliffs)
  end
  return #srcs - #laid.used
end

local function load_fluids(player, surface, j, line_sh, at_line, back, q)
  local shape = bp.shape(j.smelt)
  local exits = {}
  for _, e in ipairs(fluidnet.exits(shape.ents, boxes, products)) do
    if e.fluid then
      local w = outpost.place(j.at, shape.center, e)
      exits[#exits + 1] = { x = w.x, y = w.y, dir = (e.dir + j.at.dir) % 16, fluid = e.fluid }
    end
  end
  local lane = lanes(line_sh, at_line, q)
  local failed, pieces = 0, {}
  local first = bp.shape(fluid_entry(LOADS[1]))
  local g = fluid_geo(first, lane.far)
  local slots = plateload.slots(busy_cells(surface, lane, back, q), math.floor(lane.top), math.ceil(lane.bottom) - 1,
    g.cells, #LOADS, (lane.rail + g.sy - g.ry) % 2)
  for k, fluid in ipairs(LOADS) do
    local entry = fluid_entry(fluid)
    local sh = bp.shape(entry)
    local s = slots[k]
    if s then
      local at = pose(sh, { x = lane.far - g.rx, y = s - g.sy }, back, SOUTH)
      failed = failed + put_piece(player, surface, sh, at, entry.string)
      pieces[#pieces + 1] = { fluid = fluid, sh = sh, at = at }
    else
      failed = failed + #sh.ents
    end
  end
  local corridor = {}
  local reach = REACH * 4
  for x = math.floor(lane.far) - 2, math.ceil(lane.near) + 1 do
    for _, span in ipairs({ { lane.top - reach, lane.top - 1 }, { lane.bottom, lane.bottom + reach } }) do
      for y = math.floor(span[1]), math.ceil(span[2]) do
        local wx, wy = outpost.rotate(x + 0.5, y + 0.5, back)
        corridor[cell(wx, wy)] = true
      end
    end
  end
  local cliffs = outposts.cliffs(player.force)
  for _, piece in ipairs(pieces) do
    local srcs = {}
    for _, e in ipairs(exits) do
      if e.fluid == piece.fluid then srcs[#srcs + 1] = e end
    end
    if #srcs == 0 then
      failed = failed + 1
    else
      failed = failed + route_fluid(player, surface, cliffs, srcs, piece, corridor)
    end
  end
  return failed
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
  if j.smelt.kind == "refine" then failed = failed + load_fluids(player, surface, j, line_sh, at_line, back, q) end
  return plate.placed(items, failed, t.length)
end

return M
