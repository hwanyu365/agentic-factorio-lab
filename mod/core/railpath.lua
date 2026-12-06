local M = {}

-- 설치본 2.1.25 관측: 조각 중심 기준 두 끝점의 상대 위치와 바깥 방향(16방위).
local PIECES = {
  straight = {
    [0] = { { 0, -1, 0 }, { 0, 1, 8 } },
    [2] = { { 1, -1, 2 }, { -1, 1, 10 } },
    [4] = { { 1, 0, 4 }, { -1, 0, 12 } },
    [6] = { { 1, 1, 6 }, { -1, -1, 14 } },
  },
  half_diagonal = {
    [0] = { { 1, 2, 7 }, { -1, -2, 15 } },
    [2] = { { -1, 2, 9 }, { 1, -2, 1 } },
    [4] = { { -2, 1, 11 }, { 2, -1, 3 } },
    [6] = { { -2, -1, 13 }, { 2, 1, 5 } },
  },
  curved_a = {
    [0] = { { 0, 2, 8 }, { -1, -3, 15 } },
    [2] = { { 0, 2, 8 }, { 1, -3, 1 } },
    [4] = { { -2, 0, 12 }, { 3, -1, 3 } },
    [6] = { { -2, 0, 12 }, { 3, 1, 5 } },
    [8] = { { 0, -2, 0 }, { 1, 3, 7 } },
    [10] = { { 0, -2, 0 }, { -1, 3, 9 } },
    [12] = { { 2, 0, 4 }, { -3, 1, 11 } },
    [14] = { { 2, 0, 4 }, { -3, -1, 13 } },
  },
  curved_b = {
    [0] = { { 1, 2, 7 }, { -2, -2, 14 } },
    [2] = { { -1, 2, 9 }, { 2, -2, 2 } },
    [4] = { { -2, 1, 11 }, { 2, -2, 2 } },
    [6] = { { -2, -1, 13 }, { 2, 2, 6 } },
    [8] = { { -1, -2, 15 }, { 2, 2, 6 } },
    [10] = { { 1, -2, 1 }, { -2, 2, 10 } },
    [12] = { { 2, -1, 3 }, { -2, 2, 10 } },
    [14] = { { 2, 1, 5 }, { -2, -2, 14 } },
  },
}

local BY_TURN = {}
for kind, dirs in pairs(PIECES) do
  for dir, e in pairs(dirs) do
    for k = 1, 2 do
      local entry, exit = e[k], e[3 - k]
      local key = entry[3] .. ":" .. exit[3]
      assert(not BY_TURN[key], "rail piece table is ambiguous at " .. key)
      BY_TURN[key] = { kind = kind, direction = dir, entry = entry, exit = exit }
    end
  end
end

function M.path(start, headings)
  local pieces, x, y, h = {}, start.x, start.y, start.heading
  for _, n in ipairs(headings) do
    local p = assert(BY_TURN[((h + 8) % 16) .. ":" .. n], "no rail piece turns " .. h .. " into " .. n)
    local cx, cy = x - p.entry[1], y - p.entry[2]
    pieces[#pieces + 1] = { kind = p.kind, x = cx, y = cy, direction = p.direction }
    x, y, h = cx + p.exit[1], cy + p.exit[2], n
  end
  return pieces, { x = x, y = y, heading = h }
end

function M.ends(piece)
  local out = {}
  for k, e in ipairs(PIECES[piece.kind][piece.direction]) do
    out[k] = { x = piece.x + e[1], y = piece.y + e[2], outward = e[3] }
  end
  return out
end

return M
