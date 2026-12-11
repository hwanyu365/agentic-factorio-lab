local M = {}

M.NAMES = {
  origin = true, rails = true, place = true, clear = true, outpost = true, trunk = true,
  city = true, city_st6 = true, city_st3 = true, city_line = true, city_trunk = true, smelt = true,
  plate_unload = true, plate_load = true, solar_cbb = true, solar_city = true, science = true,
}
local GRIDLESS = {
  origin = true, outpost = true, trunk = true, city = true, city_st6 = true, city_st3 = true, city_line = true,
  city_trunk = true, smelt = true, plate_unload = true, plate_load = true, solar_cbb = true, solar_city = true,
  science = true,
}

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
  local p = players[player_index]
  local name = p and p.purpose
  if not name then return { notice = "choose-purpose" } end
  if not GRIDLESS[name] then
    if not ctx.has_grid then return { notice = "no-grid" } end
    if #ctx.blocks == 0 then return { notice = "no-blocks" } end
  end
  return { run = name }
end

-- 거부된 끌기는 상태를 바꾸지 않으므로 용도를 남겨도 두 번 처리되지 않는다 (D#209).
function M.finish(players, player_index, done)
  if done then take(players, player_index) end
end

function M.alt_selected(players, player_index)
  take(players, player_index)
end

function M.cursor_changed(players, player_index, holding_tool)
  if not holding_tool then take(players, player_index) end
end

return M
