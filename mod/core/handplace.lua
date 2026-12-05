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

return M
