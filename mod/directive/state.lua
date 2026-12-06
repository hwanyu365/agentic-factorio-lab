local M = {}

M.SCHEMA = "afl.state/1"

local function grid(g)
  if not g then return nil end
  return { origin = g.origin, pitch = g.pitch, cars = g.cars, car_gap = g.car_gap }
end

local function blocks(map)
  local list = {}
  for bx, column in pairs(map or {}) do
    for by, b in pairs(column) do
      list[#list + 1] = { bx = bx, by = by, kind = b.kind, inputs = b.inputs, status = b.status }
    end
  end
  table.sort(list, function(a, b)
    if a.bx ~= b.bx then return a.bx < b.bx end
    return a.by < b.by
  end)
  return list
end

function M.serialize(input)
  local surfaces = {}
  for _, s in ipairs(input.surfaces) do
    surfaces[#surfaces + 1] = {
      index = s.index,
      name = s.name,
      planet = s.planet,
      grid = grid(s.grid),
      blocks = blocks(s.blocks),
      production = s.production or {},
    }
  end
  table.sort(surfaces, function(a, b) return a.index < b.index end)
  local last = input.last_directive
  return {
    schema = M.SCHEMA,
    tick = input.tick,
    surfaces = surfaces,
    unlocked = { recipes = input.unlocked.recipes, technologies = input.unlocked.technologies },
    last_directive = last and { id = last.id, rejected = last.rejected, results = last.results } or { results = {} },
  }
end

return M
