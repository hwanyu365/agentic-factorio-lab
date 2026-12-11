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

function M.pick(name, enabled)
  local r = rank[name]
  if not r or enabled[name] then return name end
  for i = r.index + 1, #r.family do
    if enabled[r.family[i]] then return r.family[i] end
  end
  return name
end

return M
