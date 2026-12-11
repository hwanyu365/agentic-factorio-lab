local outpost = require("core.outpost")

local M = {}

local TRACK = 6
local VEC = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }
local WIDEN = { 0, 60, 120, 200, 300 }
local PASS = {
  tree = true, ["simple-entity"] = true, resource = true, cliff = true, fish = true, character = true,
  ["item-entity"] = true, ["rail-signal"] = true, ["rail-chain-signal"] = true,
  ["straight-rail"] = true, ["half-diagonal-rail"] = true, ["curved-rail-a"] = true, ["curved-rail-b"] = true,
  ["elevated-straight-rail"] = true, ["elevated-half-diagonal-rail"] = true,
  ["elevated-curved-rail-a"] = true, ["elevated-curved-rail-b"] = true, ["rail-ramp"] = true, ["rail-support"] = true,
}
local TURNS = { {} }
do
  local last = { {} }
  for _ = 1, 4 do
    local grown = {}
    for _, t in ipairs(last) do
      for _, d in ipairs({ 4, 12 }) do
        local n = { table.unpack(t) }
        n[#n + 1] = d
        grown[#grown + 1] = n
        TURNS[#TURNS + 1] = n
      end
    end
    last = grown
  end
end

function M.ports(ends)
  local out = {}
  for i, a in ipairs(ends) do
    for j = i + 1, #ends do
      local b = ends[j]
      if a.dir == b.dir then
        local across = (a.dir == 0 or a.dir == 8) and (a.y == b.y and math.abs(a.x - b.x) == TRACK)
          or ((a.dir == 4 or a.dir == 12) and a.x == b.x and math.abs(a.y - b.y) == TRACK)
        if across then out[#out + 1] = { x = (a.x + b.x) / 2, y = (a.y + b.y) / 2, dir = a.dir } end
      end
    end
  end
  table.sort(out, function(p, q) return p.y ~= q.y and p.y < q.y or p.x < q.x end)
  return out
end

function M.locate(center, stop_bp, stop_world)
  local rot = (stop_world.dir - stop_bp.dir) % 16
  local x, y = outpost.rotate(stop_bp.x - center.x, stop_bp.y - center.y, rot)
  return { x = stop_world.x - x, y = stop_world.y - y, dir = rot }
end

local function attach(piece, idx, at, heading)
  local port = piece.ports[idx]
  local rot = ((heading + 8) - port.dir) % 16
  local x, y = outpost.rotate(port.x - piece.center.x, port.y - piece.center.y, rot)
  local r = { key = piece.key, x = at.x - x, y = at.y - y, dir = rot }
  local other = piece.ports[3 - idx]
  local w = outpost.place(r, piece.center, other)
  return r, { x = w.x, y = w.y }, (other.dir + rot) % 16
end

local function corner(piece, at, from, to)
  for idx = 1, 2 do
    local r, exit, h = attach(piece, idx, at, from)
    if h == to then return r, exit end
  end
end

local function free(blocked, x, y)
  return not blocked[math.floor(x) .. "," .. math.floor(y)]
end

local function leg(out, P, at, h, len, blocked)
  local v = VEC[h]
  local lx, ly = v[2] * TRACK / 2, -v[1] * TRACK / 2
  for k = 0, len / 2 - 1 do
    local cx, cy = at.x + v[1] * (1 + 2 * k), at.y + v[2] * (1 + 2 * k)
    for _, s in ipairs({ -1, 1 }) do
      if not free(blocked, cx + s * lx, cy + s * ly) then return nil end
    end
  end
  local pos, rest = at, len
  while rest >= 100 do
    local r, exit = attach(P.straight, 1, pos, h)
    out.pieces[#out.pieces + 1] = r
    pos, rest = exit, rest - 100
  end
  if rest >= 54 then
    local r, exit = attach(P.half, 1, pos, h)
    out.pieces[#out.pieces + 1] = r
    pos, rest = exit, rest - 54
  end
  for k = 0, rest / 2 - 1 do
    local cx, cy = pos.x + v[1] * (1 + 2 * k), pos.y + v[2] * (1 + 2 * k)
    for _, s in ipairs({ -1, 1 }) do
      out.rails[#out.rails + 1] = { x = cx + s * lx, y = cy + s * ly, dir = (h == 0 or h == 8) and 0 or 4 }
    end
  end
  return { x = at.x + v[1] * len, y = at.y + v[2] * len }
end

local function lengths(heads, rx, ry)
  local opts = { {} }
  for _, axis in ipairs({ { 1, rx }, { 2, ry } }) do
    local legs = {}
    for i, h in ipairs(heads) do
      local s = VEC[h][axis[1]]
      if s ~= 0 then legs[#legs + 1] = { i = i, s = s } end
    end
    local R = axis[2]
    local choices
    if #legs == 0 then
      if R ~= 0 then return {} end
      choices = { {} }
    elseif #legs == 1 then
      if legs[1].s * R < 0 then return {} end
      choices = { { [legs[1].i] = legs[1].s * R } }
    else
      local a, b = legs[1], legs[2]
      if a.s == b.s then
        local t = a.s * R
        if t < 0 then return {} end
        choices = { { [a.i] = t, [b.i] = 0 }, { [a.i] = 0, [b.i] = t } }
      else
        local la, lb = math.max(a.s * R, 0), math.max(b.s * R, 0)
        choices = {}
        for _, wide in ipairs(WIDEN) do choices[#choices + 1] = { [a.i] = la + wide, [b.i] = lb + wide } end
      end
    end
    local next = {}
    for _, o in ipairs(opts) do
      for _, c in ipairs(choices) do
        local m = {}
        for k, v in pairs(o) do m[k] = v end
        for k, v in pairs(c) do m[k] = v end
        next[#next + 1] = m
      end
    end
    opts = next
  end
  return opts
end

local function corner_free(blocked, a, b, h)
  local v = VEC[h]
  local apex = { x = a.x + v[1] * math.abs((b.x - a.x) * v[1] + (b.y - a.y) * v[2]),
    y = a.y + v[2] * math.abs((b.x - a.x) * v[1] + (b.y - a.y) * v[2]) }
  for _, seg in ipairs({ { a, apex }, { apex, b } }) do
    for t = 0, 1, 0.05 do
      local x, y = seg[1].x + (seg[2].x - seg[1].x) * t, seg[1].y + (seg[2].y - seg[1].y) * t
      if not free(blocked, x, y) then return false end
    end
  end
  return true
end

function M.route(start, goal, P, blocked)
  local want = (goal.dir + 8) % 16
  local best
  for _, turns in ipairs(TURNS) do
    local heads = { start.dir }
    for i, t in ipairs(turns) do heads[i + 1] = (heads[i] + t) % 16 end
    if heads[#heads] == want then
      local ok = true
      local rx, ry = goal.x - start.x, goal.y - start.y
      for i = 1, #turns do
        local _, exit = corner(P.corner, { x = 0, y = 0 }, heads[i], heads[i + 1])
        if not exit then ok = false break end
        rx, ry = rx - exit.x, ry - exit.y
      end
      for _, lens in ipairs(ok and lengths(heads, rx, ry) or {}) do
        local even, total = true, 100 * #turns
        for i = 1, #heads do
          local l = lens[i] or 0
          if l % 2 ~= 0 then even = false end
          total = total + l
        end
        if even and (not best or total < best.length) then
          local out = { pieces = {}, rails = {}, length = total }
          local at = { x = start.x, y = start.y }
          for i = 1, #heads do
            at = leg(out, P, at, heads[i], lens[i] or 0, blocked)
            if not at then break end
            if i < #heads then
              local r, exit = corner(P.corner, at, heads[i], heads[i + 1])
              if not corner_free(blocked, at, exit, heads[i]) then at = nil break end
              out.pieces[#out.pieces + 1] = r
              at = exit
            end
          end
          if at then best = out end
        end
      end
    end
  end
  return best
end

function M.front(port)
  local v = VEC[port.dir]
  return { x = port.x + v[1], y = port.y + v[2] }
end

-- 앞자리에 선로가 있는 출입구는 다른 간선이 이미 쓰는 것이다.
function M.free(goals, taken)
  local out = {}
  for _, g in ipairs(goals) do
    local f = M.front(g)
    if not taken[f.x .. "," .. f.y] then out[#out + 1] = g end
  end
  return out
end

-- `blocked` 가 함수면 출입구마다 막힌 칸을 따로 받는다 → 경로마다 물을 찾는 범위가 다르다.
function M.solid(kind, ghost_kind)
  if kind == "entity-ghost" then return not PASS[ghost_kind] end
  return not PASS[kind]
end

function M.goals(unload, plates, taken)
  if #M.free(plates, taken) > 0 then return plates end
  local out = {}
  for _, g in ipairs(unload) do out[#out + 1] = g end
  for _, g in ipairs(plates) do out[#out + 1] = g end
  return out
end

function M.pick(start, goals, taken, P, blocked)
  local best, goal
  for _, g in ipairs(M.free(goals, taken)) do
    local r = M.route(start, g, P, type(blocked) == "function" and blocked(g) or blocked)
    if r and (not best or r.length < best.length) then best, goal = r, g end
  end
  return best, goal
end

return M
