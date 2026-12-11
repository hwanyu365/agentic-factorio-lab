local outpost = require("core.outpost")
local trunk = require("core.trunk")

local M = {}

M.STEP = 14
M.MARGIN = 16
-- 로보포트 물류 범위(반경 25)가 이웃과 맞닿도록 3조각(42칸)마다 둔다.
M.MAINT_EVERY = 3
M.UTURN = { x = 1615, y = 202 }
M.LINE_GROUND = 11
M.LINE_ELEVATED = 3
-- 빈 칸 북쪽 끝은 고가 선이 지상 선보다 2칸 안쪽에서 끝나 직선 조각을 그만큼 당겨야 두 선이 함께 이어진다.
M.LEAD = { [0] = 2, [4] = 0 }

local function down(v, base) return v - ((v - base) % M.STEP) end
local function up(v, base) return v + ((base - v) % M.STEP) end

local function bounds(grid, ext)
  local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
  for _, c in ipairs(grid.cells) do
    l, t = math.min(l, ext.min.x + c.x), math.min(t, ext.min.y + c.y)
    r, b = math.max(r, ext.max.x + c.x), math.max(b, ext.max.y + c.y)
  end
  return l, t, r, b
end

function M.outer(port, rect)
  if port.dir == 0 then return port.y < rect.content.t end
  if port.dir == 4 then return port.x > rect.content.r end
  return false
end

function M.beyond(port, rect)
  if port.dir == 8 then return port.y >= rect.content.b end
  if port.dir == 12 then return port.x <= rect.content.l end
  return M.outer(port, rect)
end

-- 남·서쪽 성벽 조각은 180°·270° 돌아 있어 자리 기준점이 조각의 반대쪽 끝이다.
function M.crossing(port)
  local along = (port.dir == 0 or port.dir == 8) and port.x or port.y
  return along - M.LINE_GROUND + ((port.dir == 8 or port.dir == 12) and M.STEP or 0)
end

function M.ring(grid, ext, ports)
  local l, t, r, b = bounds(grid, ext)
  local xbase, ybase = l, t
  for _, p in ipairs(ports) do
    if p.dir == 0 and p.y < t then xbase = p.x - M.LINE_GROUND end
  end
  for _, p in ipairs(ports) do
    if p.dir == 4 and p.x > r then ybase = p.y - M.LINE_GROUND end
  end
  local W = down(l - M.MARGIN - M.STEP, xbase)
  local N = down(t - M.MARGIN - M.STEP, ybase)
  local E = up(r + M.MARGIN, W)
  local S = up(b + M.MARGIN, N)
  local tiles = {
    { kind = "corner", dir = 0, x = E - M.STEP, y = S - M.STEP },
    { kind = "corner", dir = 4, x = W + M.STEP, y = S - M.STEP },
    { kind = "corner", dir = 8, x = W + M.STEP, y = N + M.STEP },
    { kind = "corner", dir = 12, x = E - M.STEP, y = N + M.STEP },
  }
  for x = W + M.STEP, E - 2 * M.STEP, M.STEP do tiles[#tiles + 1] = { kind = "wall", dir = 0, x = x, y = N } end
  for y = N + M.STEP, S - 2 * M.STEP, M.STEP do tiles[#tiles + 1] = { kind = "wall", dir = 4, x = E, y = y } end
  for x = W + 2 * M.STEP, E - M.STEP, M.STEP do tiles[#tiles + 1] = { kind = "wall", dir = 8, x = x, y = S } end
  for y = N + 2 * M.STEP, S - M.STEP, M.STEP do tiles[#tiles + 1] = { kind = "wall", dir = 12, x = W, y = y } end
  local ring = { tiles = tiles, W = W, N = N, E = E, S = S, content = { l = l, t = t, r = r, b = b } }
  ring.maint = M.maintenance(ring, ports)
  ring.arty = {
    { x = W + M.STEP, y = N + M.STEP }, { x = E - 2 * M.STEP, y = N + M.STEP },
    { x = W + M.STEP, y = S - 2 * M.STEP }, { x = E - 2 * M.STEP, y = S - 2 * M.STEP },
  }
  return ring
end

local INNER = { [0] = { 0, 1 }, [4] = { -1, 0 }, [8] = { 0, -1 }, [12] = { 1, 0 } }

local function key_of(t) return (t.dir == 0 or t.dir == 8) and t.x or t.y end

function M.maintenance(ring, ports)
  local lines = {}
  for _, p in ipairs(ports) do
    if M.beyond(p, ring) then
      lines[p.dir .. ":" .. M.crossing(p)] = true
    end
  end
  local out = {}
  for _, dir in ipairs({ 0, 4, 8, 12 }) do
    local side = {}
    for _, t in ipairs(ring.tiles) do
      if t.kind == "wall" and t.dir == dir then side[#side + 1] = t end
    end
    table.sort(side, function(a, b) return key_of(a) < key_of(b) end)
    -- 변 양 끝 조각의 안쪽 칸은 포격 자리이고, 그 바로 옆 조각에 로보포트를 두어야 포격 보급 상자가 물류 범위에 든다.
    local free = function(i) return i > 1 and i < #side and not lines[dir .. ":" .. key_of(side[i])] end
    local function add(k)
      local t = side[k]
      out[#out + 1] = { x = t.x + INNER[dir][1] * M.STEP, y = t.y + INNER[dir][2] * M.STEP, dir = dir }
    end
    local i, last = 2, nil
    while i < #side do
      local pick = free(i) and i or free(i + 1) and i + 1 or free(i - 1) and i - 1
      if pick then
        add(pick)
        last = pick
        i = pick + M.MAINT_EVERY
      else
        i = i + 1
      end
    end
    if not last or last < #side - 1 then
      local tail = free(#side - 1) and #side - 1 or free(#side - 2) and #side - 2
      if tail and tail ~= last then add(tail) end
    end
  end
  return out
end

local function at(port, x, y)
  local dx, dy = outpost.rotate(x, y, port.dir)
  return { x = port.x + dx, y = port.y + dy, dir = port.dir }
end

function M.line(port, ring, extra)
  if port.dir ~= 0 and port.dir ~= 4 then return nil, { code = "wall_line_side" } end
  if not M.outer(port, ring) then return nil, { code = "wall_line_inner" } end
  local reach = port.dir == 0 and (port.y - (ring.N - 5)) or ((ring.E + 5) - port.x)
  local lead = M.LEAD[port.dir]
  local n = math.ceil((reach + lead) / M.STEP) + (extra or 0)
  local pieces = {}
  for k = 1, n do
    local p = at(port, -M.LINE_GROUND, lead - M.STEP * k)
    p.key = "mixed_straight"
    pieces[#pieces + 1] = p
  end
  local u = at(port, -M.LINE_GROUND + M.LINE_ELEVATED - M.UTURN.x, lead - M.STEP * n - M.UTURN.y)
  u.key = "mixed_uturn"
  pieces[#pieces + 1] = u
  local gate
  for i, tile in ipairs(ring.tiles) do
    if tile.kind == "wall" and tile.dir == port.dir then
      local along = port.dir == 0 and tile.x == port.x - M.LINE_GROUND or tile.y == port.y - M.LINE_GROUND
      if along then gate = i end
    end
  end
  return { pieces = pieces, gate = gate, length = n, lead = lead }
end

-- 남쪽 끝 기준(끝에서 남쪽으로 뻗음) 조각 자리. 서쪽 끝은 이 배치를 시계 방향 90° 돌린다.
-- 빈 칸 남쪽 끝은 지상 선이 고가 선보다 4칸 안쪽에서 끝나, 첫 조각을 4칸 당겨 지상 선을 잇는다.
local TRUNK_LEAD = -4
local TRUNK_GROUND, CONV_AT, HYPER, EXIT_AT, ENTRY_AT, UTURN_AT = -11, 30, 7, 72, 78, { x = 3, y = 142 }

local function trunk_end(ends)
  for _, e in ipairs(ends) do
    if e.dir == 0 then return e end
  end
end

function M.trunk_line(port, ring, ends, extra)
  if port.dir ~= 8 and port.dir ~= 12 then return nil, { code = "trunk_line_side" } end
  if not M.beyond(port, ring) then return nil, { code = "wall_line_inner" } end
  local turn = port.dir == 12 and 4 or 0
  local function place(key, dx, dy, dir)
    local x, y = outpost.rotate(dx, dy + TRUNK_LEAD, turn)
    return { key = key, x = port.x + x, y = port.y + y, dir = (dir + turn) % 16 }
  end
  local reach = port.dir == 8 and (ring.S + 5 - port.y) or (port.x - (ring.W - 5))
  local n = math.ceil(reach / M.STEP) + (extra or 0)
  local S = M.STEP * n
  local pieces = {}
  for k = 1, n do pieces[#pieces + 1] = place("mixed_straight", TRUNK_GROUND, M.STEP * (k - 1), 0) end
  pieces[#pieces + 1] = place("rails_converter", TRUNK_GROUND, S + CONV_AT, 12)
  local exit = place("rails_exit_mr", TRUNK_GROUND, S + EXIT_AT, 12)
  local entry = place("rails_entry_lm", TRUNK_GROUND, S + ENTRY_AT, 12)
  pieces[#pieces + 1] = exit
  pieces[#pieces + 1] = entry
  for k = 1, HYPER do
    pieces[#pieces + 1] = place("rails_hyper_straight", TRUNK_GROUND, S + CONV_AT + M.STEP * k, 12)
  end
  pieces[#pieces + 1] = place("rails_hyper_uturn", UTURN_AT.x, S + UTURN_AT.y, 8)
  local stubs = {}
  for _, pair in ipairs({ { exit, ends.exit }, { entry, ends.entry } }) do
    local e = trunk_end(pair[2])
    local x, y = outpost.rotate(e.x, e.y, pair[1].dir)
    stubs[#stubs + 1] = { x = pair[1].x + x, y = pair[1].y + y, dir = (e.dir + pair[1].dir) % 16 }
  end
  local gate
  for i, tile in ipairs(ring.tiles) do
    if tile.kind == "wall" and tile.dir == port.dir then
      if key_of(tile) == M.crossing(port) then gate = i end
    end
  end
  return { pieces = pieces, gate = gate, length = n, port = trunk.ports(stubs)[1] }
end

M.KEYS = {
  wall = "mixed_wall", corner = "mixed_wall_corner", gate = "mixed_wall_gate",
  maint = "mixed_wall_roboport", arty = "rb_artillery",
}

local CLEARED = { tree = true, ["simple-entity"] = true, resource = true, cliff = true }
-- 공개 조각끼리 갈래 선로가 겹쳐 놓이도록 설계돼 있다. 같은 선의 조각이 놓은 것(`own`)만 겹침으로 본다.
local GROUND_RAIL = {
  ["straight-rail"] = true, ["curved-rail-a"] = true, ["curved-rail-b"] = true, ["half-diagonal-rail"] = true,
}
local BESIDE_RAIL = { ["rail-signal"] = true, ["rail-chain-signal"] = true }
for k in pairs(GROUND_RAIL) do BESIDE_RAIL[k] = true end

local OVERLAY = { ["electric-pole"] = true }
for k in pairs(BESIDE_RAIL) do OVERLAY[k] = true end

local function kind(b)
  if type(b) == "table" then return b.type, b.own end
  return b, false
end

function M.overlapped(blockers, wet)
  if wet then return false end
  local rail = false
  for _, b in ipairs(blockers) do
    local t, own = kind(b)
    if own and OVERLAY[t] then rail = true elseif not CLEARED[t] then return false end
  end
  return rail
end

function M.placeable(name, blockers, wet)
  if wet or name == "rail-support" or name:find("^elevated%-") then return false end
  for _, b in ipairs(blockers) do
    local t, own = kind(b)
    if not (CLEARED[t] or own and GROUND_RAIL[name] and BESIDE_RAIL[t]) then return false end
  end
  return true
end

function M.swap_gate(grid, gate)
  return gate ~= nil and grid.walled == true and not grid.gates[gate]
end

function M.tile_key(grid, i)
  local t = grid.wall.tiles[i]
  if t.kind == "corner" then return M.KEYS.corner end
  return grid.gates[i] and M.KEYS.gate or M.KEYS.wall
end

function M.teardown(grid)
  local out = {}
  if grid.walled then
    for i, t in ipairs(grid.wall.tiles) do
      out[#out + 1] = { key = M.tile_key(grid, i), x = t.x, y = t.y, dir = t.dir }
    end
    for _, m in ipairs(grid.wall.maint) do
      out[#out + 1] = { key = M.KEYS.maint, x = m.x, y = m.y, dir = m.dir }
    end
    for _, a in ipairs(grid.wall.arty) do
      out[#out + 1] = { key = M.KEYS.arty, x = a.x, y = a.y, dir = 0, square = true }
    end
  end
  for _, l in ipairs(grid.lines or {}) do
    for _, pc in ipairs(l.pieces) do out[#out + 1] = pc end
  end
  return out
end

return M
