local M = {}

function M.plan(target, lookup, queued)
  local order, ready, seen = {}, {}, {}
  local first_trigger
  local function visit(name)
    if seen[name] then return end
    seen[name] = true
    local t = lookup(name)
    if not t or t.researched then
      ready[name] = t ~= nil
      return
    end
    local pre = {}
    for i, n in ipairs(t.prerequisites) do pre[i] = n end
    table.sort(pre)
    for _, n in ipairs(pre) do visit(n) end
    if queued[name] then
      ready[name] = true
      return
    end
    if t.trigger then
      first_trigger = first_trigger or name
      return
    end
    for _, n in ipairs(pre) do
      if not ready[n] then return end
    end
    order[#order + 1] = name
    ready[name] = true
  end
  visit(target)
  return { order = order, trigger = first_trigger }
end

function M.button(goal, lookup)
  if not (goal and goal.kind == "tech" and not goal.done) then return nil end
  local t = lookup(goal.name)
  if not t or t.researched or t.trigger then return nil end
  return goal.name
end

function M.notices(plan, added)
  local out = {}
  local left = #plan.order - added
  if added > 0 then out[#out + 1] = { code = "research_queued", count = added } end
  if left > 0 then out[#out + 1] = { code = "research_queue_full", count = left } end
  if plan.trigger then out[#out + 1] = { code = "research_trigger", tech = plan.trigger } end
  if #out == 0 then out[1] = { code = "research_already" } end
  return out
end

return M
