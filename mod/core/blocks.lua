local grid = require("core.grid")

local M = {}

local function premultiplied(c, a)
  return { r = c.r * a, g = c.g * a, b = c.b * a, a = a }
end

local BASE = {
  planned = { r = 1, g = 0.85, b = 0 },
  building = { r = 0.2, g = 0.5, b = 1 },
  done = { r = 0.2, g = 0.85, b = 0.3 },
}

M.COLORS = {}
for state, c in pairs(BASE) do
  M.COLORS[state] = { ["game"] = { r = c.r, g = c.g, b = c.b, a = 1 }, chart = premultiplied(c, 0.4) }
end

function M.get(map, bx, by)
  return map[bx] and map[bx][by]
end

function M.put(map, bx, by, entry)
  map[bx] = map[bx] or {}
  map[bx][by] = entry
end

local function sorted_free(map, list)
  local out = {}
  for _, b in ipairs(list) do
    if not M.get(map, b.bx, b.by) then out[#out + 1] = { bx = b.bx, by = b.by } end
  end
  table.sort(out, function(a, b)
    if a.by ~= b.by then return a.by < b.by end
    return a.bx < b.bx
  end)
  return out
end

function M.pick_production(map, list, needed, fits)
  local free = sorted_free(map, list)
  local out, skipped = {}, 0
  for _, b in ipairs(free) do
    if #out == needed then break end
    if not fits or fits(b, #out + 1) then out[#out + 1] = b else skipped = skipped + 1 end
  end
  if #out == needed then return out, skipped end
  if skipped == 0 then return nil, { code = "not_enough_blocks", needed = needed, candidates = #free } end
  return nil, { code = "not_enough_clear_blocks", needed = needed, candidates = #free, skipped = skipped }
end

local BLOCK_ERRORS = { no_resource = true, blocked_tiles = true }

function M.pick_mining(map, list, target, generate)
  local out, total, skipped = {}, 0, 0
  for _, b in ipairs(sorted_free(map, list)) do
    local plan, err = generate(b, target and target - total)
    if not plan and not BLOCK_ERRORS[err.code == "does_not_fit" and err.reason or err.code] then return nil, err end
    if plan then
      out[#out + 1] = { bx = b.bx, by = b.by, plan = plan }
      total = total + plan.capacity
      if target and total >= target then return out, skipped end
    else
      skipped = skipped + 1
    end
  end
  if not target then
    if #out > 0 then return out, skipped end
    return nil, { code = "no_mining_capacity", skipped = skipped }
  end
  return nil, { code = "not_enough_capacity", target = target, total = total, skipped = skipped }
end

function M.mining_targets(picked)
  local out = {}
  for k, p in ipairs(picked) do
    out[k] = { bx = p.bx, by = p.by, entities = p.plan.blocks[1].entities, capacity = p.plan.capacity }
  end
  return out
end

function M.target_request(request, target)
  return target.capacity and M.entry_request(request, target.capacity) or request
end

function M.entry_request(request, capacity)
  if request.target then return request end
  local out = {}
  for k, v in pairs(request) do out[k] = v end
  out.target = capacity
  return out
end

local function level_of(base)
  if base.kind == "power" then return { pole = base.power_pole.name } end
  if base.kind == "nuclear" then return { pole = base.pole.name } end
  if base.kind == "depot" then return {} end
  local machine = base.kind == "mining" and base.drill or base.machine
  return { machine = machine.name, belt = base.belt.name, inserter = base.inserter, pole = base.pole.name }
end

-- 레시피를 주면 다른 레시피를 정한 기계(2단 블록의 중간재 기계)를 세지 않는다 (D#128).
function M.machine_count(entities, name, recipe)
  local n = 0
  for _, e in ipairs(entities) do
    if e.name == name and not (recipe and e.recipe and e.recipe ~= recipe) then n = n + 1 end
  end
  return n
end

-- 레시피를 단 건물은 그 레시피로, 레시피 없는 기계 역할 건물(용광로)은 블록 레시피로 센다.
function M.recipe_machines(entities, name, recipe)
  local out = {}
  for _, e in ipairs(entities) do
    local r = e.recipe or (e.name == name and recipe)
    if r then out[r] = (out[r] or 0) + 1 end
  end
  return out
end

function M.new_entry(base, request, force, origin, entities)
  local level = level_of(base)
  if base.splitter and M.machine_count(entities, base.splitter) > 0 then level.splitter = base.splitter end
  if base.underground and M.machine_count(entities, base.underground.name) > 0 then
    level.underground = base.underground.name
  end
  return {
    kind = base.kind, request = request, state = "planned", force = force, origin = origin,
    entities = entities, total = #entities, built = 0,
    machines = M.machine_count(entities, level.machine, request.recipe),
    recipe_machines = base.kind == "production" and M.recipe_machines(entities, level.machine, request.recipe) or nil,
    level = level,
  }
end

local KEEP = 20

function M.load_stops(entities)
  local out = {}
  for _, e in ipairs(entities) do
    if e.tags and e.tags.unload then
      out[#out + 1] = { name = e.name, position = { x = e.x + e.w / 2, y = e.y + e.h / 2 }, unload = e.tags.unload }
    end
  end
  return out
end

function M.remember(plans, force, id, record)
  local p = plans[force] or { order = {}, by_id = {} }
  plans[force] = p
  p.by_id[id] = record
  p.order[#p.order + 1] = id
  while #p.order > KEEP do
    p.by_id[table.remove(p.order, 1)] = nil
  end
end

local function same_grid(a, b)
  return a.pitch == b.pitch and a.origin.x == b.origin.x and a.origin.y == b.origin.y
end

local function deep_copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = deep_copy(x) end
  return out
end

local NOT_REGISTERED = { code = "block_not_registered" }

-- 표지 건물의 실제 위치에서 칸을 구한다 → 스냅 해석에 기대지 않는다 (D#121).
function M.claim(map, plans, cfg, ev)
  local tags = ev.tags
  if not (tags and tags.afl_plan) then return nil end
  local p = plans[ev.force]
  local rec = p and p.by_id[tags.afl_plan]
  local item = rec and rec.lists[tags.afl_list]
  -- 표지 목록·표지 번호가 없는 것은 표지가 첫 건물 하나이던 때의 틀·청사진이다 (D#192).
  local marker = item and (item.markers or { item.marker })[tags.afl_mark or 1]
  if not (cfg and marker and item.check == tags.afl_check and same_grid(rec.grid, cfg))
    or (ev.direction or 0) ~= (marker.direction or 0) then
    return { notice = NOT_REGISTERED }
  end
  local ox, oy = ev.position.x - marker.x, ev.position.y - marker.y
  local B = grid.CONST.B
  local bx, by = (ox - B - cfg.origin.x) / cfg.pitch, (oy - B - cfg.origin.y) / cfg.pitch
  if bx ~= math.floor(bx) or by ~= math.floor(by) then return { notice = NOT_REGISTERED } end
  local old = M.get(map, bx, by)
  if old then
    if old.plan_id == tags.afl_plan and old.plan_list == tags.afl_list then return nil end
    return { notice = { code = "block_occupied" } }
  end
  local entry = deep_copy(item.template)
  entry.origin, entry.plan_id, entry.plan_list = { x = ox, y = oy }, tags.afl_plan, tags.afl_list
  entry.force, entry.pending = ev.force, true
  M.put(map, bx, by, entry)
  return { bx = bx, by = by }
end

-- 한 번 놓기의 표지 유령은 같은 틱에 온다 → 틱이 지난 뒤 놓기마다 안내를 하나로 모은다 (D#193).
function M.note_claim(notes, player, tick, r)
  local n
  for _, x in ipairs(notes) do
    if x.player == player and x.tick == tick then n = x end
  end
  if not n then
    n = { player = player, tick = tick }
    notes[#notes + 1] = n
  end
  if r and r.tiles then
    n.tiles = n.tiles or {}
    for _, k in ipairs(r.tiles) do n.tiles[k] = true end
  end
  if not (r and r.notice) then
    n.settled = true
  elseif not n.notice or r.notice.code == "block_occupied" then
    n.notice = r.notice
  end
end

function M.flush_claims(notes, tick)
  local out, keep = {}, {}
  for _, n in ipairs(notes) do
    if n.tick >= tick then
      keep[#keep + 1] = n
    else
      if n.tiles then
        local tiles = {}
        for k in pairs(n.tiles) do tiles[#tiles + 1] = k end
        table.sort(tiles)
        out[#out + 1] = { player = n.player, notice = { code = "blocked_tiles", tiles = tiles } }
      end
      if not n.settled and n.notice then out[#out + 1] = { player = n.player, notice = n.notice } end
    end
  end
  for i = #notes, 1, -1 do notes[i] = nil end
  for i, n in ipairs(keep) do notes[i] = n end
  return out
end

function M.reserve(map, targets, entry_of)
  for i, b in ipairs(targets) do M.put(map, b.bx, b.by, entry_of(b, i)) end
end

function M.clear(map, list, busy)
  local hit = {}
  for _, b in ipairs(list) do
    if M.get(map, b.bx, b.by) then
      if busy(b) then return nil, { code = "job_running" } end
      hit[#hit + 1] = { bx = b.bx, by = b.by }
    end
  end
  if #hit == 0 then return nil, { code = "nothing_to_clear" } end
  for _, b in ipairs(hit) do map[b.bx][b.by] = nil end
  return hit
end

local function cell(x, y) return (x + 1048576) * 2097152 + (y + 1048576) end

-- 중심 좌표의 두 배는 정수다 → 칸 색인 키로 쓴다.
local function index_of(entities)
  local index = {}
  for _, e in ipairs(entities) do index[cell(2 * e.x + e.w, 2 * e.y + e.h)] = e.name end
  return index
end

-- 계획 목록에서 다시 만들 수 있으므로 storage 에 두지 않는다 → 세이브에 블록마다 색인이 쌓이지 않는다.
local indexes = setmetatable({}, { __mode = "k" })

local function planned_at(map, bx, by, ev)
  local entry = M.get(map, bx, by)
  if not entry or ev.force ~= entry.force then return nil end
  local index = indexes[entry.entities]
  if not index then
    index = index_of(entry.entities)
    indexes[entry.entities] = index
  end
  local o = entry.origin
  local planned = index[cell(2 * (ev.position.x - o.x), 2 * (ev.position.y - o.y))]
  if planned then return entry, planned end
end

function M.drop_index(all)
  for _, map in pairs(all) do
    for _, column in pairs(map) do
      for _, entry in pairs(column) do entry.index = nil end
    end
  end
end

-- 블록 칸 윗변의 가로 띠에는 그 블록의 하역 분기와 북쪽 이웃의 적재 분기가 함께 놓인다.
local function in_band(cfg, by, y)
  return y - cfg.origin.y - by * cfg.pitch < grid.CONST.B
end

-- 블록 칸 왼변의 세로 띠에는 그 블록의 서쪽 분기와 서쪽 이웃의 동쪽 분기가 함께 놓인다.
local function in_vband(cfg, bx, x)
  return x - cfg.origin.x - bx * cfg.pitch < grid.CONST.B
end

local function recount_entry(entry, bx, by, counted)
  entry.pending = nil
  local state
  state, entry.built = grid.block_state(entry.entities, entry.origin, counted)
  if state == entry.state then return nil end
  entry.state = state
  return { bx = bx, by = by, state = state }
end

function M.refresh(map, cfg, ev, is_built, ctx)
  if ev.type == "entity-ghost" then return nil end
  local bx, by = grid.block_of(cfg, ev.position.x, ev.position.y)
  local entry, planned = planned_at(map, bx, by, ev)
  if not entry and in_band(cfg, by, ev.position.y) then
    entry, planned = planned_at(map, bx, by - 1, ev)
    if entry then by = by - 1 end
  end
  if not entry and in_vband(cfg, bx, ev.position.x) then
    entry, planned = planned_at(map, bx - 1, by, ev)
    if entry then bx = bx - 1 end
  end
  if not entry then return nil end
  if planned == ev.name then
    local raw = entry.built + (ev.removed and -1 or 1)
    local built = math.max(0, math.min(entry.total, raw))
    entry.built = built
    local trigger = raw ~= built or built == entry.total - 1 or grid.state_of(entry.total, built) ~= entry.state
    if not trigger then return nil end
  end
  local function counted(name, pos)
    if ev.removed and name == ev.name and pos.x == ev.position.x and pos.y == ev.position.y then return false end
    return is_built(name, pos)
  end
  if ctx and ctx.rq.tick == ctx.tick then
    if not entry.pending then
      entry.pending = true
      ctx.rq.items[#ctx.rq.items + 1] = { surface = ctx.surface, bx = bx, by = by }
    end
    return nil
  end
  if ctx then ctx.rq.tick = ctx.tick end
  return recount_entry(entry, bx, by, counted)
end

function M.new_queue() return { items = {} } end

function M.recount(map, bx, by, is_built)
  local entry = M.get(map, bx, by)
  if not (entry and entry.pending) then return false end
  return true, recount_entry(entry, bx, by, is_built)
end

function M.drain(rq, tick, recount)
  if rq.tick == tick then return end
  while #rq.items > 0 do
    local item = table.remove(rq.items, 1)
    if recount(item) then
      rq.tick = tick
      return
    end
  end
end

function M.marks(map, cfg)
  local out = {}
  local L = cfg.pitch - grid.CONST.B
  for bx, column in pairs(map) do
    for by, entry in pairs(column) do
      local colors = M.COLORS[entry.state]
      if colors then
        local o = grid.interior_origin(cfg, bx, by)
        local rb = { x = o.x + L, y = o.y + L }
        out[#out + 1] = { bx = bx, by = by, state = entry.state, mode = "game", filled = false,
          color = colors.game, left_top = o, right_bottom = rb }
        out[#out + 1] = { bx = bx, by = by, state = entry.state, mode = "chart", filled = true,
          color = colors.chart, left_top = o, right_bottom = rb }
      end
    end
  end
  return out
end

function M.summary(map, force)
  local kinds = {}
  for _, column in pairs(map or {}) do
    for _, e in pairs(column) do
      if e.force == force then
        kinds[e.kind] = kinds[e.kind] or {}
        kinds[e.kind][e.state] = (kinds[e.kind][e.state] or 0) + 1
      end
    end
  end
  return kinds
end

return M
