local M = {}

local floor, ceil = math.floor, math.ceil

function M.cells(area, size)
  local l, t, r, b = area.left_top.x, area.left_top.y, area.right_bottom.x, area.right_bottom.y
  local out = {}
  for y = ceil(t / size) * size, b - size, size do
    for x = ceil(l / size) * size, r - size, size do out[#out + 1] = { x = x, y = y } end
  end
  if #out == 0 then
    out[1] = { x = floor((l + r) / 2 / size) * size, y = floor((t + b) / 2 / size) * size }
  end
  return out
end

function M.free_square(boxes)
  if #boxes == 0 then return nil end
  local L, T, R, B = math.huge, math.huge, -math.huge, -math.huge
  for _, b in ipairs(boxes) do
    L, T, R, B = math.min(L, floor(b[1])), math.min(T, floor(b[2])), math.max(R, ceil(b[3])), math.max(B, ceil(b[4]))
  end
  local W, H = R - L, B - T
  local busy = {}
  for _, b in ipairs(boxes) do
    for y = floor(b[2]) - T, ceil(b[4]) - T - 1 do
      local row = busy[y] or {}
      busy[y] = row
      for x = floor(b[1]) - L, ceil(b[3]) - L - 1 do row[x] = true end
    end
  end
  -- 아래·오른쪽에서부터 쌓아 각 칸을 왼쪽 위로 하는 빈 정사각형 크기를 구한다.
  local dp, best = {}, nil
  for y = H - 1, 0, -1 do
    dp[y] = {}
    for x = W - 1, 0, -1 do
      local n = 0
      if not (busy[y] and busy[y][x]) then
        local below = dp[y + 1] or {}
        n = 1 + math.min(below[x] or 0, dp[y][x + 1] or 0, below[x + 1] or 0)
      end
      dp[y][x] = n
    end
  end
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      if dp[y][x] > 0 and (not best or dp[y][x] > best.size) then best = { x = L + x, y = T + y, size = dp[y][x] } end
    end
  end
  return best
end

function M.fill(square, tile, off)
  local k = floor(square.size / tile)
  local m = floor((square.size - k * tile) / 2)
  local dx, dy = off and off.x or m, off and off.y or m
  local out = {}
  for j = 0, k - 1 do
    for i = 0, k - 1 do out[#out + 1] = { x = square.x + dx + i * tile, y = square.y + dy + j * tile } end
  end
  return out
end

function M.check(cell, empty, tiles)
  if cell.key and cell.key ~= empty then return "solar_cell_busy" end
  if cell.solar then return "solar_cell_done" end
  if not tiles or #tiles == 0 then return "solar_no_space" end
end

-- 여유 안에서 조각 변전소와 칸 전신주가 전선으로 닿는 자리를 찾는다 → 가운데에 가장 가까운 것.
function M.link(square, tile, subs, poles, reach)
  local k = floor(square.size / tile)
  local slack = square.size - k * tile
  if k == 0 then return nil end
  local m = floor(slack / 2)
  local best, bd
  for dy = 0, slack do
    for dx = 0, slack do
      local ok = false
      for _, o in ipairs(M.fill(square, tile, { x = dx, y = dy })) do
        for _, s in ipairs(subs) do
          local x, y = o.x + s.x, o.y + s.y
          for _, p in ipairs(poles) do
            local r = math.min(reach, p.reach)
            if (x - p.x) ^ 2 + (y - p.y) ^ 2 <= r * r then ok = true end
          end
        end
      end
      local d = (dx - m) ^ 2 + (dy - m) ^ 2
      if ok and (not bd or d < bd) then best, bd = { x = dx, y = dy }, d end
    end
  end
  return best
end

return M
