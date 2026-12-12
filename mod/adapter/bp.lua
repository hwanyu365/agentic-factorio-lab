local catalog = require("core.bp_catalog")
local outpost = require("core.outpost")
local outposts = require("adapter.outpost")
local station = require("core.station")

local M = {}

function M.import(stack, key)
  local e = catalog.get(key)
  if not e then return false end
  return stack.import_stack(e.string) == 0
end

function M.give_book(stack, keys, label, fuel)
  stack.set_stack({ name = "blueprint-book" })
  stack.label = label
  local inv = stack.get_inventory(defines.inventory.item_main)
  local n = 0
  for _, key in ipairs(keys) do
    local e = catalog.get(key)
    if e then
      n = n + 1
      inv.insert({ name = "blueprint" })
      inv[n].import_stack(e.string)
      if fuel and e.kind == "train" then
        local ents = inv[n].get_blueprint_entities()
        if station.refuel(ents, fuel, prototypes.item[fuel].stack_size) > 0 then inv[n].set_blueprint_entities(ents) end
      end
    end
  end
  return n
end

M.STRAIGHT = { ["straight-rail"] = true, ["legacy-straight-rail"] = true }

function M.world_rails(rails, to_world)
  local out = {}
  for i, e in ipairs(rails) do out[i] = to_world(e) end
  return out
end

local function offset(ghosts, want)
  local got, wanted = {}, {}
  for _, g in ipairs(ghosts) do
    if g.valid and g.name == "entity-ghost" and M.STRAIGHT[g.ghost_name] then got[#got + 1] = g.position end
  end
  if #got == 0 then return nil end
  for _, w in ipairs(want) do wanted[w.x .. "," .. w.y] = true end
  local function score(dx, dy)
    local n = 0
    for _, g in ipairs(got) do
      if wanted[(g.x - dx) .. "," .. (g.y - dy)] then n = n + 1 end
    end
    return n
  end
  local best, bx, by = score(0, 0), 0, 0
  for _, w in ipairs(want) do
    local dx, dy = got[1].x - w.x, got[1].y - w.y
    local n = score(dx, dy)
    if n > best then best, bx, by = n, dx, dy end
  end
  return bx, by
end

local function built(surface, want)
  for _, w in ipairs(want) do
    local found = surface.find_entities_filtered({ position = { w.x, w.y }, radius = 0.5 })
    local ok = false
    for _, e in ipairs(found) do
      if M.STRAIGHT[e.name] or (e.name == "entity-ghost" and M.STRAIGHT[e.ghost_name]) then ok = true end
    end
    if not ok then return false end
  end
  return true
end

-- 놓는 자리는 청사진 가운데 계산(곡선 선로 상자 포함)에 기댄다.
-- 그래서 실제 유령으로 어긋남을 재고 그만큼 옮겨 다시 놓는다.
function M.put(stack, surface, player, at, want)
  local x, y = at.x, at.y
  for _ = 1, 3 do
    local ghosts = stack.build_blueprint({
      surface = surface, force = player.force, position = { x, y }, direction = at.dir,
      build_mode = defines.build_mode.forced, by_player = player,
    })
    local dx, dy = offset(ghosts, want)
    if not dx or (dx == 0 and dy == 0) then return built(surface, want) end
    for _, g in ipairs(ghosts) do if g.valid then g.destroy() end end
    x, y = x - dx, y - dy
  end
  return false
end

local shapes = {}

-- 청사진 건물 목록·놓기 가운데·건물 상자 → 키마다 한 번만 읽는다.
function M.shape(entry)
  local s = shapes[entry.key]
  if s then return s end
  local inv = game.create_inventory(1)
  inv[1].import_stack(entry.string)
  local ents = inv[1].get_blueprint_entities()
  inv.destroy()
  local boxes = {}
  for i, e in ipairs(ents) do boxes[i] = outposts.box(e) end
  s = { ents = ents, center = outposts.center_of(ents), boxes = boxes }
  shapes[entry.key] = s
  return s
end

-- 칸 가장자리 건물은 옆 칸과 같은 자리에 겹친다 → 같은 이름이 이미 있으면 놓인 것으로 센다.
local function present(surface, name, w)
  return surface.count_entities_filtered({ position = w, radius = 0.3, name = name }) > 0
    or surface.count_entities_filtered({ position = w, radius = 0.3, ghost_name = name }) > 0
end

-- 격자 맞춤을 끄고 놓는다 → 청사진 좌표 p 의 건물은 at + 회전(p - center) 자리다.
function M.place_counted(string, surface, player, at, center)
  local inv = game.create_inventory(1)
  inv[1].import_stack(string)
  inv[1].blueprint_snap_to_grid = nil
  local ents = inv[1].get_blueprint_entities()
  local ghosts = inv[1].build_blueprint({
    surface = surface, force = player.force, position = { at.x, at.y }, direction = at.dir or 0,
    build_mode = defines.build_mode.forced, by_player = player,
  })
  inv.destroy()
  local want, got = {}, {}
  for i, e in ipairs(ents) do
    local w = outpost.place({ x = at.x, y = at.y, dir = at.dir or 0 }, center, e.position)
    want[i] = { name = e.name, x = w.x, y = w.y }
  end
  for _, g in ipairs(ghosts) do
    if g.valid and g.name == "entity-ghost" then
      got[#got + 1] = { name = g.ghost_name, x = g.position.x, y = g.position.y }
    end
  end
  -- 격자 맞춤이 없는 청사진은 게임이 건물을 칸에 맞추느라 자리를 조금 옮길 수 있다.
  local d = outpost.shift(want, got)
  return M.count(surface, ents, { x = at.x + d.x, y = at.y + d.y, dir = at.dir }, center), #ents, d
end

function M.absent(surface, ents, at, center)
  local out = {}
  for _, e in ipairs(ents) do
    local w = outpost.place({ x = at.x, y = at.y, dir = at.dir or 0 }, center, e.position)
    if not present(surface, e.name, w) then
      local cb = prototypes.entity[e.name].collision_box
      local h = math.max(-cb.left_top.x, -cb.left_top.y, cb.right_bottom.x, cb.right_bottom.y)
      out[#out + 1] = { x = w.x, y = w.y, h = h }
    end
  end
  return out
end

function M.count(surface, ents, at, center)
  local n = 0
  for _, e in ipairs(ents) do
    if present(surface, e.name, outpost.place({ x = at.x, y = at.y, dir = at.dir or 0 }, center, e.position)) then
      n = n + 1
    end
  end
  return n
end

return M
