local lu = require("luaunit")
local steam = require("core.steam")
local notice = require("core.notice")
local export = require("core.export")

local function args(over)
  local a = {
    target = 3, researched = { ["steam-power"] = true, electronics = true },
    pump = { name = "offshore-pump", water = 1200 },
    boiler = { name = "boiler", w = 3, h = 2, steam = 60, water = 6 },
    engine = { name = "steam-engine", w = 3, h = 5, steam = 30, mw = 0.9 },
    pole = { name = "small-electric-pole", supply = 2.5, wire = 7.5 },
    pipe = "pipe",
    fuel = 4000000,
  }
  for k, v in pairs(over or {}) do a[k] = v end
  return a
end

local function of(entities, name)
  local out = {}
  for _, e in ipairs(entities) do
    if e.name == name then out[#out + 1] = e end
  end
  return out
end

local function overlaps(a, b)
  return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

TestSteam = {}

TestSteam["test TC#295 3MW 는 보일러 2·기관 4·펌프 1·최대 3.6MW·석탄 45/분, 1MW 는 보일러 1·기관 2, 36MW 는 보일러 20"] = function()
  local r = steam.generate(args())
  lu.assertEquals({ r.pumps, r.boilers, r.engines }, { 1, 2, 4 })
  lu.assertAlmostEquals(r.max_mw, 3.6, 1e-9)
  lu.assertAlmostEquals(r.coal_per_min, 45, 1e-9)
  lu.assertEquals({ r.poles, r.pipes }, { 1, 1 })
  r = steam.generate(args({ target = 1 }))
  lu.assertEquals({ r.boilers, r.engines, r.poles, r.pipes }, { 1, 2, 1, 0 })
  r = steam.generate(args({ target = 36 }))
  lu.assertEquals({ r.boilers, r.engines, r.poles, r.pipes }, { 20, 40, 10, 10 })
  lu.assertEquals(#of(r.entities, "steam-engine"), 40)
  lu.assertEquals(#of(r.entities, "boiler"), 20)
  lu.assertEquals(#of(r.entities, "offshore-pump"), 1)
end

TestSteam["test TC#296 펌프는 첫 보일러 물 연결 칸에 서향, 보일러 줄은 맞붙거나 파이프로 이어지고, 기관은 같은 열 위로 맞붙으며 겹치지 않는다"] = function()
  for _, target in ipairs({ 1, 3, 7, 36 }) do
    local r = steam.generate(args({ target = target }))
    local boilers, engines = of(r.entities, "boiler"), of(r.entities, "steam-engine")
    local pump = of(r.entities, "offshore-pump")[1]
    table.sort(boilers, function(a, b) return a.x < b.x end)
    lu.assertEquals(pump.direction, "west")
    lu.assertEquals({ pump.x + pump.w, pump.y }, { boilers[1].x, boilers[1].y + 1 })
    for i, b in ipairs(boilers) do
      lu.assertEquals(b.direction, "north")
      lu.assertEquals(b.y, boilers[1].y)
      if i > 1 then
        local gap = b.x - (boilers[i - 1].x + b.w)
        lu.assertTrue(gap == 0 or gap == 1, "gap " .. gap)
        if gap == 1 then
          local pipe = false
          for _, p in ipairs(of(r.entities, "pipe")) do
            if p.x == b.x - 1 and p.y == b.y + 1 then pipe = true end
          end
          lu.assertTrue(pipe, "pipe before boiler " .. i)
        end
      end
      local col = {}
      for _, e in ipairs(engines) do
        if e.x == b.x then col[#col + 1] = e end
      end
      lu.assertEquals(#col, 2)
      table.sort(col, function(p, q) return p.y > q.y end)
      lu.assertEquals(col[1].y + col[1].h, b.y)
      lu.assertEquals(col[2].y + col[2].h, col[1].y)
      for _, e in ipairs(col) do lu.assertEquals(e.direction, "north") end
    end
    local allowed = { ["offshore-pump"] = true, boiler = true, ["steam-engine"] = true, ["small-electric-pole"] = true,
      pipe = true }
    for i, a in ipairs(r.entities) do
      lu.assertTrue(allowed[a.name], a.name)
      for j = i + 1, #r.entities do lu.assertFalse(overlaps(a, r.entities[j]), i .. "/" .. j) end
    end
  end
end

TestSteam["test TC#297 모든 기관이 전주 공급 범위와 겹치고 이웃 전주 거리가 전선 거리 이내다"] = function()
  local a = args()
  for _, target in ipairs({ 1, 3, 5, 36 }) do
    local r = steam.generate(args({ target = target }))
    local poles = of(r.entities, "small-electric-pole")
    lu.assertEquals(#poles, r.poles)
    for _, e in ipairs(of(r.entities, "steam-engine")) do
      local hit = false
      for _, p in ipairs(poles) do
        local cx, cy, s = p.x + 0.5, p.y + 0.5, a.pole.supply
        if overlaps(e, { x = cx - s, y = cy - s, w = 2 * s, h = 2 * s }) then hit = true end
      end
      lu.assertTrue(hit, e.x .. "," .. e.y)
    end
    table.sort(poles, function(p, q) return p.x < q.x end)
    for i = 2, #poles do
      local dx, dy = poles[i].x - poles[i - 1].x, poles[i].y - poles[i - 1].y
      lu.assertTrue(dx * dx + dy * dy <= a.pole.wire * a.pole.wire)
    end
  end
end

TestSteam["test TC#298 목표·보일러 상한·미연구·원형 값 실패는 각 코드로 거부한다"] = function()
  for _, target in ipairs({ 0, -1, "abc", math.huge, 0 / 0 }) do
    local r, err = steam.generate(args({ target = target }))
    lu.assertNil(r)
    lu.assertEquals(err, { code = "bad_target" })
  end
  local _, err = steam.generate(args({ target = 165.6 }))
  lu.assertEquals(err, { code = "steam_too_many", max = 91 })
  lu.assertEquals(steam.generate(args({ target = 163.8 })).boilers, 91)
  _, err = steam.generate(args({ target = 37, pump = { name = "offshore-pump", water = 120 } }))
  lu.assertEquals(err, { code = "steam_too_many", max = 20 })
  _, err = steam.generate(args({ researched = { electronics = true } }))
  lu.assertEquals(err, { code = "locked", tech = "steam-power" })
  _, err = steam.generate(args({ researched = { ["steam-power"] = true } }))
  lu.assertEquals(err, { code = "locked", tech = "electronics" })
  for _, key in ipairs({ "pump", "boiler", "engine", "pole", "pipe", "fuel" }) do
    local a = args()
    a[key] = nil
    _, err = steam.generate(a)
    lu.assertEquals(err, { code = "steam_no_prototype" }, key)
  end
  local a = args()
  a.engine.mw = nil
  _, err = steam.generate(a)
  lu.assertEquals(err, { code = "steam_no_prototype" })
  a = args()
  a.boiler.water = nil
  _, err = steam.generate(a)
  lu.assertEquals(err, { code = "steam_no_prototype" })
  _, err = steam.generate(args({ target = 0, researched = {} }))
  lu.assertEquals(err, { code = "bad_target" })
  _, err = steam.generate(args({ researched = {}, pump = false }))
  lu.assertEquals(err, { code = "locked", tech = "steam-power" })
  _, err = steam.generate(args({ target = 99, pump = false }))
  lu.assertEquals(err, { code = "steam_no_prototype" })
end

TestSteam["test TC#299 원형 값 표 → 입력 변환이 증기량·출력을 계산하고 원형이 없는 항목은 비운다"] = function()
  local protos = {
    pump = { name = "offshore-pump", pumping_speed = 20 },
    boiler = { name = "boiler", tile_width = 3, tile_height = 2, max_energy_usage = 30000, target_temperature = 165 },
    engine = { name = "steam-engine", tile_width = 3, tile_height = 5, fluid_usage_per_tick = 0.5,
      maximum_temperature = 165, effectivity = 1 },
    water_temperature = 15, steam_heat_capacity = 200, water_heat_capacity = 2000,
    pole = { name = "small-electric-pole", supply_area_distance = 2.5, max_wire_distance = 7.5 },
    pipe = "pipe",
    fuel_value = 4000000,
  }
  local a = steam.inputs(3, { ["steam-power"] = true, electronics = true }, protos)
  local want = args()
  lu.assertEquals({ a.target, a.researched, a.pump, a.pole, a.pipe, a.fuel },
    { want.target, want.researched, want.pump, want.pole, want.pipe, want.fuel })
  lu.assertEquals({ a.boiler.name, a.boiler.w, a.boiler.h }, { "boiler", 3, 2 })
  lu.assertAlmostEquals(a.boiler.steam, 60, 1e-9)
  lu.assertAlmostEquals(a.boiler.water, 6, 1e-9)
  lu.assertEquals({ a.engine.name, a.engine.w, a.engine.h, a.engine.steam }, { "steam-engine", 3, 5, 30 })
  lu.assertAlmostEquals(a.engine.mw, 0.9, 1e-9)
  protos.water_heat_capacity = nil
  a = steam.inputs(3, {}, protos)
  lu.assertAlmostEquals(a.boiler.steam, 60, 1e-9)
  lu.assertNil(a.boiler.water)
  a = steam.inputs(3, {}, {})
  lu.assertEquals({ a.pump, a.boiler, a.engine, a.pole, a.pipe, a.fuel }, {})
  a = steam.inputs(3, {}, { boiler = protos.boiler, engine = protos.engine })
  lu.assertEquals({ a.boiler, a.engine }, {})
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

TestSteam["test TC#300 결과 줄·실패 문구·커서 결과(steam, steam_msg)"] = function()
  local r = steam.generate(args())
  lu.assertEquals(steam.view(r), {
    "afl-steam.result", 1, 2, 4, 1, 1, 3.6, 45,
  })
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "afl-steam.result", "afl-gui.steam-title", "afl-gui.steam-target", "afl-gui.steam-give",
      "afl-notice.bad_target", "afl-notice.steam_too_many", "afl-notice.locked", "afl-notice.steam_no_prototype",
      "afl-notice.cursor-not-empty" }) do
      lu.assertTrue(keys[k], lang .. " " .. k)
    end
  end
  lu.assertEquals(notice.localise({ code = "steam_too_many", max = 20 }), { "afl-notice.steam_too_many", 20 })
  local odd = {
    pumps = 1, boilers = 1, engines = 2, poles = 1, pipes = 0, max_mw = 1.8000000000000003, coal_per_min = 22.4,
  }
  lu.assertEquals(steam.view(odd), { "afl-steam.result", 1, 1, 2, 1, 0, 1.8, 22 })
  local result = steam.cursor_result(r)
  lu.assertEquals({ result.kind, result.where }, { "steam", "steam_msg" })
  local bp = export.cursor_result(result.plan, result.kind)
  lu.assertEquals(bp.type, "blueprint")
  lu.assertEquals(#bp.entities, #r.entities)
end

TestSteam["test TC#301 증기 전력 모듈은 게임 전역을 쓰지 않는다"] = function()
  local text = io.open("mod/core/steam.lua"):read("*a")
  for _, name in ipairs({ "game", "defines", "prototypes", "storage", "helpers", "script" }) do
    lu.assertNil(text:find("%f[%w_]" .. name .. "%f[^%w_]"), name)
  end
  lu.assertTrue(#text > 0)
end
