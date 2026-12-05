local validate = require("directive.validate")

local M = {}

local function run_one(handler, action, index)
  if not handler then return { index = index, status = "failed", reason = "no-handler" } end
  local ok, ret, reason = pcall(handler, action, index)
  if not ok then return { index = index, status = "failed", reason = tostring(ret) } end
  if ret == false then return { index = index, status = "failed", reason = tostring(reason) } end
  return { index = index, status = "ok" }
end

function M.run(directive, approved, handlers)
  local results = {}
  for i, action in ipairs(directive.actions) do
    if validate.ACTIONS[action.type].approval == "item" and approved[i] ~= true then
      results[i] = { index = i, status = "skipped", reason = "not-approved" }
    else
      results[i] = run_one(handlers[action.type], action, i)
    end
  end
  return { id = directive.id, results = results }
end

return M
