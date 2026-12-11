local catalog = require("core.bp_catalog")

local M = {}

function M.import(stack, key)
  local e = catalog.get(key)
  if not e then return false end
  return stack.import_stack(e.string) == 0
end

return M
