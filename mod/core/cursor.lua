local notice = require("core.notice")

local M = {}

M.PAGES_PER_TICK = 6

function M.book_start(item)
  return { next = 1, filled = {}, item = item }
end

function M.fill(pages, rest)
  local ops = {}
  local last = math.min(#pages, rest.next + M.PAGES_PER_TICK - 1)
  for i = rest.next, last do
    local l = pages[i]
    if rest.filled[l] then
      ops[#ops + 1] = { index = i, copy = rest.filled[l] }
    else
      ops[#ops + 1] = { index = i, list = l }
      rest.filled[l] = i
    end
  end
  rest.next = last + 1
  return ops
end

function M.book_done(pages, rest)
  return rest.next > #pages
end

local function incomplete(result)
  if not (result and result.rest) then return nil end
  return { code = "book_incomplete", filled = result.rest.next - 1, pages = #result.payload.pages }
end

function M.give(has, clear, set)
  if not has() then return nil, "no-cursor" end
  if not clear() then return nil, "cursor-not-empty" end
  set()
  return true
end

function M.defer(pending, player_index, tick, result)
  pending[player_index] = { tick = tick, result = result }
end

function M.offer(pending, player_index, tick, result, view)
  M.defer(pending, player_index, tick, result)
  local hint = notice.localise("cursor_force_place")
  if not view then return hint end
  return { "", view, "\n", hint }
end

function M.cancel(pending, player_index)
  local p = pending[player_index]
  pending[player_index] = nil
  return incomplete(p and p.result)
end

function M.deliver(result, convert, give, report, requeue, holding)
  if result.payload then
    if result.rest and not holding(result.rest.item) then return report(incomplete(result)) end
    local rest = give(result.payload, result.rest)
    if rest then requeue({ payload = result.payload, rest = rest, where = result.where }) end
    return
  end
  local payload, err = convert(result.plan, result.kind, result.grid, result.id)
  if payload then
    requeue({ payload = payload, where = result.where })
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
    local give, report, holding = on(d.player_index, d.result)
    if give then
      M.deliver(d.result, convert, give, report, function(r) M.defer(pending, d.player_index, tick, r) end, holding)
    elseif give == false and d.result.rest then
      M.defer(pending, d.player_index, tick, d.result)
    end
  end
end

return M
