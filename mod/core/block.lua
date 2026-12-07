local grid = require("core.grid")
local calc = require("core.calc")
local rails = require("core.rails")
local railpath = require("core.railpath")
local station = require("core.station")

local M = {}

M.SUPPORTED_PLANETS = { nauvis = true, vulcanus = true, fulgora = true, gleba = true }

local function frame(input)
  local c = grid.CONST
  local L = input.pitch - c.B
  local f = { L = L, C = c.C, D = c.D, S = c.S, T = input.cars * input.car_gap, gap = input.car_gap }
  f.fulgora = input.planet == "fulgora"
  f.P = input.belt.speed * 480 * 60
  return f
end

-- 블록 안 좌표를 숫자 하나로 접어 문자열 키를 만들지 않는다 → 생성 비용 대부분이 칸 조회다 (NFR#4).
local function cell(x, y) return (x + 1024) * 4096 + (y + 1024) end

local Layout = {}
Layout.__index = Layout

local function new_layout(input, f)
  return setmetatable({ input = input, f = f, entities = {}, used = {}, tracks = {} }, Layout)
end

function Layout:free(x, y, w, h)
  for i = x, x + w - 1 do
    for j = y, y + h - 1 do
      if self.used[cell(i, j)] then return false end
    end
  end
  return true
end

function Layout:add(name, x, y, w, h, direction, extra)
  local e = { name = name, x = x, y = y, w = w, h = h, direction = direction or "north" }
  for k, v in pairs(extra or {}) do e[k] = v end
  for i = x, x + w - 1 do
    for j = y, y + h - 1 do self.used[cell(i, j)] = true end
  end
  self.entities[#self.entities + 1] = e
  return e
end

function Layout:belt(x, y, direction)
  return self:add(self.input.belt.name, x, y, 1, 1, direction)
end

function Layout:pole(x, y)
  if self:free(x, y, 1, 1) then
    self.poles[#self.poles + 1] = self:add(self.input.pole.name, x, y, 1, 1)
  end
end

function Layout:pole_step()
  local p = self.input.pole
  return math.max(1, math.min(math.floor(2 * p.supply), math.floor(p.wire)))
end

function Layout:connect_column(x, y_from, y_to)
  local step = math.floor(self.input.pole.wire)
  local dir = y_to > y_from and 1 or -1
  local y = y_from
  while math.abs(y_to - y) > step do
    local next_y
    for d = step, 1, -1 do
      if self:free(x, y + dir * d, 1, 1) then next_y = y + dir * d break end
    end
    y = assert(next_y, "no free tile for a connecting pole")
    self:pole(x, y)
  end
  self:pole(x, y_to)
end

function Layout:row_xs(x_from, x_to)
  local step = self:pole_step()
  local xs, x = { x_from }, x_from
  while x < x_to do
    x = math.min(x + step, x_to)
    xs[#xs + 1] = x
  end
  return xs
end

function Layout:pole_row(y, x_from, x_to)
  for _, x in ipairs(self:row_xs(x_from, x_to)) do self:pole(x, y) end
end

function Layout:north_pole_span()
  return self.f.C + 1, self.f.C + self.f.S + self.f.T
end

local MAIN_SIGNAL = rails.MAIN_SIGNAL

local BAND = { band = true }

function Layout:branch(start, headings)
  for _, p in ipairs(railpath.path(start, headings)) do
    self:add(self.input[p.kind], p.x - 1, p.y - 1, 2, 2, p.direction, BAND)
  end
  local _, first = railpath.path(start, { headings[1] })
  return first
end

function Layout:signal(rail_end, heading)
  local c, direction = rails.signal_at(rail_end, heading)
  self:add(self.input.signal, math.floor(c.x), math.floor(c.y), 1, 1, direction, BAND)
end

-- 기관차는 정거장 쪽 끝에 두고 화차만 인서터를 받는다.
-- 설치본 관측: 정거장 선로 끝 레일 옆 정거장에 선 열차는 하역과 적재가 정거장 선로 가운데를 두고 거울 위치다.
local function wagon_spans(f, xs, run, mirrored)
  local spans = {}
  local x0 = xs + run - f.T
  for k = 1, f.T / f.gap - 1 do
    local a = x0 + (k - 1) * f.gap
    if mirrored then a = 2 * xs + run - 1 - (a + 5) end
    spans[#spans + 1] = { a, a + 5 }
  end
  table.sort(spans, function(p, q) return p[1] < q[1] end)
  return spans
end

local IDENTITY = {
  point = function(x, y) return x, y end,
  cell = function(x, y, w, h) return x, y, w, h end,
  dir = function(d) return d end,
  heading = function(h) return h end,
}

local TURN = { east = "north", north = "west", west = "south", south = "east" }

-- 서쪽 정거장 띠는 북쪽 하역 띠를 블록 안 좌표 (x, y) → (y, L − x) 로 돌린 것이다.
local function west_of(L)
  return {
    point = function(x, y) return y, L - x end,
    cell = function(x, y, w, h) return y, L - x - w, h, w end,
    dir = function(d) return TURN[d] end,
    heading = function(h) return (h + 12) % 16 end,
  }
end

function Layout:station(role, item, opts)
  opts = opts or {}
  local f, input = self.f, self.input
  local tf = opts.west and west_of(f.L) or IDENTITY
  local function at(x, y)
    local px, py = tf.point(x, y)
    return { x = px, y = py }
  end
  local function put(name, x, y, w, h, direction, extra)
    local cx, cy, cw, ch = tf.cell(x, y, w, h)
    return self:add(name, cx, cy, cw, ch, tf.dir(direction), extra)
  end
  local function turn(list)
    local out = {}
    for k, h in ipairs(list) do out[k] = tf.heading(h) end
    return out
  end
  local function from(x, y, heading)
    local p = at(x, y)
    p.heading = tf.heading(heading)
    return p
  end
  local xs = f.C + f.S
  local north = role == "unload"
  local track_y = north and 0 or f.L - 2
  local ins_y = north and 2 or f.L - 3
  local belt_y = north and 3 or f.L - 4
  local pole_y = north and 4 or f.L - 5
  local run = math.ceil(f.T / 2) * 2
  for x = xs, xs + run - 1, 2 do
    put(input.rail, x, track_y, 2, 2, "east")
  end
  local outer_y = north and (rails.TRACK_OFFSETS[2] - grid.CONST.B) or (f.L + rails.TRACK_OFFSETS[1])
  local line_y = track_y + 1
  local east = xs + run + f.S
  local west = opts.west or nil
  self.tracks[#self.tracks + 1] = { a = at(xs, line_y), b = at(xs + run, line_y), west = west }
  self.tracks[#self.tracks + 1] = { branch = true, west = west, inner = at(xs, line_y), outer = at(f.C, outer_y) }
  self.tracks[#self.tracks + 1] = {
    branch = true, west = west, inner = at(xs + run, line_y), outer = at(east, outer_y),
  }
  -- 정거장 선로 끝의 출구 신호 자리는 정거장과 겹쳐 놓이지 않는다 → 합쳐지는 첫 조각 끝에 둔다 (설치본 관측).
  if north then
    self:branch(from(f.C, outer_y, 4), turn({ 5, 5, 4 }))
    local merge = self:branch(from(xs + run, line_y, 4), turn({ 3, 3, 4 }))
    self:signal(at(f.C + MAIN_SIGNAL, outer_y), tf.heading(4))
    self:signal(at(xs, line_y), tf.heading(4))
    self:signal(merge, tf.heading(3))
  else
    self:branch({ x = east, y = outer_y, heading = 12 }, { 13, 13, 12 })
    local merge = self:branch({ x = xs, y = line_y, heading = 12 }, { 11, 11, 12 })
    self:signal({ x = east - MAIN_SIGNAL, y = outer_y }, 12)
    self:signal({ x = xs + run, y = line_y }, 12)
    self:signal(merge, 11)
  end
  local tags = { station = station.name(role, item), limit = station.LIMIT }
  local spans
  if north then
    put(input.stop, xs + run - 2, ins_y, 2, 2, "east", { tags = tags })
    spans = wagon_spans(f, xs, run, false)
  else
    self:add(input.stop, xs, belt_y, 2, 2, "west", { tags = tags })
    spans = wagon_spans(f, xs, run, true)
  end
  local first, last = spans[1][1], spans[#spans][2]
  local extra = opts.filter and { filter = opts.filter } or nil
  for _, s in ipairs(spans) do
    for x = s[1], s[2] do
      put(input.inserter, x, ins_y, 1, 1, "north", extra)
    end
  end
  if opts.west then
    return pole_y, first, last, xs + run
  elseif north then
    for x = f.C + 1, last do self:belt(x, belt_y, "west") end
  else
    for x = first, f.L - f.C - 2 do self:belt(x, belt_y, "west") end
  end
  return pole_y, first, last
end

-- 서쪽 정거장 재료는 서쪽 띠 x = 3 열을 북쪽으로 흘러 정거장(x = 2·3) 바로 남쪽 행에서 x = 4 로 비키고, y = C 행에서 재료 간선에 서쪽 옆으로 들어간다.
function Layout:west_unload(item, filter, first_pole_y)
  local f = self.f
  local L, C = f.L, f.C
  local _, first, _, stop_end = self:station("unload", item, { west = true, filter = filter })
  local jog = L - stop_end + 2
  for y = jog + 1, L - first - 1 do self:belt(3, y, "north") end
  self:belt(3, jog, "east")
  for y = C + 1, jog do self:belt(4, y, "north") end
  self:belt(4, C, "east")
  for x = 5, C - 1 do self:belt(x, C, "east") end
  local wire_y = jog + 1
  for _, y in ipairs(self:row_xs(wire_y, L - C - 1)) do self:pole(4, y) end
  self:pole_row(wire_y, 4, C - 1)
  self:connect_column(C - 1, wire_y, first_pole_y)
end

function M.nearest_tile(cands, ex, ey, range2)
  local best, best_d
  for _, c in ipairs(cands) do
    local d = (c[1] + 0.5 - ex) ^ 2 + (c[2] + 0.5 - ey) ^ 2
    if d <= range2 then
      local better = not best or d < best_d
        or (d == best_d and (c[2] < best[2] or (c[2] == best[2] and c[1] < best[1])))
      if better then best, best_d = c, d end
    end
  end
  return best
end

function Layout:rods(rod_rows, rod_x)
  local input, f = self.input, self.f
  local range2 = input.rod.range ^ 2
  local rods = {}
  local function center(e) return e.x + e.w / 2, e.y + e.h / 2 end
  local function covered(e)
    local ex, ey = center(e)
    for _, r in ipairs(rods) do
      local rx, ry = center(r)
      if (ex - rx) ^ 2 + (ey - ry) ^ 2 <= range2 then return true end
    end
    return false
  end
  local targets = {}
  for _, e in ipairs(self.entities) do targets[#targets + 1] = e end
  local cands = {}
  for _, y in ipairs(rod_rows) do
    for x = f.C, f.L - f.C - 1 do
      if self:free(x, y, 1, 1) then cands[#cands + 1] = { x, y } end
    end
  end
  if rod_x then
    for y = f.C, f.L - f.C - 1 do
      if self:free(rod_x, y, 1, 1) then cands[#cands + 1] = { rod_x, y } end
    end
  end
  for _, e in ipairs(targets) do
    if not covered(e) then
      local ex, ey = center(e)
      local best = M.nearest_tile(cands, ex, ey, range2)
      if best then
        rods[#rods + 1] = self:add(input.rod.name, best[1], best[2], 1, 1)
        for i, c in ipairs(cands) do
          if c == best then
            table.remove(cands, i)
            break
          end
        end
      end
    end
  end
end

function M.check_blocked(input, blocks)
  if not input.blocked_tiles or next(input.blocked_tiles) == nil then return nil end
  local blocked = {}
  for k in pairs(input.blocked_tiles) do
    local x, y = k:match("^(-?%d+),(-?%d+)$")
    blocked[cell(tonumber(x), tonumber(y))] = k
  end
  local hit, list = {}, {}
  for _, b in ipairs(blocks) do
    for _, e in ipairs(b.entities) do
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do
          local k = blocked[cell(x, y)]
          if k and not hit[k] then
            hit[k] = true
            list[#list + 1] = k
          end
        end
      end
    end
  end
  if #list == 0 then return nil end
  table.sort(list)
  return { code = "blocked_tiles", tiles = list }
end

local function production_shape(input, f)
  local recipe = input.recipe
  for _, list in ipairs({ recipe.ingredients, recipe.results }) do
    for _, i in ipairs(list) do
      if i.type == "fluid" then return nil, { code = "does_not_fit", reason = "fluid" } end
      if i.spoils then return nil, { code = "does_not_fit", reason = "spoils" } end
    end
  end
  if #recipe.ingredients > 2 then
    return nil, { code = "does_not_fit", reason = "too_many_ingredients" }
  end
  local w = input.machine.w
  local extra = f.fulgora and 1 or 0
  local s = { w = w, unit = 2 * w + 7 + extra, top = f.C + extra, W = f.L - 2 * f.C - 2 }
  s.pairs = math.floor((f.L - 2 * f.C - extra) / s.unit)
  s.per_row = math.floor(s.W / w)
  if s.pairs < 1 or s.per_row < 1 then
    return nil, { code = "does_not_fit", reason = "machine_too_big" }
  end
  return s
end

-- 설치본 2.1.25 측정(한 종류 품목): 회전 속도마다 손 크기별 초당 처리량. 집기는 터보 벨트, 놓기는 벨트 속도마다 쟀다 (D#57, D#58).
local HAND = {
  [0.014] = {
    pick = { 0.93, 1.87, 2.2, 3.2 },
    drop = {
      { 0.03125, { 0.87, 1.73, 2.3, 2.8 } },
      { 0.0625, { 0.87, 1.67, 2.4, 3.07 } },
      { 0.09375, { 0.87, 1.67, 2.5, 3.2 } },
      { 0.125, { 0.87, 1.73, 2.5, 3.2 } },
    },
  },
  [0.04] = {
    pick = { 2.73, 5.47, 6.7, 10, 10, 12, 14, 13.33, 15, 16.67, 15.77, 17.2, 18.63, 17.27, 18.5, 19.73 },
    drop = {
      { 0.03125, { 2.5, 4.8, 5.6, 6, 6.23, 6.43, 6.57, 6.67, 6.73, 6.8, 6.87, 6.87, 6.97, 7, 7.03, 7.07 } },
      { 0.0625, { 2.5, 4.8, 6.4, 7.53, 8.37, 9, 9.57, 10.03, 10.47, 10.77, 11, 11.27, 11.4, 11.7, 11.83, 12.03 } },
      { 0.09375, { 2.5, 4.8, 6.9, 8.33, 9.4, 10.6, 11.33, 12, 12.83, 13.37, 13.77, 14.4, 14.7, 15.03, 15.53, 15.6 } },
      { 0.125, { 2.5, 4.8, 6.9, 8.67, 10, 11.2, 12.37, 13.37, 14.1, 15, 15.77, 16.37, 16.9, 17.5, 18, 18.37 } },
    },
  },
}

local function by_belt(rows, speed)
  local list = rows[1][2]
  for _, row in ipairs(rows) do
    if row[1] <= speed then list = row[2] end
  end
  return list
end

local function by_hand(list, hand) return list[math.min(hand, #list)] end

local function inserter_limit(input, recipe, per_output)
  local t = HAND[input.inserter_rotation]
  if not (t and input.inserter_hand) then return nil end
  local lane = input.belt.speed * 240
  local pick = math.min(by_hand(t.pick, input.inserter_hand), #recipe.ingredients == 1 and 2 * lane or lane)
  local drop_table = by_belt(t.drop, input.belt.speed)
  local drop = input.inserter_belt_stack and math.huge or math.min(by_hand(drop_table, input.inserter_hand), lane)
  local need = 0
  for _, ing in ipairs(recipe.ingredients) do need = need + ing.amount end
  return math.min(drop, pick * per_output / need) * 60
end

local function production_limits(input, f, s, per_machine)
  local recipe = input.recipe
  local prod = calc.productivity(input.machine, input.research_prod)
  local per_output = recipe.results[1].amount * (1 + prod)
  local lane = #recipe.ingredients == 1 and f.P or f.P / 2
  local limit_in = math.huge
  for _, ing in ipairs(recipe.ingredients) do
    limit_in = math.min(limit_in, lane * per_output / ing.amount)
  end
  local machines = s.pairs * 2 * s.per_row
  local per_inserter = inserter_limit(input, recipe, per_output)
  return {
    machine = machines * per_machine,
    output = f.P,
    input = limit_in,
    inserter = per_inserter and machines * per_inserter,
  }
end

local function build_production(input, f, s, machines)
  local lay = new_layout(input, f)
  lay.poles = {}
  local recipe = input.recipe
  local second = recipe.ingredients[2]
  local first_item = recipe.ingredients[1].name
  local north_pole_y = lay:station("unload", first_item, { filter = second and first_item })
  local south_pole_y = lay:station("load", recipe.results[1].name)
  local w = s.w
  local trunk_in, trunk_out = f.C, f.L - f.C - 1
  local used_pairs = math.ceil(machines / (2 * s.per_row))
  local placed = 0
  local first_pole_y, last_pole_y
  for k = 0, used_pairs - 1 do
    local y0 = s.top + k * s.unit
    -- 인서터 방향은 집는 쪽을 가리킨다 (설치본 관측).
    local rows = {
      { machine_y = y0 + 2, out_y = y0 + 1, in_y = y0 + 2 + w, from = "south" },
      { machine_y = y0 + 5 + w, out_y = y0 + 5 + 2 * w, in_y = y0 + 4 + w, from = "north" },
    }
    local material_y = y0 + 3 + w
    if k < used_pairs - 1 then lay:add(input.splitter, trunk_in, material_y - 1, 2, 1, "south") end
    for x = f.C + 1, trunk_out - 1 do
      lay:belt(x, y0, "east")
      if x < trunk_out - 1 then lay:belt(x, material_y, "east") end
      lay:belt(x, y0 + 6 + 2 * w, "east")
    end
    for _, r in ipairs(rows) do
      local row_start = placed
      for i = 0, s.per_row - 1 do
        if placed < machines then
          local x0 = f.C + 1 + i * w
          local mid = x0 + math.floor(w / 2)
          lay:add(input.machine.name, x0, r.machine_y, w, w, "north", { recipe = recipe.name })
          lay:add(input.inserter, mid, r.out_y, 1, 1, r.from)
          lay:add(input.inserter, mid, r.in_y, 1, 1, r.from)
          lay:pole(x0, r.out_y)
          lay:pole(x0, r.in_y)
          placed = placed + 1
        end
      end
      if placed > row_start then
        first_pole_y = first_pole_y or r.out_y
        last_pole_y = math.max(last_pole_y or 0, r.out_y, r.in_y)
      end
    end
  end
  local last_material = s.top + (used_pairs - 1) * s.unit + 3 + w
  lay:belt(trunk_in, 2, "south")
  for y = 3, last_material do
    if lay:free(trunk_in, y, 1, 1) then lay:belt(trunk_in, y, y == last_material and "east" or "south") end
  end
  for y = s.top, f.L - 4 do lay:belt(trunk_out, y, y == f.L - 4 and "west" or "south") end
  local px = f.C + 1
  lay:pole_row(north_pole_y, lay:north_pole_span())
  lay:connect_column(px, north_pole_y, first_pole_y)
  lay:connect_column(px, last_pole_y, south_pole_y)
  lay:pole_row(south_pole_y, px, f.L - f.C - 2)
  -- 하역 인서터는 벨트 한 줄에만 놓는다 → 재료가 1종이어도 서쪽 정거장이 간선 다른 줄을 채운다.
  local west_item = second and second.name or first_item
  lay:west_unload(west_item, second and west_item, first_pole_y)
  if f.fulgora then
    local rows = { 5, f.L - 6 }
    for k = 0, s.pairs do rows[#rows + 1] = f.C + k * s.unit end
    lay:rods(rows, 5)
  end
  return { entities = lay.entities, tracks = lay.tracks }
end

local function production(input, f)
  local s, err = production_shape(input, f)
  if not s then return nil, err end
  local per_machine = calc.machine_rate(input.recipe, input.machine, input.research_prod)
  local limits = production_limits(input, f, s, per_machine)
  local capacity = math.min(limits.machine, limits.output, limits.input, limits.inserter or math.huge)
  local count = math.ceil(input.target / capacity)
  local full = math.ceil(capacity / per_machine)
  local blocks = {}
  local shared
  for i = 1, count do
    if i == count then
      blocks[i] = build_production(input, f, s, math.ceil((input.target - (count - 1) * capacity) / per_machine))
    else
      shared = shared or build_production(input, f, s, full)
      blocks[i] = shared
    end
  end
  return { capacity = capacity, limits = limits, per_machine = per_machine, blocks_needed = count, blocks = blocks }
end

local function drill_reaches(drill, x0, y0, tiles)
  local cx, cy = x0 + drill.w / 2, y0 + drill.w / 2
  for tx = math.floor(cx - drill.radius), math.floor(cx + drill.radius) do
    for ty = math.floor(cy - drill.radius), math.floor(cy + drill.radius) do
      if tiles[cell(tx, ty)] then return true end
    end
  end
  return false
end

local function mining(input, f)
  local drill = input.drill
  local w = drill.w
  local extra = f.fulgora and 1 or 0
  local unit = 2 * w + 2 + extra
  local top = f.C + 1 + extra
  local pairs_n = math.floor((f.L - 2 * f.C - 1 - extra) / unit)
  local per_row = math.floor((f.L - 2 * f.C - 1) / w)
  local tiles = {}
  for _, t in ipairs(input.resource.tiles) do tiles[cell(t.x, t.y)] = true end
  local slots = {}
  for k = 0, pairs_n - 1 do
    local y0 = top + k * unit
    for _, r in ipairs({ { y = y0, dir = "south" }, { y = y0 + w + 1, dir = "north" } }) do
      for i = 0, per_row - 1 do
        local x0 = f.C + i * w
        if drill_reaches(drill, x0, r.y, tiles) then
          slots[#slots + 1] = { x = x0, y = r.y, dir = r.dir, pair = k }
        end
      end
    end
  end
  if #slots == 0 then return nil, { code = "does_not_fit", reason = "no_resource" } end
  local per_machine = drill.speed * (1 + (input.mining_prod or 0)) / input.resource.mining_time * 60
  local limits = { machine = #slots * per_machine, output = f.P }
  local capacity = math.min(limits.machine, limits.output)
  local needed = math.min(#slots, math.ceil(math.min(input.target, capacity) / per_machine))

  local lay = new_layout(input, f)
  lay.poles = {}
  local south_pole_y = lay:station("load", input.resource.name)
  local trunk_out = f.L - f.C - 1
  local last_pair = -1
  for i = 1, needed do
    local s = slots[i]
    lay:add(drill.name, s.x, s.y, w, w, s.dir)
    last_pair = math.max(last_pair, s.pair)
  end
  for k = 0, last_pair do
    local y0 = top + k * unit
    for x = f.C + 1, trunk_out - 1 do lay:belt(x, y0 + w, "east") end
    lay:pole(f.C, y0 + w)
    for i = 0, per_row - 1 do
      lay:pole(f.C + i * w, y0 - 1)
      lay:pole(f.C + i * w, y0 + 2 * w + 1)
    end
  end
  for y = top + w, f.L - 4 do lay:belt(trunk_out, y, y == f.L - 4 and "west" or "south") end
  local last_pole_y = top + last_pair * unit + 2 * w + 1
  lay:connect_column(f.C, last_pole_y, south_pole_y)
  lay:pole_row(south_pole_y, f.C, f.L - f.C - 2)
  if f.fulgora then
    local rows = { f.L - 6 }
    for k = 0, pairs_n do rows[#rows + 1] = f.C + k * unit end
    lay:rods(rows)
  end
  return {
    capacity = capacity,
    limits = limits,
    per_machine = per_machine,
    blocks_needed = math.ceil(input.target / capacity),
    blocks = { { entities = lay.entities, tracks = lay.tracks } },
  }
end

function M.generate(input)
  if not M.SUPPORTED_PLANETS[input.planet or ""] then
    return nil, { code = "unsupported_planet", planet = input.planet }
  end
  local needs = {}
  if input.kind ~= "mining" then needs[#needs + 1] = input.recipe.name end
  needs[#needs + 1] = input.rail
  needs[#needs + 1] = input.stop
  needs[#needs + 1] = input.signal
  if input.planet == "fulgora" and input.rod then needs[#needs + 1] = input.rod.name end
  for _, name in ipairs(needs) do
    if not input.enabled[name] then return nil, { code = "locked", tech = input.unlocked_by[name] } end
  end
  local f = frame(input)
  local plan, err
  if input.kind == "mining" then
    plan, err = mining(input, f)
  else
    plan, err = production(input, f)
  end
  if not plan then return nil, err end
  local blocked = M.check_blocked(input, plan.blocks)
  if blocked then return nil, blocked end
  return plan
end

return M
