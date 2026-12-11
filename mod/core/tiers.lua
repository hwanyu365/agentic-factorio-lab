local M = {}

local FAMILIES = {
  { "express-transport-belt", "fast-transport-belt", "transport-belt" },
  { "express-underground-belt", "fast-underground-belt", "underground-belt" },
  { "express-splitter", "fast-splitter", "splitter" },
  { "bulk-inserter", "fast-inserter", "inserter" },
  { "laser-turret", "gun-turret" },
}

local rank = {}
for _, f in ipairs(FAMILIES) do
  for i, name in ipairs(f) do rank[name] = { family = f, index = i } end
end

function M.pick(name, enabled, fits)
  local r = rank[name]
  if not r or enabled[name] then return name end
  for i = r.index + 1, #r.family do
    local c = r.family[i]
    if enabled[c] and (not fits or fits(c)) then return c end
  end
  return name
end

local STEP = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }

function M.underground_pairs(ents)
  local out = {}
  for i, e in ipairs(ents) do
    local v = e.type == "input" and STEP[e.direction or 0]
    if v then
      local best, gap
      for j, o in ipairs(ents) do
        if o.type == "output" and o.name == e.name and (o.direction or 0) == (e.direction or 0) then
          local dx, dy = o.position.x - e.position.x, o.position.y - e.position.y
          local k = dx * v[1] + dy * v[2]
          if k > 0 and dx * v[2] - dy * v[1] == 0 and (not gap or k < gap) then best, gap = j, k end
        end
      end
      if best then out[#out + 1] = { input = i, output = best, gap = gap } end
    end
  end
  return out
end

return M
