local validate = require("directive.validate")

local M = {}

function M.new()
  return { status = "on" }
end

function M.poll(state, recv)
  if state.status == "error" then return end
  local ok = pcall(recv)
  if not ok then state.status = "error" end
end

function M.receive(_, raw, parse, ctx)
  return validate.inspect(raw, parse, ctx)
end

return M
