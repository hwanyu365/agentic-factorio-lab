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

function M.directive_hint(text, results)
  return not results and not (text or ""):find("%S")
end

return M
