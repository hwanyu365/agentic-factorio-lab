local grid = require("core.grid")

local M = {}

function M.next_ghost(ghosts, pos)
  local best, best_d
  for _, g in ipairs(ghosts) do
    local dx, dy = g.position.x - pos.x, g.position.y - pos.y
    local d = dx * dx + dy * dy
    if not best or d < best_d
      or (d == best_d and (g.position.y < best.position.y
        or (g.position.y == best.position.y and g.position.x < best.position.x))) then
      best, best_d = g, d
    end
  end
  return best
end

function M.in_blocks(ghosts, cfg, map, force)
  local out = {}
  for _, g in ipairs(ghosts) do
    local bx, by = grid.block_of(cfg, g.position.x, g.position.y)
    local entry = map[bx] and map[bx][by]
    if entry and entry.force == force then
      local o = grid.interior_origin(cfg, bx, by)
      if g.position.x >= o.x and g.position.y >= o.y then out[#out + 1] = g end
    end
  end
  return out
end

function M.own_force(force_name)
  return function(g) return g.force.name == force_name end
end

function M.keep(target, here, radius, is_target)
  if not (target and target.valid) or target.surface_index ~= here.surface_index then return false end
  local dx, dy = target.position.x - here.position.x, target.position.y - here.position.y
  if dx * dx + dy * dy > radius * radius then return false end
  return is_target(target) and true or false
end

return M
