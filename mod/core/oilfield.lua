local outpost = require("core.outpost")

local M = {}

local floor = math.floor
local DIRS = { 0, 4, 8, 12 }
local STEP = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }
local OUT = { [0] = { 1, -2 }, [4] = { 2, 1 }, [8] = { -1, 2 }, [12] = { -2, -1 } }
local UNDER = 10
local SUPPLY = 10.5
local WIRE = 18
local CHECK_LIMIT = 1000

local function key(x, y) return x .. "," .. y end

local function cell(k)
  local x, y = k:match("^(-?%d+),(-?%d+)$")
  return tonumber(x), tonumber(y)
end

function M.interior(walls, start)
  local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
  for k in pairs(walls) do
    local x, y = cell(k)
    x1, y1, x2, y2 = math.min(x1, x), math.min(y1, y), math.max(x2, x), math.max(y2, y)
  end
  local sx, sy = floor(start.x), floor(start.y)
  local out, stack = {}, { { sx, sy } }
  out[key(sx, sy)] = true
  while #stack > 0 do
    local c = table.remove(stack)
    for _, s in pairs(STEP) do
      local x, y = c[1] + s[1], c[2] + s[2]
      local k = key(x, y)
      if not walls[k] and not out[k] then
        if x <= x1 or x >= x2 or y <= y1 or y >= y2 then return nil end
        out[k] = true
        stack[#stack + 1] = { x, y }
      end
    end
  end
  return out
end

local function fits(free)
  local out = {}
  for k in pairs(free) do
    local x, y = cell(k)
    local ok = true
    for dx = -1, 1 do
      for dy = -1, 1 do
        if ok and not free[key(x + dx, y + dy)] then ok = false end
      end
    end
    if ok then out[#out + 1] = { x, y } end
  end
  return out
end

local function turn(cand, dir, x, y)
  local rx, ry = outpost.rotate(x + 0.5 - cand.center.x, y + 0.5 - cand.center.y, dir)
  return floor(rx), floor(ry)
end

local function better(a, b)
  if a.covered ~= b.covered then return a.covered > b.covered end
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

function M.fit(cand, wells, blocked)
  if #wells == 0 then return nil end
  local slots = fits(cand.free)
  local found, ents = {}, {}
  for _, dir in ipairs(DIRS) do
    local set = {}
    for _, s in ipairs(slots) do
      local x, y = turn(cand, dir, s[1], s[2])
      set[key(x, y)] = true
    end
    ents[dir] = {}
    for i, e in ipairs(cand.ents) do
      local x, y = outpost.rotate(e.x - cand.center.x, e.y - cand.center.y, dir)
      ents[dir][i] = { x = x, y = y }
    end
    -- 물·절벽은 기지 가장자리에 먼저 걸린다 → 바깥 건물부터 검사해 막힌 자리를 빨리 버린다.
    table.sort(ents[dir], function(a, b) return a.x * a.x + a.y * a.y > b.x * b.x + b.y * b.y end)
    local rx, ry = outpost.rotate(cand.rail.x - cand.center.x, cand.rail.y - cand.center.y, dir)
    local px, py = cand.rail.x % 2, cand.rail.y % 2
    if dir == 4 or dir == 12 then px, py = py, px end
    local votes = {}
    for _, w in ipairs(wells) do
      local wx, wy = floor(w.x), floor(w.y)
      for k in pairs(set) do
        local sx, sy = cell(k)
        local x, y = wx - sx, wy - sy
        if (x + rx) % 2 == px and (y + ry) % 2 == py then
          local v = key(x, y)
          votes[v] = (votes[v] or 0) + 1
        end
      end
    end
    for v, n in pairs(votes) do
      local x, y = cell(v)
      found[#found + 1] = { x = x, y = y, dir = dir, covered = n }
    end
  end
  local tiers = {}
  for _, f in ipairs(found) do
    tiers[f.covered] = tiers[f.covered] or {}
    table.insert(tiers[f.covered], f)
  end
  for n = #wells, 1, -1 do
    local list = tiers[n]
    if list then
      table.sort(list, better)
      for i = 1, math.min(#list, CHECK_LIMIT) do
        if clear(list[i], ents, blocked) then return list[i] end
      end
    end
  end
  return nil
end

function M.world(cand, r, set)
  local out = {}
  for k in pairs(set) do
    local x, y = cell(k)
    local tx, ty = turn(cand, r.dir, x, y)
    out[key(r.x + tx, r.y + ty)] = true
  end
  return out
end

function M.inlets(pumps, tanks)
  local out = {}
  for _, p in ipairs(pumps) do
    local s = STEP[p.dir or 0]
    if tanks[key(floor(p.x + s[1] * 1.5), floor(p.y + s[2] * 1.5))] then
      out[key(floor(p.x - s[1] * 1.5), floor(p.y - s[2] * 1.5))] = true
    end
  end
  return out
end

local function back(d) return (d + 8) % 16 end

local function spans(ptg)
  local out = {}
  for _, e in ipairs(ptg) do
    local s = STEP[back(e.dir)]
    for d = 1, UNDER do
      local x, y = e.x + s[1] * d, e.y + s[2] * d
      local hit
      for _, o in ipairs(ptg) do
        if o.x == x and o.y == y then hit = o end
      end
      if hit then
        if hit.dir == back(e.dir) then
          for i = 0, d do out[key(e.x + s[1] * i, e.y + s[2] * i) .. (s[1] ~= 0 and "h" or "v")] = true end
        end
        break
      end
    end
  end
  return out
end

local function route(outs, free, ring, net, ptgs, span)
  local best
  local dist, parent, buckets = {}, {}, {}
  local function push(state, cost, from, ents)
    if dist[state.id] and dist[state.id] <= cost then return end
    dist[state.id] = cost
    parent[state.id] = { from = from, ents = ents, state = state }
    buckets[cost] = buckets[cost] or {}
    table.insert(buckets[cost], state)
  end
  for i, o in ipairs(outs) do
    local s = STEP[o.dir]
    push({ id = "s" .. i, x = o.x - s[1], y = o.y - s[2], head = o.dir, start = i }, 0, nil, {})
  end
  local cost = 0
  while cost <= 400 and not best do
    local list = buckets[cost]
    local i = 1
    while list and i <= #list and not best do
      local st = list[i]
      i = i + 1
      if dist[st.id] == cost then
        for _, d in ipairs(DIRS) do
          if not best and (st.head == nil or st.head == d) then
            local s = STEP[d]
            local nx, ny = st.x + s[1], st.y + s[2]
            local nk = key(nx, ny)
            if ring[nk] or net[nk] then
              best = { state = st, cost = cost }
            elseif free[nk] then
              local pipe = { { name = "pipe", x = nx, y = ny } }
              push({ id = nk, x = nx, y = ny, start = st.start }, cost + 1, st.id, pipe)
              local axis = s[1] ~= 0 and "h" or "v"
              if not span[nk .. axis] then
                for g = 2, UNDER do
                  local mx, my = nx + s[1] * g, ny + s[2] * g
                  local mk = key(mx, my)
                  if ptgs[mk] or span[mk .. axis] then break end
                  if free[mk] then
                    push({ id = mk .. "|" .. d, x = mx, y = my, head = d, start = st.start }, cost + 2, st.id, {
                      { name = "pipe-to-ground", x = nx, y = ny, dir = back(d) },
                      { name = "pipe-to-ground", x = mx, y = my, dir = d },
                    })
                  end
                end
              end
            end
          end
        end
      end
    end
    cost = cost + 1
  end
  if not best then return nil end
  local ents, id = {}, best.state.id
  while id do
    local p = parent[id]
    for j = #p.ents, 1, -1 do table.insert(ents, 1, p.ents[j]) end
    id = p.from
  end
  return best.state.start, ents
end

local function unit(a, b)
  local dx, dy = b.x - a.x, b.y - a.y
  local n = math.abs(dx) + math.abs(dy)
  if n == 0 or (dx ~= 0 and dy ~= 0) then return nil end
  local u = { dx / n, dy / n }
  for d, st in pairs(STEP) do
    if st[1] == u[1] and st[2] == u[2] then return d, n end
  end
end

local function widen(b, x, y)
  return { math.min(b[1], x), math.min(b[2], y), math.max(b[3], x), math.max(b[4], y) }
end

local function union(a, b) return widen(widen(a, b[1], b[2]), b[3], b[4]) end

local function extent(b) return math.max(b[3] - b[1], b[4] - b[2]) + 1 end

-- 2.x 의 관 구간은 가로·세로 크기 한계를 넘으면 유체가 흐르지 않는다 → 펌프로 구간을 나눈다.
function M.cut(ents, start_dir, head, tail, free, limit, prefer)
  local nodes, under = {}, false
  for i, e in ipairs(ents) do
    local kind = "pipe"
    if e.name == "pipe-to-ground" then
      kind = under and "exit" or "entry"
      under = not under
    end
    nodes[i] = { x = e.x, y = e.y, kind = kind, dir = e.dir }
  end
  local n = #nodes
  local path = {}
  for _, nd in ipairs(nodes) do path[key(nd.x, nd.y)] = true end
  local function open(x, y) return free[key(x, y)] and not path[key(x, y)] end
  local function plan(j)
    local a, b = nodes[j], nodes[j + 1]
    if not b or a.kind == "entry" then return nil end
    local d, len = unit(a, b)
    if not d or len ~= 1 then return nil end
    local s = STEP[d]
    local p = { j = j, d = d }
    if a.kind == "exit" then
      local e_in = nodes[j - 1]
      local ud = unit(e_in, a)
      local nx, ny = a.x - s[1], a.y - s[2]
      if ud ~= d or (nx == e_in.x and ny == e_in.y) or not open(nx, ny) then return nil end
      p.back = { x = nx, y = ny }
    else
      local pred = nodes[j - 1] or { x = a.x - STEP[start_dir][1], y = a.y - STEP[start_dir][2], kind = "pipe" }
      if pred.x ~= a.x - s[1] or pred.y ~= a.y - s[2] then return nil end
      if pred.kind == "exit" and pred.dir ~= d then return nil end
    end
    if b.kind == "entry" then
      local e_out = nodes[j + 2]
      local ud = unit(b, e_out)
      local nx, ny = b.x + s[1], b.y + s[2]
      if ud ~= d or (nx == e_out.x and ny == e_out.y) or not open(nx, ny) then return nil end
      p.front = { x = nx, y = ny }
    elseif b.kind == "pipe" then
      local succ = nodes[j + 2]
      if not succ or succ.x ~= b.x + s[1] or succ.y ~= b.y + s[2] then return nil end
      if succ.kind == "entry" and succ.dir ~= (d + 8) % 16 then return nil end
    else
      return nil
    end
    return p
  end
  local function span(j, k, extra)
    local b = extra or { nodes[j].x, nodes[j].y, nodes[j].x, nodes[j].y }
    for i = j, k do b = widen(b, nodes[i].x, nodes[i].y) end
    return b
  end
  local cuts, last = {}, -2
  local function find(k, extra)
    for pass = prefer and 1 or 2, 2 do
      for j = k - 2, math.max(last + 3, 1), -1 do
        local p = plan(j)
        local b = p and span(j, k, extra)
        if b and extent(b) <= limit and (pass == 2 or prefer(nodes[j].x, nodes[j].y)) then
          cuts[#cuts + 1] = p
          last = j
          return b
        end
      end
    end
  end
  local cur = { head[1], head[2], head[3], head[4] }
  for k = 1, n do
    local nb = widen(cur, nodes[k].x, nodes[k].y)
    if extent(nb) <= limit then
      cur = nb
    else
      cur = find(k)
      if not cur then return nil end
    end
  end
  local whole = union(cur, tail)
  if extent(whole) > limit then
    whole = find(n, { tail[1], tail[2], tail[3], tail[4] })
    if not whole then return nil end
  end
  local skip, out, pumps = {}, {}, {}
  local at = {}
  for _, p in ipairs(cuts) do
    skip[p.j], skip[p.j + 1] = true, true
    at[p.j] = p
  end
  for i, nd in ipairs(nodes) do
    local p = at[i]
    if p then
      local a, b = nodes[p.j], nodes[p.j + 1]
      if p.back then out[#out + 1] = { name = "pipe-to-ground", x = p.back.x, y = p.back.y, dir = p.d } end
      local pump = { name = "pump", x = a.x, y = a.y, x2 = b.x, y2 = b.y, dir = (p.d + 8) % 16 }
      out[#out + 1] = pump
      pumps[#pumps + 1] = pump
      if p.front then
        out[#out + 1] = { name = "pipe-to-ground", x = p.front.x, y = p.front.y, dir = (p.d + 8) % 16 }
      end
    elseif not skip[i] then
      out[#out + 1] = { name = ents[i].name, x = nd.x, y = nd.y, dir = ents[i].dir }
    end
  end
  return { ents = out, pumps = pumps, tail = whole }
end

function M.feed(sources, free, ring, ptg, limit)
  local open = {}
  for k in pairs(free) do open[k] = true end
  local ready = {}
  for _, src in ipairs(sources) do
    local ok = true
    for _, k in ipairs(src.cells) do
      if not open[k] then ok = false end
    end
    if ok then
      for _, k in ipairs(src.cells) do open[k] = nil end
      ready[#ready + 1] = src
    end
  end
  local ptgs = {}
  for _, e in ipairs(ptg) do ptgs[key(e.x, e.y)] = true end
  local span = spans(ptg)
  local net, out = {}, { used = {}, ents = {} }
  for _, src in ipairs(ready) do
    if limit and #out.used >= limit then break end
    local i, ents = route(src.outs, open, ring, net, ptgs, span)
    if i then
      out.used[#out.used + 1] = { source = src, out = src.outs[i] }
      local placed = {}
      for _, e in ipairs(ents) do
        local k = key(e.x, e.y)
        open[k] = nil
        out.ents[#out.ents + 1] = e
        if e.name == "pipe" then
          net[k] = true
        else
          ptgs[k] = true
          placed[#placed + 1] = e
        end
      end
      for k in pairs(spans(placed)) do span[k] = true end
    end
  end
  return out
end

function M.shore_plan(sources, free, goals, ptg, limit)
  local laid = M.feed(sources, free, goals, ptg, limit)
  if #laid.used == 0 then return nil, "waterfield_no_pump" end
  return laid
end

function M.pipes(wells, free, ring, ptg)
  local sources = {}
  for i, w in ipairs(wells) do
    local x, y = floor(w.x), floor(w.y)
    local cells, outs = {}, {}
    for dx = -1, 1 do
      for dy = -1, 1 do cells[#cells + 1] = key(x + dx, y + dy) end
    end
    for _, dir in ipairs(DIRS) do outs[#outs + 1] = { x = x + OUT[dir][1], y = y + OUT[dir][2], dir = dir } end
    sources[i] = { cells = cells, outs = outs, well = w }
  end
  local r = M.feed(sources, free, ring, ptg)
  local jacks = {}
  for i, u in ipairs(r.used) do jacks[i] = { x = u.source.well.x, y = u.source.well.y, dir = u.out.dir } end
  return { jacks = jacks, ents = r.ents }
end

function M.fit_shore(cand, shore, blocked, margin, at)
  if #shore == 0 then return nil end
  local list = {}
  for i, p in ipairs(shore) do list[i] = { p.x, p.y } end
  local box, count = outpost.prefix(list)
  local wet = outpost.parse(blocked)
  local dry
  if #wet > 0 then
    local _, n = outpost.prefix(wet)
    dry = n
  end
  local found = {}
  for _, dir in ipairs(DIRS) do
    local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
    for k in pairs(cand.free) do
      local cx, cy = cell(k)
      local x, y = turn(cand, dir, cx, cy)
      x1, y1, x2, y2 = math.min(x1, x), math.min(y1, y), math.max(x2, x), math.max(y2, y)
    end
    x1, y1, x2, y2 = x1 - margin, y1 - margin, x2 + margin, y2 + margin
    local e1, f1, e2, f2 = math.huge, math.huge, -math.huge, -math.huge
    for _, e in ipairs(cand.ents) do
      local x, y = outpost.rotate(e.x - cand.center.x, e.y - cand.center.y, dir)
      e1, f1, e2, f2 = math.min(e1, floor(x)), math.min(f1, floor(y)), math.max(e2, floor(x)), math.max(f2, floor(y))
    end
    local rx, ry = outpost.rotate(cand.rail.x - cand.center.x, cand.rail.y - cand.center.y, dir)
    local px, py = cand.rail.x % 2, cand.rail.y % 2
    if dir == 4 or dir == 12 then px, py = py, px end
    for y = box.y1 - y2 - 1, box.y2 - y1 + 1 do
      for x = box.x1 - x2 - 1, box.x2 - x1 + 1 do
        if (x + rx) % 2 == px and (y + ry) % 2 == py then
          local n = count(x + x1, y + y1, x + x2, y + y2)
          if n > 0 and (not dry or dry(x + e1, y + f1, x + e2, y + f2) == 0) then
            found[#found + 1] = { x = x, y = y, dir = dir, covered = n, d = (x - at.x) ^ 2 + (y - at.y) ^ 2 }
          end
        end
      end
    end
  end
  local best
  for _, f in ipairs(found) do
    if not best or f.d < best.d or (f.d == best.d and better(f, best)) then best = f end
  end
  if best then best.d = nil end
  return best
end

local function covered(j, subs)
  for _, s in ipairs(subs) do
    if math.abs(j.x - s.x) < SUPPLY and math.abs(j.y - s.y) < SUPPLY then return true end
  end
  return false
end

local function spot_free(free, taken, x, y)
  for dx = -1, 0 do
    for dy = -1, 0 do
      local k = key(x + dx, y + dy)
      if not free[k] or taken[k] then return false end
    end
  end
  return true
end

local ALL, EVEN = {}, {}
for dx = -WIRE, WIRE do
  for dy = -WIRE, WIRE do
    if dx * dx + dy * dy <= WIRE * WIRE then
      ALL[#ALL + 1] = { dx, dy }
      if dx % 2 == 0 and dy % 2 == 0 then EVEN[#EVEN + 1] = { dx, dy } end
    end
  end
end

local function grow(roots, target, free, taken)
  local seen, queue, from = {}, {}, {}
  for _, r in ipairs(roots) do
    seen[key(r.x, r.y)] = true
    queue[#queue + 1] = r
  end
  local i = 1
  while i <= #queue do
    local c = queue[i]
    i = i + 1
    local even = c.x % 2 == 0 and c.y % 2 == 0
    for _, o in ipairs(even and EVEN or ALL) do
      local x, y = c.x + o[1], c.y + o[2]
      local k = key(x, y)
      if x % 2 == 0 and y % 2 == 0 and not seen[k] and spot_free(free, taken, x, y) then
        seen[k] = true
        local n = { x = x, y = y }
        from[k] = c
        if math.abs(target.x - x) < SUPPLY and math.abs(target.y - y) < SUPPLY then
          local path = {}
          while n and from[key(n.x, n.y)] do
            table.insert(path, 1, n)
            n = from[key(n.x, n.y)]
          end
          return path
        end
        queue[#queue + 1] = n
      end
    end
  end
end

function M.power(jacks, free, subs)
  local all, added, taken = {}, {}, {}
  for _, s in ipairs(subs) do all[#all + 1] = s end
  for _, j in ipairs(jacks) do
    if not covered(j, all) then
      local path = grow(all, j, free, taken)
      for _, n in ipairs(path or {}) do
        added[#added + 1] = n
        all[#all + 1] = n
        for dx = -1, 0 do
          for dy = -1, 0 do taken[key(n.x + dx, n.y + dy)] = true end
        end
      end
    end
  end
  return added
end

return M
