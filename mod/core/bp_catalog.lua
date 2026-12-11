local index = require("blueprints.index")

local M = {}

function M.get(key)
  if key == "order" then return nil end
  return index[key]
end

function M.list(kind)
  local out = {}
  for _, key in ipairs(index.order) do
    if index[key].kind == kind then out[#out + 1] = index[key] end
  end
  return out
end

return M
