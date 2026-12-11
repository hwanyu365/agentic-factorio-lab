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

local function route(jack, free, ring, net, ptgs, span)
  local wx, wy = floor(jack.x), floor(jack.y)
  local best
  local dist, parent, buckets = {}, {}, {}
  local function push(state, cost, from, ents)
    if dist[state.id] and dist[state.id] <= cost then return end
    dist[state.id] = cost
    parent[state.id] = { from = from, ents = ents, state = state }
    buckets[cost] = buckets[cost] or {}
    table.insert(buckets[cost], state)
  end
  for _, dir in ipairs(DIRS) do
    local o, s = OUT[dir], STEP[dir]
    push({ id = "s" .. dir, x = wx + o[1] - s[1], y = wy + o[2] - s[2], head = dir, start = dir }, 0, nil, {})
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
  return { x = jack.x, y = jack.y, dir = best.state.start }, ents
end

function M.pipes(wells, free, ring, ptg)
  local open, jacks = {}, {}
  for k in pairs(free) do open[k] = true end
  for _, w in ipairs(wells) do
    local x, y = floor(w.x), floor(w.y)
    local ok = true
    for dx = -1, 1 do
      for dy = -1, 1 do
        if ok and not open[key(x + dx, y + dy)] then ok = false end
      end
    end
    if ok then
      for dx = -1, 1 do
        for dy = -1, 1 do open[key(x + dx, y + dy)] = nil end
      end
      jacks[#jacks + 1] = w
    end
  end
  local all = {}
  for _, e in ipairs(ptg) do all[#all + 1] = e end
  local ptgs = {}
  for _, e in ipairs(all) do ptgs[key(e.x, e.y)] = true end
  local span = spans(all)
  local net, out = {}, { jacks = {}, ents = {} }
  for _, w in ipairs(jacks) do
    local jack, ents = route(w, open, ring, net, ptgs, span)
    if jack then
      out.jacks[#out.jacks + 1] = jack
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
