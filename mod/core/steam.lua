local M = {}

M.TECHS = { "steam-power", "electronics" }

function M.inputs(target, researched, protos)
  local a = { target = target, researched = researched }
  if protos.pump then a.pump = { name = protos.pump.name, water = protos.pump.pumping_speed * 60 } end
  local heat, water = protos.steam_heat_capacity, protos.water_temperature
  local b, e = protos.boiler, protos.engine
  if b and heat and water then
    a.boiler = {
      name = b.name, w = b.tile_width, h = b.tile_height,
      steam = b.max_energy_usage * 60 / ((b.target_temperature - water) * heat),
      water = protos.water_heat_capacity
        and b.max_energy_usage * 60 / ((b.target_temperature - water) * protos.water_heat_capacity),
    }
  end
  if e and heat and water then
    local steam = e.fluid_usage_per_tick * 60
    a.engine = {
      name = e.name, w = e.tile_width, h = e.tile_height, steam = steam,
      mw = steam * (e.maximum_temperature - water) * heat * e.effectivity / 1000000,
    }
  end
  local p = protos.pole
  if p then a.pole = { name = p.name, supply = p.supply_area_distance, wire = p.max_wire_distance } end
  a.pipe = protos.pipe
  a.fuel = protos.fuel_value
  return a
end

-- 설치본 관측: 펌프와 보일러 줄이 이 칸 수를 넘으면 첫 보일러에도 물이 들어가지 않는다 (D#132).
local MAX_SPAN = 320

local function span_limit(w)
  local n = 1
  while true do
    local i = n
    local x = math.floor(i / 2) * (2 * w + 1) + (i % 2) * (w + 1)
    if x + w + 1 > MAX_SPAN then return n end
    n = n + 1
  end
end

local function valid_target(t)
  return type(t) == "number" and t > 0 and t < math.huge
end

local function complete(a)
  return a.pump and a.boiler and a.boiler.water and a.engine and a.engine.mw and a.pole and a.pipe and a.fuel and true
end

-- 보일러 두 열을 한 쌍으로 두고 쌍 안 1칸 틈에 전주를 둔다 → 전주 하나가 두 열의 기관에 닿는다.
local function layout(a, boilers, per_boiler)
  local b, e = a.boiler, a.engine
  local by = per_boiler * e.h
  local pair = 2 * b.w + 1
  local entities = { { name = a.pump.name, x = -1, y = by + 1, w = 1, h = 1, direction = "west" } }
  local function add(name, x, y, w, h)
    entities[#entities + 1] = { name = name, x = x, y = y, w = w, h = h, direction = "north" }
  end
  for i = 0, boilers - 1 do
    local m, side = math.floor(i / 2), i % 2
    local x = m * pair + side * (b.w + 1)
    add(b.name, x, by, b.w, b.h)
    for j = 0, per_boiler - 1 do add(e.name, x, j * e.h, e.w, e.h) end
    if side == 0 then
      add(a.pole.name, x + b.w, math.floor(by / 2), 1, 1)
      if i + 1 < boilers then add(a.pipe, x + b.w, by + 1, 1, 1) end
    end
  end
  return entities, math.ceil(boilers / 2), math.floor(boilers / 2)
end

function M.generate(a)
  if not valid_target(a.target) then return nil, { code = "bad_target" } end
  for _, tech in ipairs(M.TECHS) do
    if not (a.researched and a.researched[tech]) then return nil, { code = "locked", tech = tech } end
  end
  if not complete(a) then return nil, { code = "steam_no_prototype" } end
  local per_boiler = math.floor(a.boiler.steam / a.engine.steam + 1e-9)
  local boilers = math.ceil(a.target / (a.engine.mw * per_boiler) - 1e-9)
  local max = math.min(math.floor(a.pump.water / a.boiler.water + 1e-9), span_limit(a.boiler.w))
  if boilers > max then return nil, { code = "steam_too_many", max = max } end
  local engines = boilers * per_boiler
  local entities, poles, pipes = layout(a, boilers, per_boiler)
  return {
    pumps = 1, boilers = boilers, engines = engines, poles = poles, pipes = pipes,
    max_mw = engines * a.engine.mw, coal_per_min = a.target * 1000000 / a.fuel * 60,
    entities = entities,
  }
end

function M.view(r)
  return {
    "afl-steam.result", r.pumps, r.boilers, r.engines, r.poles, r.pipes, math.floor(r.max_mw * 10 + 0.5) / 10,
    math.floor(r.coal_per_min + 0.5),
  }
end

function M.cursor_result(r)
  return { plan = { blocks = { { entities = r.entities } } }, kind = "steam", where = "steam_msg" }
end

return M
