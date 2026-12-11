local catalog = require("core.bp_catalog")

local M = {}

function M.import(stack, key)
  local e = catalog.get(key)
  if not e then return false end
  return stack.import_stack(e.string) == 0
end

function M.give_book(stack, keys, label)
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

return M
