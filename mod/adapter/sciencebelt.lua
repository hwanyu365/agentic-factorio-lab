local beltroute = require("core.beltroute")
local catalog = require("core.bp_catalog")
local tiers = require("core.tiers")
local outposts = require("adapter.outpost")

local M = {}

M.MARGIN = 20
M.BELT = "express-transport-belt"
M.UNDER = "express-underground-belt"

local KIND = { ["transport-belt"] = "belt", ["underground-belt"] = "underground", splitter = "splitter" }
local STEP = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }

local function key(x, y) return x .. "," .. y end

local function belts_in(surface, area)
  local out = {}
  for _, e in ipairs(surface.find_entities_filtered({ area = area })) do
    local ghost = e.type == "entity-ghost"
    local kind = KIND[ghost and e.ghost_type or e.type]
    if kind then
      local b = { kind = kind, x = e.position.x, y = e.position.y, dir = e.direction }
      if kind == "underground" then b.type = e.belt_to_ground_type end
      out[#out + 1] = b
    end
  end
  return out
end

local function blocked(surface, area, cliffs)
  local list = {}
  for _, e in ipairs(surface.find_entities_filtered({ area = area })) do
    local b = e.bounding_box
    list[#list + 1] = {
      type = e.type, ghost_type = e.type == "entity-ghost" and e.ghost_type or nil,
      box = { b.left_top.x, b.left_top.y, b.right_bottom.x, b.right_bottom.y },
    }
  end
  return beltroute.blocked(list, cliffs)
end

local function place(player, surface, cliffs, ents, names, spans)
  for i, e in ipairs(ents) do
    if e.name == "belt" then
      outposts.ghost(player, surface, names.belt, e.x + 0.5, e.y + 0.5, e.dir, cliffs)
    else
      outposts.ghost(player, surface, names.under, e.x + 0.5, e.y + 0.5, e.dir, cliffs, e.type)
      local o = ents[i + 1]
      if e.type == "input" and o then
        local ax = (e.x ~= o.x) and "h" or "v"
        for x = math.min(e.x, o.x), math.max(e.x, o.x) do
          for y = math.min(e.y, o.y), math.max(e.y, o.y) do spans[key(x, y) .. ax] = true end
        end
      end
    end
  end
end

-- 과학 칸 모듈 줄 맨 위 입력마다 같은 품목 판 하역 칸 출구에서 벨트 유령을 잇는다 (FR#65, D#290).
function M.feed(player, surface)
  local out = { fed = 0, lost = 0, missing = {} }
  local grid = storage.cityblock and storage.cityblock[surface.index]
  if not grid then return out end
  local size = catalog.get("mixed_empty").info.snap.w
  local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
  local sources, inputs = {}, {}
  for _, c in ipairs(grid.cells) do
    if c.plate and prototypes.item[c.plate] then
      local area = { { c.x, c.y }, { c.x + size, c.y + size } }
      for _, e in ipairs(beltroute.ends(belts_in(surface, area))) do
        sources[#sources + 1] = { x = e.x, y = e.y, dir = e.dir, item = c.plate }
      end
    end
    for _, i in ipairs(c.science and c.inputs or {}) do inputs[#inputs + 1] = i end
    if (c.plate and prototypes.item[c.plate]) or c.science then
      x1, y1, x2, y2 = math.min(x1, c.x), math.min(y1, c.y), math.max(x2, c.x + size), math.max(y2, c.y + size)
    end
  end
  if #inputs == 0 then return out end
  local area = { { x1 - M.MARGIN, y1 - M.MARGIN }, { x2 + M.MARGIN, y2 + M.MARGIN } }
  local cliffs = outposts.cliffs(player.force)
  local belts = belts_in(surface, area)
  local on = {}
  for name, r in pairs(player.force.recipes) do
    if r.enabled then on[name] = true end
  end
  local names = { belt = tiers.pick(M.BELT, on), under = tiers.pick(M.UNDER, on) }
  -- 공개 모듈 작성자는 입력 벨트 뒤 칸에 품목 표시 조합기를 둔다 → 그 칸이 벨트가 들어올 자리라 철거하고 쓴다.
  local markers = {}
  for _, i in ipairs(inputs) do
    local s = STEP[i.dir]
    local bx, by = math.floor(i.x) - s[1], math.floor(i.y) - s[2]
    local m = surface.find_entities_filtered({ position = { bx + 0.5, by + 0.5 }, name = "constant-combinator" })[1]
    if m then markers[key(bx, by)] = m end
  end
  local function clear(x, y)
    local m = markers[key(x, y)]
    if m and m.valid then m.order_deconstruction(player.force, player) end
  end
  local occupied = beltroute.tiles(belts)
  for _, t in ipairs(beltroute.joints(inputs, markers, belts)) do
    clear(t.x, t.y)
    outposts.ghost(player, surface, names.belt, t.x + 0.5, t.y + 0.5, t.dir, cliffs)
    occupied[key(t.x, t.y)] = true
    markers[key(t.x, t.y)] = nil
  end
  local targets = beltroute.tops(inputs, occupied)
  local plan = beltroute.assign(targets, sources)
  out.missing = plan.missing
  if #plan.jobs == 0 then return out end
  local taken = blocked(surface, area, cliffs)
  local water = outposts.water_of(surface, area)
  local free = {}
  for x = math.floor(area[1][1]), math.floor(area[2][1]) do
    for y = math.floor(area[1][2]), math.floor(area[2][2]) do
      local k = key(x, y)
      if not taken[k] and not water[k] then free[k] = true end
    end
  end
  -- 쓰지 않는 벨트 끝 앞 칸에 벨트를 놓으면 그 품목이 섞여 들어온다.
  for _, e in ipairs(beltroute.ends(belts)) do
    local s = STEP[e.dir]
    free[key(e.x + s[1], e.y + s[2])] = nil
  end
  for k, m in pairs(markers) do
    if m.valid and not water[k] then free[k] = true end
  end
  local spans = beltroute.spans(belts)
  local under = prototypes.entity[names.under].max_underground_distance
  local merges = {}
  for _, j in ipairs(plan.jobs) do
    local t = j.target
    local goal = { x = t.x, y = t.y, dir = t.dir }
    if #t.items > 1 then
      if merges[t] == nil then merges[t] = beltroute.merge(goal, free) or false end
      goal = merges[t] and (j.slot == 1 and merges[t].a or merges[t].b)
    end
    local s = STEP[j.source.dir]
    local start = { x = j.source.x + s[1], y = j.source.y + s[2], dir = j.source.dir }
    local sk = key(start.x, start.y)
    if not taken[sk] and not water[sk] then free[sk] = true end
    local ents = goal and beltroute.route(start, goal, free, under, spans)
    local m = merges[t]
    if ents and m and not m.placed then
      m.placed = true
      clear(m.belt.x, m.belt.y)
      outposts.ghost(player, surface, names.belt, m.belt.x + 0.5, m.belt.y + 0.5, m.belt.dir, cliffs)
    end
    -- 합류 칸으로 이은 경로가 하나도 없으면 비워 둔 합류 칸과 그 뒤 칸을 다른 경로에 돌려준다.
    if m and not m.placed and j.slot == #t.items then
      local d = STEP[t.dir]
      free[key(m.belt.x, m.belt.y)], free[key(m.belt.x - d[1], m.belt.y - d[2])] = true, true
    end
    if ents then
      for _, e in ipairs(ents) do clear(e.x, e.y) end
      place(player, surface, cliffs, ents, names, spans)
      for _, e in ipairs(ents) do free[key(e.x, e.y)] = nil end
      out.fed = out.fed + 1
    else
      free[sk] = nil
      out.lost = out.lost + 1
    end
  end
  return out
end

return M
