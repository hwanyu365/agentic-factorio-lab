local grid = require("core.grid")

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

-- 오른쪽 통행: 동서 선로는 남쪽(2번)이 동행, 남북 선로는 서쪽(1번)이 남행이다.
function M.enters(key, track, node)
  local nodes = M.edge_nodes(key)
  local dir = parse_edge(key)
  local forward = (dir == "h" and track == 2) or (dir == "v" and track == 1)
  return node == (forward and nodes[2] or nodes[1])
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

local function tile_key(x, y) return x .. "," .. y end

-- 칸 하나는 가로 띠 하나와 세로 띠 하나에만 속할 수 있다 → 한 번 순회로 변별로 나눈다.
local function blocked_by_edge(input)
  local out = {}
  local p, B, o = input.pitch, grid.CONST.B, input.origin
  local function put(edge, key)
    out[edge] = out[edge] or {}
    out[edge][#out[edge] + 1] = key
  end
  for key in pairs(input.blocked) do
    local x, y = key:match("^(-?%d+),(-?%d+)$")
    local dx, dy = tonumber(x) - o.x, tonumber(y) - o.y
    local i, j = math.floor(dx / p), math.floor(dy / p)
    if dy - j * p < B then put("h:" .. i .. "," .. j, key) end
    if dx - i * p < B then put("v:" .. i .. "," .. j, key) end
  end
  for _, list in pairs(out) do table.sort(list) end
  return out
end

function M.bands(input)
  local out = {}
  for _, key in ipairs(edges_for(input.blocks)) do
    if not input.existing[key] then
      local b = band(input, key)
      out[#out + 1] = { edge = key, x = b.x, y = b.y, w = b.w, h = b.h }
    end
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
      local kind = input.blocked[tile_key(at(area, t + dt, off + dc))]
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

local function crossing(input, area, tiles)
  if input.planet ~= "fulgora" then return nil, "blocked" end
  if not input.elevated_unlocked then return nil, "elevated_locked" end
  local w1, w2
  for _, k in ipairs(tiles) do
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    local t = area.dir == "h" and tonumber(x) - area.x or tonumber(y) - area.y
    w1, w2 = math.min(w1 or t, t), math.max(w2 or t, t)
  end
  local e1, e2 = w1 - w1 % 2, w2 + 1 + (w2 + 1) % 2
  if e1 - RAMP < grid.CONST.B + 2 or e2 + RAMP > input.pitch - 2 then return nil, "ramp_room" end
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

local function signal_position(area, track, node_at_start)
  local off, B = M.TRACK_OFFSETS[track], grid.CONST.B
  if area.dir == "h" then
    return { x = node_at_start and area.x + B or area.x + area.w - 1, y = area.y + off }
  end
  return { x = area.x + off, y = node_at_start and area.y + B or area.y + area.h - 1 }
end

function M.generate(input)
  for _, name in ipairs({ input.rail, input.chain_signal, input.signal }) do
    if not input.enabled[name] then return nil, { code = "locked", tech = input.unlocked_by[name] } end
  end
  local plan = { segments = {}, signals = {}, supports = {}, ramps = {}, skipped = {} }
  local by_edge = blocked_by_edge(input)
  for _, key in ipairs(edges_for(input.blocks)) do
    if not input.existing[key] then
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
        local nodes = M.edge_nodes(key)
        for track, off in ipairs(M.TRACK_OFFSETS) do
          local a, b
          if area.dir == "h" then
            a, b = { x = area.x, y = area.y + off }, { x = area.x + area.w, y = area.y + off }
          else
            a, b = { x = area.x + off, y = area.y }, { x = area.x + off, y = area.y + area.h }
          end
          plan.segments[#plan.segments + 1] = { edge = key, track = track, a = a, b = b, elevated = span }
          for n, node in ipairs(nodes) do
            plan.signals[#plan.signals + 1] = {
              node = node, edge = key, track = track,
              type = M.enters(key, track, node) and "chain" or "rail",
              position = signal_position(area, track, n == 1),
            }
          end
        end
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
  return out
end

return M
