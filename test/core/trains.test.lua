local lu = require("luaunit")
local trains = require("core.trains")
local city = require("core.city")

local LOCO = { weight = 2000, friction = 0.5, air = 0.0075, braking = 10, max_speed = 1.2 }
local WAGON = { weight = 1000, friction = 0.5, air = 0.01, braking = 3, slots = 40 }
local FLUID_WAGON = { weight = 1000, friction = 0.5, air = 0.01, braking = 3, capacity = 50000 }
local COAL = { accel = 1, top = 1 }
local NUCLEAR = { accel = 2.5, top = 1.15 }

local function args(over)
  local a = {
    distance = 300, fuel = COAL, brake_bonus = 1, loco = LOCO, wagon = WAGON, fluid_wagon = FLUID_WAGON,
    stack = function(item) return item ~= "unknown" and 100 or nil end,
  }
  for k, v in pairs(over or {}) do a[k] = v end
  return a
end

TestTrains = {}

TestTrains["test TC#375 주행 틱은 기관차 물리 식을 틱마다 되풀이한 값이다"] = function()
  local c = trains.consist(LOCO, WAGON)
  lu.assertEquals({ c.weight, c.friction, c.braking, c.air }, { 6000, 2.5, 22, 0.0075 })
  for _, case in ipairs({
    { 100, COAL, 457 }, { 300, COAL, 844 }, { 100, NUCLEAR, 287 }, { 300, NUCLEAR, 502 }, { 1000, NUCLEAR, 1036 },
  }) do
    local ticks, top = trains.travel(case[1], c, case[2], 1)
    lu.assertEquals(ticks, case[3], case[1] .. " " .. case[2].accel)
    lu.assertTrue(top <= 1.2 * case[2].top + 1e-12)
  end
  local _, top = trains.travel(1000, c, NUCLEAR, 1)
  lu.assertAlmostEquals(top, 1.38, 1e-9)
  lu.assertEquals(trains.travel(100, c, COAL, 0), 480)
  lu.assertEquals(trains.travel(300, c, COAL, 0), 892)
end

TestTrains["test TC#376 주행 열차 수는 왕복 주행 동안 쌓이는 양을 운반량으로 나눠 올림한 값이다"] = function()
  lu.assertEquals(trains.cargo("item", WAGON, FLUID_WAGON, 100), 16000)
  lu.assertEquals(trains.cargo("fluid", WAGON, FLUID_WAGON), 200000)
  lu.assertEquals(trains.count(600, 16000, 844), 1)
  lu.assertEquals(trains.count(40000, 16000, 844), 2)
  local edge = 16000 * 3600 / (2 * 844)
  lu.assertEquals(trains.count(edge, 16000, 844), 1)
  lu.assertEquals(trains.count(edge * 1.001, 16000, 844), 2)
  local calc, err = trains.calculator(args())
  lu.assertNil(err)
  lu.assertEquals(calc("iron-plate", "item", 600), 1)
  lu.assertEquals(calc("iron-plate", "item", 40000), 2)
  lu.assertEquals(calc("sulfuric-acid", "fluid", 1000), 1)
  lu.assertNil(calc("unknown", "item", 600))
  lu.assertNotNil(trains.calculator(args({ distance = 3000 })))
  for _, d in ipairs({ 0, -1, 3001, math.huge, 0 / 0, "300" }) do
    local f, e = trains.calculator(args({ distance = d }))
    lu.assertNil(f, tostring(d))
    lu.assertEquals(e, { code = "bad_train_distance" }, tostring(d))
  end
  for _, missing in ipairs({ "fuel", "loco", "wagon" }) do
    local a = args()
    a[missing] = nil
    local f = assert(trains.calculator(a))
    lu.assertNil(f("iron-plate", "item", 600), missing)
  end
  local f = assert(trains.calculator(args({ fluid_wagon = false })))
  lu.assertNil(f("sulfuric-acid", "fluid", 1000))
  lu.assertEquals(f("iron-plate", "item", 600), 1)
end

local function locale_keys(lang)
  local keys, section = {}, nil
  for line in io.lines("mod/locale/" .. lang .. "/locale.cfg") do
    local name = line:match("^%[(.+)%]$")
    if name then
      section = name
    else
      local k = line:match("^([^=]+)=")
      if k then
        lu.assertNil(keys[section .. "." .. k], lang .. " duplicate " .. section .. "." .. k)
        keys[section .. "." .. k] = true
      end
    end
  end
  return keys
end

TestTrains["test TC#377 보기 줄마다 열차 수가 담기고 주행 틱은 열차 구성 값마다 한 번 계산한다"] = function()
  local calls = 0
  local real = trains.travel
  trains.travel = function(...)
    calls = calls + 1
    return real(...)
  end
  local f = assert(trains.calculator(args()))
  for i = 1, 30 do f("x" .. i, "item", i * 10) end
  for i = 1, 5 do f("y" .. i, "fluid", i * 10) end
  local heavy = assert(trains.calculator(args({
    fluid_wagon = { weight = 1500, friction = 0.5, air = 0.01, braking = 3, capacity = 50000 },
  })))
  heavy("x", "item", 10)
  heavy("y", "fluid", 10)
  trains.travel = real
  lu.assertEquals(calls, 3)
  local r = {
    rows = { { item = "sulfuric-acid", kind = "fluid", rate = 1000, machines = 2, machine = "chemical-plant" } },
    raw = { { item = "iron-ore", kind = "item", rate = 40000 }, { item = "water", kind = "fluid", rate = 10 } },
  }
  local v = city.view(r, function() return true end, f)
  lu.assertEquals(v.rows[1].trains, 1)
  lu.assertEquals(v.raw[1].trains, 2)
  lu.assertEquals(v.raw[2].trains, 1)
  local none = city.view(r, function() return true end, nil)
  lu.assertNil(none.rows[1].trains)
  lu.assertNil(none.raw[1].trains)
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "afl-gui.city-distance", "afl-gui.city-fuel", "afl-bus.city-trains",
      "afl-bus.city-no-trains", "afl-notice.bad_train_distance" }) do
      lu.assertTrue(keys[k], lang .. " " .. k)
    end
  end
  local text = io.open("mod/core/trains.lua"):read("*a")
  for _, name in ipairs({ "game", "defines", "prototypes", "storage", "helpers", "script" }) do
    lu.assertNil(text:find("%f[%w_]" .. name .. "%f[^%w_]"), name)
  end
end

TestTrains["test TC#452 열차 계산기는 묶음 크기를 품목마다 한 번만 읽고 결과는 처음과 같다"] = function()
  local reads = {}
  local f = assert(trains.calculator(args({
    stack = function(item)
      reads[item] = (reads[item] or 0) + 1
      return item ~= "unknown" and 100 or nil
    end,
  })))
  local first = { f("iron-plate", "item", 600), f("unknown", "item", 600), f("water", "fluid", 600) }
  for _ = 1, 3 do
    lu.assertEquals({ f("iron-plate", "item", 600), f("unknown", "item", 600), f("water", "fluid", 600) }, first)
  end
  lu.assertEquals(first[1], 1)
  lu.assertNil(first[2])
  lu.assertEquals(reads, { ["iron-plate"] = 1, unknown = 1 })
end
