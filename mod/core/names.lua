local M = {}

function M.tech(name)
  return M.lookup and M.lookup(name) or { "technology-name." .. name }
end

return M
