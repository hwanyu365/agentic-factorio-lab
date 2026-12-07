local lu = require("luaunit")
local robots = require("core.robots")
local notice = require("core.notice")

local PROTOS = {
  robot = { speed = 0.05, energy_per_move = 5000, energy_per_tick = 50, max_payload_size = 1 },
  roboport = { charging_energy = 500000 / 60, charging_station_count = 4, logistic_radius = 25 },
}
local RESEARCHED = { ["logistic-robotics"] = true }
local NO_BONUS = { speed = 0, cargo = 0 }

local function args(target, distance, pitch, bonus)
  return robots.inputs(target, distance, RESEARCHED, PROTOS, bonus or NO_BONUS, pitch)
end

TestRobots = {}

TestRobots["test TC#304 설치본 값으로 분당 600·거리 50 의 로봇·충전 로보포트·전력·블록당 로보포트"] = function()
  local r = robots.plan(args(600, 50, 100))
  lu.assertAlmostEquals(r.trip_ticks, 2000, 1e-9)
  lu.assertEquals(r.robots, 346)
  lu.assertAlmostEquals(r.charging, 12, 1e-9)
  lu.assertEquals(r.charging_roboports, 3)
  lu.assertAlmostEquals(r.mw, 6, 1e-9)
  lu.assertEquals(r.block_roboports, 4)
  lu.assertEquals(r.spacing, 50)
  r = robots.plan(args(600, 50, nil))
  lu.assertEquals(r.robots, 346)
  lu.assertNil(r.block_roboports)
  lu.assertEquals(robots.plan(args(600, 50, 120)).block_roboports, 9)
end

TestRobots["test TC#305 속도·적재 보너스는 왕복 시간과 운반 횟수를 줄여 로봇 수를 줄인다"] = function()
  local base = robots.plan(args(600, 50, nil))
  local r = robots.plan(args(600, 50, nil, { speed = 1, cargo = 2 }))
  lu.assertAlmostEquals(r.trip_ticks, base.trip_ticks / 2, 1e-9)
  lu.assertEquals(r.robots, 60)
  lu.assertTrue(r.robots < base.robots)
  lu.assertAlmostEquals(r.charging, 66 / 18, 1e-9)
  lu.assertEquals(r.charging_roboports, 1)
end

TestRobots["test TC#306 입력·연구·원형 실패 코드와 검사 순서"] = function()
  for _, bad in ipairs({ 0, -1, math.huge, "x" }) do
    local _, err = robots.plan(args(bad, 50, nil))
    lu.assertEquals(err, { code = "bad_target" })
    _, err = robots.plan(args(600, bad, nil))
    lu.assertEquals(err, { code = "bad_distance" })
  end
  local _, err = robots.plan(args(0 / 0, 50, nil))
  lu.assertEquals(err, { code = "bad_target" })
  _, err = robots.plan(robots.inputs(600, 50, {}, PROTOS, NO_BONUS))
  lu.assertEquals(err, { code = "locked", tech = "logistic-robotics" })
  _, err = robots.plan(robots.inputs(600, 50, RESEARCHED, {}, NO_BONUS))
  lu.assertEquals(err, { code = "robot_no_prototype" })
  _, err = robots.plan(robots.inputs(600, 50, RESEARCHED, { robot = PROTOS.robot }, NO_BONUS))
  lu.assertEquals(err, { code = "robot_no_prototype" })
  local function with(kind, key, value)
    local protos = { robot = {}, roboport = {} }
    for k, v in pairs(PROTOS.robot) do protos.robot[k] = v end
    for k, v in pairs(PROTOS.roboport) do protos.roboport[k] = v end
    protos[kind][key] = value
    return protos
  end
  for _, case in ipairs({ { "robot", "speed" }, { "robot", "max_payload_size" }, { "roboport", "charging_energy" },
    { "roboport", "charging_station_count" }, { "roboport", "logistic_radius" } }) do
    _, err = robots.plan(robots.inputs(600, 50, RESEARCHED, with(case[1], case[2], 0), NO_BONUS))
    lu.assertEquals(err, { code = "robot_no_prototype" }, case[2])
  end
  _, err = robots.plan(robots.inputs(600, 50, RESEARCHED, PROTOS, { speed = -1, cargo = 0 }))
  lu.assertEquals(err, { code = "robot_no_prototype" })
  _, err = robots.plan(robots.inputs(600, 50, RESEARCHED, PROTOS, { speed = 0, cargo = -1 }))
  lu.assertEquals(err, { code = "robot_no_prototype" })
  _, err = robots.plan(robots.inputs(0, 0, {}, {}, NO_BONUS))
  lu.assertEquals(err, { code = "bad_target" })
  _, err = robots.plan(robots.inputs(600, 0, {}, {}, NO_BONUS))
  lu.assertEquals(err, { code = "bad_distance" })
  _, err = robots.plan(robots.inputs(600, 50, {}, {}, NO_BONUS))
  lu.assertEquals(err, { code = "locked", tech = "logistic-robotics" })
end

TestRobots["test TC#307 원형 값 표 변환은 값을 옮기고 보너스를 더하며 없는 원형은 비운다"] = function()
  local a = robots.inputs(600, 50, RESEARCHED, PROTOS, { speed = 0.35, cargo = 1 }, 100)
  lu.assertEquals({ a.target, a.distance, a.pitch }, { 600, 50, 100 })
  lu.assertAlmostEquals(a.robot.speed, 0.05 * 1.35, 1e-12)
  lu.assertEquals({ a.robot.move, a.robot.tick, a.robot.payload }, { 5000, 50, 2 })
  lu.assertAlmostEquals(a.port.charge, 500000 / 60, 1e-9)
  lu.assertEquals({ a.port.stations, a.port.radius }, { 4, 25 })
  a = robots.inputs(600, 50, RESEARCHED, {}, NO_BONUS)
  lu.assertEquals({ a.robot, a.port }, {})
end

local function locale_keys(lang)
  local keys, section = {}, nil
  for line in io.lines("mod/locale/" .. lang .. "/locale.cfg") do
    local name = line:match("^%[(.+)%]$")
    if name then
      section = name
    else
      local k = line:match("^([^=]+)=")
      if k then keys[section .. "." .. k] = true end
    end
  end
  return keys
end

TestRobots["test TC#308 결과 줄·격자 블록 줄·실패 문구"] = function()
  lu.assertEquals(robots.view(robots.plan(args(600, 50, nil))), { "afl-robots.result", 346, 3, 6 })
  lu.assertEquals(robots.view(robots.plan(args(600, 50, 100))), { "afl-robots.result-block", 346, 3, 6, 4, 50 })
  lu.assertEquals(robots.view({ robots = 1, charging_roboports = 1, mw = 0.04999 }), { "afl-robots.result", 1, 1, 0 })
  lu.assertEquals(robots.view({ robots = 1, charging_roboports = 1, mw = 1.25 }), { "afl-robots.result", 1, 1, 1.3 })
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "afl-robots.result", "afl-robots.result-block", "afl-gui.robots-title",
      "afl-gui.robots-target", "afl-gui.robots-distance", "afl-gui.robots-calc",
      "afl-notice.bad_target", "afl-notice.bad_distance", "afl-notice.locked", "afl-notice.robot_no_prototype" }) do
      lu.assertTrue(keys[k], lang .. " " .. k)
    end
  end
  lu.assertEquals(notice.localise({ code = "bad_distance" }), { "afl-notice.bad_distance" })
  lu.assertEquals(notice.localise({ code = "robot_no_prototype" }), { "afl-notice.robot_no_prototype" })
end

TestRobots["test TC#309 물류 로봇 계획 모듈은 게임 전역을 쓰지 않는다"] = function()
  local text = io.open("mod/core/robots.lua"):read("*a")
  for _, name in ipairs({ "game", "defines", "prototypes", "storage", "helpers", "script" }) do
    lu.assertNil(text:find("%f[%w_]" .. name .. "%f[^%w_]"), name)
  end
  lu.assertTrue(#text > 0)
end
