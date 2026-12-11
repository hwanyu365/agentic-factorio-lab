local M = {}

M.ROWS = 4
M.MARGIN = 4

local TURNS = { belt = true, splitter = true, underground = true, inserter = true, combinator = true }
local SWAP = { left = "right", right = "left" }

local function odd(v) return v % 2 == 1 end

local function turns(name)
  for k in pairs(TURNS) do
    if name:find(k) then return true end
  end
  return false
end

function M.mirror(ents, axis, cut)
  local out = {}
  for i, e in ipairs(ents) do
    local c = {}
    for k, v in pairs(e) do c[k] = v end
    if e.position.y > axis and e.position.x > cut then
      c.position = { x = e.position.x, y = 2 * axis - e.position.y }
      if turns(e.name) then c.direction = (8 - (e.direction or 0)) % 16 end
      if e.input_priority then c.input_priority = SWAP[e.input_priority] end
      if e.output_priority then c.output_priority = SWAP[e.output_priority] end
    end
    out[i] = c
  end
  return out
end

local function west(out, from, to, y)
  for x = from, to, -1 do out[#out + 1] = { x = x, y = y, dir = 12 } end
end

local function south(out, x, from, to)
  for y = from, to do out[#out + 1] = { x = x, y = y, dir = 8 } end
end

local function north(out, x, from, to)
  for y = from, to, -1 do out[#out + 1] = { x = x, y = y, dir = 0 } end
end

-- 줄마다 서쪽으로 가다 북쪽 입구로 올라간다 → 북쪽 줄일수록 동쪽 입구를 맡아야 엇갈리지 않는다.
-- 뒤 조각 줄은 조각 동쪽에서 남쪽으로 내려가 뒤쪽 입구 아래를 돌아 들어간다 → 남쪽 줄일수록 바깥(동쪽·남쪽)을 돈다.
function M.layout(exits, prov, line, tail)
  if #exits < M.ROWS * 2 then return nil end
  local rows = {}
  for i, e in ipairs(exits) do rows[i] = e.y end
  table.sort(rows)
  local ex = exits[1].x
  local inputs = {}
  for i, p in ipairs(prov.inputs) do inputs[i] = p end
  table.sort(inputs, function(a, b) return a.x > b.x end)
  local iy = inputs[1].y
  local track = math.floor(ex - M.MARGIN - (M.ROWS - 1) - (prov.box.r - prov.track))
  if not odd(track) then track = track - 1 end
  local ox = track - prov.track
  local function parity(y, step)
    if not odd(y + prov.rail) then y = y + step end
    return y
  end
  local a = parity(rows[1] - 1 - iy, -1)
  local b = parity(math.ceil(rows[M.ROWS] + 1 - prov.box.t), 1)
  local belts = {}
  for k = 1, M.ROWS do
    local c = ox + inputs[k].x
    west(belts, ex - 1, c + 1, rows[k])
    north(belts, c, rows[k], a + iy)
  end
  local used = {}
  for k = 1, M.ROWS do used[k] = k end
  if tail then
    local c = ox + inputs[1].x
    west(belts, ex - 1, c + 1, rows[#rows])
    north(belts, c, rows[#rows], b + iy)
    used[#used + 1] = #rows
  else
    local vbase = ox + prov.box.r
    for k = 1, M.ROWS do
      local r, v, s = rows[M.ROWS + k], vbase + k - 1, b + iy + k
      local c = ox + inputs[k].x
      west(belts, ex - 1, v + 1, r)
      south(belts, v, r, s - 1)
      west(belts, v, c + 1, s)
      north(belts, c, s, b + iy)
      used[#used + 1] = M.ROWS + k
    end
  end
  local ly = math.floor(a + prov.box.t - line.top)
  if not odd(ly + line.rail) then ly = ly - 1 end
  if b + prov.box.b > ly + line.bottom then return nil end
  return {
    provs = { { x = ox, y = a }, { x = ox, y = b } },
    line = { x = track - line.lane, y = ly },
    belts = belts,
    used = used,
  }
end

return M
