local grid = require("core.grid")
local railpath = require("core.railpath")

local M = {}

M.TRACK_OFFSETS = { 3, 7 }

function M.node_position(input, i, j)
  return { x = input.origin.x + i * input.pitch, y = input.origin.y + j * input.pitch }
end

local function parse_edge(key)
  local dir, i, j = key:match("^([hv]):(-?%d+),(-?%d+)$")
  return dir, tonumber(i), tonumber(j)
end

function M.edge_nodes(key)
  local dir, i, j = parse_edge(key)
  if dir == "h" then return { i .. "," .. j, (i + 1) .. "," .. j } end
  return { i .. "," .. j, i .. "," .. (j + 1) }
end

local function edges_for(blocks)
  local set = {}
  for _, b in ipairs(blocks) do
    local bx, by = b[1], b[2]
    set["h:" .. bx .. "," .. by] = true
    set["h:" .. bx .. "," .. (by + 1)] = true
    set["v:" .. bx .. "," .. by] = true
    set["v:" .. (bx + 1) .. "," .. by] = true
  end
  local list = {}
  for k in pairs(set) do list[#list + 1] = k end
  table.sort(list)
  return list
end

local function band(input, key)
  local dir, i, j = parse_edge(key)
  local p, B = input.pitch, grid.CONST.B
  local n = M.node_position(input, i, j)
  if dir == "h" then return { x = n.x, y = n.y, w = p, h = B, dir = dir } end
  return { x = n.x, y = n.y, w = B, h = p, dir = dir }
end

local function blocked_at(index, x, y)
  local col = index.at[x]
  return col and col[y]
end

-- 칸 하나는 가로 띠 하나와 세로 띠 하나에만 속할 수 있다 → 한 번 순회로 변별로 나눈다.
-- 같은 순회에서 칸 키를 풀어 좌표 색인을 만든다 → 계획의 다른 단계가 칸 키를 다시 만들거나 풀지 않는다 (D#174).
local function blocked_by_edge(input)
  local out, names = {}, { h = {}, v = {} }
  local index = { at = {}, x = {}, y = {} }
  local p, B, o = input.pitch, grid.CONST.B, input.origin
  local function put(dir, i, j, key)
    local row = names[dir][i] or {}
    names[dir][i] = row
    local edge = row[j]
    if not edge then
      edge = dir .. ":" .. i .. "," .. j
      row[j] = edge
      out[edge] = {}
    end
    local list = out[edge]
    list[#list + 1] = key
  end
  for key in pairs(input.blocked) do
    local x, y = key:match("^(-?%d+),(-?%d+)$")
    x, y = tonumber(x), tonumber(y)
    index.x[key], index.y[key] = x, y
    local col = index.at[x] or {}
    index.at[x] = col
    col[y] = key
    local dx, dy = x - o.x, y - o.y
    local i, j = math.floor(dx / p), math.floor(dy / p)
    if dy - j * p < B then put("h", i, j, key) end
    if dx - i * p < B then put("v", i, j, key) end
  end
  for _, list in pairs(out) do table.sort(list) end
  return out, index
end

-- 영역 안 칸 이름 하나로 종류를 정한다 → 종류마다 영역을 다시 찾지 않는다 (D#174).
-- tiles 는 이름 → 충돌 층 집합이다. 물 층도 용암 층도 없는 타일은 배치 불가 칸이 아니라 결과에 없다.
function M.tile_kinds(tiles, fill_names)
  local fill = {}
  for _, name in ipairs(fill_names) do fill[name] = true end
  local out = {}
  for name, layers in pairs(tiles) do
    if layers.lava_tile then
      out[name] = "lava"
    elseif name == "oil-ocean-deep" then
      out[name] = "deep"
    elseif layers.water_tile then
      out[name] = fill[name] and "fill" or "water"
    end
  end
  return out
end

-- 같은 좌표 값의 문자열을 다시 만들지 않는다 → 숫자 서식이 칸 키 비용의 대부분이다 (D#174).
function M.key_maker()
  local text = {}
  return function(x, y)
    local sx, sy = text[x], text[y]
    if not sx then
      sx = tostring(x)
      text[x] = sx
    end
    if not sy then
      sy = tostring(y)
      text[y] = sy
    end
    return sx .. "," .. sy
  end
end

function M.bands(input)
  local out = {}
  for _, key in ipairs(edges_for(input.blocks)) do
    local b = band(input, key)
    out[#out + 1] = { edge = key, x = b.x, y = b.y, w = b.w, h = b.h }
  end
  return out
end

local RAMP = 16

-- 받침 거리는 설치본 관측값이다: 프로토타입 범위에서 1을 뺀 뒤 선로 2칸 격자로 내린다.
local function reach(range) return 2 * math.floor((range - 1) / 2) end

local function at(area, t, off)
  if area.dir == "h" then return area.x + t, area.y + off end
  return area.x + off, area.y + t
end

local function support_ok(input, area, off, t, deep_ok)
  for dt = -2, 1 do
    for dc = -2, 1 do
      local key = blocked_at(input.index, at(area, t + dt, off + dc))
      local kind = key and input.blocked[key]
      if not (kind == nil or kind == "water" or (kind == "deep" and deep_ok)) then return false end
    end
  end
  return true
end

local function supports_for(input, area, off, e1, e2, deep_ok)
  local sr = reach(input.support_range)
  local covered, out = e1 + reach(input.ramp_range), {}
  while covered < e2 - reach(input.ramp_range) do
    local pick
    for c = math.min(covered + sr, e2 - 2), math.max(covered - sr + 2, e1 + 2), -2 do
      if support_ok(input, area, off, c, deep_ok) then pick = c break end
    end
    if not pick then return nil end
    out[#out + 1] = pick
    covered = pick + sr
  end
  return out
end

-- 교차로 이음과 정거장 분기 이음(분기점에서 본선 신호까지 10칸)은 지상 조각이라 경사로를 그 바깥에 둔다.
local function ramp_bounds(input, dir)
  local c = grid.CONST
  if dir == "v" then return c.B + c.J + 2, input.pitch - c.J - 2 end
  local run = math.ceil(input.station_length / 2) * 2
  return c.B + c.C + 12, c.B + c.C + 2 * c.S + run - 12
end

local function all_fill(input, keys)
  for _, k in ipairs(keys) do
    if input.blocked[k] ~= "fill" then return false end
  end
  return true
end

local function crossing(input, area, tiles)
  if input.planet ~= "fulgora" then
    if not all_fill(input, tiles) then return nil, "blocked" end
    if not input.landfill_unlocked then return nil, "landfill_locked" end
    return { landfill = true }
  end
  if not input.elevated_unlocked then return nil, "elevated_locked" end
  local w1, w2
  for _, k in ipairs(tiles) do
    local t = area.dir == "h" and input.index.x[k] - area.x or input.index.y[k] - area.y
    w1, w2 = math.min(w1 or t, t), math.max(w2 or t, t)
  end
  local e1, e2 = w1 - w1 % 2, w2 + 1 + (w2 + 1) % 2
  local lo, hi = ramp_bounds(input, area.dir)
  if e1 - RAMP < lo or e2 + RAMP > hi then return nil, "ramp_room" end
  local supports, reason = {}, nil
  for track, off in ipairs(M.TRACK_OFFSETS) do
    supports[track] = supports_for(input, area, off, e1, e2, input.foundations_unlocked)
    if not supports[track] then
      if input.foundations_unlocked or not supports_for(input, area, off, e1, e2, true) then
        return nil, "support_gap"
      end
      reason = "foundations_locked"
    end
  end
  if reason then return nil, reason end
  return { e1 = e1, e2 = e2, supports = supports }
end

local function heading_of(dir, track)
  if dir == "h" then return track == 2 and 4 or 12 end
  return track == 1 and 8 or 0
end

-- 설치본 관측: 선로 끝점의 신호는 진행 방향 오른쪽 칸 가운데에 서고, 방향 값이 진행 방향의 반대여야 선로에 붙는다.
-- 대각선 쪽 끝(3·11·15)은 관측한 자리만 쓴다.
local SIGNAL_OFFSET = {
  [0] = { 1.5, 0.5 }, [3] = { -0.5, 1.5 }, [4] = { -0.5, 1.5 },
  [7] = { -1.5, -0.5 }, [8] = { -1.5, -0.5 }, [11] = { 0.5, -1.5 }, [12] = { 0.5, -1.5 }, [15] = { 1.5, 0.5 },
}

function M.signal_at(e, heading)
  local o = assert(SIGNAL_OFFSET[heading], "no observed signal place for heading " .. heading)
  return { x = e.x + o[1], y = e.y + o[2] }, (heading + 8) % 16
end

-- 본선 신호를 갈라짐 바로 뒤에 두면 분기 선로와 겹친다 (설치본 관측).
M.MAIN_SIGNAL = 10

local function crossing_signals(key, area, input, elevated)
  local c, out = grid.CONST, {}
  local nodes = M.edge_nodes(key)
  for track, off in ipairs(M.TRACK_OFFSETS) do
    local heading = heading_of(area.dir, track)
    for n, node in ipairs(nodes) do
      local x, y = at(area, n == 1 and c.B + c.J or input.pitch - c.J, off)
      local position, direction = M.signal_at({ x = x, y = y }, heading)
      out[#out + 1] = {
        node = node, edge = key, track = track,
        type = "chain",
        position = position, direction = direction,
      }
    end
  end
  -- 진출 신호가 연쇄라, 정거장 분기가 없는 변에도 각 선로의 분기 본선 신호 자리에 일반 신호를 둬 연쇄를 끊는다.
  local run = math.ceil(input.station_length / 2) * 2
  local mains
  if area.dir == "v" then
    mains = { [2] = input.pitch - c.C - M.MAIN_SIGNAL, [1] = input.pitch - c.C - 2 * c.S - run + M.MAIN_SIGNAL }
  else
    mains = { [2] = c.B + c.C + M.MAIN_SIGNAL, [1] = c.B + c.C + 2 * c.S + run - M.MAIN_SIGNAL }
  end
  for _, track in ipairs({ 2, 1 }) do
    local t = mains[track]
    local ramped = elevated and t >= elevated.e1 - RAMP - 1 and t <= elevated.e2 + RAMP + 1
    if not ramped then
      local x, y = at(area, t, M.TRACK_OFFSETS[track])
      local position, direction = M.signal_at({ x = x, y = y }, heading_of(area.dir, track))
      out[#out + 1] = {
        main = true, edge = key, track = track, type = "rail", position = position, direction = direction,
      }
    end
  end
  return out
end

local TURN = 10

local function block_turns(input, bx, by)
  local B, near, far = grid.CONST.B, M.TRACK_OFFSETS[1], M.TRACK_OFFSETS[2]
  local ne, se = M.node_position(input, bx + 1, by), M.node_position(input, bx + 1, by + 1)
  local sw, nw = M.node_position(input, bx, by + 1), M.node_position(input, bx, by)
  local list = {
    { node = (bx + 1) .. "," .. by, from = "h:" .. bx .. "," .. by, to = "v:" .. (bx + 1) .. "," .. by,
      start = { x = ne.x - TURN, y = ne.y + far, heading = 4 } },
    { node = (bx + 1) .. "," .. (by + 1), from = "v:" .. (bx + 1) .. "," .. by, to = "h:" .. bx .. "," .. (by + 1),
      start = { x = se.x + near, y = se.y - TURN, heading = 8 } },
    { node = bx .. "," .. (by + 1), from = "h:" .. bx .. "," .. (by + 1), to = "v:" .. bx .. "," .. by,
      start = { x = sw.x + B + TURN, y = sw.y + near, heading = 12 } },
    { node = bx .. "," .. by, from = "v:" .. bx .. "," .. by, to = "h:" .. bx .. "," .. by,
      start = { x = nw.x + far, y = nw.y + B + TURN, heading = 0 } },
  }
  for _, t in ipairs(list) do
    local h = t.start.heading
    t.pieces = railpath.path(t.start, { (h + 1) % 16, (h + 2) % 16, (h + 3) % 16, (h + 4) % 16 })
  end
  return list
end

local function all_turns(input)
  local out = {}
  for _, b in ipairs(input.blocks) do
    for _, t in ipairs(block_turns(input, b[1], b[2])) do out[#out + 1] = t end
  end
  return out
end

local REACH = 3

-- 막힌 칸을 돌려준다 → 모두 매립 가능 칸이면 매립하고 회전을 놓는다 (D#127).
local function turn_blocked(input, t)
  local out = {}
  for _, p in ipairs(t.pieces) do
    for x = p.x - REACH, p.x + REACH - 1 do
      for y = p.y - REACH, p.y + REACH - 1 do
        local k = blocked_at(input.index, x, y)
        if k then out[#out + 1] = k end
      end
    end
  end
  return out
end

function M.turn_areas(input)
  local out = {}
  for _, t in ipairs(all_turns(input)) do
    local x1, y1, x2, y2
    for _, p in ipairs(t.pieces) do
      x1, y1 = math.min(x1 or p.x, p.x), math.min(y1 or p.y, p.y)
      x2, y2 = math.max(x2 or p.x, p.x), math.max(y2 or p.y, p.y)
    end
    out[#out + 1] = { node = t.node, x = x1 - REACH, y = y1 - REACH, w = x2 - x1 + 2 * REACH, h = y2 - y1 + 2 * REACH }
  end
  return out
end

function M.generate(input)
  for _, name in ipairs({ input.rail, input.chain_signal, input.signal }) do
    if not input.enabled[name] then return nil, { code = "locked", tech = input.unlocked_by[name] } end
  end
  local plan = { segments = {}, signals = {}, supports = {}, ramps = {}, skipped = {}, turns = {}, landfill = {} }
  local filled = {}
  local function fill(keys)
    for _, k in ipairs(keys) do
      if not filled[k] then
        filled[k] = true
        plan.landfill[#plan.landfill + 1] = { x = input.index.x[k], y = input.index.y[k] }
      end
    end
  end
  local by_edge, index = blocked_by_edge(input)
  input = setmetatable({ index = index }, { __index = input })
  for _, key in ipairs(edges_for(input.blocks)) do
    local area = band(input, key)
    local tiles = by_edge[key] or {}
    local elevated, reason
    if #tiles > 0 then
      elevated, reason = crossing(input, area, tiles)
    end
    if reason then
      local skip = { edge = key, reason = reason }
      if reason == "blocked" then skip.tiles = tiles end
      plan.skipped[#plan.skipped + 1] = skip
    else
      local span
      if elevated and elevated.landfill then
        fill(tiles)
        elevated = nil
      end
      if elevated then
        local x1, y1 = at(area, elevated.e1, 0)
        local x2, y2 = at(area, elevated.e2, 0)
        span = area.dir == "h" and { from = x1, to = x2 } or { from = y1, to = y2 }
        local up, down = area.dir == "h" and "east" or "south", area.dir == "h" and "west" or "north"
        for track, off in ipairs(M.TRACK_OFFSETS) do
          local ux, uy = at(area, elevated.e1 - RAMP / 2, off)
          local dx, dy = at(area, elevated.e2 + RAMP / 2, off)
          plan.ramps[#plan.ramps + 1] = { edge = key, track = track, x = ux, y = uy, dir = up }
          plan.ramps[#plan.ramps + 1] = { edge = key, track = track, x = dx, y = dy, dir = down }
          for _, c in ipairs(elevated.supports[track]) do
            local sx, sy = at(area, c, off)
            plan.supports[#plan.supports + 1] = { edge = key, track = track, x = sx, y = sy }
          end
        end
      end
      for track, off in ipairs(M.TRACK_OFFSETS) do
        local a, b
        if area.dir == "h" then
          a, b = { x = area.x, y = area.y + off }, { x = area.x + area.w, y = area.y + off }
        else
          a, b = { x = area.x + off, y = area.y }, { x = area.x + off, y = area.y + area.h }
        end
        plan.segments[#plan.segments + 1] = { edge = key, track = track, a = a, b = b, elevated = span }
      end
      for _, sg in ipairs(crossing_signals(key, area, input, elevated)) do plan.signals[#plan.signals + 1] = sg end
    end
  end
  local skipped = {}
  for _, s in ipairs(plan.skipped) do skipped[s.edge] = true end
  for _, t in ipairs(all_turns(input)) do
    if not (skipped[t.from] or skipped[t.to]) then
      local hit = turn_blocked(input, t)
      if #hit > 0 and not (input.planet ~= "fulgora" and input.landfill_unlocked and all_fill(input, hit)) then
        plan.skipped[#plan.skipped + 1] = { node = t.node, reason = "turn_blocked" }
      else
        fill(hit)
        plan.turns[#plan.turns + 1] = t
      end
    end
  end
  return plan
end

local function ground(x, span)
  return not span or x + 1 <= span.from - RAMP or x - 1 >= span.to + RAMP
end

local function high(x, span)
  return span and x - 1 >= span.from and x + 1 <= span.to
end

function M.items(plan, names)
  local out = {}
  local function add(name, x, y, dir, w, h)
    out[#out + 1] = { name = name, position = { x = x, y = y }, direction = dir, w = w, h = h }
  end
  for _, s in ipairs(plan.segments) do
    local h = s.a.y == s.b.y
    local from, to = h and s.a.x or s.a.y, h and s.b.x or s.b.y
    for v = from + 1, to - 1, 2 do
      local x, y = h and v or s.a.x, h and s.a.y or v
      local dir = h and "east" or "north"
      if ground(v, s.elevated) then add(names.rail, x, y, dir, 2, 2) end
      if high(v, s.elevated) then add(names.elevated, x, y, dir, 2, 2) end
    end
  end
  for _, r in ipairs(plan.ramps) do
    local h = r.dir == "east" or r.dir == "west"
    add(names.ramp, r.x, r.y, r.dir, h and RAMP or 2, h and 2 or RAMP)
  end
  for _, sp in ipairs(plan.supports) do
    local h = sp.edge:sub(1, 1) == "h"
    add(names.support, sp.x, sp.y, h and "east" or "north", 3, 3)
  end
  for _, t in ipairs(plan.turns) do
    for _, p in ipairs(t.pieces) do add(names[p.kind], p.x, p.y, p.direction, 2, 2) end
  end
  return out
end


return M
