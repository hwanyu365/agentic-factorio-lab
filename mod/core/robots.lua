local M = {}

M.TECH = "logistic-robotics"

function M.inputs(target, distance, researched, protos, bonus, pitch)
  local a = { target = target, distance = distance, researched = researched, pitch = pitch }
  local r, p = protos.robot, protos.roboport
  if r and p then
    a.robot = {
      speed = r.speed * (1 + bonus.speed), move = r.energy_per_move, tick = r.energy_per_tick,
      payload = r.max_payload_size + bonus.cargo,
    }
    a.port = { charge = p.charging_energy, stations = p.charging_station_count, radius = p.logistic_radius }
  end
  return a
end

local function positive(v)
  return type(v) == "number" and v > 0 and v < math.huge
end

function M.plan(a)
  if not positive(a.target) then return nil, { code = "bad_target" } end
  if not positive(a.distance) then return nil, { code = "bad_distance" } end
  if not (a.researched and a.researched[M.TECH]) then return nil, { code = "locked", tech = M.TECH } end
  local robot, port = a.robot, a.port
  if not (robot and port and positive(robot.speed) and positive(robot.payload) and positive(port.charge)
      and positive(port.stations) and positive(port.radius)) then
    return nil, { code = "robot_no_prototype" }
  end
  local trip = 2 * a.distance / robot.speed
  local energy = 2 * a.distance * robot.move + trip * robot.tick
  local charge = energy / port.charge
  local per_tick = a.target / 3600 / robot.payload
  local charging = per_tick * charge
  local spacing = 2 * port.radius
  local side = a.pitch and math.ceil(a.pitch / spacing - 1e-9)
  return {
    trip_ticks = trip,
    robots = math.ceil(per_tick * (trip + charge) - 1e-9),
    charging = charging,
    charging_roboports = math.ceil(charging / port.stations - 1e-9),
    mw = per_tick * energy * 60 / 1000000,
    block_roboports = side and side * side,
    spacing = spacing,
  }
end

function M.view(r)
  local mw = math.floor(r.mw * 10 + 0.5) / 10
  if r.block_roboports then
    return { "afl-robots.result-block", r.robots, r.charging_roboports, mw, r.block_roboports, r.spacing }
  end
  return { "afl-robots.result", r.robots, r.charging_roboports, mw }
end

return M
