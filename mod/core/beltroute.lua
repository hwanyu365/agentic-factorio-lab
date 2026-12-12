local M = {}

local STEP = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }

local function key(x, y) return x .. "," .. y end
local function axis(d) return (d == 4 or d == 12) and "h" or "v" end

local function push(heap, item)
  heap[#heap + 1] = item
  local i = #heap
  while i > 1 do
    local p = math.floor(i / 2)
    if heap[p].f <= heap[i].f then break end
    heap[p], heap[i] = heap[i], heap[p]
    i = p
  end
end

local function pop(heap)
  local top = heap[1]
  local last = table.remove(heap)
  if #heap > 0 then
    heap[1] = last
    local i = 1
    while true do
      local l, r, m = i * 2, i * 2 + 1, i
      if heap[l] and heap[l].f < heap[m].f then m = l end
      if heap[r] and heap[r].f < heap[m].f then m = r end
      if m == i then break end
      heap[m], heap[i] = heap[i], heap[m]
      i = m
    end
  end
  return top
end

-- 상태는 다음 건물을 놓을 칸과 그 칸에 들어오는 방향이다 → 지하 벨트 입구는 들어오는 방향으로만 놓는다.
function M.route(start, goal, free, under, spans)
  spans = spans or {}
  local function h(x, y) return (math.abs(x - goal.x) + math.abs(y - goal.y)) * 2 / (under + 1) end
  local best, parent, heap = {}, {}, {}
  local function add(x, y, din, g, from, ents)
    local id = key(x, y) .. "|" .. din
    if best[id] and best[id] <= g then return end
    best[id] = g
    parent[id] = { from = from, ents = ents }
    push(heap, { id = id, x = x, y = y, din = din, g = g, f = g + h(x, y) })
  end
  add(start.x, start.y, start.dir, 0, nil, {})
  local done
  local seen = 0
  while #heap > 0 and not done do
    local st = pop(heap)
    seen = seen + 1
    if seen > 200000 then return nil end
    if best[st.id] == st.g then
      if st.x == goal.x and st.y == goal.y and st.din == goal.dir then
        done = st.id
      elseif free[key(st.x, st.y)] then
        for _, d in ipairs({ st.din, (st.din + 4) % 16, (st.din + 12) % 16 }) do
          local s = STEP[d]
          add(st.x + s[1], st.y + s[2], d, st.g + 1, st.id, { { name = "belt", x = st.x, y = st.y, dir = d } })
        end
        local s, ax = STEP[st.din], axis(st.din)
        if not spans[key(st.x, st.y) .. ax] then
          for k = 1, under do
            local ox, oy = st.x + s[1] * k, st.y + s[2] * k
            if spans[key(ox, oy) .. ax] then break end
            if free[key(ox, oy)] then
              add(ox + s[1], oy + s[2], st.din, st.g + 2, st.id, {
                { name = "underground", x = st.x, y = st.y, dir = st.din, type = "input" },
                { name = "underground", x = ox, y = oy, dir = st.din, type = "output" },
              })
            end
          end
        end
      end
    end
  end
  if not done then return nil end
  local out, id = {}, done
  while id do
    local p = parent[id]
    for j = #p.ents, 1, -1 do table.insert(out, 1, p.ents[j]) end
    id = p.from
  end
  return out
end

function M.merge(goal, free)
  local s = STEP[goal.dir]
  local mx, my = goal.x - s[1], goal.y - s[2]
  local bx, by = mx - s[1], my - s[2]
  if not free[key(mx, my)] or not free[key(bx, by)] then return nil end
  free[key(mx, my)], free[key(bx, by)] = nil, nil
  return {
    belt = { name = "belt", x = mx, y = my, dir = goal.dir },
    a = { x = mx, y = my, dir = (goal.dir + 4) % 16 },
    b = { x = mx, y = my, dir = (goal.dir + 12) % 16 },
  }
end

return M
