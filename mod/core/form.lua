local M = {}

local INPUTS = {
  production = { recipe = true, product = true },
  mining = { resource = true },
}

function M.inputs(kind)
  local out = {}
  for key in pairs(INPUTS[kind] or {}) do out[key] = true end
  return out
end

return M
