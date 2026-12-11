local catalog = require("core.bp_catalog")
local cityblock = require("core.cityblock")
local science = require("core.science")
local solar = require("core.solar")
local bp = require("adapter.bp")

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
  return bp.place_counted(entry.string, surface, player, at, sh.center)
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
  local packs, mods, given = {}, {}, {}
  for _, e in ipairs(catalog.list("science")) do
    packs[#packs + 1] = { item = e.variant, rate = spm / 60, inside = set(e.info.recipes) }
  end
  for _, e in ipairs(catalog.list("intermediate")) do
    mods[#mods + 1] = { key = e.key, item = e.variant, rate = e.rate, inside = set(e.info.recipes) }
  end
  for _, kind in ipairs({ "plate_unload", "unload" }) do
    for _, e in ipairs(catalog.list(kind)) do given[e.variant] = true end
  end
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

return M
