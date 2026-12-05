local M = {}

local MOVING = {
  character = true,
  car = true,
  ["spider-vehicle"] = true,
  locomotive = true,
  ["cargo-wagon"] = true,
  ["fluid-wagon"] = true,
  ["artillery-wagon"] = true,
}

local function intersects(a, b)
  return a.x < b.x + b.w and a.x + a.w > b.x and a.y < b.y + b.h and a.y + a.h > b.y
end

local function same_ghost(p, f)
  return f.type == "entity-ghost" and f.ghost_name == p.name
    and f.x == p.x and f.y == p.y and f.direction == p.direction
end

function M.check(planned, found)
  local result = { blocking = {}, skip = {} }
  for i, p in ipairs(planned) do
    for _, f in ipairs(found) do
      if not MOVING[f.type] and intersects(p, f) then
        if same_ghost(p, f) then
          result.skip[i] = true
        else
          result.blocking[#result.blocking + 1] = { index = i, found = f }
        end
      end
    end
  end
  return result
end

return M
