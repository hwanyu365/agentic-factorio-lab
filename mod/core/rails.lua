local grid = require("core.grid")

local M = {}

M.TRACK_OFFSETS = { 3, 7 }
local SUPPORT_OFFSET = 5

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

local function support_plan(input, area)
  local function at(t)
    if area.dir == "h" then return area.x + t, area.y + SUPPORT_OFFSET end
    return area.x + SUPPORT_OFFSET, area.y + t
  end
  local function usable(t)
    local kind = input.blocked[tile_key(at(t))]
    return kind == nil or (kind == "deep" and input.foundations_unlocked)
  end
  local last = input.pitch - 1
  if not usable(0) or not usable(last) then return nil end
  local supports, pos = {}, 0
  while last - pos > input.ramp_range do
    local reach = pos == 0 and input.ramp_range or input.support_range
    local pick
    for t = math.min(pos + reach, last - 1), pos + 1, -1 do
      if usable(t) then pick = t break end
    end
    if not pick then return nil end
    local x, y = at(pick)
    supports[#supports + 1] = { x = x, y = y }
    pos = pick
  end
  local ax, ay = at(0)
  local bx, by = at(last)
  return supports, { { x = ax, y = ay }, { x = bx, y = by } }
end

local function crossing(input, area, tiles)
  if input.planet ~= "fulgora" then return nil, "blocked" end
  if not input.elevated_unlocked then return nil, "elevated_locked" end
  if not input.foundations_unlocked then
    for _, k in ipairs(tiles) do
      if input.blocked[k] == "deep" then return nil, "foundations_locked" end
    end
  end
  local supports, ramps = support_plan(input, area)
  if not supports then return nil, "support_gap" end
  return { supports = supports, ramps = ramps }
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
        if elevated then
          for _, s in ipairs(elevated.supports) do
            plan.supports[#plan.supports + 1] = { edge = key, x = s.x, y = s.y }
          end
          for _, r in ipairs(elevated.ramps) do
            plan.ramps[#plan.ramps + 1] = { edge = key, x = r.x, y = r.y }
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
          plan.segments[#plan.segments + 1] = { edge = key, track = track, a = a, b = b, elevated = elevated ~= nil }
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

return M
