local index = require("blueprints.index")

local M = {}

function M.get(key)
  return index.entries[key]
end

function M.list(kind)
  local out = {}
  for _, key in ipairs(index.order) do
    if index.entries[key].kind == kind then out[#out + 1] = index.entries[key] end
  end
  return out
end

return M
