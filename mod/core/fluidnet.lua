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
          table.insert(ends[k], { id = id, x = x, y = y, dir = cd })
        end
      end
    end
  end
  for _, list in pairs(ends) do
    for _, a in ipairs(list) do
      local s = STEP[a.dir]
      for _, b in ipairs(ends[key(a.x + s[1], a.y + s[2]) .. "|" .. (a.dir + 8) % 16] or {}) do
        if a.id < b.id then link(a.id, b.id) end
      end
    end
  end
  local at = {}
  for _, u in ipairs(unders) do at[key(u.x, u.y)] = u end
  local open = {}
  for _, u in ipairs(unders) do
    local s, partner = STEP[u.dir], nil
    for k = 1, u.max do
      local v = at[key(u.x + s[1] * k, u.y + s[2] * k)]
      if v and v.dir == (u.dir + 8) % 16 then
        partner = v
        break
      end
    end
    if partner then link(u.id, partner.id) else open[#open + 1] = u end
  end
  return nodes, adj, open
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
