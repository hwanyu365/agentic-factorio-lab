local grid = require("core.grid")
local calc = require("core.calc")
local rails = require("core.rails")
local railpath = require("core.railpath")
local station = require("core.station")
local power = require("core.power")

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

function Layout:connect_row(y, x_from, x_to)
  local step = math.floor(self.input.pole.wire)
  local dir = x_to > x_from and 1 or -1
  local x = x_from
  while math.abs(x_to - x) > step do
    local next_x
    for d = step, 1, -1 do
      if self:free(x + dir * d, y, 1, 1) then next_x = x + dir * d break end
    end
    x = assert(next_x, "no free tile for a connecting pole")
    self:pole(x, y)
  end
  self:pole(x_to, y)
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

-- 설치본 관측: 유체 화차 한 면의 펌프 자리는 화차 칸 인서터 칸 시작 기준 −1·+2·+4 다.
local PUMP_AT = { -1, 2, 4 }

-- 차량 수가 짝수면 열차가 정거장 선로를 꽉 채워 첫 화차의 −1 자리가 선로 밖 진입 신호 칸이다 → 그 자리는 펌프를 두지 않는다.
local function pump_inside(x, xs, run) return x >= xs and x <= xs + run - 1 end

local function station_pumps(f)
  local run, n = math.ceil(f.T / 2) * 2, 0
  for _, s in ipairs(wagon_spans(f, 0, run, false)) do
    for _, dx in ipairs(PUMP_AT) do
      if pump_inside(s[1] + dx, 0, run) then n = n + 1 end
    end
  end
  return n
end

function Layout:station(role, item, opts)
  opts = opts or {}
  local f, input = self.f, self.input
  local tf = (opts.west or opts.east) and west_of(f.L) or IDENTITY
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
  local c0 = f.C + (opts.shift or 0)
  local xs = c0 + f.S
  local north = (role == "unload" or opts.north) and not opts.east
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
  local east_band = opts.east or nil
  self.tracks[#self.tracks + 1] = { a = at(xs, line_y), b = at(xs + run, line_y), west = west, east = east_band }
  self.tracks[#self.tracks + 1] = {
    branch = true, west = west, east = east_band, inner = at(xs, line_y), outer = at(c0, outer_y),
  }
  self.tracks[#self.tracks + 1] = {
    branch = true, west = west, east = east_band, inner = at(xs + run, line_y), outer = at(east, outer_y),
  }
  -- 정거장 선로 끝의 출구 신호 자리는 정거장과 겹쳐 놓이지 않는다 → 합쳐지는 첫 조각 끝에 둔다 (설치본 관측).
  if north then
    self:branch(from(c0, outer_y, 4), turn({ 5, 5, 4 }))
    local merge = self:branch(from(xs + run, line_y, 4), turn({ 3, 3, 4 }))
    self:signal(at(c0 + MAIN_SIGNAL, outer_y), tf.heading(4))
    self:signal(at(xs, line_y), tf.heading(4))
    self:signal(merge, tf.heading(3))
  else
    self:branch(from(east, outer_y, 12), turn({ 13, 13, 12 }))
    local merge = self:branch(from(xs, line_y, 12), turn({ 11, 11, 12 }))
    self:signal(at(east - MAIN_SIGNAL, outer_y), tf.heading(12))
    self:signal(at(xs + run, line_y), tf.heading(12))
    self:signal(merge, tf.heading(11))
  end
  local tags = { station = opts.name or station.name(role, item, opts.kind), limit = station.LIMIT }
  if role == "load" and item and not opts.name then tags.unload = station.name("unload", item, opts.kind) end
  local spans
  if north then
    put(input.stop, xs + run - 2, ins_y, 2, 2, "east", { tags = tags })
    spans = wagon_spans(f, xs, run, false)
  else
    put(input.stop, xs, belt_y, 2, 2, "west", { tags = tags })
    spans = wagon_spans(f, xs, run, true)
  end
  if opts.bare then return xs, run end
  local first, last = spans[1][1], spans[#spans][2]
  if opts.pumps then
    local bottom, left = 0, math.huge
    for _, s in ipairs(spans) do
      for _, dx in ipairs(PUMP_AT) do
        -- 남쪽 띠 열차는 북쪽 띠의 거울 위치에 선다 → 펌프 자리도 화차 칸 안에서 거울이다.
        local x = north and s[1] + dx or s[2] - dx
        if pump_inside(x, xs, run) then
          local e = put(input.pump.name, x, math.min(ins_y, belt_y), 1, 2,
            (opts.east or (north and role == "load")) and "north" or "south")
          bottom, left = math.max(bottom, e.y), math.min(left, e.x)
        end
      end
    end
    if north then return bottom, left end
    return pole_y - 1, left
  end
  local extra = opts.filter and { filter = opts.filter } or nil
  for _, s in ipairs(spans) do
    for x = s[1], s[2] do
      local pick = (north and role == "load") or (opts.east and role ~= "load")
      put(input.inserter, x, ins_y, 1, 1, pick and "south" or "north", extra)
    end
  end
  if opts.west or opts.east then
    return pole_y, first, last, xs + run
  elseif north and role == "load" then
    return pole_y, first, last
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

-- 펌프 출력은 x = 4 열에서 모아 y = C 행으로 기계 영역 쪽 x = C − 2 열까지 보낸다 → 행마다 x = C − 1 지하 배관이 받는다.
function Layout:west_fluid(fluid, last_in_y)
  local C, input = self.f.C, self.input
  local bottom = self:station("unload", fluid, { west = true, pumps = true, kind = "fluid" })
  for y = C, bottom do self:add(input.pipe, 4, y, 1, 1) end
  for x = 5, C - 2 do self:add(input.pipe, x, C, 1, 1) end
  for y = C + 1, last_in_y do self:add(input.pipe, C - 2, y, 1, 1) end
  for _, y in ipairs(self:row_xs(C + 1, bottom)) do self:pole(5, y) end
  self:pole_row(C + 1, 5, C - 3)
  self:pole(C - 1, C + 1)
end

-- 동쪽 정거장 셋째 재료는 x = L − 4 열을 북쪽으로 흘러 y = C 행에서 서쪽으로 꺾이고, 동쪽 띠 둘째 간선 첫 칸에 동쪽 옆에서 들어간다.
function Layout:east_unload(item, trunk_x, first_pole_y, first_row_last, fourth, top)
  local f = self.f
  local L, C = f.L, f.C
  local shift = fourth and 2 * f.S + math.ceil(f.T / 2) * 2 or 0
  local _, first = self:station("unload", item, { east = true, filter = item, shift = shift })
  local bottom = L - first - 1
  for y = C + 1, bottom do self:belt(L - 4, y, "north") end
  for x = trunk_x + 1, L - 4 do self:belt(x, C, "west") end
  if fourth then bottom = self:east_fourth(fourth, trunk_x, top + 2) end
  for _, y in ipairs(self:row_xs(C + 1, bottom)) do
    if self:free(L - 5, y, 1, 1) then
      self:pole(L - 5, y)
    else
      self:pole(L - 5, y - 1)
      self:pole(L - 5, y + 1)
    end
  end
  self:pole(first_row_last, first_pole_y)
  self:connect_row(first_pole_y, first_row_last, L - 5)
end

-- 둘째 결과는 결과 간선 끝 분배기 동쪽 출력에서 x = L − 5 열로 정거장 옆을 올라 적재 인서터 행 바로 남쪽에서 x = L − 4 열로 들어간다 (D#231).
function Layout:east_load(item, trunk_x, first_pole_y, first_row_last)
  local f = self.f
  local L, C = f.L, f.C
  local _, first, last = self:station("load", item, { east = true })
  local top, bottom = L - last - 1, L - first - 1
  for x = trunk_x + 1, L - 6 do self:belt(x, L - 6, "east") end
  for y = bottom + 2, L - 6 do self:belt(L - 5, y, "north") end
  self:belt(L - 5, bottom + 1, "east")
  for y = top, bottom + 1 do self:belt(L - 4, y, "north") end
  for _, y in ipairs(self:row_xs(C + 1, bottom)) do self:pole(L - 5, y) end
  self:pole(first_row_last, first_pole_y)
  self:connect_row(first_pole_y, first_row_last, L - 5)
end

-- 넷째 재료는 셋째 재료 하역 열(x = L − 4)을 피해 x = L − 8 열로 올라가 간선 밑 지하 벨트를 지나 간선 첫 칸에 서쪽 옆에서 들어간다 (D#118).
-- 지나는 행은 첫 전주 행(s.top + 1) 한 행 아래다 → 기계 영역 망을 동쪽 띠 전주에 잇는 행을 막지 않는다.
function Layout:east_fourth(item, trunk_x, row)
  local f = self.f
  local L, C = f.L, f.C
  local _, first, last = self:station("unload", item, { east = true, filter = item })
  local bottom, jog = L - first - 1, L - last - 2
  for y = jog + 1, bottom do self:belt(L - 4, y, "north") end
  self:belt(L - 4, jog, "west")
  for x = L - 7, L - 5 do self:belt(x, jog, "west") end
  self:belt(L - 8, jog, "north")
  for y = row + 1, jog - 1 do self:belt(L - 8, y, "north") end
  self:belt(L - 8, row, "west")
  for x = trunk_x + 2, L - 9 do self:belt(x, row, "west") end
  local ug = self.input.underground.name
  self:add(ug, trunk_x + 1, row, 1, 1, "west", { type = "input" })
  self:add(ug, trunk_x - 1, row, 1, 1, "west", { type = "output" })
  for y = C + 1, row do self:belt(trunk_x - 2, y, "north") end
  self:belt(trunk_x - 2, C, "east")
  self:belt(trunk_x - 1, C, "east")
  return bottom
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

function Layout:rods(rod_rows, rod_cols)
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
  for _, rod_x in ipairs(rod_cols or {}) do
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

local function has_corners(list, y, dir)
  for _, x in ipairs({ -1, 1 }) do
    local hit = false
    for _, c in ipairs(list or {}) do
      if c.x == x and c.y == y and c.dir == dir then hit = true end
    end
    if not hit then return false end
  end
  return true
end

function M.fluid_corners(machine)
  return machine.w == 3 and has_corners(machine.fluid_inputs, -1, 0)
end

function M.fluid_out_corners(machine)
  return M.fluid_corners(machine) and has_corners(machine.fluid_outputs, 1, 8)
end

local function one_side(w, list, others)
  list = list or {}
  if #list == 0 or w % 2 == 0 then return false end
  local edge = list[1].y
  if math.abs(edge) ~= (w - 1) / 2 then return false end
  local dir = edge > 0 and 8 or 0
  for _, c in ipairs(list) do
    if c.y ~= edge or c.dir ~= dir or math.abs(c.x) > (w - 1) / 2 - 1 then return false end
  end
  for _, c in ipairs(others or {}) do
    if c.y == edge or math.abs(c.x) == (w - 1) / 2 then return false end
  end
  return true
end

function M.fluid_side(machine)
  return one_side(machine.w, machine.fluid_inputs, machine.fluid_outputs)
end

function M.fluid_side_three(machine)
  return M.fluid_side(machine) and machine.w == 3
end

function M.fluid_side_feed(machine)
  if not M.fluid_side(machine) or machine.w ~= 5 then return false end
  local left, right = false, false
  for _, c in ipairs(machine.fluid_inputs) do
    if c.x == -1 then left = true end
    if c.x == 1 then right = true end
  end
  return left and right
end

function M.fluid_side_feed_out(machine)
  local ins, outs = machine.fluid_inputs or {}, machine.fluid_outputs or {}
  if machine.w ~= 5 or #outs == 0 or not one_side(5, ins) then return false end
  local edge = ins[1].y
  local left, right = false, false
  for _, c in ipairs(ins) do
    if c.x == -1 then left = true end
    if c.x == 1 then right = true end
  end
  for _, c in ipairs(outs) do
    if c.y ~= -edge or c.dir ~= (edge > 0 and 0 or 8) then return false end
  end
  return left and right
end

function M.fluid_side_out(machine)
  return one_side(machine.w, machine.fluid_outputs, machine.fluid_inputs)
end

local REFINERY_IN = { { -1, 2, 8 }, { 1, 2, 8 } }
local REFINERY_OUT = { { -2, -2, 0 }, { 0, -2, 0 }, { 2, -2, 0 } }

local function same_ports(list, want)
  list = list or {}
  if #list ~= #want then return false end
  for i, c in ipairs(list) do
    if c.x ~= want[i][1] or c.y ~= want[i][2] or c.dir ~= want[i][3] then return false end
  end
  return true
end

function M.refinery_machine(machine)
  return machine.w == 5 and same_ports(machine.fluid_inputs, REFINERY_IN)
    and same_ports(machine.fluid_outputs, REFINERY_OUT)
end

-- 상자 번호가 목록 순서와 다르면 유체가 어느 연결 칸으로 드나드는지 목록으로 알 수 없다.
local function fluids_in_order(list, n)
  if #list ~= n then return false end
  for k, it in ipairs(list) do
    if it.type ~= "fluid" or (it.box and it.box ~= k) then return false end
  end
  return true
end

function M.crack_shape(r)
  return fluids_in_order(r.ingredients, 2) and fluids_in_order(r.results, 1)
end

function M.refinery_chain(recipe, cracking)
  if not (fluids_in_order(recipe.ingredients, 2) and fluids_in_order(recipe.results, 3)) then return nil end
  local water, crude = recipe.ingredients[1].name, recipe.ingredients[2].name
  local made = {}
  for _, r in ipairs(recipe.results) do made[r.name] = true end
  local step = {}
  for _, c in ipairs(cracking or {}) do
    local r = c.recipe
    local feed = r.ingredients[2]
    if M.crack_shape(r) and r.ingredients[1].name == water
      and made[feed.name] and made[r.results[1].name] and r.results[1].name ~= feed.name and not step[feed.name] then
      step[feed.name] = c
    end
  end
  for _, r in ipairs(recipe.results) do
    local a = step[r.name]
    local y = a and a.recipe.results[1].name
    local b = y and step[y]
    local z = b and b.recipe.results[1].name
    if z and z ~= r.name and not step[z] then
      return { x = r.name, y = y, z = z, water = water, crude = crude, x_crack = a, y_crack = b }
    end
  end
  return nil
end

-- 고체 재료 없이 유체 1종 → 고체 1종이면 넣는 행 전체를 배관으로 쓸 수 있어 입력 연결 자리가 어디든 된다.
local function side_shape(recipe)
  local fluids = 0
  for _, i in ipairs(recipe.ingredients) do
    if i.type ~= "fluid" then return false end
    fluids = fluids + 1
  end
  return fluids == 1 and #recipe.results == 1 and recipe.results[1].type ~= "fluid"
end

local function melt_shape(recipe)
  for _, i in ipairs(recipe.ingredients) do
    if i.type == "fluid" then return false end
  end
  local n = #recipe.ingredients
  return n >= 1 and n <= 2 and #recipe.results == 1 and recipe.results[1].type == "fluid"
end

local function feed_shape(recipe)
  local fluids, solids = 0, 0
  for _, i in ipairs(recipe.ingredients) do
    if i.type == "fluid" then fluids = fluids + 1 else solids = solids + 1 end
  end
  return fluids == 1 and solids >= 1 and solids <= 2 and #recipe.results == 1 and recipe.results[1].type ~= "fluid"
end

local function has_fluid_input(recipe)
  for _, i in ipairs(recipe.ingredients) do
    if i.type == "fluid" then return true end
  end
  return false
end

local function refinery_of(input)
  if input.kind == "mining" or not input.cracking or not M.refinery_machine(input.machine) then return nil end
  local chain = M.refinery_chain(input.recipe, input.cracking)
  if not chain then return nil end
  for _, c in ipairs({ chain.x_crack, chain.y_crack }) do
    if not M.fluid_out_corners(c.machine) then return nil end
  end
  chain.heavy = input.product == chain.x
  return chain
end

local function product_error(input, chain)
  if input.product and input.product ~= chain.x and input.product ~= chain.z then
    return { code = "bad_product", x = "[fluid=" .. chain.x .. "]", z = "[fluid=" .. chain.z .. "]" }
  end
  return nil
end

-- 맞는 유체 기계 후보가 없으면 전체에서 고른다 → 생성기가 유체 모양으로 거부해 사유가 맞는다.
function M.machine_candidates(cands, recipe)
  if not has_fluid_input(recipe) then
    local out = {}
    for _, c in ipairs(cands) do
      if M.fluid_side_out(c) or M.fluid_out_corners(c) then out[#out + 1] = c end
    end
    return (#out > 0 and melt_shape(recipe)) and out or cands
  end
  local corner, side = {}, {}
  for _, c in ipairs(cands) do
    if M.fluid_corners(c) then corner[#corner + 1] = c end
    if M.fluid_side(c) then side[#side + 1] = c end
  end
  if #corner > 0 then return corner end
  if #side > 0 and (side_shape(recipe) or feed_shape(recipe)) then return side end
  return cands
end

function M.choose_machine(cands, recipe)
  local list = {}
  for _, c in ipairs(M.machine_candidates(cands, recipe)) do list[#list + 1] = c end
  table.sort(list, function(a, b) return a.name < b.name end)
  local best
  for _, c in ipairs(list) do
    if not best or c.speed > best.speed then best = c end
  end
  return best
end

-- 유체 재료가 없으면 nil, 지원하는 유체 모양이면 { solid, fluid } 또는 유체 변 블록은 { fluid, side }, 아니면 false 다.
local function fluid_kind(input)
  local recipe = input.recipe
  local solids, fluids, fluid_out = {}, {}, false
  for _, i in ipairs(recipe.ingredients) do
    if i.type == "fluid" then fluids[#fluids + 1] = i else solids[#solids + 1] = i end
  end
  for _, r in ipairs(recipe.results) do
    if r.type == "fluid" then fluid_out = true end
  end
  if #fluids == 0 and not fluid_out then return nil end
  local corners = fluid_out and M.fluid_out_corners or M.fluid_corners
  if #fluids == 1 and #solids == 2 and #recipe.results == 1 and corners(input.machine) then
    return { solid = solids[1], solid2 = solids[2], fluid = fluids[1], east = true, out = fluid_out }
  end
  if #fluids == 2 and #solids == 0 and #recipe.results == 1 and corners(input.machine) then
    return { fluid = fluids[1], second = fluids[2], out = fluid_out }
  end
  if side_shape(recipe) and not M.fluid_corners(input.machine) and M.fluid_side(input.machine) then
    return { fluid = fluids[1], side = input.machine.fluid_inputs[1].y > 0 and "south" or "north" }
  end
  if #fluids == 2 and #solids == 1 and #recipe.results == 1 and not fluid_out
    and M.fluid_side_feed(input.machine) then
    local side = input.machine.fluid_inputs[1].y > 0 and "south" or "north"
    -- 유체 상자는 레시피 유체 순서대로 받는다 → x0 + 1 칸에 오는 연결의 유체가 서쪽 띠 유체다.
    local a, b = fluids[1], fluids[2]
    if (side == "south") ~= (input.machine.fluid_inputs[1].x < 0) then a, b = b, a end
    return { solid = solids[1], fluid = a, fluid2 = b, side = side }
  end
  if #fluids == 1 and #solids == 2 and #recipe.results == 1 and not fluid_out
    and M.fluid_side_feed(input.machine) then
    return { solid = solids[1], solid2 = solids[2], fluid = fluids[1], east = true,
      side = input.machine.fluid_inputs[1].y > 0 and "south" or "north" }
  end
  if #fluids == 1 and #solids == 2 and #recipe.results == 1 and fluid_out
    and not M.fluid_corners(input.machine) and M.fluid_side_feed_out(input.machine) then
    return { solid = solids[1], solid2 = solids[2], fluid = fluids[1], east = true, out = true,
      side = input.machine.fluid_inputs[1].y > 0 and "south" or "north" }
  end
  if #fluids == 1 and #solids == 1 and #recipe.results == 1 and not fluid_out
    and M.fluid_side_feed(input.machine) then
    return { solid = solids[1], fluid = fluids[1], side = input.machine.fluid_inputs[1].y > 0 and "south" or "north" }
  end
  if feed_shape(recipe) and M.fluid_side_three(input.machine) then
    return { solid = solids[1], solid2 = solids[2], fluid = fluids[1], east = true, three = true,
      side = input.machine.fluid_inputs[1].y > 0 and "south" or "north" }
  end
  if melt_shape(recipe) and (M.fluid_side_out(input.machine) or M.fluid_out_corners(input.machine)) then
    local north = input.machine.fluid_outputs[1].y < 0
    return { solid = solids[1], solid2 = solids[2], out = true, out_side = north and "north" or "south" }
  end
  if #fluids ~= 1 or #solids > (fluid_out and 0 or 1) or #recipe.results ~= 1 or not corners(input.machine) then
    return false
  end
  return { solid = solids[1], fluid = fluids[1], out = fluid_out }
end

-- 동쪽 정거장 띠는 남쪽 적재 띠를 서쪽 띠와 같은 변환으로 돌린 것이다 → 펌프 출력은 x = L − 5 열로 나와 첫 넣는 행 높이에서 분배 배관 열(x = L − C + 1)로 간다.
function Layout:east_fluid(fluid, first_in_y, last_in_y)
  local f, input = self.f, self.input
  local L, C = f.L, f.C
  self:station("unload", fluid, { east = true, pumps = true, kind = "fluid" })
  local top, bottom = first_in_y, first_in_y
  for _, e in ipairs(self.entities) do
    if e.name == input.pump.name and e.direction == "west" then
      top, bottom = math.min(top, e.y), math.max(bottom, e.y)
    end
  end
  for y = top, bottom do self:add(input.pipe, L - 5, y, 1, 1) end
  for x = L - C + 2, L - 6 do self:add(input.pipe, x, first_in_y, 1, 1) end
  for y = first_in_y, last_in_y do self:add(input.pipe, L - C + 1, y, 1, 1) end
  for _, y in ipairs(self:row_xs(C + 1, L - C - 1)) do
    if not self:free(L - 6, y, 1, 1) then y = y + 1 end
    self:pole(L - 6, y)
  end
end

function M.solid_four(recipe)
  if #recipe.ingredients ~= 4 or #recipe.results ~= 1 or recipe.results[1].type == "fluid" then return false end
  for _, i in ipairs(recipe.ingredients) do
    if i.type == "fluid" then return false end
  end
  return true
end

function M.four_pitch(f)
  local c = grid.CONST
  return c.B + 2 * f.C + 4 * f.S + 2 * (math.ceil(f.T / 2) * 2)
end

-- 블록이 생기면 격자를 다시 저장할 수 없다(D#24) → 재료 4종 블록을 못 만드는 피치는 저장할 때 알린다 (D#233).
function M.saved_notice(cfg)
  local min = M.four_pitch({ C = grid.CONST.C, S = grid.CONST.S, T = cfg.cars * cfg.car_gap })
  if cfg.pitch < min then return { code = "grid_saved_four", min = min } end
  return { code = "grid_saved" }
end

-- 전주(x0)·가운데 넣는 인서터를 뺀 칸 중 전주에 가장 가까운 칸이다.
function M.long_offset(w) return w == 3 and 2 or 1 end

local function production_shape(input, f)
  local recipe = input.recipe
  for _, list in ipairs({ recipe.ingredients, recipe.results }) do
    for _, i in ipairs(list) do
      if i.spoils then return nil, { code = "does_not_fit", reason = "spoils" } end
    end
  end
  local items, fluids = 0, 0
  for _, list in ipairs({ recipe.ingredients, recipe.results }) do
    for _, i in ipairs(list) do
      if i.type ~= "item" then fluids = fluids + 1 elseif list == recipe.results then items = items + 1 end
    end
  end
  if items >= 2 and fluids == 0 then return nil, { code = "does_not_fit", reason = "too_many_results" } end
  -- 재료를 받는 정거장 띠가 북·서·동 셋뿐이다 → 재료 넷은 기계·모양을 바꿔도 받을 자리가 없다 (D#82).
  -- 고체 넷만은 동쪽 띠에 정거장 둘이 들어가는 피치에서 받는다 (D#118).
  if #recipe.ingredients >= 4 then
    if not M.solid_four(recipe) then return nil, { code = "does_not_fit", reason = "too_many_inputs" } end
  end
  local fluid = fluid_kind(input)
  if fluid == false then return nil, { code = "does_not_fit", reason = "fluid" } end
  if #recipe.ingredients > ((fluid and not fluid.solid2 and not fluid.fluid2) and 2 or fluid and 3 or 4) then
    return nil, { code = "does_not_fit", reason = "too_many_ingredients" }
  end
  local three = not fluid and #recipe.ingredients >= 3
  if three and not input.long_inserter then return nil, { code = "does_not_fit", reason = "too_many_ingredients" } end
  -- 피치를 키워도 받을 수 없는 거부를 먼저 낸다 → 피치 안내를 따른 뒤 다른 사유로 다시 거부되지 않는다.
  if #recipe.ingredients >= 4 then
    local min = M.four_pitch(f)
    if f.L + grid.CONST.B < min then return nil, { code = "does_not_fit", reason = "inputs_pitch", min = min } end
  end
  local w = input.machine.w
  local extra = f.fulgora and 1 or 0
  -- 넣는 행 다섯 칸이 모두 차 둘째 유체를 아래쪽 기계 쪽으로 넘길 자리가 없다 → 기계를 한 행씩 둔다.
  local single = fluid and (fluid.fluid2 ~= nil or fluid.three == true)
  local s = { w = w, unit = 2 * w + 7 + extra + (three and 1 or 0), top = f.C + extra, W = f.L - 2 * f.C - 2,
    fluid = fluid, three = three, single = single }
  if single then s.unit = w + 5 + extra end
  s.pairs = math.floor((f.L - 2 * f.C - extra) / s.unit)
  -- 유체 블록은 분배기 동쪽 칸을 비워 행 첫 지하 배관이 그 밑을 지난다.
  local piped = fluid and fluid.fluid
  s.first_x = piped and f.C + 2 or f.C + 1
  -- 유체 결과 블록은 마지막 짝 동쪽 지하 배관 한 칸을 더 비운다.
  s.per_row = math.floor((piped and s.W - (fluid.out and 2 or 1) or s.W) / w)
  s.step = w
  -- 마지막 기계의 x0 + 4 지하 벨트 출구가 결과 간선 두 칸 앞을 넘지 않게 한다.
  if single then s.per_row = math.floor((s.W - 2) / w) end
  if three then
    -- 롱 인서터가 재료 벨트 A 끝(x = L − C − 3)을 넘지 않는 기계까지만 둔다.
    while s.per_row > 0 and s.first_x + (s.per_row - 1) * w + M.long_offset(w) > f.L - f.C - 3 do
      s.per_row = s.per_row - 1
    end
  end
  if fluid and fluid.second then
    s.step = w + 1
    -- 결과 유체 블록은 T·B 행 끝 배관과 결과 간선 열 배관 사이에 한 칸을 더 비워 넣는 망과 빼는 망을 떼어 둔다.
    s.per_row = math.floor((s.W - (fluid.out and 3 or 2)) / s.step)
  end
  if input.beacon_on then
    local b = input.beacon.w
    s.beacon = b
    s.step = w + b
    s.first_x = s.first_x + b
    s.per_row = math.floor((s.W - b) / s.step)
  end
  if input.stage then
    s.stage = true
    s.step = 2 * w + 1
    s.per_row = math.floor(s.W / s.step)
  end
  if s.pairs < 1 or s.per_row < 1 then
    return nil, { code = "does_not_fit", reason = "machine_too_big" }
  end
  return s
end

-- 설치본 2.1.25 측정(한 종류 품목): 회전 속도마다 손 크기별 초당 처리량. 집기는 터보 벨트, 놓기는 벨트 속도마다 쟀다 (D#57, D#58).
local HAND = {
  [0.014] = {
    pick = { 0.93, 1.87, 2.2, 3.2 },
    -- 화차 적재, 벨트 한 줄만 찬 경우. 채굴 블록은 한 줄이 첫 열 쌍 한 행만 받아 정거장 앞 벨트가 한쪽으로 기운다 (D#225).
    load = { 0.869, 1.733, 2.267 },
    -- 화차에서 집어 벨트 한 줄에 놓는 하역 (D#228).
    unload = { 0.85, 1.7, 2.55 },
    drop = {
      { 0.03125, { 0.87, 1.73, 2.3, 2.8 } },
      { 0.0625, { 0.87, 1.67, 2.4, 3.07 } },
      { 0.09375, { 0.87, 1.67, 2.5, 3.2 } },
      { 0.125, { 0.87, 1.73, 2.5, 3.2 } },
    },
  },
  [0.04] = {
    pick = { 2.73, 5.47, 6.7, 10, 10, 12, 14, 13.33, 15, 16.67, 15.77, 17.2, 18.63, 17.27, 18.5, 19.73 },
    -- 손 2·3 은 시험 벨트 한 줄(30/초)에 걸린 하한이다 (D#225).
    load = { 2.608, 5.017, 5.025 },
    drop = {
      { 0.03125, { 2.5, 4.8, 5.6, 6, 6.23, 6.43, 6.57, 6.67, 6.73, 6.8, 6.87, 6.87, 6.97, 7, 7.03, 7.07 } },
      { 0.0625, { 2.5, 4.8, 6.4, 7.53, 8.37, 9, 9.57, 10.03, 10.47, 10.77, 11, 11.27, 11.4, 11.7, 11.83, 12.03 } },
      { 0.09375, { 2.5, 4.8, 6.9, 8.33, 9.4, 10.6, 11.33, 12, 12.83, 13.37, 13.77, 14.4, 14.7, 15.03, 15.53, 15.6 } },
      { 0.125, { 2.5, 4.8, 6.9, 8.67, 10, 11.2, 12.37, 13.37, 14.1, 15, 15.77, 16.37, 16.9, 17.5, 18, 18.37 } },
    },
  },
}

-- 설치본 2.1.25 측정(터보 벨트·철판): 롱 인서터의 2칸 떨어진 벨트 집기 (D#74).
local LONG_PICK = { [0.02] = { 1.2, 2.33, 3.4, 4.53 } }

local function by_belt(rows, speed)
  local list = rows[1][2]
  for _, row in ipairs(rows) do
    if row[1] <= speed then list = row[2] end
  end
  return list
end

local function by_hand(list, hand) return list[math.min(hand, #list)] end

local function inserter_limit(input, solids, per_output, lanes, no_drop)
  local t = HAND[input.inserter_rotation]
  if not (t and input.inserter_hand) then return nil end
  local lane = input.belt.speed * 240
  local pick = math.min(by_hand(t.pick, input.inserter_hand), lanes * lane)
  local drop_table = by_belt(t.drop, input.belt.speed)
  local drop = (no_drop or input.inserter_belt_stack) and math.huge
    or math.min(by_hand(drop_table, input.inserter_hand), lane)
  local need = 0
  for _, ing in ipairs(solids) do need = need + ing.amount end
  if need == 0 then return drop * 60 end
  return math.min(drop, pick * per_output / need) * 60
end

local function pick_rate(list, hand, lane)
  if not (list and hand) then return nil end
  return math.min(by_hand(list, hand), lane)
end

-- 위쪽 기계는 A(첫째·둘째 재료)를 넣는 인서터, B(셋째 재료)를 롱 인서터로 받고 아래쪽 기계는 그 반대다.
local function three_limit(input, ings, per_output, per_machine)
  local lane = input.belt.speed * 240
  local long = input.long_inserter
  local t = HAND[input.inserter_rotation]
  local near = pick_rate(t and t.pick, input.inserter_hand, lane)
  local far = pick_rate(LONG_PICK[long.rotation], long.hand, lane)
  if not (near or far) then return nil end
  local drop = math.huge
  if t and input.inserter_hand and not input.inserter_belt_stack then
    drop = math.min(by_hand(by_belt(t.drop, input.belt.speed), input.inserter_hand), lane)
  end
  local a, b = ings[1].amount + ings[2].amount, ings[3].amount + (ings[4] and ings[4].amount or 0)
  local function rate(r, need) return r and r * per_output / need or math.huge end
  -- 빠른 행이 제작 속도에 걸려도 느린 행을 메우지 못한다 → 행마다 제작 속도로 자른 뒤 평균한다 (D#234).
  local cap = per_machine / 60
  local upper = math.min(drop, rate(near, a), rate(far, b), cap)
  local lower = math.min(drop, rate(near, b), rate(far, a), cap)
  return (upper + lower) / 2 * 60, math.max(upper, lower) * 60, upper * 60
end

-- 넣는 인서터는 재료마다 따로 집고, 사이 인서터는 기계에서 집어 기계에 넣으므로 벨트 줄·놓기 한도가 없다.
local function stage_limit(input, solids, per_output)
  local lanes = #solids == 1 and 2 or 1
  local limit
  local function low(v) if v then limit = math.min(limit or math.huge, v) end end
  for _, ing in ipairs(solids) do low(inserter_limit(input, { ing }, per_output, lanes)) end
  -- 사이 인서터는 기계에서 집어 기계에 넣는다 → 벨트를 쫓지 않고 한 바퀴(1 ÷ 회전 속도 틱)에 손 크기만큼 옮긴다 (D#237).
  if input.inserter_hand and input.inserter_rotation then
    low(input.inserter_hand * input.inserter_rotation * 60 * per_output / input.stage.amount * 60)
  end
  return limit
end

-- 용량이 줄 한도의 합이면 나눗셈 오차로 한 대가 더 세어져 그 줄 한도를 넘는다.
local function machines_for(amount, e) return math.ceil(amount / e - 1e-9) end

-- 머리 행이 줄 기계 수 k 에 걸리거나 나머지 행 속도가 양수가 아니면 행을 나눠 세는 전제가 서지 않는다 (D#234).
function M.production_machines(amount, s)
  if not (s.head_e and s.rest_e and s.rest_e > 0 and s.k >= s.per_row) then return machines_for(amount, s.e) end
  if amount <= s.per_row * s.head_e + 1e-9 then return machines_for(amount, s.head_e) end
  return s.per_row + machines_for(amount - s.per_row * s.head_e, s.rest_e)
end

-- 적재 인서터는 화차 칸 6칸마다 하나씩이고 두 줄 벨트에서 집는다 → 놓기는 화차라 한도가 없다.
local function load_limit(input, f)
  local t = HAND[input.inserter_rotation]
  if not (t and input.inserter_hand) then return nil end
  local measured = t.load and input.inserter_hand <= #t.load
  local pick = math.min(by_hand(measured and t.load or t.pick, input.inserter_hand), 2 * input.belt.speed * 240)
  return (f.T / f.gap - 1) * 6 * pick * 60
end

-- 하역 인서터는 화차에서 집어 벨트 한 줄에 놓는다 → 집기는 화차라 한도가 없다.
local function unload_limit(input, f)
  local t = HAND[input.inserter_rotation]
  if not (t and input.inserter_hand) or input.inserter_belt_stack then return nil end
  local lane = input.belt.speed * 240
  local measured = t.unload and input.inserter_hand <= #t.unload
  local drop = math.min(by_hand(measured and t.unload or by_belt(t.drop, input.belt.speed), input.inserter_hand), lane)
  return (f.T / f.gap - 1) * 6 * drop * 60
end

local function production_limits(input, f, s, per_machine)
  local recipe = input.recipe
  local prod = calc.productivity(input.machine, input.research_prod)
  local per_output = recipe.results[1].amount * (1 + prod)
  local solids = s.fluid and { s.fluid.solid, s.fluid.solid2 } or recipe.ingredients
  -- 3칸 유체 변 고체 블록의 고체 1종은 북쪽·서쪽 정거장이 간선 두 줄을 채운다.
  local one = #recipe.ingredients == 1 or (s.fluid and s.fluid.three and not s.fluid.solid2)
  local lane = one and f.P or f.P / 2
  local limit_in
  for _, ing in ipairs(solids) do
    limit_in = math.min(limit_in or math.huge, lane * per_output / ing.amount)
  end
  local by_station
  local function low(v) if v then by_station = math.min(by_station or math.huge, v) end end
  local unload = unload_limit(input, f)
  if unload then
    for _, ing in ipairs(solids) do low((one and 2 or 1) * unload * per_output / ing.amount) end
  end
  local machines = s.pairs * (s.single and 1 or 2) * s.per_row
  -- 유체 블록의 고체 재료와 재료 2종 블록의 재료는 재료마다 벨트 한 줄에 실린다.
  local lanes = ((#recipe.ingredients == 1 and not (s.fluid and s.fluid.fluid)) or one) and 2 or 1
  local out = s.fluid and s.fluid.out
  local per_inserter, inserter_max, head_rate
  if s.three then
    per_inserter, inserter_max, head_rate = three_limit(input, solids, per_output, per_machine)
  elseif s.stage then
    per_inserter = stage_limit(input, solids, per_output)
  elseif not (out and not s.fluid.solid) then
    per_inserter = inserter_limit(input, solids, per_output, lanes, out)
  end
  local fluid, pump_rate
  if s.fluid then
    pump_rate = station_pumps(f) * input.pump.speed * 60
    fluid = s.fluid.fluid and pump_rate * per_output / s.fluid.fluid.amount
    if s.fluid.second then fluid = math.min(fluid, pump_rate * per_output / s.fluid.second.amount) end
    if s.fluid.fluid2 then fluid = math.min(fluid, pump_rate * per_output / s.fluid.fluid2.amount) end
  end
  local output
  if out then
    output = pump_rate
    s.e, s.k = math.min(per_machine, per_inserter or math.huge), math.huge
  else
    -- 빼는 인서터는 결과 벨트 한 줄에 놓고, 머리 행과 나머지 행이 결과 간선 한 줄씩을 쓴다.
    local half = f.P / 2
    s.e = math.min(per_machine, per_inserter or math.huge, half)
    s.k = math.max(1, math.floor(half / math.min(per_machine, inserter_max or per_inserter or math.huge, half)))
    output = math.min(math.min(s.per_row, s.k) * s.e, half) + math.min(math.min(machines - s.per_row, s.k) * s.e, half)
    -- 기계는 머리 행(첫 열 쌍 위 행)부터 놓인다 → 재료 3종 블록은 머리 행과 나머지 행의 속도를 따로 센다 (D#234).
    if head_rate and machines > s.per_row then
      s.head_e = math.min(head_rate, half)
      s.rest_e = (machines * s.e - s.per_row * s.head_e) / (machines - s.per_row)
    end
  end
  local loaded = not out and load_limit(input, f)
  local sp = input.split
  if loaded and sp then
    -- 남쪽 정거장은 첫 결과만, 동쪽 정거장은 둘째 결과만 싣는다 → 합친 결과 기준 한도로 바꾼다.
    low(loaded * (sp.a + sp.b) / sp.a)
    low(loaded * (sp.a + sp.b) / sp.b)
  elseif loaded then
    low(loaded)
  end
  return {
    machine = machines * per_machine,
    output = output,
    input = limit_in,
    inserter = per_inserter and machines * per_inserter,
    fluid = fluid,
    station = by_station,
  }
end

-- 기계 쌍 안쪽 모서리 배관이 두 기계에 하나씩 붙고, 쌍 사이는 바깥 인서터 밑 지하 배관 짝이 잇는다.
local function fluid_inserter_row(lay, r, xs, feed, east)
  local input = lay.input
  local ptg = input.pipe_to_ground.name
  if not east then lay:add(ptg, lay.f.C - 1, r.in_y, 1, 1, "west") end
  for i, x0 in ipairs(xs) do
    if i % 2 == 1 then
      if feed then lay:add(input.inserter, x0, r.in_y, 1, 1, r.from) end
      lay:add(ptg, x0 + 1, r.in_y, 1, 1, "east")
      lay:add(input.pipe, x0 + 2, r.in_y, 1, 1)
    else
      lay:add(input.pipe, x0, r.in_y, 1, 1)
      lay:add(ptg, x0 + 1, r.in_y, 1, 1, "west")
      if feed then lay:add(input.inserter, x0 + 2, r.in_y, 1, 1, r.from) end
    end
  end
  -- 동쪽 공급 행은 마지막 지하 배관 짝이 결과 간선 밑을 지나 동쪽 분배 배관 열에서 받는다.
  -- 덜 찬 행은 그 짝이 지하 배관 최대 거리를 넘으므로 행 끝에서 배관으로 결과 간선 앞까지 잇는다.
  if east then
    local L, C, last = lay.f.L, lay.f.C, xs[#xs]
    local odd = #xs % 2 == 1
    local exit = odd and last + 3 or last + 1
    if L - C - exit <= input.pipe_to_ground.max then
      if odd then lay:add(ptg, exit, r.in_y, 1, 1, "west") end
    else
      local from = exit
      if not odd then
        lay:add(ptg, last + 3, r.in_y, 1, 1, "east")
        from = last + 4
      end
      for x = from, L - C - 3 do lay:add(input.pipe, x, r.in_y, 1, 1) end
      lay:add(ptg, L - C - 2, r.in_y, 1, 1, "west")
    end
    lay:add(ptg, L - C, r.in_y, 1, 1, "east")
  end
end

-- 지하 배관 짝이 넣는 인서터·전주 밑을 지나고, x0 + 1 배관은 위·아래 행 모두 입력 연결 자리다.
-- 두 유체면 x0 + 3 은 둘째 유체 배관이다 → 지하 배관의 땅 위 연결은 향한 쪽 하나라 두 망이 닿지 않는다.
local function fluid_side_feed_row(lay, r, xs, two, east)
  local input = lay.input
  local ptg = input.pipe_to_ground.name
  if not east then lay:add(ptg, lay.f.C - 1, r.in_y, 1, 1, "west") end
  for _, x0 in ipairs(xs) do
    lay:add(ptg, x0, r.in_y, 1, 1, "east")
    lay:add(input.pipe, x0 + 1, r.in_y, 1, 1)
    lay:add(ptg, x0 + 2, r.in_y, 1, 1, "west")
    if two then
      lay:add(input.pipe, x0 + 3, r.in_y, 1, 1)
      lay:add(input.inserter, x0 + 4, r.in_y, 1, 1, r.from)
    else
      lay:add(input.inserter, x0 + 3, r.in_y, 1, 1, r.from)
      lay:pole(x0 + 4, r.in_y)
    end
  end
  -- 동쪽 공급 행은 마지막 x0 + 2 지하 배관 짝이 결과 간선 밑을 지나 동쪽 분배 배관 열에서 받는다.
  -- 덜 찬 행은 그 짝이 지하 배관 최대 거리를 넘으므로 행 끝에서 배관으로 결과 간선 앞까지 잇는다.
  if east then
    local L, C, last = lay.f.L, lay.f.C, xs[#xs]
    if L - C - (last + 2) > input.pipe_to_ground.max then
      lay:add(ptg, last + 5, r.in_y, 1, 1, "east")
      for x = last + 6, L - C - 3 do lay:add(input.pipe, x, r.in_y, 1, 1) end
      lay:add(ptg, L - C - 2, r.in_y, 1, 1, "west")
    end
    lay:add(ptg, L - C, r.in_y, 1, 1, "east")
  end
end

-- 넣는 행에 전주 자리가 없다 → 재료 벨트를 지하 벨트로 비워 전주와 둘째 유체 세로 배관을 두고, 그 아래 행이 둘째 유체를 동쪽 띠에서 받는다.
local function fluid_two_side_rows(lay, y, xs)
  local f, input = lay.f, lay.input
  local ug, ptg = input.underground.name, input.pipe_to_ground.name
  for _, x0 in ipairs(xs) do
    lay:add(ug, x0 + 1, y, 1, 1, "east", { type = "input" })
    lay:pole(x0 + 2, y)
    lay:add(input.pipe, x0 + 3, y, 1, 1)
    lay:add(ug, x0 + 4, y, 1, 1, "east", { type = "output" })
  end
  for x = f.C + 1, f.L - f.C - 3 do
    if lay:free(x, y, 1, 1) then lay:belt(x, y, "east") end
  end
  for x = xs[1] + 3, f.L - f.C - 3 do lay:add(input.pipe, x, y + 1, 1, 1) end
  lay:add(ptg, f.L - f.C - 2, y + 1, 1, 1, "west")
  lay:add(ptg, f.L - f.C, y + 1, 1, 1, "east")
end

-- 넣는 행 세 칸이 인서터·배관·전주로 차 이웃 기계로 유체를 넘길 자리가 없다 → 기계마다 세로 배관이 아래 유체 행에서 받는다.
local function fluid_three_rows(lay, r, material_y, xs)
  local f, input = lay.f, lay.input
  local ug, ptg = input.underground.name, input.pipe_to_ground.name
  for _, x0 in ipairs(xs) do
    lay:add(input.inserter, x0, r.in_y, 1, 1, r.from)
    lay:add(input.pipe, x0 + 1, r.in_y, 1, 1)
    lay:pole(x0 + 2, r.in_y)
    lay:add(ug, x0, material_y, 1, 1, "east", { type = "input" })
    lay:add(input.pipe, x0 + 1, material_y, 1, 1)
    lay:add(ug, x0 + 2, material_y, 1, 1, "east", { type = "output" })
  end
  for x = f.C + 1, f.L - f.C - 3 do
    if lay:free(x, material_y, 1, 1) then lay:belt(x, material_y, "east") end
  end
  for x = xs[1] + 1, f.L - f.C - 3 do lay:add(input.pipe, x, material_y + 1, 1, 1) end
  lay:add(ptg, f.L - f.C - 2, material_y + 1, 1, 1, "west")
  lay:add(ptg, f.L - f.C, material_y + 1, 1, 1, "east")
end

local function fluid_side_row(lay, y, xs, w)
  local input, C = lay.input, lay.f.C
  local ptg = input.pipe_to_ground.name
  lay:add(ptg, C - 1, y, 1, 1, "west")
  lay:add(ptg, C + 2, y, 1, 1, "east")
  for x = C + 3, xs[#xs] + w - 2 do lay:add(input.pipe, x, y, 1, 1) end
end

-- 넣는 인서터 행에 전주 자리가 없다 → 쌍 가운데 재료 벨트를 지하 벨트로 비워 전주를 둔다.
local function fluid_material_row(lay, y, xs)
  local f, ug = lay.f, lay.input.underground.name
  local last
  for i = 1, #xs, 2 do
    local x0 = xs[i]
    if xs[i + 1] then
      lay:add(ug, x0 + 1, y, 1, 1, "east", { type = "input" })
      lay:pole(x0 + 2, y)
      lay:pole(x0 + 3, y)
      lay:add(ug, x0 + 4, y, 1, 1, "east", { type = "output" })
      last = x0 + 5
    else
      lay:pole(x0 + 1, y)
      last = x0
    end
  end
  for x = f.C + 1, last do
    if lay:free(x, y, 1, 1) then lay:belt(x, y, x == f.L - f.C - 2 and "south" or "east") end
  end
end

-- 빼는 쪽은 넣는 쪽 배관 무늬를 그대로 쓰고 인서터 자리에 전주를 둔다 → 행 끝 배관이 결과 간선 열에 닿는다.
local function fluid_output_row(lay, y, xs)
  local input = lay.input
  local ptg = input.pipe_to_ground.name
  local tail
  for i = 1, #xs, 2 do
    local x0 = xs[i]
    lay:pole(x0, y)
    lay:add(ptg, x0 + 1, y, 1, 1, "east")
    lay:add(input.pipe, x0 + 2, y, 1, 1)
    tail = x0 + 3
    if xs[i + 1] then
      lay:add(input.pipe, x0 + 3, y, 1, 1)
      lay:add(ptg, x0 + 4, y, 1, 1, "west")
      lay:pole(x0 + 5, y)
      tail = x0 + 6
    end
  end
  if #xs % 2 == 0 then
    lay:add(ptg, tail, y, 1, 1, "east")
    tail = tail + 1
  end
  for x = tail, lay.f.L - lay.f.C - 1 do
    if lay:free(x, y, 1, 1) then lay:add(input.pipe, x, y, 1, 1) end
  end
end

-- 두 유체 기계는 같은 x 열에 같은 유체 모서리가 위아래로 온다 → T 행은 둘째 유체, B 행은 첫째 유체 주 배관이고 M 행이 열마다 위아래를 잇는다.
local function two_fluid_rows(lay, rows, tops, bottoms)
  local input, C = lay.input, lay.f.C
  local ptg, pipe = input.pipe_to_ground.name, input.pipe
  local t, m, b = rows[1].in_y, rows[1].in_y + 1, rows[2].in_y
  lay:add(pipe, C + 1, t, 1, 1)
  lay:add(ptg, C - 1, b, 1, 1, "west")
  lay:add(ptg, tops[1] + 1, b, 1, 1, "east")
  for i, x0 in ipairs(tops) do
    local last = i == #tops
    lay:add(pipe, x0, t, 1, 1)
    lay:add(ptg, x0 + 1, t, 1, 1, "west")
    lay:add(pipe, x0 + 2, t, 1, 1)
    lay:add(ptg, x0 + 3, t, 1, 1, "east")
    lay:add(pipe, x0 + 2, m, 1, 1)
    lay:add(pipe, x0 + 2, b, 1, 1)
    if not last then
      lay:add(ptg, x0 + 3, b, 1, 1, "west")
      lay:add(ptg, x0 + 5, b, 1, 1, "east")
    end
    if i <= bottoms then
      lay:add(pipe, x0 + 4, m, 1, 1)
      lay:add(pipe, x0 + 4, b, 1, 1)
    end
  end
  lay:add(pipe, tops[#tops] + 4, t, 1, 1)
end

local function build_production(input, f, s, machines)
  local lay = new_layout(input, f)
  lay.poles = {}
  local recipe = input.recipe
  local fluid = s.fluid
  local piped = fluid and fluid.fluid
  local melt = fluid and fluid.out_side
  local second = (not fluid and recipe.ingredients[2]) or (fluid and fluid.solid2)
  local solid = not fluid or fluid.solid ~= nil
  local first_item = solid and (fluid and fluid.solid.name or recipe.ingredients[1].name)
  local north_pole_y = solid and lay:station("unload", first_item, { filter = second and first_item })
  local two = fluid and fluid.second
  local north_pumps_y
  if two then
    north_pumps_y = lay:station("unload", two.name, { pumps = true, kind = "fluid" })
    north_pole_y = north_pumps_y + 3
  end
  local fluid_out = fluid and fluid.out
  local south_pole_y, pump_x = lay:station("load", recipe.results[1].name,
    fluid_out and { pumps = true, kind = "fluid" } or nil)
  local w = s.w
  local trunk_in, trunk_out = f.C, f.L - f.C - 1
  local head_n = math.min(machines, s.per_row, s.k)
  local rest = machines - head_n
  local used_pairs = rest > 0 and math.ceil((rest + s.per_row) / ((s.single and 1 or 2) * s.per_row)) or 1
  local first_two_y, last_two_y
  local first_pole_y, last_pole_y, last_in_y, last_t_y, first_out_y, first_in_y, first_row_last
  local trunk_b, last_b_y = f.L - f.C + 2, nil
  for k = 0, used_pairs - 1 do
    local y0 = s.top + k * s.unit
    -- 인서터 방향은 집는 쪽을 가리킨다 (설치본 관측).
    -- 유체 블록 기계는 유체 입력 변이 가운데 재료 벨트를 향한다.
    local flip = fluid and (fluid.side == "south" or melt == "north")
    local g = s.three and 1 or 0
    local rows = {
      { machine_y = y0 + 2, out_y = y0 + 1, in_y = y0 + 2 + w, from = "south",
        dir = (fluid and not flip) and "south" or "north" },
      {
        machine_y = y0 + 5 + w + g, out_y = y0 + 5 + 2 * w + g, in_y = y0 + 4 + w + g, from = "north",
        dir = flip and "south" or "north",
      },
    }
    if s.single then rows[2] = nil end
    local material_y = y0 + 3 + w
    if solid and k < used_pairs - 1 then lay:add(input.splitter, trunk_in, material_y - 1, 2, 1, "south") end
    for x = f.C + 1, trunk_out - 1 do
      if not fluid_out then lay:belt(x, y0, "east") end
      if x < trunk_out - 1 and (not piped or (fluid.side and solid)) and not s.single then
        lay:belt(x, material_y, "east")
      end
      if not fluid_out and not s.single then lay:belt(x, y0 + 6 + 2 * w + g, "east") end
    end
    if s.three then
      local b_y = material_y + 1
      last_b_y = b_y
      if k < used_pairs - 1 then lay:add(input.splitter, trunk_b - 1, material_y, 2, 1, "south") end
      lay:belt(trunk_b - 1, b_y, "west")
      lay:add(input.underground.name, trunk_out + 1, b_y, 1, 1, "west", { type = "input" })
      lay:add(input.underground.name, trunk_out - 1, b_y, 1, 1, "west", { type = "output" })
      for x = f.C + 2, trunk_out - 2 do lay:belt(x, b_y, "west") end
    end
    local row_xs = {}
    for n, r in ipairs(rows) do
      local xs = {}
      local quota = (k == 0 and n == 1) and head_n or rest
      for i = 0, s.per_row - 1 do
        if #xs < quota then
          local x0 = s.first_x + i * s.step + ((two and n == 2) and 2 or 0)
          if s.stage then
            lay:add(input.machine.name, x0, r.machine_y, w, w, r.dir, { recipe = input.stage.recipe.name })
            lay:add(input.inserter, x0 + math.floor(w / 2), r.in_y, 1, 1, r.from)
            lay:add(input.inserter, x0 + w, r.machine_y + math.floor(w / 2), 1, 1, "west")
            lay:pole(x0, r.out_y)
            lay:pole(x0, r.in_y)
            x0 = x0 + w + 1
          end
          local mid = x0 + math.floor(w / 2)
          lay:add(input.machine.name, x0, r.machine_y, w, w, r.dir, { recipe = recipe.name })
          if not fluid_out then lay:add(input.inserter, mid, r.out_y, 1, 1, r.from) end
          if not piped then lay:add(input.inserter, mid, r.in_y, 1, 1, r.from) end
          if s.three then
            -- 분배기 자리라 x0 전주가 없는 기계는 다음 기계 전주 쪽 칸을 쓴다.
            local off = lay:free(x0, r.in_y, 1, 1) and M.long_offset(w) or w - 1
            lay:add(input.long_inserter.name, x0 + off, r.in_y, 1, 1, r.from)
          end
          if not fluid_out then lay:pole(x0, r.out_y) end
          if not piped then lay:pole(x0, r.in_y) end
          if s.beacon then
            local b = input.beacon
            local by = r.machine_y + math.floor((w - b.w) / 2)
            for _, bx in ipairs({ x0 - b.w, x0 + w }) do
              if lay:free(bx, by, b.w, b.w) then
                lay:add(b.name, bx, by, b.w, b.w, "north", { modules = { name = b.module.name, count = b.slots } })
              end
            end
          end
          xs[#xs + 1] = x0
        end
      end
      if not (k == 0 and n == 1) then rest = rest - #xs end
      row_xs[n] = xs
      -- 행 마지막 비컨은 다음 기계 전주가 없어 그 위 인서터 행에 전주를 둔다.
      if s.beacon and #xs > 0 then lay:pole(xs[#xs] + w, r.out_y) end
      first_row_last = first_row_last or xs[#xs]
      if #xs > 0 then
        if fluid and fluid.three then
          fluid_three_rows(lay, r, material_y, xs)
          first_in_y = first_in_y or material_y + 1
          last_in_y = material_y + 1
        elseif fluid and fluid.side and solid then
          fluid_side_feed_row(lay, r, xs, s.single, fluid.east)
          first_in_y = first_in_y or r.in_y
          last_in_y = r.in_y
        elseif fluid and fluid.side then
          fluid_side_row(lay, r.in_y, xs, w)
          last_in_y = r.in_y
        elseif piped and not two then
          fluid_inserter_row(lay, r, xs, solid, fluid.east)
          first_in_y = first_in_y or r.in_y
          last_in_y = r.in_y
        end
        first_out_y = first_out_y or r.out_y
        if fluid_out and (two or melt or fluid.side) then
          -- 결과 유체 상자 하나가 두 출력 모서리에 모두 붙어 빼는 행 배관 한 줄이 모든 기계를 한 망으로 잇는다.
          for x = f.C + 2, trunk_out do lay:add(input.pipe, x, r.out_y, 1, 1) end
          local pole_y = n == 1 and y0 or y0 + 6 + 2 * w + g
          lay:pole_row(pole_y, f.C + 1, f.L - f.C - 2)
          first_pole_y = first_pole_y or pole_y
          last_pole_y = math.max(last_pole_y or 0, pole_y, (melt or fluid.side) and r.in_y or 0)
        else
          if fluid_out then fluid_output_row(lay, r.out_y, xs) end
          first_pole_y = first_pole_y or r.out_y
          last_pole_y = math.max(last_pole_y or 0, r.out_y, fluid and r.out_y or r.in_y)
        end
      end
    end
    if piped and solid and not fluid.side then fluid_material_row(lay, material_y, row_xs[1]) end
    if s.single and not fluid.three and #row_xs[1] > 0 then
      fluid_two_side_rows(lay, material_y, row_xs[1])
      first_two_y, last_two_y = first_two_y or material_y + 1, material_y + 1
    end
    if two and #row_xs[1] > 0 then
      two_fluid_rows(lay, rows, row_xs[1], #row_xs[2])
      last_in_y, last_t_y = rows[2].in_y, rows[1].in_y
    end
  end
  if s.three then
    lay:belt(trunk_b, f.C, "south")
    for y = f.C + 1, last_b_y do
      if lay:free(trunk_b, y, 1, 1) then lay:belt(trunk_b, y, y == last_b_y and "west" or "south") end
    end
  end
  if solid then
    local last_material = s.top + (used_pairs - 1) * s.unit + 3 + w
    lay:belt(trunk_in, 2, "south")
    for y = 3, last_material do
      if lay:free(trunk_in, y, 1, 1) then lay:belt(trunk_in, y, y == last_material and "east" or "south") end
    end
  end
  if fluid_out then
    for y = first_out_y, south_pole_y + 1 do
      if lay:free(trunk_out, y, 1, 1) then lay:add(input.pipe, trunk_out, y, 1, 1) end
    end
    for x = pump_x, trunk_out - 1 do lay:add(input.pipe, x, south_pole_y + 1, 1, 1) end
  else
    local sy = input.split and f.L - 7
    for y = s.top, f.L - 4 do
      if y ~= sy then lay:belt(trunk_out, y, y == f.L - 4 and "west" or "south") end
    end
    if sy then
      lay:add(input.splitter, trunk_out, sy, 2, 1, "south",
        { split_filter = input.split.item, output_priority = "left" })
    end
  end
  if two then
    local right = f.C
    for _, e in ipairs(lay.entities) do
      if e.name == input.pump.name and e.y == north_pumps_y then right = math.max(right, e.x) end
    end
    for x = f.C + 1, right do lay:add(input.pipe, x, north_pumps_y + 2, 1, 1) end
    for y = north_pumps_y + 2, last_t_y do lay:add(input.pipe, f.C, y, 1, 1) end
  end
  local px = f.C + 1
  if north_pole_y then
    lay:pole_row(north_pole_y, lay:north_pole_span())
    lay:connect_column(px, north_pole_y, first_pole_y)
    -- 두 유체 블록은 재료 벨트 행 전주가 없어 열 쌍 사이를 이 열이 잇는다.
    if two then lay:connect_column(px, first_pole_y, last_pole_y) end
  else
    lay:pole(px, first_pole_y)
    lay:connect_column(px, first_pole_y, last_pole_y)
  end
  lay:pole(px, last_pole_y)
  lay:connect_column(px, last_pole_y, south_pole_y)
  lay:pole_row(south_pole_y, px, f.L - f.C - 2)
  if fluid and fluid.east then
    lay:east_fluid(fluid.fluid.name, first_in_y, last_in_y)
    -- 유체 결과 행은 결과 간선 열까지 배관이라 비어 있는 첫 결과 벨트 행으로 동쪽 전주 열에 잇는다.
    local east_y = fluid_out and s.top or first_pole_y
    lay:pole(first_row_last, east_y)
    lay:connect_row(east_y, first_row_last, f.L - 6)
    -- 빼는 행이 배관 한 줄인 블록은 첫 전주 행이 결과 벨트 행 자리라 나우비스에서 (C − 1, C) 칸이 서쪽 하역 벨트다 → 한 행 아래에서 잇는다.
    local west_y = (fluid_out and fluid.side) and first_pole_y + 1 or first_pole_y
    lay:west_unload(second and second.name or first_item, second and second.name, west_y)
  elseif piped then
    lay:west_fluid(fluid.fluid.name, last_in_y)
    if s.single then
      lay:east_fluid(fluid.fluid2.name, first_two_y, last_two_y)
      lay:pole(first_row_last, first_pole_y)
      lay:connect_row(first_pole_y, first_row_last, f.L - 6)
    end
  else
    if s.three then
      local fourth = recipe.ingredients[4]
      lay:east_unload(recipe.ingredients[3].name, trunk_b, first_pole_y, first_row_last, fourth and fourth.name, s.top)
    end
    -- 하역 인서터는 벨트 한 줄에만 놓는다 → 재료가 1종이어도 서쪽 정거장이 간선 다른 줄을 채운다.
    local west_item = second and second.name or first_item
    -- 용해 블록의 첫 전주 행 (C − 1, C) 칸은 서쪽 하역 벨트라 한 행 아래에서 잇는다.
    lay:west_unload(west_item, second and west_item, melt and first_pole_y + 1 or first_pole_y)
  end
  if input.split then lay:east_load(input.split.item, trunk_out, first_pole_y, first_row_last) end
  if f.fulgora then
    local rows = { 5, f.L - 6 }
    for k = 0, s.pairs do rows[#rows + 1] = f.C + k * s.unit end
    lay:rods(rows, { 5, (s.three or s.single or (fluid and fluid.east) or input.split) and f.L - 7 or nil })
  end
  return { entities = lay.entities, tracks = lay.tracks }
end

local refinery

local function beacon_count(input, blocks)
  local n = 0
  for _, b in ipairs(blocks) do
    for _, e in ipairs(b.entities) do
      if e.name == input.beacon.name then n = n + 1 end
    end
  end
  return { name = input.beacon.name, module = input.beacon.module.name, count = n }
end

local function production_size(input, f)
  local s, err = production_shape(input, f)
  if not s then return nil, err end
  local per_machine = calc.machine_rate(input.recipe, input.machine, input.research_prod)
  local stage = input.stage
  if stage then
    local per_output = input.recipe.results[1].amount * (1 + calc.productivity(input.machine, input.research_prod))
    local fed = calc.machine_rate(stage.recipe, input.machine, stage.research_prod) / stage.amount * per_output
    per_machine = math.min(per_machine, fed)
  end
  local limits = production_limits(input, f, s, per_machine)
  local capacity = math.min(limits.machine, limits.output, limits.input or math.huge, limits.inserter or math.huge,
    limits.fluid or math.huge)
  -- 정거장 한도를 넘는 기계 몫은 적재가 받지 못하거나 재료가 모자라 그 기계가 멈춘다.
  if limits.station and limits.station < capacity then
    capacity = math.max(1, math.floor(limits.station / s.e + 1e-9)) * s.e
  end
  local count = math.ceil(input.target / capacity)
  local too_many = grid.too_many_blocks(count)
  if too_many then return nil, too_many end
  return { input = input, s = s, limits = limits, per_machine = per_machine, capacity = capacity, count = count }
end

-- 후보 틀은 용량만으로 고른다 → 블록 건물 목록은 고른 후보 하나만 만든다 (NFR#4).
local function production_build(f, z)
  local input, s, capacity, count, stage = z.input, z.s, z.capacity, z.count, z.input.stage
  local full = M.production_machines(capacity, s)
  local blocks = {}
  local shared
  local last = M.production_machines(input.target - (count - 1) * capacity, s)
  for i = 1, count do
    if i == count and last ~= full then
      blocks[i] = build_production(input, f, s, last)
    else
      shared = shared or build_production(input, f, s, full)
      blocks[i] = shared
    end
  end
  local machines = (count - 1) * full + last
  return {
    capacity = capacity, limits = z.limits, per_machine = z.per_machine, machines = machines,
    blocks_needed = count, blocks = blocks,
    stage = stage and { item = stage.item, machines = machines },
    beacon = input.beacon_on and beacon_count(input, blocks),
    ingredients = stage and calc.ingredient_lines(input.recipe, input.machine, input.research_prod, input.target),
  }
end

-- 많이 드는 재료를 재료 3종 틀의 벨트 A 두 줄에 나눠 싣고 적게 드는 재료를 벨트 B 에 싣는다 (D#110).
local function two_belt_input(input)
  local recipe = input.recipe
  if #recipe.ingredients ~= 2 or input.split or fluid_kind(input) ~= nil then return nil end
  if not (input.long_inserter and input.underground) then
    return nil
  end
  if not (input.enabled[input.long_inserter.name] and input.enabled[input.underground.name]) then return nil end
  local big, small = recipe.ingredients[1], recipe.ingredients[2]
  if big.amount < small.amount then big, small = small, big end
  local half = { type = big.type, name = big.name, amount = big.amount / 2 }
  local split = {}
  for k, v in pairs(recipe) do split[k] = v end
  split.ingredients = { half, half, small }
  local out = {}
  for k, v in pairs(input) do out[k] = v end
  out.recipe = split
  return out
end

-- 많이 드는 두 재료를 벨트 A, 적게 드는 두 재료를 벨트 B 에 싣는다 (D#118).
local function four_sorted(input)
  local recipe = input.recipe
  if not M.solid_four(recipe) then return input end
  local list = {}
  for k, i in ipairs(recipe.ingredients) do list[k] = { i = i, k = k } end
  table.sort(list, function(p, q)
    if p.i.amount ~= q.i.amount then return p.i.amount > q.i.amount end
    return p.k < q.k
  end)
  local sorted = {}
  for k, v in pairs(recipe) do sorted[k] = v end
  sorted.ingredients = {}
  for k, v in ipairs(list) do sorted.ingredients[k] = v.i end
  local out = {}
  for k, v in pairs(input) do out[k] = v end
  out.recipe = sorted
  return out
end

local function solid_only(recipe)
  for _, list in ipairs({ recipe.ingredients, recipe.results }) do
    for _, i in ipairs(list) do
      if i.type ~= "item" then return false end
    end
  end
  return true
end

local function intermediate(m, name)
  local r = m and m.recipe
  return r and m.enabled and m.machine_ok and solid_only(r) and #r.ingredients == 1 and #r.results == 1
    and r.results[1].name == name
end

-- 중간재를 그 원재료로 바꿔, 재료 간선에 결과 한 번 제작당 원재료 수량을 싣는다 (D#128).
local function stage_input(input)
  local recipe, list = input.recipe, input.intermediates
  if not list or #recipe.ingredients ~= 2 or #recipe.results ~= 1 or not solid_only(recipe) then return nil end
  local k
  for i, ing in ipairs(recipe.ingredients) do
    if intermediate(list[ing.name], ing.name) and not (k and recipe.ingredients[k].amount >= ing.amount) then k = i end
  end
  if not k then return nil end
  local ing = recipe.ingredients[k]
  local m = list[ing.name]
  local raw = m.recipe.ingredients[1]
  local made = m.recipe.results[1].amount * (1 + calc.productivity(input.machine, m.research_prod))
  local feed = { type = "item", name = raw.name, amount = ing.amount * raw.amount / made, spoils = raw.spoils }
  local other = recipe.ingredients[3 - k]
  local ingredients = {}
  if other.name == feed.name then
    ingredients[1] = { type = "item", name = feed.name, amount = feed.amount + other.amount, spoils = other.spoils }
  else
    ingredients[k], ingredients[3 - k] = feed, other
  end
  local out = {}
  for key, v in pairs(input) do out[key] = v end
  out.recipe = { name = recipe.name, energy = recipe.energy, ingredients = ingredients, results = recipe.results }
  out.stage = { recipe = m.recipe, item = ing.name, amount = ing.amount, research_prod = m.research_prod }
  return out
end

-- 기계마다 좌우 비컨 둘이 닿는다 → 기계 속도에 비컨 둘의 속도 효과를 곱한다 (D#129).
local function beacon_input(input)
  local b = input.beacon
  if not b or b.w > input.machine.w or fluid_kind(input) ~= nil or #input.recipe.ingredients > 2 then return nil end
  local bonus = 2 * b.slots * b.module.speed * b.effectivity * (b.profile[2] or b.profile[#b.profile])
  local m = {}
  for k, v in pairs(input.machine) do m[k] = v end
  m.speed = m.speed * (1 + bonus)
  local out = {}
  for k, v in pairs(input) do out[k] = v end
  out.machine = m
  out.beacon_on = true
  return out
end

-- 두 결과를 수량 A + B 인 결과 하나로 보고 계산한다 → 빼는 인서터·결과 간선이 두 결과를 함께 나른다 (D#231).
local function split_input(input)
  local recipe = input.recipe
  if #recipe.results ~= 2 or #recipe.ingredients > 2 then return nil end
  for _, list in ipairs({ recipe.ingredients, recipe.results }) do
    for _, i in ipairs(list) do
      if i.type ~= "item" or i.spoils then return nil end
    end
  end
  local a, b = recipe.results[1], recipe.results[2]
  for _, i in ipairs(recipe.ingredients) do
    if i.name == a.name or i.name == b.name then return nil end
  end
  local total = a.amount + b.amount
  local merged = {}
  for k, v in pairs(recipe) do merged[k] = v end
  merged.results = { { type = "item", name = a.name, amount = total } }
  local out = {}
  for k, v in pairs(input) do out[k] = v end
  out.recipe = merged
  out.target = input.target * total / a.amount
  out.split = { item = b.name, a = a.amount, b = b.amount }
  return out
end

local function unsplit(plan, input, sp)
  local share = sp.a / (sp.a + sp.b)
  local limits = {}
  for k, v in pairs(plan.limits) do limits[k] = v * share end
  plan.limits = limits
  plan.capacity = plan.capacity * share
  plan.per_machine = plan.per_machine * share
  plan.byproduct_east = { icon = "[item=" .. sp.item .. "]", rate = input.target * sp.b / sp.a }
  return plan
end

local production_core

local function production(input, f)
  local split = split_input(input)
  if not split then return production_core(input, f) end
  local plan, err = production_core(split, f)
  if not plan then return nil, err end
  return unsplit(plan, input, split.split)
end

production_core = function(input, f)
  local chain = refinery_of(input)
  if chain then return refinery(input, f, chain) end
  local staged = stage_input(input)
  local stage_size = staged and production_size(staged, f)
  if stage_size then return production_build(f, stage_size) end
  input = four_sorted(input)
  local best, err = production_size(input, f)
  local two = best and two_belt_input(input)
  local alt = two and production_size(two, f)
  if alt and alt.capacity > best.capacity then best = alt end
  local lit = best and beacon_input(input)
  local bright = lit and production_size(lit, f)
  if bright and bright.capacity > best.capacity then best = bright end
  if not best then return nil, err end
  return production_build(f, best)
end

-- 정유소당 분당 양이다. 분해 기계 수는 정유소가 내는 원료를 모두 분해하도록 올림한다 (D#81).
local function refinery_rates(input, chain)
  local heavy = chain.heavy
  local recipe = input.recipe
  local c = 60 * input.machine.speed / recipe.energy
  local p = 1 + calc.productivity(input.machine, input.research_prod)
  local made = {}
  for _, r in ipairs(recipe.results) do made[r.name] = r.amount * p * c end
  local function crack(entry)
    local r = entry.recipe
    return {
      per = 60 * entry.machine.speed / r.energy * r.ingredients[2].amount,
      feed = r.ingredients[2].amount,
      water = r.ingredients[1].amount,
      out = r.results[1].amount * (1 + calc.productivity(entry.machine, entry.research_prod)),
    }
  end
  local a, b = crack(chain.x_crack), crack(chain.y_crack)
  local x = made[chain.x]
  local cracked = heavy and 0 or x
  local y = made[chain.y] + cracked / a.feed * a.out
  local z = made[chain.z] + y / b.feed * b.out
  return {
    z = z,
    per = heavy and x or z,
    crude = recipe.ingredients[2].amount * c,
    water = recipe.ingredients[1].amount * c + cracked / a.feed * a.water + y / b.feed * b.water,
    x_cracks = function(n) return heavy and 0 or machines_for(n * x, a.per) end,
    y_cracks = function(n) return machines_for(n * y, b.per) end,
  }
end

function M.refinery_feed(input, chain)
  local rates = refinery_rates(input, chain)
  return { [chain.crude] = rates.crude / rates.per, [chain.water] = rates.water / rates.per }
end

-- 정유소 행은 북향(A)·남향(B)을 번갈아 두고, 한 쌍이 출력 구역 7행·A 5행·입력 구역 5행·B 5행을 쓴다.
local function refinery_plan(f, chain, rates, n)
  local L, C = f.L, f.C
  local X0, E = C + 2, L - C - 7
  local rows, left, i = {}, n, 0
  while left > 0 do
    local k, south = math.floor(i / 2), i % 2 == 1
    local x0 = X0 + k % 5 + (south and 2 or 0)
    local cap = math.floor((E - 4 - x0) / 5) + 1
    if cap < 1 then return nil end
    rows[#rows + 1] = { y = C + 7 + 22 * k + (south and 10 or 0), x0 = x0, n = math.min(cap, left), south = south }
    left = left - rows[#rows].n
    i = i + 1
  end
  local last = rows[#rows]
  local y = (last.south and last.y + 10 or last.y + 8) + 2
  local per = math.floor((E - 2 - X0) / 4) + 1
  if per < 1 then return nil end
  local cracks = {}
  local steps = {
    { entry = chain.x_crack, n = rates.x_cracks(n), feed = "x", out = "y" },
    { entry = chain.y_crack, n = rates.y_cracks(n), feed = "y", out = "z" },
  }
  for _, st in ipairs(steps) do
    left = st.n
    while left > 0 do
      cracks[#cracks + 1] = { y = y, n = math.min(per, left), entry = st.entry, feed = st.feed, out = st.out }
      left = left - cracks[#cracks].n
      y = y + 9
    end
  end
  if y - 2 > L - C - 1 then return nil end
  return { rows = rows, cracks = cracks }
end

local function build_refinery(input, f, chain, plan)
  local lay = new_layout(input, f)
  lay.poles = {}
  local L, C = f.L, f.C
  local X0, E = C + 2, L - C - 7
  local pipe, ptg = input.pipe, input.pipe_to_ground.name
  local cols = { x = L - C - 5, y = L - C - 3, z = L - C - 1, w = L - C + 1 }
  local px = C + 1
  local lines = {}
  local function touch(y, net, x)
    local l = lines[y] or { net = net, min = x, max = x }
    assert(l.net == net, "line " .. y)
    l.min, l.max = math.min(l.min, x), math.max(l.max, x)
    lines[y] = l
  end
  local function drop(x, y, toward, exit_y, net, line_y)
    lay:add(ptg, x, y, 1, 1, toward)
    lay:add(ptg, x, exit_y, 1, 1, toward == "north" and "south" or "north")
    touch(line_y, net, x)
  end
  for _, r in ipairs(plan.rows) do
    for j = 0, r.n - 1 do
      local x0 = r.x0 + 5 * j
      lay:add(input.machine.name, x0, r.y, 5, 5, r.south and "south" or "north", { recipe = input.recipe.name })
      if r.south then
        local d, p = r.y - 1, r.y + 5
        lay:add(pipe, x0 + 1, d, 1, 1)
        touch(d - 1, "crude", x0 + 1)
        drop(x0 + 3, d, "south", d - 2, "w", d - 3)
        lay:pole(x0, d)
        lay:add(pipe, x0, p, 1, 1)
        touch(p + 1, "z", x0)
        drop(x0 + 4, p, "north", p + 2, "x", p + 3)
        drop(x0 + 2, p, "north", p + 4, "y", p + 5)
      else
        local q, a = r.y - 1, r.y + 5
        lay:add(pipe, x0 + 2, q, 1, 1)
        touch(q - 1, "y", x0 + 2)
        drop(x0, q, "south", q - 2, "x", q - 3)
        drop(x0 + 4, q, "south", q - 4, "z", q - 5)
        lay:add(pipe, x0 + 1, a, 1, 1)
        touch(a + 1, "w", x0 + 1)
        drop(x0 + 3, a, "north", a + 2, "crude", a + 3)
        lay:pole(x0 + 2, a)
      end
    end
    lay:pole(px, r.south and r.y - 1 or r.y + 5)
  end
  for _, c in ipairs(plan.cracks) do
    for j = 0, c.n - 1 do
      local x0 = X0 + 4 * j
      lay:add(c.entry.machine.name, x0, c.y + 4, 3, 3, "north", { recipe = c.entry.recipe.name })
      lay:add(pipe, x0, c.y + 3, 1, 1)
      touch(c.y + 2, "w", x0)
      drop(x0 + 2, c.y + 3, "south", c.y + 1, c.feed, c.y)
      lay:pole(x0 + 1, c.y + 3)
      touch(c.y + 7, c.out, x0)
    end
    lay:pole(px, c.y + 3)
  end
  local ys = {}
  for y in pairs(lines) do ys[#ys + 1] = y end
  table.sort(ys)
  local span = {}
  for _, y in ipairs(ys) do
    local l = lines[y]
    if l.net == "crude" then
      for x = C - 1, l.max do lay:add(pipe, x, y, 1, 1) end
    else
      for x = l.min, E do lay:add(pipe, x, y, 1, 1) end
      -- 다른 망의 모음 열 밑은 지하 배관으로 지난다.
      if l.net == "x" then
        lay:add(pipe, E + 1, y, 1, 1)
      else
        lay:add(ptg, E + 1, y, 1, 1, "west")
        lay:add(ptg, cols[l.net] - 1, y, 1, 1, "east")
      end
    end
    local s = span[l.net]
    span[l.net] = { s and s[1] or y, y }
  end
  if chain.heavy then
    local pumps_y, left = lay:station("load", chain.x, { pumps = true, kind = "fluid", north = true })
    for x = left, cols.x do lay:add(pipe, x, pumps_y + 2, 1, 1) end
    span.x[1] = pumps_y + 3
    lay:pole_row(pumps_y + 3, lay:north_pole_span())
    lay:connect_column(px, pumps_y + 3, C + 1)
  end
  for _, net in ipairs({ "x", "y" }) do
    for y = span[net][1], span[net][2] do lay:add(pipe, cols[net], y, 1, 1) end
  end
  lay:west_fluid(chain.crude, span.crude[2])
  lay:east_fluid(chain.water, span.w[1], span.w[2])
  local south_pole_y, pump_x = lay:station("load", chain.z, { pumps = true, kind = "fluid" })
  for y = span.z[1], south_pole_y + 1 do lay:add(pipe, cols.z, y, 1, 1) end
  for x = pump_x, cols.z - 1 do lay:add(pipe, x, south_pole_y + 1, 1, 1) end
  lay:pole(px, C + 1)
  lay:connect_column(px, C + 1, south_pole_y)
  lay:pole_row(south_pole_y, px, L - C - 2)
  local first = plan.rows[1]
  lay:connect_row(first.y + 5, first.x0 + 5 * (first.n - 1) + 2, L - 6)
  if f.fulgora then
    local seen, rows = {}, {}
    local function row(y)
      if not seen[y] then seen[y], rows[#rows + 1] = true, y end
    end
    row(5)
    row(L - 6)
    for _, r in ipairs(plan.rows) do
      if r.south then row(r.y - 3) row(r.y + 7) row(r.y + 9) else row(r.y - 5) row(r.y - 3) row(r.y + 7) end
    end
    for _, c in ipairs(plan.cracks) do row(c.y + 1) end
    table.sort(rows)
    lay:rods(rows, { 5, L - 7 })
  end
  return { entities = lay.entities, tracks = lay.tracks }
end

refinery = function(input, f, chain)
  local rates = refinery_rates(input, chain)
  local most = 0
  while refinery_plan(f, chain, rates, most + 1) do most = most + 1 end
  if most == 0 then return nil, { code = "does_not_fit", reason = "machine_too_big" } end
  local pump = station_pumps(f) * input.pump.speed * 60
  local per = rates.per
  local limits = {
    machine = most * per,
    input = pump / rates.crude * per,
    fluid = pump / rates.water * per,
    output = math.min(pump, pump / rates.z * per),
  }
  local capacity = math.min(limits.machine, limits.input, limits.fluid, limits.output)
  local count = math.ceil(input.target / capacity)
  local too_many = grid.too_many_blocks(count)
  if too_many then return nil, too_many end
  local full = machines_for(capacity, per)
  local last = machines_for(input.target - (count - 1) * capacity, per)
  local blocks, shared = {}, nil
  for i = 1, count do
    if i == count then
      blocks[i] = build_refinery(input, f, chain, refinery_plan(f, chain, rates, last))
    else
      shared = shared or build_refinery(input, f, chain, refinery_plan(f, chain, rates, full))
      blocks[i] = shared
    end
  end
  local runs = input.target / per
  local ingredients = {
    { icon = "[fluid=" .. chain.crude .. "]", rate = runs * rates.crude },
    { icon = "[fluid=" .. chain.water .. "]", rate = runs * rates.water },
  }
  table.sort(ingredients, function(a, b) return a.icon < b.icon end)
  return {
    capacity = capacity, limits = limits, per_machine = per, machines = (count - 1) * full + last,
    blocks_needed = count, blocks = blocks,
    ingredients = ingredients,
    byproduct = chain.heavy and { icon = "[fluid=" .. chain.z .. "]", rate = runs * rates.z } or nil,
  }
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

-- 무한 자원은 우물 양이 수율이다 → amount 를 빼면 기본 양(수율 100%) 기준이다.
function M.drill_rate(input, amount)
  local r = input.resource
  local yield = 1
  if r.infinite then yield = math.max(amount or r.normal, r.minimum or 0) / r.normal end
  local prod = r.offshore and 0 or (input.mining_prod or 0)
  return input.drill.speed * (1 + prod) / r.mining_time * (r.per_cycle or 1) * yield * 60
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
  local per_machine = M.drill_rate(input)
  -- 채굴기는 벨트의 가까운 줄에 놓아, 간선이 꺾여 시작하는 열 쌍의 간선에서 먼 쪽 행 채굴기만 간선의 다른 한 줄을 쓴다.
  local half = f.P / 2
  local e = math.min(per_machine, half)
  local cap = math.max(1, math.floor(half / e))
  local one = load_limit(input, f)
  local function plan_for(groups)
    local p = { groups = {}, limits = { machine = 0, output = 0, inserter = one and 0 or nil }, capacity = 0 }
    for _, g in ipairs(groups) do
      g.slots, g.in_lane = {}, { 0, 0 }
      for _, sl in ipairs(slots) do
        if sl.pair >= g.from and sl.pair <= g.to then
          g.slots[#g.slots + 1] = sl
          g.in_lane[g.lane(sl)] = g.in_lane[g.lane(sl)] + 1
        end
      end
      if #g.slots > 0 then
        local machine = #g.slots * per_machine
        local output = math.min(math.min(g.in_lane[1], cap) * e, half) + math.min(math.min(g.in_lane[2], cap) * e, half)
        p.limits.machine = p.limits.machine + machine
        p.limits.output = p.limits.output + output
        if one then p.limits.inserter = p.limits.inserter + one end
        p.capacity = p.capacity + math.min(machine, output, one or math.huge)
        p.groups[#p.groups + 1] = g
      end
    end
    return p
  end
  local function south_flow(from, to)
    return { from = from, to = to, lane = function(sl) return (sl.pair == from and sl.dir == "south") and 1 or 2 end }
  end
  local plan = plan_for({ south_flow(0, pairs_n - 1) })
  if input.target > plan.capacity and pairs_n >= 2 then
    local h = math.floor(pairs_n / 2)
    local split = plan_for({
      south_flow(h, pairs_n - 1),
      {
        from = 0, to = h - 1, north = true,
        lane = function(sl) return (sl.pair == h - 1 and sl.dir == "north") and 1 or 2 end,
      },
    })
    if split.capacity > plan.capacity then plan = split end
  end
  local limits, capacity = plan.limits, plan.capacity
  local needed = machines_for(math.min(input.target, capacity), e)
  -- 정거장 적재 한도를 넘는 채굴기 몫은 적재가 못 받아 그 채굴기가 출력 막힘이 된다.
  local most = one and math.max(1, math.floor(one / e + 1e-9)) or math.huge
  local total = 0
  for _, g in ipairs(plan.groups) do
    local used = { 0, 0 }
    g.chosen = {}
    for _, sl in ipairs(g.slots) do
      local ln = g.lane(sl)
      if total < needed and #g.chosen < most and used[ln] < cap then
        g.chosen[#g.chosen + 1] = sl
        used[ln], total = used[ln] + 1, total + 1
      end
    end
  end

  local lay = new_layout(input, f)
  lay.poles = {}
  local trunk_out = f.L - f.C - 1
  local north_used = false
  local function pair_rows(k0, k1)
    for k = k0, k1 do
      local y0 = top + k * unit
      for x = f.C + 1, trunk_out - 1 do lay:belt(x, y0 + w, "east") end
      lay:pole(f.C, y0 + w)
      for i = 0, per_row - 1 do
        lay:pole(f.C + i * w, y0 - 1)
        lay:pole(f.C + i * w, y0 + 2 * w + 1)
      end
    end
  end
  for _, g in ipairs(plan.groups) do
    if #g.chosen > 0 then
      local lo, hi = math.huge, -1
      for _, sl in ipairs(g.chosen) do
        lay:add(drill.name, sl.x, sl.y, w, w, sl.dir)
        lo, hi = math.min(lo, sl.pair), math.max(hi, sl.pair)
      end
      if g.north then
        north_used = true
        local pole_y, first, last = lay:station("load", input.resource.name, { north = true })
        pair_rows(lo, g.to)
        for y = top + g.to * unit + w, pole_y + 2, -1 do lay:belt(trunk_out, y, "north") end
        for x = trunk_out, last + 2, -1 do lay:belt(x, pole_y + 1, "west") end
        lay:belt(last + 1, pole_y + 1, "north")
        lay:belt(last + 1, pole_y, "north")
        for x = last + 1, first, -1 do lay:belt(x, pole_y - 1, "west") end
        lay:pole_row(pole_y, f.C, last)
        lay:connect_column(f.C, pole_y, top + lo * unit - 1)
      else
        local south_pole_y = lay:station("load", input.resource.name)
        pair_rows(g.from, hi)
        for y = top + g.from * unit + w, f.L - 4 do lay:belt(trunk_out, y, y == f.L - 4 and "west" or "south") end
        lay:connect_column(f.C, top + hi * unit + 2 * w + 1, south_pole_y)
        lay:pole_row(south_pole_y, f.C, f.L - f.C - 2)
      end
    end
  end
  local fluid_in = input.resource.fluid_input
  if fluid_in then
    local east, ys = {}, {}
    for _, g in ipairs(plan.groups) do
      for _, sl in ipairs(g.chosen) do
        if not east[sl.y] then ys[#ys + 1] = sl.y end
        east[sl.y] = math.max(east[sl.y] or sl.x, sl.x)
      end
    end
    table.sort(ys)
    if #ys > 0 then
      lay:west_fluid(fluid_in.name, ys[#ys] + 1)
      for _, y in ipairs(ys) do
        for x = f.C - 1, east[y] - 1 do
          if lay:free(x, y + 1, 1, 1) then lay:add(input.pipe, x, y + 1, 1, 1) end
        end
      end
      lay:connect_column(f.C - 1, f.C + 1, ys[1])
    end
  end
  if f.fulgora then
    local rows = { f.L - 6 }
    if north_used then
      rows[#rows + 1] = 5
      rows[#rows + 1] = 6
    end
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

-- 펌프잭 출력 칸: 원형 출력 연결 (1, −1) 북향을 방향대로 돌린 칸 (왼쪽 위 기준).
local JACK_OUT = {
  { dir = "north", dx = 2, dy = -1 }, { dir = "east", dx = 3, dy = 2 },
  { dir = "south", dx = 0, dy = 3 }, { dir = "west", dx = -1, dy = 0 },
}
local NEAR = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }

local function fluid_wells(input, f)
  local L, C, res = f.L, f.C, input.resource
  local wells = {}
  for _, t in ipairs(res.tiles) do
    local x0, y0 = t.x - 1, t.y - 1
    if x0 >= C and x0 + 2 <= L - C - 1 and y0 >= C and y0 + 2 <= L - 8 then
      wells[#wells + 1] = { x0 = x0, y0 = y0, rate = M.drill_rate(input, t.amount) }
    end
  end
  table.sort(wells, function(a, b)
    if a.rate ~= b.rate then return a.rate > b.rate end
    if a.y0 ~= b.y0 then return a.y0 < b.y0 end
    return a.x0 < b.x0
  end)
  return wells
end

-- 망 칸에서 빈 칸으로 넓혀 가며 거리와 되짚을 칸을 남긴다.
local function pipe_field(lay, f, net, jack)
  local L, C = f.L, f.C
  local function open(x, y)
    if x < C or x > L - C - 1 or y < C or y > L - 5 then return false end
    local w = jack.w or 3
    if x >= jack.x0 and x <= jack.x0 + w - 1 and y >= jack.y0 and y <= jack.y0 + w - 1 then return false end
    return lay:free(x, y, 1, 1)
  end
  local dist, back, queue, head = {}, {}, {}, 1
  for _, c in ipairs(net) do
    for _, d in ipairs(NEAR) do
      local x, y = c[1] + d[1], c[2] + d[2]
      local k = cell(x, y)
      if not dist[k] and open(x, y) then
        dist[k] = 1
        queue[#queue + 1] = { x, y }
      end
    end
  end
  while head <= #queue do
    local x, y = queue[head][1], queue[head][2]
    head = head + 1
    for _, d in ipairs(NEAR) do
      local nx, ny = x + d[1], y + d[2]
      local k = cell(nx, ny)
      if not dist[k] and open(nx, ny) then
        dist[k] = dist[cell(x, y)] + 1
        back[k] = { x, y }
        queue[#queue + 1] = { nx, ny }
      end
    end
  end
  return dist, back
end

local function free_near(lay, x, y)
  for _, d in ipairs(NEAR) do
    if lay:free(x + d[1], y + d[2], 1, 1) then return x + d[1], y + d[2] end
  end
end

local function pole_gap(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

local function joined(poles, before, wire)
  local reach, queue = {}, {}
  for i = 1, before do reach[i], queue[#queue + 1] = true, i end
  local head = 1
  while head <= #queue do
    local a = poles[queue[head]]
    head = head + 1
    for i = before + 1, #poles do
      if not reach[i] and pole_gap(a, poles[i]) <= wire then reach[i], queue[#queue + 1] = true, i end
    end
  end
  for i = before + 1, #poles do
    if not reach[i] then return false end
  end
  return true
end

-- 펌프잭 옆 전주가 없거나 새 전주가 기존 망에 닿지 않으면 거짓이다.
local function connect_jack(lay, path)
  local wire = lay.input.pole.wire
  local before = #lay.poles
  local jx, jy = free_near(lay, path[1][1], path[1][2])
  if not jx then return false end
  lay:pole(jx, jy)
  local last = lay.poles[#lay.poles]
  for i = 2, #path do
    local c = path[i]
    if not last or pole_gap(last, { x = c[1], y = c[2] }) >= wire - 2 then
      local px, py = free_near(lay, c[1], c[2])
      if px then
        lay:pole(px, py)
        last = lay.poles[#lay.poles]
      end
    end
  end
  local linked = false
  for i = 1, before do
    if pole_gap(lay.poles[i], last) <= wire then linked = true end
  end
  if not linked then
    local tail = path[#path]
    local px, py = free_near(lay, tail[1], tail[2])
    if px then lay:pole(px, py) end
  end
  return joined(lay.poles, before, wire)
end

local function rollback(lay, entities, poles)
  for i = #lay.entities, entities + 1, -1 do
    local e = lay.entities[i]
    for x = e.x, e.x + e.w - 1 do
      for y = e.y, e.y + e.h - 1 do lay.used[cell(x, y)] = nil end
    end
    lay.entities[i] = nil
  end
  for i = #lay.poles, poles + 1, -1 do lay.poles[i] = nil end
end

local function build_fluid_mining(input, f, wells, limit)
  local L, C = f.L, f.C
  local lay = new_layout(input, f)
  lay.poles = {}
  local south_pole_y, pump_x = lay:station("load", input.resource.name, { pumps = true, kind = "fluid" })
  local net = {}
  for x = pump_x, L - C - 2 do
    lay:add(input.pipe, x, south_pole_y + 1, 1, 1)
    net[#net + 1] = { x, south_pole_y + 1 }
  end
  lay:pole_row(south_pole_y, C, L - C - 2)
  local placed = {}
  for _, w in ipairs(wells) do
    if limit and #placed >= limit then break end
    if lay:free(w.x0, w.y0, 3, 3) then
      local dist, back = pipe_field(lay, f, net, w)
      local best
      for _, o in ipairs(JACK_OUT) do
        local d = dist[cell(w.x0 + o.dx, w.y0 + o.dy)]
        if d and (not best or d < best.d) then best = { d = d, o = o } end
      end
      if best then
        local path, x, y = {}, w.x0 + best.o.dx, w.y0 + best.o.dy
        while x do
          path[#path + 1] = { x, y }
          local b = back[cell(x, y)]
          if b then x, y = b[1], b[2] else x = nil end
        end
        local entities, poles, nets = #lay.entities, #lay.poles, #net
        lay:add(input.drill.name, w.x0, w.y0, 3, 3, best.o.dir)
        for _, c in ipairs(path) do
          lay:add(input.pipe, c[1], c[2], 1, 1)
          net[#net + 1] = c
        end
        if connect_jack(lay, path) then
          placed[#placed + 1] = w
        else
          rollback(lay, entities, poles)
          for i = #net, nets + 1, -1 do net[i] = nil end
        end
      end
    end
  end
  return lay, placed
end

-- 앞 칸은 덤프 물 필요 영역이 반만 걸치는 칸까지 넣은 3 × 2 다 → 놓은 자리는 모두 설치할 수 있다.
local OFFSHORE = {
  { dir = "north", front = { -1, 1, -2, -1 }, out = { 0, 1 } },
  { dir = "east", front = { 1, 2, -1, 1 }, out = { -1, 0 } },
  { dir = "south", front = { -1, 1, 1, 2 }, out = { 0, -1 } },
  { dir = "west", front = { -2, -1, -1, 1 }, out = { 1, 0 } },
}

local function offshore_sites(input, f)
  local L, C = f.L, f.C
  local fluid = {}
  for _, t in ipairs(input.resource.tiles) do fluid[cell(t.x, t.y)] = t.fluid end
  local function front_fluid(x, y, o)
    local name
    for dx = o.front[1], o.front[2] do
      for dy = o.front[3], o.front[4] do
        local v = fluid[cell(x + dx, y + dy)]
        if not v or (name and v ~= name) then return nil end
        name = v
      end
    end
    return name
  end
  local sites, kind = {}, nil
  for y = L - 7, C, -1 do
    for x = C, L - C - 1 do
      if not fluid[cell(x, y)] then
        for _, o in ipairs(OFFSHORE) do
          local name = front_fluid(x, y, o)
          if name and (not kind or name == kind) then
            kind = kind or name
            sites[#sites + 1] = { x0 = x, y0 = y, w = 1, o = o, fluid = name }
            break
          end
        end
      end
    end
  end
  return sites, fluid
end

local function build_offshore(input, f, sites, fluid, limit)
  local L, C = f.L, f.C
  local lay = new_layout(input, f)
  lay.poles = {}
  local name = sites[1] and sites[1].fluid or "water"
  local south_pole_y, pump_x = lay:station("load", name, { pumps = true, kind = "fluid" })
  local net = {}
  for x = pump_x, L - C - 2 do
    lay:add(input.pipe, x, south_pole_y + 1, 1, 1)
    net[#net + 1] = { x, south_pole_y + 1 }
  end
  lay:pole_row(south_pole_y, C, L - C - 2)
  for k in pairs(fluid) do lay.used[k] = true end
  local placed, near = {}, {}
  for _, s in ipairs(sites) do
    if limit and #placed >= limit then break end
    local ox, oy = s.x0 + s.o.out[1], s.y0 + s.o.out[2]
    if not near[cell(s.x0, s.y0)] and lay:free(s.x0, s.y0, 1, 1) then
      local dist, back = pipe_field(lay, f, net, s)
      if dist[cell(ox, oy)] then
        lay:add(input.drill.name, s.x0, s.y0, 1, 1, s.o.dir)
        -- 해양 펌프 충돌 상자는 폭 1.2 칸이라 옆 칸 펌프와 겹친다.
        for dx = -1, 1 do
          for dy = -1, 1 do near[cell(s.x0 + dx, s.y0 + dy)] = true end
        end
        local x, y = ox, oy
        while x do
          lay:add(input.pipe, x, y, 1, 1)
          net[#net + 1] = { x, y }
          local b = back[cell(x, y)]
          if b then x, y = b[1], b[2] else x = nil end
        end
        placed[#placed + 1] = s
      end
    end
  end
  return lay, placed
end

local function offshore_mining(input, f)
  local sites, fluid = offshore_sites(input, f)
  local q = M.drill_rate(input)
  local pump = station_pumps(f) * input.pump.speed * 60
  -- 정거장 펌프 양을 넘는 자리는 용량을 바꾸지 않는다 → 자리마다 탐색하는 비용을 그만큼에서 멈춘다 (NFR#4).
  local _, all = build_offshore(input, f, sites, fluid, math.ceil(pump / q - 1e-9))
  if #all == 0 then return nil, { code = "does_not_fit", reason = "no_resource" } end
  local limits = { machine = #all * q, output = pump }
  local capacity = math.min(limits.machine, pump)
  local n = math.ceil(math.min(input.target, capacity) / q - 1e-9)
  local lay = build_offshore(input, f, all, fluid, n)
  return {
    capacity = capacity,
    limits = limits,
    per_machine = q,
    blocks_needed = math.ceil(input.target / capacity),
    blocks = { { entities = lay.entities, tracks = lay.tracks } },
  }
end

local function fluid_mining(input, f)
  local wells = fluid_wells(input, f)
  local _, all = build_fluid_mining(input, f, wells)
  if #all == 0 then return nil, { code = "does_not_fit", reason = "no_resource" } end
  local sum = 0
  for _, w in ipairs(all) do sum = sum + w.rate end
  local pump = station_pumps(f) * input.pump.speed * 60
  local limits = { machine = sum, output = pump }
  local capacity = math.min(sum, pump)
  local want, n, got = math.min(input.target, capacity), 0, 0
  while n < #all and got < want - 1e-9 do
    n = n + 1
    got = got + all[n].rate
  end
  local lay = build_fluid_mining(input, f, all, n)
  return {
    capacity = capacity,
    limits = limits,
    per_machine = M.drill_rate(input),
    blocks_needed = math.ceil(input.target / capacity),
    blocks = { { entities = lay.entities, tracks = lay.tracks } },
  }
end

local first_locked

local NUCLEAR_PLANETS = { nauvis = true, vulcanus = true, gleba = true }
local NUCLEAR_SIZES = { reactor = { 5, 5 }, exchanger = { 3, 2 }, turbine = { 3, 5 } }

local function nuclear_numbers(input)
  local r, x, t = input.reactor, input.exchanger, input.turbine
  local heat = 2 * r.power * (1 + r.bonus)
  local h = math.ceil(heat / x.power - 1e-9)
  local per = math.ceil(x.steam / t.steam - 1e-9)
  return {
    heat = heat, h = h, hn = math.ceil(h / 2), per = per,
    capacity = math.min(heat, h * x.power, h * per * t.power),
    water = h * x.water, fuel = 2 * 60 * r.power / input.fuel.value,
  }
end

-- 서쪽 펌프 열의 전주는 배관이 지나는 칸이면 위·아래 칸에 둔다 → 공급 주기 칸이 막혀도 펌프 사이가 끊기지 않는다.
function Layout:pump_poles(top, bottom)
  for _, y in ipairs(self:row_xs(top, bottom)) do
    if self:free(5, y, 1, 1) then
      self:pole(5, y)
    else
      self:pole(5, y - 1)
      self:pole(5, y + 1)
    end
  end
end

-- 열교환기 기둥을 둘씩 묶고 묶음 안 1칸 틈에 전주를 둔다 → 틈 전주 하나가 양쪽 터빈 기둥에 닿는다.
-- 열 축 서쪽 끝 배관이 두 열교환기 행의 물 연결에 닿고, 묶음 안 틈은 배관이, 묶음 사이는 열교환기끼리 물 연결을 잇는다 (D#130).
local function build_nuclear(input, f, n)
  local lay = new_layout(input, f)
  lay.poles = {}
  local L, C = f.L, f.C
  local r, x, t = input.reactor, input.exchanger, input.turbine
  local H = n.per * t.h
  local ux, uy = C + 1, C + 3
  local Y = uy + H + x.h
  local function column_x(i) return ux + 1 + (2 * x.w + 1) * math.floor(i / 2) + (x.w + 1) * (i % 2) end
  local R = column_x(n.hn - 1) + x.w
  local E = R + 2 * r.w
  local yb = Y + 1 + x.h + H
  if E >= L - C - 1 or yb >= L - 6 then return nil end
  local rows = { { count = n.hn, hx_y = Y - x.h, dir = "north" }, { count = n.h - n.hn, hx_y = Y + 1, dir = "south" } }
  for _, row in ipairs(rows) do
    local north = row.dir == "north"
    for i = 0, row.count - 1 do
      local hx = column_x(i)
      lay:add(x.name, hx, row.hx_y, x.w, x.h, row.dir)
      for k = 0, n.per - 1 do
        local ty = north and row.hx_y - (k + 1) * t.h or row.hx_y + x.h + k * t.h
        lay:add(t.name, hx, ty, t.w, t.h)
        if i % 2 == 0 then lay:pole(hx + x.w, ty + math.floor(t.h / 2)) end
      end
      if i % 2 == 1 then lay:add(input.pipe, hx - 1, north and Y - 1 or Y + 1, 1, 1) end
    end
  end
  for hx = ux + 1, R - 1 do lay:add(input.heat_pipe, hx, Y, 1, 1) end
  local ry = Y - math.floor(r.h / 2)
  lay:add(r.name, R, ry, r.w, r.h)
  lay:add(r.name, R + r.w, ry, r.w, r.h)
  local _, first_n, last_n = lay:station("unload", input.fuel.name)
  for y = 3, uy - 2 do lay:belt(C, y, "south") end
  for bx = C, R do lay:belt(bx, uy - 1, "east") end
  for y = uy - 1, Y - 5 do lay:belt(R + 1, y, "south") end
  for bx = R + 1, R + 2 * r.w - 2 do lay:belt(bx, Y - 4, "east") end
  local fx = { R + r.w - 2, R + r.w + 1 }
  for _, ix in ipairs(fx) do
    lay:add(input.inserter, ix, Y - 3, 1, 1, "north")
    lay:add(input.inserter, ix, Y + 3, 1, 1, "north")
  end
  local _, first_s, last_s = lay:station("load", input.fuel.burnt)
  local out_x = L - C - 1
  for bx = fx[1], out_x - 1 do lay:belt(bx, Y + 4, "east") end
  for y = Y + 4, L - 5 do lay:belt(out_x, y, "south") end
  lay:belt(out_x, L - 4, "west")
  local bottom = lay:station("unload", "water", { west = true, pumps = true, kind = "fluid" })
  local top = math.huge
  for _, e in ipairs(lay.entities) do
    if e.name == input.pump.name then top = math.min(top, e.y) end
  end
  for y = math.min(top, Y), math.max(bottom, Y) do lay:add(input.pipe, 4, y, 1, 1) end
  for px = 5, ux - 1 do lay:add(input.pipe, px, Y, 1, 1) end
  for y = Y - 1, Y + 1 do lay:add(input.pipe, ux, y, 1, 1) end
  lay:pole_row(uy - 2, ux, E)
  lay:pole_row(yb, ux, E)
  lay:connect_column(E, uy - 2, yb)
  lay:pole(fx[1] + 1, Y - 3)
  lay:pole(fx[1] + 1, Y + 3)
  lay:connect_row(Y - 3, fx[1] + 1, E)
  lay:connect_row(Y + 3, fx[1] + 1, E)
  lay:pole_row(4, first_n, last_n)
  lay:connect_column(first_n, 4, uy - 2)
  lay:pole_row(L - 5, first_s, last_s)
  lay:pole(first_s, yb)
  lay:connect_column(first_s, yb, L - 5)
  lay:pump_poles(top, bottom)
  lay:connect_column(5, top, uy - 2)
  lay:connect_row(uy - 2, 5, ux)
  return { entities = lay.entities, tracks = lay.tracks }
end

local function nuclear(input, f)
  if not NUCLEAR_PLANETS[input.planet or ""] then return nil, { code = "unsupported_planet", planet = input.planet } end
  local locked = first_locked(input, {
    input.reactor.name, input.exchanger.name, input.turbine.name, input.heat_pipe, input.pump.name, input.pipe,
    input.belt.name, input.inserter, input.pole.name, input.rail, input.stop, input.signal,
  })
  if locked then return nil, locked end
  local NO_UNIT = { code = "does_not_fit", reason = "no_unit" }
  for k, size in pairs(NUCLEAR_SIZES) do
    if input[k].w ~= size[1] or input[k].h ~= size[2] then return nil, NO_UNIT end
  end
  local n = nuclear_numbers(input)
  local shared = build_nuclear(input, f, n)
  if not shared then return nil, NO_UNIT end
  local count = math.ceil(input.target * 1e6 / n.capacity - 1e-9)
  local too_many = grid.too_many_blocks(count)
  if too_many then return nil, too_many end
  local blocks = {}
  for i = 1, count do blocks[i] = shared end
  return {
    capacity = n.capacity, blocks_needed = count, blocks = blocks, reactors = 2, exchangers = n.h,
    turbines = n.h * n.per, water = n.water, fuel = n.fuel,
  }
end

local DEPOT_WAITS = 3

local function depot(input, f)
  if input.planet == "fulgora" then return nil, { code = "unsupported_planet", planet = input.planet } end
  local locked = first_locked(input, { input.rail, input.stop, input.signal, input.chest, input.fuel_inserter })
  if locked then return nil, locked end
  local lay = new_layout(input, f)
  local xs, run = lay:station("unload", nil, { name = station.FUEL, bare = true })
  local loco = xs + run - f.gap
  for x = loco, loco + 1 do
    lay:add(input.fuel_inserter, x, 2, 1, 1, "south")
    lay:add(input.chest, x, 3, 1, 1)
  end
  local wait = { name = station.WAIT, bare = true }
  lay:station("load", nil, wait)
  lay:station("unload", nil, { name = station.WAIT, bare = true, west = true })
  lay:station("unload", nil, { name = station.WAIT, bare = true, east = true })
  local count = math.ceil(input.target / DEPOT_WAITS - 1e-9)
  local too_many = grid.too_many_blocks(count)
  if too_many then return nil, too_many end
  local shared = { entities = lay.entities, tracks = lay.tracks }
  local blocks = {}
  for i = 1, count do blocks[i] = shared end
  return { per_block = DEPOT_WAITS, blocks_needed = count, blocks = blocks }
end

local function refinery_needs(input, chain)
  local cracks = chain.heavy and { chain.y_crack } or { chain.x_crack, chain.y_crack }
  local needs = { input.recipe.name, input.machine.name }
  for _, c in ipairs(cracks) do needs[#needs + 1] = c.recipe.name end
  for _, c in ipairs(cracks) do needs[#needs + 1] = c.machine.name end
  for _, name in ipairs({ input.pole.name, input.rail, input.stop, input.signal }) do needs[#needs + 1] = name end
  if input.planet == "fulgora" and input.rod then needs[#needs + 1] = input.rod.name end
  needs[#needs + 1] = input.pump.name
  needs[#needs + 1] = input.pipe
  needs[#needs + 1] = input.pipe_to_ground.name
  return needs
end

first_locked = function(input, needs)
  for _, name in ipairs(needs) do
    if not input.enabled[name] then return { code = "locked", tech = input.unlocked_by[name] } end
  end
  return nil
end

function M.unlock_error(input)
  local chain = refinery_of(input)
  if chain then return product_error(input, chain) or first_locked(input, refinery_needs(input, chain)) end
  local needs = {}
  if input.kind == "mining" and input.resource.fluid then
    needs = { input.drill.name, input.pole.name, input.rail, input.stop, input.signal }
    if input.planet == "fulgora" and input.rod then needs[#needs + 1] = input.rod.name end
    needs[#needs + 1] = input.pump.name
    needs[#needs + 1] = input.pipe
    return first_locked(input, needs)
  end
  if input.kind == "mining" then
    needs[#needs + 1] = input.drill.name
    if input.resource.fluid_input then
      needs[#needs + 1] = input.pump.name
      needs[#needs + 1] = input.pipe
    end
  else
    needs[#needs + 1] = input.recipe.name
    needs[#needs + 1] = input.machine.name
  end
  needs[#needs + 1] = input.belt.name
  needs[#needs + 1] = input.splitter
  needs[#needs + 1] = input.inserter
  needs[#needs + 1] = input.pole.name
  needs[#needs + 1] = input.rail
  needs[#needs + 1] = input.stop
  needs[#needs + 1] = input.signal
  if input.planet == "fulgora" and input.rod then needs[#needs + 1] = input.rod.name end
  local fluid = input.kind ~= "mining" and fluid_kind(input)
  if fluid then
    needs[#needs + 1] = input.pump.name
    needs[#needs + 1] = input.pipe
    if fluid.fluid then
      needs[#needs + 1] = input.pipe_to_ground.name
      if fluid.solid and (not fluid.side or fluid.fluid2 or fluid.three) then
        needs[#needs + 1] = input.underground.name
      end
    end
  end
  if input.kind ~= "mining" and fluid == nil and input.long_inserter
    and (#input.recipe.ingredients == 3 or M.solid_four(input.recipe)) then
    needs[#needs + 1] = input.long_inserter.name
    needs[#needs + 1] = input.underground.name
  end
  return first_locked(input, needs)
end

function M.generate(input)
  local plan, err
  if input.kind == "power" then
    plan, err = power.generate(input, frame(input).L)
  elseif input.kind == "nuclear" then
    plan, err = nuclear(input, frame(input))
  else
    if not M.SUPPORTED_PLANETS[input.planet or ""] then
      return nil, { code = "unsupported_planet", planet = input.planet }
    end
    local locked = input.kind ~= "depot" and M.unlock_error(input)
    if locked then return nil, locked end
    local f = frame(input)
    if input.kind == "depot" then
      plan, err = depot(input, f)
    elseif input.kind == "mining" and input.resource.offshore then
      plan, err = offshore_mining(input, f)
    elseif input.kind == "mining" and input.resource.fluid then
      plan, err = fluid_mining(input, f)
    elseif input.kind == "mining" then
      plan, err = mining(input, f)
    else
      plan, err = production(input, f)
    end
  end
  if not plan then return nil, err end
  local blocked = M.check_blocked(input, plan.blocks)
  if blocked then return nil, blocked end
  return plan
end

local LIMIT_ORDER = { "machine", "inserter", "input", "output", "fluid", "station" }

function M.limiting(limits)
  local best
  for _, k in ipairs(LIMIT_ORDER) do
    if limits[k] and (not best or limits[k] < limits[best] * (1 - 1e-9)) then best = k end
  end
  return best
end

return M
