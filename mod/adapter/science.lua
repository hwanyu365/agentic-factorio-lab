local catalog = require("core.bp_catalog")
local cityblock = require("core.cityblock")
local science = require("core.science")
local solar = require("core.solar")
local beltroute = require("core.beltroute")
local bp = require("adapter.bp")
local fluidnet = require("core.fluidnet")
local oilfield = require("core.oilfield")
local outposts = require("adapter.outpost")
local plates = require("adapter.plate")

local M = {}

M.EMPTY = "mixed_empty"
M.LAB_PIECE = 35

local function bounds(entry)
  local L, T, R, B = math.huge, math.huge, -math.huge, -math.huge
  for _, b in ipairs(bp.shape(entry).boxes) do
    L, T = math.min(L, math.floor(b[1])), math.min(T, math.floor(b[2]))
    R, B = math.max(R, math.ceil(b[3])), math.max(B, math.ceil(b[4]))
  end
  return { l = L, t = T, w = R - L, h = B - T }
end

M.BRIDGE = "medium-electric-pole"

local function reach(name)
  local p = prototypes.entity[name]
  return p and p.type == "electric-pole" and p.get_max_wire_distance() or nil
end

-- 청사진 좌표 p 는 놓은 뒤 at + (p - center) 다 → 전신주·상자를 세계 좌표로 옮겨 모은다.
local function collect(entry, at, center, poles, boxes)
  local sh = bp.shape(entry)
  local dx, dy = at.x - center.x, at.y - center.y
  for _, e in ipairs(sh.ents) do
    local r = reach(e.name)
    if r then poles[#poles + 1] = { x = e.position.x + dx, y = e.position.y + dy, reach = r } end
  end
  for _, b in ipairs(sh.boxes) do boxes[#boxes + 1] = { b[1] + dx, b[2] + dy, b[3] + dx, b[4] + dy } end
end

-- 격자 맞춤이 없는 모듈은 상자 왼쪽 위가 칸 자리 pos 에 오도록 놓기 가운데를 옮긴다.
local function place(player, surface, entry, cell, pos, poles, boxes)
  local sh, bd = bp.shape(entry), bounds(entry)
  local at = { x = cell.x + pos.x + sh.center.x - bd.l, y = cell.y + pos.y + sh.center.y - bd.t }
  collect(entry, at, sh.center, poles, boxes)
  local n, total, d = bp.place_counted(entry.string, surface, player, at, sh.center)
  cell.inputs = cell.inputs or {}
  local moved = { x = at.x + d.x, y = at.y + d.y }
  for _, i in ipairs(beltroute.inputs(entry.info and entry.info.belts or {}, sh.ents, moved, sh.center)) do
    cell.inputs[#cell.inputs + 1] = i
  end
  return n, total
end

-- 공개 모듈은 칸 둘레 전신주에 닿는 전신주가 없다 → 묶음마다 칸 전신주에서 중형 전신주를 잇는다.
local function power(player, surface, empty, cell, poles, boxes)
  local starts = {}
  collect(empty, cell, { x = 0, y = 0 }, starts, boxes)
  local r = reach(M.BRIDGE)
  local made, lost = 0, 0
  for _, group in ipairs(science.components(poles)) do
    local path = science.feed(starts, group, r, boxes)
    if not path then
      lost = lost + 1
    else
      for _, p in ipairs(path) do
        local g = surface.create_entity({
          name = "entity-ghost", inner_name = M.BRIDGE, position = { p.x, p.y }, force = player.force, player = player,
        })
        if g then made = made + 1 end
        boxes[#boxes + 1] = { p.x - 0.5, p.y - 0.5, p.x + 0.5, p.y + 0.5 }
      end
    end
  end
  return made, lost
end

local function cells_in(grid, q, size, area)
  local out = {}
  for _, c in ipairs(grid.cells) do
    local x, y = c.x + q.x, c.y + q.y
    if not c.skip and x < area.right_bottom.x and x + size > area.left_top.x
      and y < area.right_bottom.y and y + size > area.left_top.y then
      out[#out + 1] = c
    end
  end
  table.sort(out, function(a, b) return a.y < b.y or (a.y == b.y and a.x < b.x) end)
  return out
end

local function set(t)
  local out = {}
  for k in pairs(t or {}) do out[k] = true end
  return out
end

-- 레시피는 필요한 품목만 원형에서 읽는다.
local function recipes()
  return setmetatable({}, { __index = function(t, item)
    local r, v = prototypes.recipe[item], false
    if r then
      local out = 0
      for _, p in ipairs(r.products) do
        if p.name == item then out = out + (p.amount or (p.amount_min + p.amount_max) / 2) * (p.probability or 1) end
      end
      if out > 0 then
        local ing = {}
        for _, i in ipairs(r.ingredients) do ing[#ing + 1] = { i.name, i.amount } end
        v = { out = out, ing = ing }
      end
    end
    t[item] = v
    return v
  end })
end

local function intermediates(spm)
  local packs, mods = {}, {}
  for _, e in ipairs(catalog.list("science")) do
    packs[#packs + 1] = { item = e.variant, rate = spm / 60, inside = set(e.info.recipes) }
  end
  for _, e in ipairs(catalog.list("intermediate")) do
    mods[#mods + 1] = { key = e.key, item = e.variant, rate = e.rate, inside = set(e.info.recipes) }
  end
  local given = science.given({ catalog.list("plate_unload"), catalog.list("unload") })
  return science.demand(recipes(), packs, mods, given)
end

local function research(force)
  local r = force.current_research
  local unit = r and r.research_unit_energy / 60 or 60
  return unit, 1 + force.laboratory_speed_modifier
end

function M.district(player, surface, area, spm)
  if not spm or spm <= 0 then return nil, { code = "science_no_target" } end
  local grid = storage.cityblock and storage.cityblock[surface.index]
  if not grid then return nil, { code = "city_no_grid" } end
  local empty = catalog.get(M.EMPTY)
  local size = empty.info.snap.w
  local q = cityblock.square({ size = size, min = empty.info.min, max = empty.info.max })
  local free = {}
  for _, c in ipairs(cells_in(grid, q, size, area)) do
    if science.usable(c, M.EMPTY) then free[#free + 1] = c end
  end
  if #free == 0 then return nil, { code = "science_no_cell" } end
  local square = solar.free_square(bp.shape(empty).boxes)
  if not square then return nil, { code = "solar_no_space" } end
  local wants, sizes = {}, {}
  for _, e in ipairs(catalog.list("science")) do
    local bd = bounds(e)
    local _, cap = science.stack(square, bd.w, bd.h, 0)
    wants[#wants + 1] = { key = e.key, n = science.modules(spm, e.rate), cap = cap }
    sizes[e.key] = bd
  end
  local lab, lab_end = catalog.get("labs_tile"), catalog.get("labs_tile_end")
  local lb = bounds(lab)
  local unit, speed = research(player.force)
  local pieces = math.ceil(science.labs(spm, unit, speed) / M.LAB_PIECE)
  wants[#wants + 1] = { key = "labs", n = pieces, cap = #science.rows(square, lb.w, lb.h, math.huge) }
  local inter = intermediates(spm)
  for _, e in ipairs(catalog.list("intermediate")) do
    local bd = bounds(e)
    local _, cap = science.stack(square, bd.w, bd.h, 0)
    wants[#wants + 1] = { key = e.key, n = inter.counts[e.key], cap = cap }
    sizes[e.key] = bd
  end
  local jobs, short = science.assign(free, wants)
  local placed, failed, modules, labs, bridges, unpowered = 0, 0, 0, 0, 0, 0
  for _, j in ipairs(jobs) do
    local poles, boxes = {}, {}
    local list
    if j.key == "labs" then
      list = science.rows(square, lb.w, lb.h, j.n)
      labs = labs + j.n
    else
      list = science.stack(square, sizes[j.key].w, sizes[j.key].h, j.n)
      modules = modules + j.n
    end
    for _, pos in ipairs(list) do
      local entry = j.key == "labs" and (pos.last and lab_end or lab) or catalog.get(j.key)
      local n, total = place(player, surface, entry, j.cell, pos, poles, boxes)
      placed, failed = placed + n, failed + (total - n)
    end
    local made, lost = power(player, surface, empty, j.cell, poles, boxes)
    bridges, unpowered = bridges + made, unpowered + lost
    j.cell.science = j.key
    local icon = j.key == "labs" and "[entity=lab]" or ("[item=" .. catalog.get(j.key).variant .. "]")
    rendering.draw_text({
      text = icon, surface = surface, use_rich_text = true, scale = 8, color = { 1, 1, 1 },
      target = { j.cell.x + square.x + square.size / 2, j.cell.y + square.y - 6 }, alignment = "center",
    })
  end
  return {
    cells = #jobs, modules = modules, labs = labs * M.LAB_PIECE, short = short, placed = placed, failed = failed,
    bridges = bridges, unpowered = unpowered, lacking = inter.lacking,
  }
end

M.FLUIDS = { "sulfuric-acid", "lubricant" }
M.FLUID_MARGIN = 20

local function key(x, y) return math.floor(x) .. "," .. math.floor(y) end

local function inputs(recipe)
  local out = {}
  local r = prototypes.recipe[recipe]
  for _, i in ipairs(r and r.ingredients or {}) do
    if i.type == "fluid" then out[#out + 1] = i.name end
  end
  return out
end

local function world_ents(surface, c, size)
  local out = {}
  for _, e in ipairs(surface.find_entities_filtered({ area = { { c.x, c.y }, { c.x + size, c.y + size } } })) do
    local ghost = e.type == "entity-ghost"
    local name = ghost and e.ghost_name or e.name
    if #plates.boxes(name) > 0 then
      local recipe
      if (ghost and e.ghost_type or e.type) == "assembling-machine" then
        local r = e.get_recipe()
        recipe = r and r.name
      end
      out[#out + 1] = {
        name = name, position = { x = e.position.x, y = e.position.y }, direction = e.direction, recipe = recipe,
        box = e.bounding_box,
      }
    end
  end
  return out
end

M.PIPE_EXTENT = 300
M.POLE_REACH = 24

local function tiles_box(list, ents, b)
  for _, m in ipairs(list) do
    local bb = ents[m].box
    local x1, y1 = math.floor(bb.left_top.x + 0.01), math.floor(bb.left_top.y + 0.01)
    local x2, y2 = math.ceil(bb.right_bottom.x - 0.01) - 1, math.ceil(bb.right_bottom.y - 0.01) - 1
    b = b and { math.min(b[1], x1), math.min(b[2], y1), math.max(b[3], x2), math.max(b[4], y2) } or { x1, y1, x2, y2 }
  end
  return b
end

-- 펌프 옆 빈 칸에 중형 전신주를 두고, 가까운 전신주에서 그 자리까지 중형 전신주를 잇는다.
local function power_pump(player, surface, pump)
  local cx, cy = (pump.x + pump.x2) / 2 + 0.5, (pump.y + pump.y2) / 2 + 0.5
  local r = M.POLE_REACH
  local area = { { cx - r, cy - r }, { cx + r, cy + r } }
  local starts, boxes = {}, {}
  for _, e in ipairs(surface.find_entities_filtered({ area = area })) do
    local name = e.type == "entity-ghost" and e.ghost_name or e.name
    local wire = reach(name)
    if wire then starts[#starts + 1] = { x = e.position.x, y = e.position.y, reach = wire } end
    local b = e.bounding_box
    boxes[#boxes + 1] = { b.left_top.x, b.left_top.y, b.right_bottom.x, b.right_bottom.y }
  end
  local target
  for _, d in ipairs({ { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 }, { -1, -1 }, { 1, 1 }, { -1, 1 }, { 1, -1 } }) do
    if not target then
      for _, t in ipairs({ { pump.x, pump.y }, { pump.x2, pump.y2 } }) do
        local x, y = t[1] + d[1] + 0.5, t[2] + d[2] + 0.5
        local hit = surface.find_entities_filtered({ area = { { x - 0.4, y - 0.4 }, { x + 0.4, y + 0.4 } } })
        local tile = surface.get_tile(x, y)
        if not target and #hit == 0 and not tile.collides_with("water_tile") then target = { x = x, y = y } end
      end
    end
  end
  if not target or #starts == 0 then return false end
  target.reach = reach(M.BRIDGE)
  local path = science.feed(starts, { target }, target.reach, boxes)
  if not path then return false end
  path[#path + 1] = target
  for _, p in ipairs(path) do
    surface.create_entity({
      name = "entity-ghost", inner_name = M.BRIDGE, position = { p.x, p.y }, force = player.force, player = player,
    })
  end
  return true
end

-- 펌프는 전신주에서 이을 수 있는 자리를 먼저 고른다 → 빈 칸 한가운데 펌프는 전력을 받지 못한다.
local function near_pole(surface, rect)
  local cell, r = 16, M.POLE_REACH - 4
  local buckets = {}
  local area = { { rect[1] - r, rect[2] - r }, { rect[3] + r, rect[4] + r } }
  for _, e in ipairs(surface.find_entities_filtered({ area = area })) do
    local name = e.type == "entity-ghost" and e.ghost_name or e.name
    if reach(name) then
      local k = math.floor(e.position.x / cell) .. "," .. math.floor(e.position.y / cell)
      buckets[k] = buckets[k] or {}
      table.insert(buckets[k], e.position)
    end
  end
  return function(x, y)
    local bx, by = math.floor(x / cell), math.floor(y / cell)
    for dx = -2, 2 do
      for dy = -2, 2 do
        for _, p in ipairs(buckets[(bx + dx) .. "," .. (by + dy)] or {}) do
          if (p.x - x - 0.5) ^ 2 + (p.y - y - 0.5) ^ 2 <= r * r then return true end
        end
      end
    end
    return false
  end
end

-- 모듈 관망 하나를 같은 유체 하역 칸의 탱크 관망까지 잇고, 관 구간이 한계를 넘으면 펌프로 나눈다.
local function feed_net(player, surface, cliffs, net, ents, tanks, own_base)
  local own = {}
  for k in pairs(own_base) do own[k] = true end
  for _, m in ipairs(net.members) do plates.box_cells(ents[m].box, own) end
  local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
  local function grow(x, y)
    x1, y1, x2, y2 = math.min(x1, x), math.min(y1, y), math.max(x2, x), math.max(y2, y)
  end
  local outs = {}
  for _, sd in ipairs(net.sides) do
    outs[#outs + 1] = { x = math.floor(sd.x), y = math.floor(sd.y), dir = sd.dir }
    grow(sd.x, sd.y)
  end
  local goal, at = {}, {}
  for _, t in ipairs(tanks) do
    for k, p in pairs(t.cells) do
      goal[k] = true
      at[k] = t
      grow(p.x, p.y)
    end
  end
  local m = M.FLUID_MARGIN
  local rect = { math.floor(x1) - m, math.floor(y1) - m, math.floor(x2) + m, math.floor(y2) + m }
  local free, ptg = plates.space(surface, rect, cliffs, own)
  local laid = oilfield.feed({ { cells = {}, outs = outs } }, free, goal, ptg)
  if #laid.used == 0 then return nil end
  local hit = fluidnet.touch(laid.ents[#laid.ents], at)
  if not hit then return nil end
  local head = tiles_box(net.members, ents)
  local prefer = near_pole(surface, rect)
  local cut = oilfield.cut(laid.ents, laid.used[1].out.dir, head, hit.box, free, M.PIPE_EXTENT, prefer)
  if not cut then return nil end
  hit.box = cut.tail
  for _, e in ipairs(cut.ents) do
    if e.name == "pump" then
      outposts.ghost(player, surface, "pump", (e.x + e.x2) / 2 + 0.5, (e.y + e.y2) / 2 + 0.5, e.dir, cliffs)
    else
      outposts.ghost(player, surface, e.name, e.x + 0.5, e.y + 0.5, e.dir or 0, cliffs)
    end
  end
  local unpowered = 0
  for _, pump in ipairs(cut.pumps) do
    if not power_pump(player, surface, pump) then unpowered = unpowered + 1 end
  end
  return #cut.pumps, unpowered
end

-- 과학 칸 모듈 관망 가운데 황산·윤활유를 받는 관망을 같은 유체 하역 칸 관망과 관으로 잇는다 (FR#65, D#289).
function M.fluids(player, surface)
  local out = { fed = 0, lost = 0, pumps = 0, unpowered = 0 }
  local grid = storage.cityblock and storage.cityblock[surface.index]
  if not grid then return out end
  local size = catalog.get(M.EMPTY).info.snap.w
  local cliffs = outposts.cliffs(player.force)
  for _, fluid in ipairs(M.FLUIDS) do
    local tanks, own = {}, {}
    for _, c in ipairs(grid.cells) do
      if c.plate == fluid then
        local ents = world_ents(surface, c, size)
        for _, n in ipairs(fluidnet.nets(ents, plates.boxes)) do
          local cells = {}
          for _, p in ipairs(fluidnet.tank_cells({ n }, ents)) do cells[key(p.x, p.y)] = p end
          if next(cells) then
            tanks[#tanks + 1] = { cells = cells, box = tiles_box(n.members, ents) }
            for _, mb in ipairs(n.members) do plates.box_cells(ents[mb].box, own) end
          end
        end
      end
    end
    grid.fluid_done = grid.fluid_done or {}
    grid.fluid_done[fluid] = grid.fluid_done[fluid] or {}
    local done = grid.fluid_done[fluid]
    if #tanks > 0 then
      for _, c in ipairs(grid.cells) do
        if c.science then
          local ents = world_ents(surface, c, size)
          local nets = fluidnet.fresh(fluidnet.nets(ents, plates.boxes), ents, done)
          for _, n in ipairs(fluidnet.takes(nets, ents, inputs, fluid)) do
            local pumps, unpowered = feed_net(player, surface, cliffs, n, ents, tanks, own)
            if pumps then
              fluidnet.mark(n, ents, done)
              out.fed, out.pumps, out.unpowered = out.fed + 1, out.pumps + pumps, out.unpowered + unpowered
            else
              out.lost = out.lost + 1
            end
          end
        end
      end
    end
  end
  return out
end

return M
