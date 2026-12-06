local M = {}

function M.give(clear, set)
  if not clear() then return nil, "cursor-not-empty" end
  set()
  return true
end

function M.defer(pending, player_index, tick, result)
  pending[player_index] = { tick = tick, result = result }
end

function M.cancel(pending, player_index)
  pending[player_index] = nil
end

function M.deliver(result, convert, give, report, requeue)
  if result.payload then return give(result.payload) end
  local payload, err = convert(result.plan, result.kind)
  if payload then
    requeue({ payload = payload })
  else
    report(err)
  end
end

function M.due(pending, tick)
  local out = {}
  for index, p in pairs(pending) do
    if p.tick < tick then out[#out + 1] = { player_index = index, result = p.result } end
  end
  table.sort(out, function(a, b) return a.player_index < b.player_index end)
  for _, d in ipairs(out) do pending[d.player_index] = nil end
  return out
end

function M.step(pending, tick, convert, on)
  for _, d in ipairs(M.due(pending, tick)) do
    local give, report = on(d.player_index)
    if give then
      M.deliver(d.result, convert, give, report, function(r) M.defer(pending, d.player_index, tick, r) end)
    end
  end
end

return M
