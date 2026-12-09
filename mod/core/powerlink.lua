local M = {}

M.EDGE = 4
M.STEP = 3

local SIDES = {
  east = { dx = 1, dy = 0, back = "west" }, west = { dx = -1, dy = 0, back = "east" },
  south = { dx = 0, dy = 1, back = "north" }, north = { dx = 0, dy = -1, back = "south" },
}
local ORDER = { "east", "south", "west", "north" }

-- 맵 좌표는 ±2^21 안이다 → 두 좌표를 숫자 하나로 겹치지 않게 묶는다. 문자열 열쇠보다 블록 칸 읽기가 빠르다.
function M.tile(x, y) return x * 4194304 + y end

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
      for y = y0, y0 + size - 1 do out[#out + 1] = M.tile(x, y) end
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
    if outcome then
      if outcome == "linked" then job.linked = job.linked + 1 end
      if outcome == "failed" then job.failed = job.failed + 1 end
      job.next = job.next + 1
    end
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
      for y = e.y, e.y + e.h - 1 do used[M.tile(o.x + x, o.y + y)] = true end
    end
    local reach = reach_of(e.name)
    if reach then poles[#poles + 1] = { x = o.x + e.x + e.w / 2, y = o.y + e.y + e.h / 2, reach = reach } end
  end
  return { poles = poles, used = used, rect = { x0 = o.x, y0 = o.y, x1 = o.x + L, y1 = o.y + L } }
end

local function free(blk, x, y, size)
  if x < blk.rect.x0 or y < blk.rect.y0 or x + size > blk.rect.x1 or y + size > blk.rect.y1 then return false end
  for i = x, x + size - 1 do
    for j = y, y + size - 1 do
      if blk.used[M.tile(i, j)] then return false end
    end
  end
  return true
end

local function dist2(a, b)
  local dx, dy = a.x - b.x, a.y - b.y
  return dx * dx + dy * dy
end

local function edge_range(r, side)
  local e = M.EDGE - 2
  if side == "east" then return r.x1 - 2 - e, r.x1 - 2, r.y0, r.y1 - 2 end
  if side == "west" then return r.x0, r.x0 + e, r.y0, r.y1 - 2 end
  if side == "south" then return r.x0, r.x1 - 2, r.y1 - 2 - e, r.y1 - 2 end
  return r.x0, r.x1 - 2, r.y0, r.y0 + e
end

local function depth(r, side, x, y)
  if side == "east" then return r.x1 - x end
  if side == "west" then return x - r.x0 end
  if side == "south" then return r.y1 - y end
  return y - r.y0
end

local function candidates(blk, side, small, big, wide)
  local out = {}
  local r = blk.rect
  local limit = math.huge
  if not wide then
    local nearest = math.huge
    for _, p in ipairs(blk.poles) do nearest = math.min(nearest, depth(r, side, p.x, p.y)) end
    limit = nearest + small.reach
  end
  for y = r.y0, r.y1 - 1, M.STEP do
    for x = r.x0, r.x1 - 1, M.STEP do
      if depth(r, side, x + 0.5, y + 0.5) <= limit and free(blk, x, y, 1) then
        out[#out + 1] = { x = x + 0.5, y = y + 0.5, reach = small.reach, name = small.name }
      end
    end
  end
  local x0, x1, y0, y1 = edge_range(r, side)
  local along_x = side == "south" or side == "north"
  for y = y0, y1 do
    for x = x0, x1 do
      local on = along_x and (x - r.x0) % M.STEP == 0 or not along_x and (y - r.y0) % M.STEP == 0
      if on and free(blk, x, y, 2) then
        out[#out + 1] = { x = x + 1, y = y + 1, reach = big.reach, name = big.name, big = true }
      end
    end
  end
  return out
end

local function open(a, b, side, small, big, wide_area)
  local s = {
    found = false, done = false, nodes = {}, prev = {}, queue = {}, head = 1, cells = {}, size = small.reach,
    side = side, small = small, big = big, wide = wide_area,
  }
  if #a.poles == 0 or #b.poles == 0 then
    s.done = true
    return s
  end
  for _, p in ipairs(a.poles) do s.nodes[#s.nodes + 1] = { x = p.x, y = p.y, reach = p.reach, source = true } end
  for _, p in ipairs(b.poles) do s.nodes[#s.nodes + 1] = { x = p.x, y = p.y, reach = p.reach, target = true } end
  for _, c in ipairs(candidates(a, side, small, big, wide_area)) do s.nodes[#s.nodes + 1] = c end
  return s
end

local function close(s, b)
  if s.done then return s end
  for _, c in ipairs(candidates(b, SIDES[s.side].back, s.small, s.big, s.wide)) do s.nodes[#s.nodes + 1] = c end
  for i, n in ipairs(s.nodes) do
    local k = math.floor(n.x / s.size) * 1048576 + math.floor(n.y / s.size)
    s.cells[k] = s.cells[k] or {}
    table.insert(s.cells[k], i)
    if n.source then
      s.prev[i] = 0
      s.queue[#s.queue + 1] = i
    end
  end
  return s
end

function M.start(a, b, side, small, big, wide_area)
  return close(open(a, b, side, small, big, wide_area), b)
end

local function chain_of(s, last)
  local out = {}
  local i = last
  while i ~= 0 and not s.nodes[i].source do
    local n = s.nodes[i]
    table.insert(out, 1, { name = n.name, x = n.x, y = n.y, big = n.big })
    i = s.prev[i]
  end
  return out
end

function M.advance(s, budget)
  local nodes, size = s.nodes, s.size
  local count = 0
  while not s.done and count < budget do
    local i = s.queue[s.head]
    if not i then
      s.done = true
      break
    end
    s.head = s.head + 1
    count = count + 1
    local n = nodes[i]
    local cx, cy, r = math.floor(n.x / size), math.floor(n.y / size), math.ceil(n.reach / size)
    for gx = cx - r, cx + r do
      for gy = cy - r, cy + r do
        for _, j in ipairs(s.cells[gx * 1048576 + gy] or {}) do
          local m = nodes[j]
          if not s.done and s.prev[j] == nil and not m.source then
            local reach = math.min(n.reach, m.reach)
            if dist2(n, m) <= reach * reach then
              if m.target then
                s.done = true
                s.found = true
                s.chain = chain_of(s, i)
              else
                s.prev[j] = i
                s.queue[#s.queue + 1] = j
              end
            end
          end
        end
      end
    end
  end
  return s.done
end

M.BUDGET = 25

-- 한 번에 한 단계만 한다 → 쌍 하나가 여러 틱에 나뉜다 (NFR#4). 상태는 storage 에 둘 수 있는 표다.
function M.work(cur, io)
  if cur.phase == nil then
    local ea, eb = io.entry(cur.pr.a), io.entry(cur.pr.b)
    if not (ea and eb) then return "skip" end
    cur.a = M.side_of(ea, io.L, io.reach_of, io.taken)
    cur.phase = "b"
    return nil
  end
  if cur.phase == "b" then
    local eb = io.entry(cur.pr.b)
    if not eb then return "skip" end
    cur.b = M.side_of(eb, io.L, io.reach_of, io.taken)
    if io.linked(cur.a, cur.b, cur.pr.side) then return "skip" end
    cur.phase, cur.wide = "open", false
    return nil
  end
  if cur.phase == "open" then
    cur.search = open(cur.a, cur.b, cur.pr.side, io.small, io.big, cur.wide)
    cur.phase = "close"
    return nil
  end
  if cur.phase == "close" then
    close(cur.search, cur.b)
    cur.phase = "search"
    return nil
  end
  if not M.advance(cur.search, M.BUDGET) then return nil end
  if cur.search.found then return "plan", cur.search.chain end
  if cur.wide then return "failed" end
  cur.phase, cur.wide = "open", true
  return nil
end

function M.plan(a, b, side, small, big)
  for _, wide_area in ipairs({ false, true }) do
    local s = M.start(a, b, side, small, big, wide_area)
    M.advance(s, math.huge)
    if s.found then return s.chain end
  end
  return nil
end

return M
