local grid = require("core.grid")

local M = {}

local function center(e, shift)
  shift = shift or 0
  return { x = e.x + e.w / 2 + shift, y = e.y + e.h / 2 + shift }
end

function M.blueprint_entities(entities, shift)
  local out = {}
  for i, e in ipairs(entities) do
    out[i] = {
      entity_number = i, name = e.name, position = center(e, shift), direction = e.direction, tags = e.tags,
      recipe = e.recipe, filter = e.filter, type = e.type,
    }
  end
  return out
end

function M.ghost(e, origin)
  return {
    name = e.name, position = { x = e.x + e.w / 2 + origin.x, y = e.y + e.h / 2 + origin.y },
    direction = e.direction, tags = e.tags, recipe = e.recipe, filter = e.filter, type = e.type,
  }
end

function M.ghosts(entities, origin)
  local out = {}
  for i, e in ipairs(entities) do out[i] = M.ghost(e, origin) end
  return out
end

-- 게임은 청사진 건물 영역의 중심을 축마다 내림(2칸 격자면 2칸 단위)한 점을 position 에 맞춘다.
-- 두 격자가 섞인 청사진은 맞추는 점이 이 규칙과 달라 격자별로 나눈다.
local function anchor(items, step)
  local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
  for _, it in ipairs(items) do
    local hw, hh = (it.w or 1) / 2, (it.h or 1) / 2
    x1, y1 = math.min(x1, it.position.x - hw), math.min(y1, it.position.y - hh)
    x2, y2 = math.max(x2, it.position.x + hw), math.max(y2, it.position.y + hh)
  end
  return { x = math.floor((x1 + x2) / 2 / step) * step, y = math.floor((y1 + y2) / 2 / step) * step }
end

function M.blueprints(batch, grid2)
  local by_step = { [1] = {}, [2] = {} }
  for _, it in ipairs(batch) do
    local list = by_step[grid2(it.name) and 2 or 1]
    list[#list + 1] = it
  end
  local out = {}
  for step = 1, 2 do
    local items = by_step[step]
    if #items > 0 then out[#out + 1] = { items = items, anchor = anchor(items, step) } end
  end
  return out
end

-- 격자가 있으면 블록 칸 좌상단 기준 좌표와 절대 스냅을 준다 → 놓을 때 커서가 있는 블록 칸에 붙는다 (D#120).
function M.cursor_result(plan, kind, cfg)
  if kind == "mining" then return nil, { code = "no_cursor_for_mining" } end
  local shift = cfg and grid.CONST.B or nil
  local snap = cfg and { size = cfg.pitch, offset = { x = cfg.origin.x % cfg.pitch, y = cfg.origin.y % cfg.pitch } }
  if #plan.blocks == 1 then
    return { type = "blueprint", entities = M.blueprint_entities(plan.blocks[1].entities, shift), snap = snap }
  end
  local pages, made = {}, {}
  for i, b in ipairs(plan.blocks) do
    made[b.entities] = made[b.entities] or M.blueprint_entities(b.entities, shift)
    pages[i] = { entities = made[b.entities] }
  end
  return { type = "blueprint-book", pages = pages, snap = snap }
end

local function root(parent, i)
  while parent[i] ~= i do i = parent[i] end
  return i
end

-- 게임은 같은 청사진 안 전주끼리는 지을 때 전선으로 잇지 않는다 (설치본 관측) → 청사진에 전선을 넣는다.
function M.pole_wires(list, reach)
  local poles = {}
  for i, e in ipairs(list) do
    local r = reach(e.name)
    if r then poles[#poles + 1] = { i = i, p = e.position, r = r } end
  end
  local edges = {}
  for a = 1, #poles do
    for b = a + 1, #poles do
      local A, B = poles[a], poles[b]
      local dx, dy = A.p.x - B.p.x, A.p.y - B.p.y
      local d2, r = dx * dx + dy * dy, math.min(A.r, B.r)
      if d2 <= r * r then edges[#edges + 1] = { d2 = d2, a = A.i, b = B.i } end
    end
  end
  table.sort(edges, function(x, y)
    if x.d2 ~= y.d2 then return x.d2 < y.d2 end
    if x.a ~= y.a then return x.a < y.a end
    return x.b < y.b
  end)
  local parent, out = {}, {}
  for _, p in ipairs(poles) do parent[p.i] = p.i end
  for _, e in ipairs(edges) do
    local ra, rb = root(parent, e.a), root(parent, e.b)
    if ra ~= rb then
      parent[ra] = rb
      out[#out + 1] = { e.a, e.b }
    end
  end
  return out
end

-- 곡선·반대각선 선로 조각은 4방위 이름이 아니라 16방위 숫자로 방향을 가진다.
function M.direction(d, names)
  if type(d) == "number" then return d end
  return names[d]
end

return M
