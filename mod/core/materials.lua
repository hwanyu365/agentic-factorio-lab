local M = {}

function M.required(ghosts)
  local out = {}
  for _, g in ipairs(ghosts) do out[g.name] = (out[g.name] or 0) + 1 end
  return out
end

function M.shortage(required, inventory)
  local rows = {}
  for name, n in pairs(required) do
    local have = inventory[name] or 0
    rows[#rows + 1] = { name = name, required = n, have = have, short = math.max(n - have, 0) }
  end
  table.sort(rows, function(a, b) return a.name < b.name end)
  return rows
end

return M
