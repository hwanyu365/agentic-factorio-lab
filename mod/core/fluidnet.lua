local M = {}

local STEP = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }
local SLOT = { [0] = 1, [4] = 2, [8] = 3, [12] = 4 }

local function key(x, y) return string.format("%.1f,%.1f", x, y) end

local function graph(ents, boxes)
  local nodes, ends, unders, adj = {}, {}, {}, {}
  local function link(a, b)
    adj[a] = adj[a] or {}
    adj[b] = adj[b] or {}
    table.insert(adj[a], b)
    table.insert(adj[b], a)
  end
  for i, e in ipairs(ents) do
    local d = e.direction or 0
    local outs = 0
    for b, box in ipairs(boxes(e.name) or {}) do
      local id = i .. ":" .. b
      if box.production == "output" then outs = outs + 1 end
      nodes[id] = { ent = e, output = box.production == "output" and outs or nil }
      for _, c in ipairs(box.connections) do
        local p = c.positions[SLOT[d]]
        local cd = (c.direction + d) % 16
        local x, y = e.position.x + p.x, e.position.y + p.y
        if c.type == "underground" then
          unders[#unders + 1] = { id = id, x = x, y = y, dir = cd, max = c.max, ent = e }
        else
          local k = key(x, y) .. "|" .. cd
          ends[k] = ends[k] or {}
          table.insert(ends[k], { id = id, x = x, y = y, dir = cd, ent = i })
        end
      end
    end
  end
  for _, list in pairs(ends) do
    for _, a in ipairs(list) do
      local s = STEP[a.dir]
      for _, b in ipairs(ends[key(a.x + s[1], a.y + s[2]) .. "|" .. (a.dir + 8) % 16] or {}) do
        a.matched = true
        if a.id < b.id then link(a.id, b.id) end
      end
    end
  end
  local at = {}
  for _, u in ipairs(unders) do at[key(u.x, u.y)] = u end
  local nearest = {}
  for _, u in ipairs(unders) do
    local s = STEP[u.dir]
    for k = 1, u.max do
      local v = at[key(u.x + s[1] * k, u.y + s[2] * k)]
      if v and v.dir == (u.dir + 8) % 16 then
        nearest[u] = v
        break
      end
    end
  end
  -- 게임은 서로 가장 가까운 지하 관끼리만 잇는다 → 더 가까운 짝을 가진 지하 관은 짝이 없다.
  local open = {}
  for _, u in ipairs(unders) do
    local v = nearest[u]
    if v and nearest[v] == u then link(u.id, v.id) else open[#open + 1] = u end
  end
  return nodes, adj, open, ends
end

local PIPES = { pipe = true, ["pipe-to-ground"] = true }

function M.nets(ents, boxes)
  local nodes, adj, _, ends = graph(ents, boxes)
  local ids = {}
  for id in pairs(nodes) do ids[#ids + 1] = id end
  table.sort(ids)
  local net_of, out = {}, {}
  for _, start in ipairs(ids) do
    if not net_of[start] then
      local n = { members = {}, sides = {} }
      out[#out + 1] = n
      local seen, queue, i = {}, { start }, 1
      net_of[start] = n
      while queue[i] do
        local id = queue[i]
        i = i + 1
        local ent = tonumber(id:match("^(%d+):"))
        if not seen[ent] then
          seen[ent] = true
          n.members[#n.members + 1] = ent
        end
        for _, nb in ipairs(adj[id] or {}) do
          if not net_of[nb] then
            net_of[nb] = n
            queue[#queue + 1] = nb
          end
        end
      end
    end
  end
  for _, list in pairs(ends) do
    for _, a in ipairs(list) do
      if not a.matched and PIPES[ents[a.ent].name] then
        local s = STEP[a.dir]
        local sides = net_of[a.id].sides
        sides[#sides + 1] = { x = a.x + s[1], y = a.y + s[2], dir = a.dir }
      end
    end
  end
  return out
end

function M.takes(nets, ents, inputs, fluid)
  local out = {}
  for _, n in ipairs(nets) do
    local hit = false
    for _, m in ipairs(n.members) do
      local r = ents[m].recipe
      for _, f in ipairs(r and inputs(r) or {}) do
        if f == fluid then hit = true end
      end
    end
    if hit and #n.sides > 0 then out[#out + 1] = n end
  end
  return out
end

local function spot(e) return e.position.x .. "," .. e.position.y end

-- 이은 관망은 원래 건물 자리에 놓은 관이 붙어 있다 → 붙은 관이 지워졌으면 다시 고른다.
function M.fresh(nets, ents, done)
  local out = {}
  for _, n in ipairs(nets) do
    local old, extra = false, false
    for _, m in ipairs(n.members) do
      if done[spot(ents[m])] then old = true else extra = true end
    end
    if not (old and extra) then out[#out + 1] = n end
  end
  return out
end

function M.mark(net, ents, done)
  for _, m in ipairs(net.members) do done[spot(ents[m])] = true end
end

-- 경로 끝 건물이 잇는 쪽 칸에 있는 값. 관은 네 방향, 지하 관은 일반 연결 쪽만 잇는다.
function M.touch(last, at)
  for d, st in pairs(STEP) do
    if last.name == "pipe" or last.dir == d then
      local v = at[(last.x + st[1]) .. "," .. (last.y + st[2])]
      if v then return v end
    end
  end
end

function M.tank_cells(nets, ents)
  local out = {}
  for _, n in ipairs(nets) do
    local tank = false
    for _, m in ipairs(n.members) do
      if ents[m].name == "storage-tank" then tank = true end
    end
    if tank then
      for _, m in ipairs(n.members) do
        if PIPES[ents[m].name] then out[#out + 1] = { x = ents[m].position.x, y = ents[m].position.y } end
      end
    end
  end
  return out
end

function M.exits(ents, boxes, products)
  local nodes, adj, open = graph(ents, boxes)
  local out = {}
  for _, u in ipairs(open) do
    local seen, queue, fluids, count = { [u.id] = true }, { u.id }, {}, 0
    local i = 1
    while queue[i] do
      local id = queue[i]
      i = i + 1
      local n = nodes[id]
      local f = n.output and n.ent.recipe and products(n.ent.recipe)[n.output]
      if f and not fluids[f] then
        fluids[f] = true
        count = count + 1
      end
      for _, nb in ipairs(adj[id] or {}) do
        if not seen[nb] then
          seen[nb] = true
          queue[#queue + 1] = nb
        end
      end
    end
    local fluid = count == 1 and next(fluids) or nil
    out[#out + 1] = { x = u.ent.position.x, y = u.ent.position.y, dir = u.dir, fluid = fluid }
  end
  return out
end

return M
