local M = {}

local function center(e) return { x = e.x + e.w / 2, y = e.y + e.h / 2 } end

function M.blueprint_entities(entities)
  local out = {}
  for i, e in ipairs(entities) do
    out[i] = { entity_number = i, name = e.name, position = center(e), direction = e.direction, tags = e.tags }
  end
  return out
end

function M.ghosts(entities, origin)
  local out = {}
  for i, e in ipairs(entities) do
    local c = center(e)
    out[i] = {
      name = e.name, position = { x = c.x + origin.x, y = c.y + origin.y }, direction = e.direction, tags = e.tags,
    }
  end
  return out
end

return M
