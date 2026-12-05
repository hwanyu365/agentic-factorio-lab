local validate = require("directive.validate")

local M = {}

local function run_one(handler, action, index)
  if not handler then return { index = index, status = "failed", reason = "no-handler" } end
  local ok, ret, reason = pcall(handler, action, index)
  if not ok then return { index = index, status = "failed", reason = tostring(ret) } end
  if ret == false then return { index = index, status = "failed", reason = tostring(reason) } end
  return { index = index, status = "ok" }
end

-- 미리보기 뒤 상태가 바뀌었거나 검사를 거치지 않은 지시서가 들어올 수 있어 실행 직전 같은 검사를 다시 거친다.
function M.run(directive, approved, handlers, ctx)
  local ok, err = validate.check(directive, ctx)
  if not ok then
    local id = type(directive) == "table" and type(directive.id) == "string" and directive.id or nil
    return { id = id, rejected = err, results = {} }
  end
  approved = approved or {}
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
