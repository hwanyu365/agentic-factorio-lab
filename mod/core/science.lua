local M = {}

local floor, ceil = math.floor, math.ceil

function M.modules(spm, rate)
  if spm <= 0 then return 0 end
  return ceil(spm / 60 / rate)
end

function M.labs(spm, unit, speed)
  if spm <= 0 then return 0 end
  return ceil(spm * unit / 60 / speed)
end

local function expand(recipes, item, rate, inside, acc, top)
  local r = recipes[item]
  if not r or not (top or inside[item]) then
    acc[item] = (acc[item] or 0) + rate
    return
  end
  for _, i in ipairs(r.ing) do expand(recipes, i[1], rate * i[2] / r.out, inside, acc) end
end

function M.given(lists)
  local out = {}
  for _, list in ipairs(lists) do
    for _, e in ipairs(list) do out[e.variant] = true end
  end
  return out
end

function M.demand(recipes, packs, modules, given)
  local need, total, by = {}, {}, {}
  for _, p in ipairs(packs) do expand(recipes, p.item, p.rate, p.inside, need, true) end
  for _, m in ipairs(modules) do
    by[m.item] = m
    total[m.key] = 0
  end
  local moved = true
  while moved do
    moved = false
    for item, rate in pairs(need) do
      local m = by[item]
      if m and rate > 0 then
        need[item] = nil
        total[m.key] = total[m.key] + rate
        expand(recipes, item, rate, m.inside, need, true)
        moved = true
        break
      end
    end
  end
  local counts = {}
  for _, m in ipairs(modules) do counts[m.key] = math.max(ceil(total[m.key] / m.rate - 1e-9), 0) end
  local lacking = {}
  for item in pairs(need) do
    if not given[item] then lacking[#lacking + 1] = item end
  end
  table.sort(lacking)
  return { counts = counts, need = need, lacking = lacking }
end

function M.stack(square, w, h, n)
  local cols, rows = floor(square.size / w), floor(square.size / h)
  local out = {}
  for i = 0, cols - 1 do
    for j = 0, rows - 1 do
      if #out >= n then return out, cols * rows end
      out[#out + 1] = { x = square.x + i * w, y = square.y + j * h }
    end
  end
  return out, cols * rows
end

function M.rows(square, w, h, n)
  local cols, rows = floor(square.size / w), floor(square.size / h)
  local out = {}
  for j = 0, rows - 1 do
    for i = 0, cols - 1 do
      if #out >= n then
        out[#out].last = true
        return out
      end
      out[#out + 1] = { x = square.x + i * w, y = square.y + j * h, last = i == cols - 1 or nil }
    end
  end
  return out
end

function M.assign(cells, wants)
  local jobs, k = {}, 1
  local left = {}
  for i, w in ipairs(wants) do left[i] = w.n end
  for _, cell in ipairs(cells) do
    while wants[k] and (left[k] <= 0 or wants[k].cap <= 0) do k = k + 1 end
    if not wants[k] then break end
    local n = math.min(left[k], wants[k].cap)
    jobs[#jobs + 1] = { cell = cell, key = wants[k].key, n = n }
    left[k] = left[k] - n
  end
  local short = 0
  for _, n in ipairs(left) do short = short + math.max(n, 0) end
  return jobs, short
end

local function near(a, b, r)
  return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 <= r * r
end

function M.components(points)
  local parent = {}
  for i in ipairs(points) do parent[i] = i end
  local function root(i)
    while parent[i] ~= i do i = parent[i] end
    return i
  end
  for i = 1, #points do
    for j = i + 1, #points do
      if near(points[i], points[j], math.min(points[i].reach, points[j].reach)) then parent[root(i)] = root(j) end
    end
  end
  local groups, at = {}, {}
  for i, p in ipairs(points) do
    local r = root(i)
    if not at[r] then
      at[r] = #groups + 1
      groups[at[r]] = {}
    end
    local g = groups[at[r]]
    g[#g + 1] = p
  end
  return groups
end

local function blocked(x, y, boxes)
  for _, b in ipairs(boxes) do
    if x - 0.5 < b[3] and x + 0.5 > b[1] and y - 0.5 < b[4] and y + 0.5 > b[2] then return true end
  end
  return false
end

-- 가까운 짝부터, 다음 전신주를 전선 안 빈 칸 중 목표에 가장 가까운 곳에 둔다 → 더 가까워지지 않으면 다음 짝.
local function walk(start, target, reach, boxes)
  local path, cur = {}, start
  local function dist(p) return (p.x - target.x) ^ 2 + (p.y - target.y) ^ 2 end
  for _ = 1, 64 do
    if near(cur, target, math.min(reach, cur.reach or reach, target.reach)) then return path end
    local r = math.min(reach, cur.reach or reach)
    local best, bd = nil, dist(cur)
    for dx = -math.floor(r), math.floor(r) do
      for dy = -math.floor(r), math.floor(r) do
        local x, y = math.floor(cur.x) + 0.5 + dx, math.floor(cur.y) + 0.5 + dy
        local p = { x = x, y = y }
        if near(cur, p, r) and not blocked(x, y, boxes) and dist(p) < bd then best, bd = p, dist(p) end
      end
    end
    if not best then return nil end
    path[#path + 1] = best
    cur = best
  end
end

function M.feed(starts, targets, reach, boxes)
  local pairs_ = {}
  for _, s in ipairs(starts) do
    for _, t in ipairs(targets) do
      pairs_[#pairs_ + 1] = { s = s, t = t, d = (s.x - t.x) ^ 2 + (s.y - t.y) ^ 2 }
    end
  end
  table.sort(pairs_, function(a, b) return a.d < b.d end)
  for i = 1, math.min(#pairs_, 8) do
    local path = walk(pairs_[i].s, pairs_[i].t, reach, boxes)
    if path then return path end
  end
end

function M.usable(cell, empty)
  if cell.key and cell.key ~= empty then return false end
  return not cell.solar and not cell.science
end

return M
