local outpost = require("core.outpost")
local tiers = require("core.tiers")

local M = {}

-- 땅 위 건물은 고가 선로 밑에 놓인다 → 고가 선로는 벨트를 막지 않는다. 기둥·경사로는 막는다.
local ELEVATED = {
  ["elevated-straight-rail"] = true, ["elevated-curved-rail-a"] = true, ["elevated-curved-rail-b"] = true,
  ["elevated-half-diagonal-rail"] = true,
}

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

M.LIMIT = 1000000

-- 상태는 다음 건물을 놓을 칸과 그 칸에 들어오는 방향이다 → 지하 벨트 입구는 들어오는 방향으로만 놓는다.
function M.route(start, goal, free, under, spans)
  spans = spans or {}
  -- 맨해튼 거리를 두 배로 쳐서 목표 쪽으로 기운다 → 가장 싼 경로를 보장하지 않는 대신 칸 사이 수백 칸 경로를 상한 안에서 찾는다.
  local function h(x, y) return (math.abs(x - goal.x) + math.abs(y - goal.y)) * 2 end
  local best, parent, heap = {}, {}, {}
  local function add(x, y, din, g, from, ents)
    local id = ((x + 32768) * 65536 + y + 32768) * 16 + din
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
    if seen > M.LIMIT then return nil end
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
              add(ox + s[1], oy + s[2], st.din, st.g + k + 2, st.id, {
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

function M.blocked(ents, cliffs)
  local out = {}
  for _, e in ipairs(ents) do
    local t = e.ghost_type or e.type
    if not ELEVATED[t] and (e.type == "entity-ghost" or not outpost.clearable(e.type, cliffs)) then
      local b = e.box
      for x = math.floor(b[1] + 0.01), math.ceil(b[3] - 0.01) - 1 do
        for y = math.floor(b[2] + 0.01), math.ceil(b[4] - 0.01) - 1 do out[key(x, y)] = true end
      end
    end
  end
  return out
end

-- 이미 있는 지하 벨트 짝 사이 칸은 같은 축으로 지하 벨트를 놓지 못한다.
function M.spans(belts)
  local list = {}
  for _, b in ipairs(belts) do
    if b.kind == "underground" then
      list[#list + 1] = { name = "u", type = b.type, direction = b.dir, position = { x = b.x, y = b.y } }
    end
  end
  local out = {}
  for _, pair in ipairs(tiers.underground_pairs(list)) do
    local a, o = list[pair.input].position, list[pair.output].position
    local ax = (a.x ~= o.x) and "h" or "v"
    for x = math.floor(math.min(a.x, o.x)), math.floor(math.max(a.x, o.x)) do
      for y = math.floor(math.min(a.y, o.y)), math.floor(math.max(a.y, o.y)) do out[key(x, y) .. ax] = true end
    end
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

local function cells(b)
  local x, y = math.floor(b.x), math.floor(b.y)
  if b.kind ~= "splitter" then return { { x, y } } end
  local s = STEP[b.dir]
  local px, py = -s[2], s[1]
  return {
    { math.floor(b.x - px * 0.5), math.floor(b.y - py * 0.5) },
    { math.floor(b.x + px * 0.5), math.floor(b.y + py * 0.5) },
  }
end

function M.tiles(belts)
  local out = {}
  for _, b in ipairs(belts) do
    for _, c in ipairs(cells(b)) do out[key(c[1], c[2])] = true end
  end
  return out
end

-- 지하 입구는 땅 밑으로 이어지므로 끝이 아니다.
function M.ends(belts)
  local at, out = M.tiles(belts), {}
  for _, b in ipairs(belts) do
    if not (b.kind == "underground" and b.type == "input") then
      local s = STEP[b.dir]
      for _, c in ipairs(cells(b)) do
        if not at[key(c[1] + s[1], c[2] + s[2])] then out[#out + 1] = { x = c[1], y = c[2], dir = b.dir } end
      end
    end
  end
  return out
end

-- 표시 칸 너머에서 같은 방향 벨트가 들어오면 쌓은 모듈의 이음매다 → 표시 칸을 벨트로 바꿔 줄을 잇는다.
function M.joints(inputs, markers, belts)
  local dir = {}
  for _, b in ipairs(belts) do
    if b.kind ~= "splitter" then dir[key(math.floor(b.x), math.floor(b.y))] = b.dir end
  end
  local out = {}
  for _, i in ipairs(inputs) do
    local x, y, s = math.floor(i.x), math.floor(i.y), STEP[i.dir]
    local mx, my = x - s[1], y - s[2]
    if markers[key(mx, my)] and dir[key(mx - s[1], my - s[2])] == i.dir then
      out[#out + 1] = { x = mx, y = my, dir = i.dir }
    end
  end
  return out
end

-- 쌓은 모듈 줄은 위 모듈 출구가 아래 모듈 입력에 붙는다 → 뒤 칸에 벨트가 없는 입력만 바깥에서 먹인다.
function M.tops(inputs, occupied)
  local out = {}
  for _, i in ipairs(inputs) do
    local x, y, s = math.floor(i.x), math.floor(i.y), STEP[i.dir]
    if not occupied[key(x - s[1], y - s[2])] then out[#out + 1] = { x = x, y = y, dir = i.dir, items = i.items } end
  end
  return out
end

-- 묶음 표 좌표는 원본 문자열 기준이라 게임이 읽은 청사진 좌표와 어긋날 수 있다 → 같은 엔티티 번호의 게임 쪽 건물을 쓴다.
function M.inputs(rows, ents, at, center)
  local by = {}
  for _, e in ipairs(ents) do by[e.entity_number] = e end
  local out = {}
  for _, r in ipairs(rows) do
    local e = not r.out and by[r.n]
    if e then
      out[#out + 1] = {
        x = at.x + e.position.x - center.x, y = at.y + e.position.y - center.y, dir = e.direction or 0, items = r.items,
      }
    end
  end
  return out
end

-- 두 품목 입력은 합류 칸 양옆이 비어야 한다 → 다른 경로가 옆을 막기 전에 먼저 잇는다.
function M.assign(targets, sources)
  local order = {}
  for i, t in ipairs(targets) do order[i] = { t = t, i = i } end
  table.sort(order, function(a, b)
    if #a.t.items ~= #b.t.items then return #a.t.items > #b.t.items end
    return a.i < b.i
  end)
  local used, jobs, missing = {}, {}, {}
  for _, o in ipairs(order) do
    local t = o.t
    local first = #jobs + 1
    for slot, item in ipairs(t.items) do
      local best, bd
      for _, src in ipairs(sources) do
        if not used[src] and src.item == item then
          local d = math.abs(src.x - t.x) + math.abs(src.y - t.y)
          if not bd or d < bd then best, bd = src, d end
        end
      end
      if best then
        used[best] = true
        jobs[#jobs + 1] = { target = t, item = item, source = best, slot = slot }
      else
        missing[#missing + 1] = item
      end
    end
    if #jobs >= first then jobs[#jobs].last = true end
  end
  return { jobs = jobs, missing = missing }
end

return M
