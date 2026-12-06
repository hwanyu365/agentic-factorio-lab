local M = {}

function M.key(name, position, direction)
  return string.format("%s@%.17g,%.17g@%d", name, position.x, position.y, direction)
end

function M.set(list)
  local set = {}
  for _, e in ipairs(list) do set[M.key(e.name, e.position, e.direction)] = true end
  return set
end

function M.missing(items, set, direction_of)
  local out = {}
  for _, it in ipairs(items) do
    local dir = direction_of and direction_of(it.direction) or it.direction
    if not set[M.key(it.name, it.position, dir)] then out[#out + 1] = it end
  end
  return out
end

return M
