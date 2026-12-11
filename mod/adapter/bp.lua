local catalog = require("core.bp_catalog")

local M = {}

function M.import(stack, key)
  local e = catalog.get(key)
  if not e then return false end
  return stack.import_stack(e.string) == 0
end

function M.give_book(stack, keys, label)
  stack.set_stack({ name = "blueprint-book" })
  stack.label = label
  local inv = stack.get_inventory(defines.inventory.item_main)
  local n = 0
  for _, key in ipairs(keys) do
    local e = catalog.get(key)
    if e then
      n = n + 1
      inv.insert({ name = "blueprint" })
      inv[n].import_stack(e.string)
    end
  end
  return n
end

return M
