local M = {}

M.EDGE = 4
M.DEPTH = math.huge
M.STEP = 3

local SIDES = {
  east = { dx = 1, dy = 0, back = "west" }, west = { dx = -1, dy = 0, back = "east" },
  south = { dx = 0, dy = 1, back = "north" }, north = { dx = 0, dy = -1, back = "south" },
}
local ORDER = { "east", "south", "west", "north" }

M.BACK = {}
for name, d in pairs(SIDES) do M.BACK[name] = d.back end

function M.pairs(cells, has_entry)
  local fresh, seen, out = {}, {}, {}
  for _, c in ipairs(cells) do fresh[c.bx .. "," .. c.by] = true end
  for _, c in ipairs(cells) do
    for _, side in ipairs(ORDER) do
      local d = SIDES[side]
      local nx, ny = c.bx + d.dx, c.by + d.dy
      local key = nx .. "," .. ny
      if fresh[key] or has_entry(nx, ny) then
        local a, b = c.bx .. "," .. c.by, key
        local id = a < b and a .. "|" .. b or b .. "|" .. a
        if not seen[id] then
          seen[id] = true
          out[#out + 1] = { a = { bx = c.bx, by = c.by }, b = { bx = nx, by = ny }, side = side }
        end
      end
    end
  end
  return out
end

function M.own(entry, force)
  return entry ~= nil and entry.force == force
end

function M.strip(rect, side)
  local e = M.EDGE
  if side == "east" then return { { rect.x1 - e, rect.y0 }, { rect.x1, rect.y1 } } end
  if side == "west" then return { { rect.x0, rect.y0 }, { rect.x0 + e, rect.y1 } } end
  if side == "south" then return { { rect.x0, rect.y1 - e }, { rect.x1, rect.y1 } } end
  return { { rect.x0, rect.y0 }, { rect.x1, rect.y0 + e } }
end

function M.linked_already(a_count, b_count)
  return a_count > 0 and b_count > 0
end

function M.tiles(chain)
  local out = {}
  for _, p in ipairs(chain) do
    local size = p.big and 2 or 1
    local x0, y0 = math.floor(p.x - size / 2), math.floor(p.y - size / 2)
    for x = x0, x0 + size - 1 do
      for y = y0, y0 + size - 1 do out[#out + 1] = x .. "," .. y end
    end
  end
  return out
end

function M.new_job(pairs_, extra)
  local job = { pairs = pairs_, next = 1, linked = 0, failed = 0, taken = {} }
  for k, v in pairs(extra or {}) do job[k] = v end
  return job
end

function M.step(job, run)
  local pr = job.pairs[job.next]
  if pr then
    local outcome = run(pr, job.taken)
    if outcome == "linked" then job.linked = job.linked + 1 end
    if outcome == "failed" then job.failed = job.failed + 1 end
    job.next = job.next + 1
  end
  return job.next > #job.pairs
end

function M.result(linked, failed)
  if failed > 0 then return { code = "power_link_failed", count = failed, linked = linked } end
  if linked > 0 then return { code = "power_linked", count = linked } end
  return nil
end

function M.side_of(entry, L, reach_of, taken)
  local o = entry.origin
  local used, poles = {}, {}
  for k in pairs(taken or {}) do used[k] = true end
  for _, e in ipairs(entry.entities) do
    for x = e.x, e.x + e.w - 1 do
      for y = e.y, e.y + e.h - 1 do used[(o.x + x) .. "," .. (o.y + y)] = true end
    end
    local reach = reach_of(e.name)
    if reach then poles[#poles + 1] = { x = o.x + e.x + e.w / 2, y = o.y + e.y + e.h / 2, reach = reach } end
  end
  return { poles = poles, used = used, rect = { x0 = o.x, y0 = o.y, x1 = o.x + L, y1 = o.y + L } }
end

-- 가장자리까지의 깊이: 0 이 이웃 쪽 맨 끝 칸이다.
local function depth(rect, side, x, y, size)
  if side == "east" then return rect.x1 - (x + size) end
  if side == "west" then return x - rect.x0 end
  if side == "south" then return rect.y1 - (y + size) end
  return y - rect.y0
end

local function free(blk, x, y, size)
  if x < blk.rect.x0 or y < blk.rect.y0 or x + size > blk.rect.x1 or y + size > blk.rect.y1 then return false end
  for i = x, x + size - 1 do
    for j = y, y + size - 1 do
      if blk.used[i .. "," .. j] then return false end
    end
  end
  return true
end

local function dist2(a, b) return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 end

local function candidates(blk, side, small, big)
  local out = {}
  local r = blk.rect
  for y = r.y0, r.y1 - 1 do
    for x = r.x0, r.x1 - 1 do
      local lattice = (x - r.x0) % M.STEP == 0 and (y - r.y0) % M.STEP == 0
      if lattice and depth(r, side, x, y, 1) < M.DEPTH and free(blk, x, y, 1) then
        out[#out + 1] = { x = x + 0.5, y = y + 0.5, reach = small.reach, name = small.name, tx = x, ty = y }
      end
      if depth(r, side, x, y, 2) >= 0 and depth(r, side, x, y, 2) < M.EDGE and free(blk, x, y, 2) then
        out[#out + 1] = { x = x + 1, y = y + 1, reach = big.reach, name = big.name, big = true, tx = x, ty = y }
      end
    end
  end
  return out
end

function M.plan(a, b, side, small, big)
  if #a.poles == 0 or #b.poles == 0 then return nil end
  local nodes = {}
  for _, p in ipairs(a.poles) do nodes[#nodes + 1] = { x = p.x, y = p.y, reach = p.reach, source = true } end
  for _, p in ipairs(b.poles) do nodes[#nodes + 1] = { x = p.x, y = p.y, reach = p.reach, target = true } end
  for _, c in ipairs(candidates(a, side, small, big)) do nodes[#nodes + 1] = c end
  for _, c in ipairs(candidates(b, SIDES[side].back, small, big)) do nodes[#nodes + 1] = c end
  local cell = 10
  local grid = {}
  local function key(x, y) return math.floor(x / cell) .. "," .. math.floor(y / cell) end
  local wide = {}
  for i, n in ipairs(nodes) do
    n.i = i
    local k = key(n.x, n.y)
    grid[k] = grid[k] or {}
    table.insert(grid[k], n)
    if n.reach > cell then wide[#wide + 1] = n end
  end
  local function each_near(n, fn)
    local cx, cy = math.floor(n.x / cell), math.floor(n.y / cell)
    for gx = cx - 1, cx + 1 do
      for gy = cy - 1, cy + 1 do
        for _, m in ipairs(grid[gx .. "," .. gy] or {}) do fn(m) end
      end
    end
    if n.reach > cell then for _, m in ipairs(wide) do fn(m) end end
  end
  local prev, queue, head = {}, {}, 1
  for _, n in ipairs(nodes) do
    if n.source then
      prev[n.i] = false
      queue[#queue + 1] = n
    end
  end
  local found
  while head <= #queue and not found do
    local n = queue[head]
    head = head + 1
    each_near(n, function(m)
      if found or prev[m.i] ~= nil or m.source then return end
      local r = math.min(n.reach, m.reach)
      if dist2(n, m) > r * r then return end
      if m.target then
        found = n
        return
      end
      prev[m.i] = n
      queue[#queue + 1] = m
    end)
  end
  if not found then return nil end
  local out = {}
  local n = found
  while n and not n.source do
    table.insert(out, 1, { name = n.name, x = n.x, y = n.y, big = n.big })
    n = prev[n.i]
  end
  return out
end

return M
