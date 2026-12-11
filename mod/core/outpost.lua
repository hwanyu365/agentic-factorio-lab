local M = {}

local floor = math.floor
local DIRS = { 0, 4, 8, 12 }
local CHECK_LIMIT = 1000

function M.rotate(x, y, dir)
  if dir == 4 then return -y, x end
  if dir == 8 then return -x, -y end
  if dir == 12 then return y, -x end
  return x, y
end

function M.center(boxes)
  local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
  for _, box in ipairs(boxes) do
    l, t = math.min(l, box[1]), math.min(t, box[2])
    r, b = math.max(r, box[3]), math.max(b, box[4])
  end
  return { x = floor((l + r) / 2), y = floor((t + b) / 2) }
end

function M.shift(want, got)
  local by = {}
  for _, w in ipairs(want) do
    by[w.name] = by[w.name] or {}
    by[w.name][#by[w.name] + 1] = w
  end
  local votes, best, top = {}, { x = 0, y = 0 }, 0
  for _, g in ipairs(got) do
    for _, w in ipairs(by[g.name] or {}) do
      local dx, dy = g.x - w.x, g.y - w.y
      local k = dx .. "," .. dy
      votes[k] = (votes[k] or 0) + 1
      local v = votes[k]
      if v > top or (v == top and math.abs(dx) + math.abs(dy) < math.abs(best.x) + math.abs(best.y)) then
        best, top = { x = dx, y = dy }, v
      end
    end
  end
  return best
end

function M.bases(list)
  local out = {}
  for _, kind in ipairs({ "mining", "oilfield", "waterfield" }) do
    for _, e in ipairs(list(kind)) do out[#out + 1] = e end
  end
  return out
end

local CLEARABLE = {
  tree = true, ["simple-entity"] = true, resource = true, character = true, corpse = true,
  ["entity-ghost"] = true, ["tile-ghost"] = true, ["item-entity"] = true,
}

function M.clearable(type, cliffs)
  if type == "cliff" then return cliffs == true end
  return CLEARABLE[type] == true
end

local REMOVABLE = { tree = true, ["simple-entity"] = true }

function M.removable(type, cliffs)
  if type == "cliff" then return cliffs == true end
  return REMOVABLE[type] == true
end

function M.unload_for(name, unloads)
  local want = "Main Base " .. name
  for _, e in ipairs(unloads) do
    for _, s in ipairs(e.info.stops) do
      if s.name == want then return e, s end
    end
  end
end

function M.place(r, center, p)
  local x, y = M.rotate(p.x - center.x, p.y - center.y, r.dir)
  return { x = r.x + x, y = r.y + y }
end

function M.parse(set)
  local list = {}
  for k in pairs(set) do
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    list[#list + 1] = { tonumber(x), tonumber(y) }
  end
  return list
end

function M.prefix(list)
  local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
  for _, t in ipairs(list) do
    x1, y1 = math.min(x1, t[1]), math.min(y1, t[2])
    x2, y2 = math.max(x2, t[1]), math.max(y2, t[2])
  end
  local w = x2 - x1 + 1
  local s = {}
  for _, t in ipairs(list) do
    local i = (t[2] - y1 + 1) * (w + 1) + (t[1] - x1 + 1)
    s[i] = (s[i] or 0) + 1
  end
  for y = 1, y2 - y1 + 1 do
    for x = 1, w do
      local i = y * (w + 1) + x
      s[i] = (s[i] or 0) + (s[i - 1] or 0) + (s[i - w - 1] or 0) - (s[i - w - 2] or 0)
    end
  end
  local function at(x, y)
    if x < 1 or y < 1 then return 0 end
    if x > w then x = w end
    if y > y2 - y1 + 1 then y = y2 - y1 + 1 end
    return s[y * (w + 1) + x] or 0
  end
  local box = { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }
  return box, function(ax, ay, bx, by)
    ax, ay, bx, by = ax - x1 + 1, ay - y1 + 1, bx - x1 + 1, by - y1 + 1
    if bx < 1 or by < 1 or ax > w or ay > y2 - y1 + 1 then return 0 end
    return at(bx, by) - at(ax - 1, by) - at(bx, ay - 1) + at(ax - 1, ay - 1)
  end
end

local function rotated(list, center, dir)
  local out = {}
  for i, p in ipairs(list) do
    local x, y = M.rotate(p.x - center.x, p.y - center.y, dir)
    out[i] = { x = x, y = y }
  end
  return out
end

local function better(a, b)
  if a.covered ~= b.covered then return a.covered > b.covered end
  if a.tiles ~= b.tiles then return a.tiles > b.tiles end
  if a.dir ~= b.dir then return a.dir < b.dir end
  if a.y ~= b.y then return a.y < b.y end
  return a.x < b.x
end

local function clear(r, ents, blocked)
  for _, e in ipairs(ents[r.dir]) do
    if blocked[floor(r.x + e.x) .. "," .. floor(r.y + e.y)] then return false end
  end
  return true
end

function M.fit(cand, field)
  local ore = M.parse(field.ore)
  if #ore == 0 then return nil end
  local box, count = M.prefix(ore)
  local found, ents = {}, {}
  for _, dir in ipairs(DIRS) do
    local drills = rotated(cand.drills, cand.center, dir)
    -- 물·절벽은 기지 가장자리에 먼저 걸린다 → 바깥 건물부터 검사해 막힌 자리를 빨리 버린다.
    ents[dir] = rotated(cand.ents, cand.center, dir)
    table.sort(ents[dir], function(a, b) return a.x * a.x + a.y * a.y > b.x * b.x + b.y * b.y end)
    local rx, ry = M.rotate(cand.rail.x - cand.center.x, cand.rail.y - cand.center.y, dir)
    local px, py = cand.rail.x % 2, cand.rail.y % 2
    if dir == 4 or dir == 12 then px, py = py, px end
    local dx1, dy1, dx2, dy2 = math.huge, math.huge, -math.huge, -math.huge
    for _, d in ipairs(drills) do
      dx1, dy1 = math.min(dx1, d.x), math.min(dy1, d.y)
      dx2, dy2 = math.max(dx2, d.x), math.max(dy2, d.y)
    end
    local x0 = floor(box.x1 - dx2 - 3)
    if (x0 + rx) % 2 ~= px then x0 = x0 + 1 end
    local y0 = floor(box.y1 - dy2 - 3)
    if (y0 + ry) % 2 ~= py then y0 = y0 + 1 end
    for y = y0, box.y2 - dy1 + 3, 2 do
      for x = x0, box.x2 - dx1 + 3, 2 do
        local covered, tiles = 0, 0
        for _, d in ipairs(drills) do
          local tx, ty = floor(x + d.x), floor(y + d.y)
          local n = count(tx - 2, ty - 2, tx + 2, ty + 2)
          if n > 0 then
            covered = covered + 1
            tiles = tiles + n
          end
        end
        if covered > 0 then found[#found + 1] = { x = x, y = y, dir = dir, covered = covered, tiles = tiles } end
      end
    end
  end
  table.sort(found, better)
  for i = 1, math.min(#found, CHECK_LIMIT) do
    if clear(found[i], ents, field.blocked) then return found[i] end
  end
  return nil
end

function M.choose(cands, field)
  local best, res
  for _, cand in ipairs(cands) do
    local r = M.fit(cand, field)
    if r and (not res or better(r, res)) then best, res = cand, r end
  end
  return best, res
end

return M
