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
      recipe = e.recipe, filter = e.filter, type = e.type, modules = e.modules,
      split_filter = e.split_filter, output_priority = e.output_priority,
    }
  end
  return out
end

function M.ghost(e, origin)
  return {
    name = e.name, position = { x = e.x + e.w / 2 + origin.x, y = e.y + e.h / 2 + origin.y },
    direction = e.direction, tags = e.tags, recipe = e.recipe, filter = e.filter, type = e.type, modules = e.modules,
    split_filter = e.split_filter, output_priority = e.output_priority,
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

local function landing_key(name, x, y) return name .. "|" .. x .. "," .. y end

-- 게임이 청사진을 맞추는 점은 실제 건물 영역으로 정해져 계획 크기로 센 점과 다를 수 있다 (D#235).
-- 놓인 유령이 모두 계획 자리에서 같은 거리만큼 떨어져 있을 때만 그 거리를 돌려준다.
-- 방향은 보지 않는다 → 게임이 대칭 건물의 방향을 바꿔 돌려줘도 제자리에 놓인 청사진을 지우지 않는다.
function M.landing_shift(items, landed)
  local planned, by_name = {}, {}
  for _, it in ipairs(items) do
    planned[landing_key(it.name, it.position.x, it.position.y)] = true
    by_name[it.name] = by_name[it.name] or {}
    table.insert(by_name[it.name], it.position)
  end
  local function fits(dx, dy)
    for _, g in ipairs(landed) do
      if not planned[landing_key(g.name, g.position.x - dx, g.position.y - dy)] then return false end
    end
    return true
  end
  if fits(0, 0) then return { x = 0, y = 0 } end
  local first = landed[1]
  for _, p in ipairs(by_name[first.name] or {}) do
    local dx, dy = first.position.x - p.x, first.position.y - p.y
    if fits(dx, dy) then return { x = dx, y = dy } end
  end
  return nil
end

-- 다시 놓는 것은 한 번뿐이다 → 다시 놓아도 어긋나면 계획과 다른 자리에 건물을 남기지 않게 지운다.
function M.landing_next(items, landed, origin, retried)
  local shift = M.landing_shift(items, landed)
  if shift and shift.x == 0 and shift.y == 0 then return { keep = true } end
  if shift and not retried then return { retry = { x = origin.x - shift.x, y = origin.y - shift.y } } end
  return { drop = true }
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

-- 계획 번호는 저장 파일마다 1부터다 → 다른 저장 파일의 청사진과 번호가 겹쳐도 틀과 다른 쪽을 가려낸다 (D#121).
function M.check(entities)
  local recipe = ""
  for _, e in ipairs(entities) do
    if e.recipe then
      recipe = e.recipe
      break
    end
  end
  return #entities .. ":" .. recipe
end

local function marker_candidate(name)
  return name:sub(-#"transport-belt") == "transport-belt" or name:sub(-#"inserter") == "inserter"
end

-- 표지 자리 하나가 막혀도 다른 표지로 등록되도록 서로 먼 네 귀퉁이에도 둔다 (D#192).
-- 귀퉁이 표지는 돌리면 유령 방향이 바뀌는 벨트·인서터만 고른다 → 돌려 놓은 청사진을 표지 방향으로 가려낸다.
function M.marker_indexes(entities)
  if not entities[1] then return {} end
  local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
  for _, e in ipairs(entities) do
    local c = center(e)
    x1, y1, x2, y2 = math.min(x1, c.x), math.min(y1, c.y), math.max(x2, c.x), math.max(y2, c.y)
  end
  local out, seen = { 1 }, { [1] = true }
  for _, corner in ipairs({ { x1, y1 }, { x2, y1 }, { x1, y2 }, { x2, y2 } }) do
    local best, best_d
    for i, e in ipairs(entities) do
      if marker_candidate(e.name) then
        local c = center(e)
        local d = (c.x - corner[1]) ^ 2 + (c.y - corner[2]) ^ 2
        if not best_d or d < best_d then best, best_d = i, d end
      end
    end
    if best and not seen[best] then
      seen[best] = true
      out[#out + 1] = best
    end
  end
  return out
end

function M.markers(entities, names)
  local out = {}
  for k, i in ipairs(M.marker_indexes(entities)) do
    local e = entities[i]
    local c = center(e)
    out[k] = { x = c.x, y = c.y, direction = M.direction(e.direction, names) or 0 }
  end
  return out
end

function M.marker_tags(tags)
  if not (tags and tags.afl_plan) then return nil end
  return { afl_plan = tags.afl_plan, afl_list = tags.afl_list, afl_check = tags.afl_check, afl_mark = tags.afl_mark }
end

-- 격자가 있으면 블록 칸 좌상단 기준 좌표와 절대 스냅을 준다 → 놓을 때 커서가 있는 블록 칸에 붙는다 (D#120).
-- 계획 번호가 있으면 쪽 목록마다 표지 건물에 표지 태그를 단다 → 놓인 청사진을 블록으로 등록한다 (D#121).
function M.cursor_result(plan, kind, cfg, id)
  if kind == "mining" then return nil, { code = "no_cursor_for_mining" } end
  local shift = cfg and grid.CONST.B or nil
  local snap = cfg and { size = cfg.pitch, offset = { x = cfg.origin.x % cfg.pitch, y = cfg.origin.y % cfg.pitch } }
  local made, count = {}, 0
  local function list_of(entities)
    if not made[entities] then
      local out = M.blueprint_entities(entities, shift)
      count = count + 1
      if id then
        local check = M.check(entities)
        for mark, i in ipairs(M.marker_indexes(entities)) do
          local tags = { afl_plan = id, afl_list = count, afl_check = check, afl_mark = mark }
          for k, v in pairs(out[i].tags or {}) do tags[k] = v end
          out[i].tags = tags
        end
      end
      made[entities] = { entities = out, list = count }
    end
    return made[entities]
  end
  if #plan.blocks == 1 then
    return { type = "blueprint", entities = list_of(plan.blocks[1].entities).entities, snap = snap }
  end
  local pages = {}
  for i, b in ipairs(plan.blocks) do
    local m = list_of(b.entities)
    pages[i] = { entities = m.entities, list = m.list }
  end
  return { type = "blueprint-book", pages = pages, snap = snap }
end

local EMPTY = {}

local function root(parent, i)
  while parent[i] ~= i do i = parent[i] end
  return i
end

-- 게임은 같은 청사진 안 전주끼리는 지을 때 전선으로 잇지 않는다 (설치본 관측) → 청사진에 전선을 넣는다.
-- 칸 크기가 가장 긴 연결 거리 이상이면 이을 수 있는 쌍은 이웃 칸 안에 있다 → 모든 쌍을 비교한 것과 간선이 같다.
function M.pole_wires(list, reach)
  local poles, known, size = {}, {}, 1
  for i, e in ipairs(list) do
    local r = known[e.name]
    if r == nil then
      r = reach(e.name) or false
      known[e.name] = r
    end
    if r then
      poles[#poles + 1] = { i = i, p = e.position, r = r }
      if r > size then size = r end
    end
  end
  local cells = {}
  for _, P in ipairs(poles) do
    P.cx, P.cy = math.floor(P.p.x / size), math.floor(P.p.y / size)
    local col = cells[P.cx] or {}
    cells[P.cx] = col
    local cell = col[P.cy] or {}
    col[P.cy] = cell
    cell[#cell + 1] = P
  end
  local edges = {}
  for _, A in ipairs(poles) do
    for cx = A.cx - 1, A.cx + 1 do
      local col = cells[cx]
      if col then
        for cy = A.cy - 1, A.cy + 1 do
          for _, B in ipairs(col[cy] or EMPTY) do
            if B.i > A.i then
              local dx, dy = A.p.x - B.p.x, A.p.y - B.p.y
              local d2, r = dx * dx + dy * dy, math.min(A.r, B.r)
              if d2 <= r * r then edges[#edges + 1] = { d2 = d2, a = A.i, b = B.i } end
            end
          end
        end
      end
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
