local catalog = require("core.bp_catalog")
local cityblock = require("core.cityblock")
local solar = require("core.solar")
local bp = require("adapter.bp")

local M = {}

M.CBB = "power_solar_cbb"
M.TILE = "power_solar_mixed"
M.EMPTY = "mixed_empty"

local CLEARED = { tree = true, ["simple-entity"] = true, resource = true, cliff = true, fish = true, character = true }

-- 칸 청사진은 이웃 칸과 둘레 전신주를 나눠 가진다 → 막힘은 청사진이 칸 밖으로 넘친 폭만큼 안쪽에서 본다.
local function inner(entry, cell)
  local size, info = entry.info.snap.w, entry.info
  local m = math.max(-info.min.x, -info.min.y, info.max.x - size, info.max.y - size, 0) + 1
  return { { cell.x + m, cell.y + m }, { cell.x + size - m, cell.y + size - m } }
end

local function blocked(surface, box)
  if surface.count_tiles_filtered({ area = box, collision_mask = "water_tile", limit = 1 }) > 0 then return true end
  for _, e in ipairs(surface.find_entities_filtered({ area = box })) do
    if not CLEARED[e.type] then return true end
  end
  return false
end

function M.cbb(player, surface, area)
  local entry = catalog.get(M.CBB)
  local sh = bp.shape(entry)
  local cells, skipped, placed, failed = 0, 0, 0, 0
  for _, cell in ipairs(solar.cells(area, entry.info.snap.w)) do
    if blocked(surface, inner(entry, cell)) then
      skipped = skipped + 1
    else
      local n, total = bp.place_counted(entry.string, surface, player,
        { x = sh.center.x + cell.x, y = sh.center.y + cell.y }, sh.center)
      cells, placed, failed = cells + 1, placed + n, failed + (total - n)
    end
  end
  return { cells = cells, skipped = skipped, placed = placed, failed = failed }
end

local layout

local function reach(name)
  local p = prototypes.entity[name]
  return p and p.type == "electric-pole" and p.get_max_wire_distance() or nil
end

-- 빈 칸 빈 정사각형과, 조각 변전소가 칸 전신주에 닿는 조각 묶음 이동 → 청사진만으로 정해지므로 한 번 구한다.
local function plan(empty, tile)
  if layout then return layout end
  local square = solar.free_square(bp.shape(empty).boxes)
  if not square then
    layout = { tiles = {}, linked = false }
    return layout
  end
  local poles, subs, sub_reach = {}, {}, 0
  for _, e in ipairs(bp.shape(empty).ents) do
    local r = reach(e.name)
    if r then poles[#poles + 1] = { x = e.position.x, y = e.position.y, reach = r } end
  end
  for _, e in ipairs(bp.shape(tile).ents) do
    local r = reach(e.name)
    if r then
      subs[#subs + 1] = { x = e.position.x, y = e.position.y }
      sub_reach = math.max(sub_reach, r)
    end
  end
  local off = solar.link(square, tile.info.snap.w, subs, poles, sub_reach)
  layout = { tiles = solar.fill(square, tile.info.snap.w, off), linked = off ~= nil }
  return layout
end

function M.city(player, surface, area)
  local grid = storage.cityblock and storage.cityblock[surface.index]
  if not grid then return nil, { code = "city_no_grid" } end
  local empty = catalog.get(M.EMPTY)
  local q = cityblock.square({ size = empty.info.snap.w, min = empty.info.min, max = empty.info.max })
  local mid = { x = (area.left_top.x + area.right_bottom.x) / 2, y = (area.left_top.y + area.right_bottom.y) / 2 }
  local cell = cityblock.cell_at(grid, empty.info.snap.w, q, mid)
  if not cell then return nil, { code = "city_no_cell" } end
  local tile = catalog.get(M.TILE)
  local tsh = bp.shape(tile)
  local lay = plan(empty, tile)
  local bad = solar.check(cell, M.EMPTY, lay.tiles)
  if bad then return nil, { code = bad } end
  local placed, failed, tiles = 0, 0, lay.tiles
  for _, o in ipairs(tiles) do
    local n, total = bp.place_counted(tile.string, surface, player,
      { x = tsh.center.x + cell.x + o.x, y = tsh.center.y + cell.y + o.y }, tsh.center)
    placed, failed = placed + n, failed + (total - n)
  end
  cell.solar = true
  return { tiles = #tiles, placed = placed, failed = failed, linked = lay.linked }
end

return M
