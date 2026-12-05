local M = {}

M.NAMES = { origin = true, rails = true, place = true, clear = true }

function M.set(players, player_index, name)
  if not M.NAMES[name] then return false end
  players[player_index] = players[player_index] or {}
  players[player_index].purpose = name
  return true
end

local function take(players, player_index)
  local p = players[player_index]
  local name = p and p.purpose
  if p then p.purpose = nil end
  return name
end

function M.selected(players, player_index, ctx)
  local name = take(players, player_index)
  if not name then return { notice = "choose-purpose" } end
  if name ~= "origin" then
    if not ctx.has_grid then return { notice = "no-grid" } end
    if #ctx.blocks == 0 then return { notice = "no-blocks" } end
  end
  return { run = name }
end

function M.alt_selected(players, player_index)
  take(players, player_index)
end

function M.cursor_changed(players, player_index, holding_tool)
  if not holding_tool then take(players, player_index) end
end

return M
