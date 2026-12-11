local catalog = require("core.bp_catalog")
local plate = require("core.plate")
local outpost = require("core.outpost")
local bp = require("adapter.bp")
local cities = require("adapter.cityblock")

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
  local item = cell.plate
  if not item then
    local taken = {}
    for _, c in ipairs(grid.cells) do if c.plate then taken[c.plate] = true end end
    item = plate.next(taken)
  end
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
  local inv = game.create_inventory(1)
  inv[1].import_stack(entry.string)
  inv[1].blueprint_snap_to_grid = nil
  bp.put(inv[1], surface, player, at, want)
  inv.destroy()
  cell.plate = item
  return { item = item, missing = #sh.ents - bp.count(surface, sh.ents, at, sh.center) }
end

return M
