local M = {}

local CHUNK = 32

function M.chunks_of(origin, pitch, bx, by)
  local x0, y0 = origin.x + bx * pitch, origin.y + by * pitch
  local out = {}
  for cy = math.floor(y0 / CHUNK), math.floor((y0 + pitch - 1) / CHUNK) do
    for cx = math.floor(x0 / CHUNK), math.floor((x0 + pitch - 1) / CHUNK) do
      out[#out + 1] = { x = cx, y = cy }
    end
  end
  return out
end

function M.targets(blocks, in_territory, confirmed)
  local targets, warnings = {}, {}
  for _, b in ipairs(blocks) do
    if in_territory(b) and not confirmed[b.bx .. "," .. b.by] then
      warnings[#warnings + 1] = b
    else
      targets[#targets + 1] = b
    end
  end
  return targets, warnings
end

-- 게임은 같은 영역도 조회마다 다른 래퍼를 돌려주고 `==` 로만 같다고 판정한다 → 테이블 키로 캐시할 수 없다.
function M.in_territory(origin, pitch, territory_of, alive)
  local seen = {}
  local function lookup(t)
    for _, e in ipairs(seen) do
      if e.t == t then return e.live end
    end
    local live = alive(t)
    seen[#seen + 1] = { t = t, live = live }
    return live
  end
  return function(b)
    for _, c in ipairs(M.chunks_of(origin, pitch, b.bx, b.by)) do
      local t = territory_of(c)
      if t and lookup(t) then return true end
    end
    return false
  end
end

local function same_place(memo, surface_index, grid)
  return memo and memo.surface == surface_index and memo.pitch == grid.pitch
    and memo.x == grid.origin.x and memo.y == grid.origin.y
end

function M.settle(memo, surface_index, grid, err)
  if not err then return nil end
  if err.code ~= "demolisher_territory" then return memo end
  if not same_place(memo, surface_index, grid) then
    memo = { surface = surface_index, x = grid.origin.x, y = grid.origin.y, pitch = grid.pitch, keys = {} }
  end
  for _, b in ipairs(err.blocks) do memo.keys[b.bx .. "," .. b.by] = true end
  return memo
end

function M.confirmed(memo, surface_index, grid)
  if same_place(memo, surface_index, grid) then return memo.keys end
  return {}
end

return M
