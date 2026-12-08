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

function M.elem_tip(kind, name, protos)
  local found = name ~= nil and protos[kind] and protos[kind][name]
  if found then return { type = kind, name = name } end
end

return M
