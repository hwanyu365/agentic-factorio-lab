local memo = require("core.memo")

local M = {}

M.WAGONS = 4
M.MAX_DISTANCE = 3000

function M.consist(loco, wagon)
  local n = M.WAGONS
  return {
    weight = loco.weight + n * wagon.weight,
    friction = loco.friction + n * wagon.friction,
    braking = loco.braking + n * wagon.braking,
    air = loco.air,
    power = 10,
    max_speed = loco.max_speed,
  }
end

function M.travel(distance, c, fuel, brake_bonus)
  local dec = c.braking * (1 + brake_bonus) / c.weight
  local top = c.max_speed * fuel.top
  local drag = 1 - c.air / (c.weight / 1000)
  local v, x, t, peak = 0, 0, 0, 0
  while true do
    t = t + 1
    if v * v / (2 * dec) >= distance - x then
      v = math.max(0, v - dec)
      if v <= 0 then break end
    else
      v = math.max(0, v - c.friction / c.weight)
      v = (v + c.power * fuel.accel / c.weight) * drag
      v = math.min(v, top)
    end
    peak = math.max(peak, v)
    x = x + v
    if x >= distance then break end
  end
  return t, peak
end

function M.cargo(kind, wagon, fluid_wagon, stack)
  if kind == "fluid" then return M.WAGONS * fluid_wagon.capacity end
  return M.WAGONS * wagon.slots * stack
end

function M.count(rate, cargo, ticks)
  return math.ceil(2 * ticks * rate / 3600 / cargo - 1e-9)
end

local function distance_ok(d)
  return type(d) == "number" and d > 0 and d <= M.MAX_DISTANCE
end

function M.calculator(a)
  if not distance_ok(a.distance) then return nil, { code = "bad_train_distance" } end
  local ticks, trips, stack_of = {}, {}, memo.each(a.stack)
  local function trip(wagon)
    if not trips[wagon] then
      local c = M.consist(a.loco, wagon)
      local key = table.concat({ c.weight, c.friction, c.braking, c.air, c.max_speed }, " ")
      ticks[key] = ticks[key] or M.travel(a.distance, c, a.fuel, a.brake_bonus)
      trips[wagon] = ticks[key]
    end
    return trips[wagon]
  end
  return function(item, kind, rate)
    if not (a.fuel and a.loco) then return nil end
    local wagon, stack = a.wagon, 1
    if kind == "fluid" then
      wagon = a.fluid_wagon
    elseif wagon then
      stack = stack_of(item)
    end
    if not (wagon and stack) then return nil end
    return M.count(rate, M.cargo(kind, a.wagon, a.fluid_wagon, stack), trip(wagon))
  end
end

return M
