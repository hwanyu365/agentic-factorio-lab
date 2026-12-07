local M = {}

local MOVING = {
  character = true,
  car = true,
  ["spider-vehicle"] = true,
  locomotive = true,
  ["cargo-wagon"] = true,
  ["fluid-wagon"] = true,
  ["artillery-wagon"] = true,
  unit = true,
  ["spider-unit"] = true,
  ["segmented-unit"] = true,
  segment = true,
  ["spider-leg"] = true,
}

-- forced 배치는 철거 표시할 수 있는 중립 건물만 비켜 유령을 놓는다 → 그 밖의 다른 세력 건물 자리에는 유령이 조용히 빠진다.
local function cleared(f)
  if not f.foreign then return false end
  return not f.collides or (f.force == "neutral" and f.deconstructable)
end

local function intersects(a, b)
  return a.x < b.x + b.w and a.x + a.w > b.x and a.y < b.y + b.h and a.y + a.h > b.y
end

local function track_found(f, track)
  if f.type == "entity-ghost" then return track[f.ghost_name] == true end
  return track[f.name] == true
end

-- 블록 분기 선로·신호는 철도 띠에 놓여 테두리 철도의 선로·신호와 칸이 겹친다 → 선로끼리는 게임이 잇거나 합친다.
local function passes(p, f, track)
  return track ~= nil and not f.foreign and track[p.name] == true and track_found(f, track)
end

local NONE = {}

-- 맵 좌표 범위(±2^20)를 넘지 않으므로 두 좌표를 숫자 하나로 접는다 → 문자열 키를 만들지 않는다 (NFR#4).
local function cell(x, y) return (x + 1048576) * 2097152 + (y + 1048576) end

-- 발견 건물을 차지한 칸마다 색인해 두면 계획 건물은 자기 칸만 본다 (NFR#4).
local function cell_index(found, own)
  local index, box = {}, nil
  for n, f in ipairs(found) do
    if not own[n] and not MOVING[f.type] and not cleared(f) then
      if box then
        box.x1, box.y1 = math.min(box.x1, f.x), math.min(box.y1, f.y)
        box.x2, box.y2 = math.max(box.x2, f.x + f.w), math.max(box.y2, f.y + f.h)
      else
        box = { x1 = f.x, y1 = f.y, x2 = f.x + f.w, y2 = f.y + f.h }
      end
      for x = math.floor(f.x), math.ceil(f.x + f.w) - 1 do
        for y = math.floor(f.y), math.ceil(f.y + f.h) - 1 do
          local k = cell(x, y)
          index[k] = index[k] or {}
          index[k][#index[k] + 1] = n
        end
      end
    end
  end
  return index, box
end

local function touching(index, p)
  local seen, list = {}, {}
  for x = math.floor(p.x), math.ceil(p.x + p.w) - 1 do
    for y = math.floor(p.y), math.ceil(p.y + p.h) - 1 do
      for _, n in ipairs(index[cell(x, y)] or NONE) do
        if not seen[n] then
          seen[n] = true
          list[#list + 1] = n
        end
      end
    end
  end
  table.sort(list)
  return list
end

-- 계획 건물끼리는 처음 배치에서 함께 놓였으므로, 남은 같은 계획 유령의 경계 상자가 다른 계획 건물과 겹쳐도 막지 않는다 (D#53).
-- 곡선 선로는 계획 상자(중심 2×2)와 유령 경계 상자가 달라 위치는 중심으로 맞춘다.
local function center_cell(b)
  local x, y = (b.cx or b.x + b.w / 2) * 2, (b.cy or b.y + b.h / 2) * 2
  return (x + 2097152) * 4194304 + (y + 2097152)
end

local function plan_index(plan)
  if not plan.at then
    local at = {}
    for _, p in ipairs(plan.list) do
      local k = center_cell(p)
      at[k] = at[k] or {}
      at[k][#at[k] + 1] = p
    end
    plan.at = at
  end
  return plan.at
end

local function planned_ghosts(found, plan)
  local own, at = {}, nil
  for n, f in ipairs(found) do
    if f.type == "entity-ghost" and not f.foreign then
      at = at or plan_index(plan)
      for _, p in ipairs(at[center_cell(f)] or NONE) do
        if p.name == f.ghost_name and p.direction == f.direction then own[n] = true end
      end
    end
  end
  return own
end

-- 같은 계획 유령은 이름·중심·방향으로만 맞춘다 → 남은 유령이 많은 재배치에서 경계 상자를 읽지 않는다 (NFR#4).
local function own_skips(planned, found, own, plan, skip)
  if not next(own) then return end
  local slot = {}
  for i, p in ipairs(planned) do slot[p] = i end
  local at = plan_index(plan)
  for n in pairs(own) do
    local f = found[n]
    for _, p in ipairs(at[center_cell(f)]) do
      if slot[p] and p.name == f.ghost_name and p.direction == f.direction then skip[slot[p]] = true end
    end
  end
end

local function check(planned, found, track, plan)
  local result = { blocking = {}, skip = {} }
  local own = planned_ghosts(found, plan)
  own_skips(planned, found, own, plan, result.skip)
  local index, box = cell_index(found, own)
  if not box then return result end
  for i, p in ipairs(planned) do
    local near = p.x < box.x2 and p.x + p.w > box.x1 and p.y < box.y2 and p.y + p.h > box.y1
    for _, n in ipairs(near and touching(index, p) or NONE) do
      local f = found[n]
      if intersects(p, f) and not passes(p, f, track) then
        result.blocking[#result.blocking + 1] = { index = i, found = f }
      end
    end
  end
  return result
end

function M.check(planned, found, track)
  return check(planned, found, track, { list = planned })
end

-- 블록마다 { planned, found } 를 받아 선택 전체 계획을 한 번만 색인한다.
-- planned 는 목록을 돌려주는 함수여도 된다 → 빈 땅 배치는 계획 건물 수만큼 표를 만들지 않는다 (NFR#4).
function M.check_all(targets, track)
  local results, any = {}, false
  for k, t in ipairs(targets) do
    results[k] = { blocking = {}, skip = {} }
    any = any or #t.found > 0
  end
  if not any then return results end
  local all, lists = {}, {}
  for k, t in ipairs(targets) do
    local planned = t.planned
    if type(planned) == "function" then planned = planned() end
    lists[k] = planned
    for _, p in ipairs(planned) do all[#all + 1] = p end
  end
  local plan = { list = all }
  for k, t in ipairs(targets) do results[k] = check(lists[k], t.found, track, plan) end
  return results
end

-- 이웃 블록의 검사 영역은 띠만큼 겹친다 → 같은 건물이 다른 표로 다시 나온다.
function M.blockers(results)
  local seen, out = {}, {}
  for _, r in ipairs(results) do
    for _, b in ipairs(r.blocking) do
      local f = b.found
      local k = (f.ghost_name or f.name) .. "@" .. f.x .. "," .. f.y .. "@" .. tostring(f.direction)
      if not seen[k] then
        seen[k] = true
        out[#out + 1] = f
      end
    end
  end
  return out
end

return M
