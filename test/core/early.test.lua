local lu = require("luaunit")
local early = require("core.early")
local notice = require("core.notice")
local export = require("core.export")
local cursor = require("core.cursor")

local function args(over)
  local a = {
    resource = "iron-ore", target = 30, mining_time = 1,
    drill = {
      name = "burner-mining-drill", w = 2, h = 2, speed = 0.25, out = { x = -0.35, y = -1.3 }, energy = 150000,
    },
    furnace = { name = "stone-furnace", w = 2, h = 2, speed = 1 },
    smelt = { energy = 3.2, amount = 1 },
    chest = { name = "wooden-chest" },
    fuel = 4000000,
  }
  for k, v in pairs(over or {}) do a[k] = v end
  return a
end

local function count(entities, name)
  local n = 0
  for _, e in ipairs(entities) do
    if e.name == name then n = n + 1 end
  end
  return n
end

local function drills(entities)
  local out = {}
  for _, e in ipairs(entities) do
    if e.name == "burner-mining-drill" then out[#out + 1] = e end
  end
  return out
end

local function inside(p, e)
  return p.x > e.x and p.x < e.x + e.w and p.y > e.y and p.y < e.y + e.h
end

local function overlaps(a, b)
  return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

local function output_point(d, out)
  local cx, cy = d.x + d.w / 2, d.y + d.h / 2
  if d.direction == "south" then return { x = cx - out.x, y = cy - out.y } end
  return { x = cx + out.x, y = cy + out.y }
end

local function check_layout(r, out)
  for i, a in ipairs(r.entities) do
    for j = i + 1, #r.entities do
      lu.assertFalse(overlaps(a, r.entities[j]), a.name .. " " .. i .. " / " .. r.entities[j].name .. " " .. j)
    end
  end
  local ds = drills(r.entities)
  local top = ds[1].y
  for _, d in ipairs(ds) do
    local p = output_point(d, out)
    local hits = 0
    for _, e in ipairs(r.entities) do
      if e.name ~= d.name and inside(p, e) then hits = hits + 1 end
    end
    lu.assertEquals(hits, 1, d.x .. "," .. d.y)
    lu.assertEquals(d.direction, d.y == top and "north" or "south")
    lu.assertEquals(d.x % d.w, 0)
    lu.assertTrue(d.y == top or d.y == top + d.h)
  end
  for i, e in ipairs(r.entities) do
    if e.name == "stone-furnace" then
      local d = r.entities[i - 1]
      lu.assertEquals(e.x, d.x)
      lu.assertEquals(e.y, d.direction == "north" and d.y - e.h or d.y + d.h)
    end
  end
end

TestEarly = {}

TestEarly["test TC#286 철 광석 30 은 쌍당 15·2쌍, 31 은 3쌍, 45 는 3쌍(위 줄 2, 아래 줄 1)이고 드릴·용광로 수가 쌍 수다"] = function()
  local r = early.generate(args())
  lu.assertEquals({ r.pairs, r.per_pair }, { 2, 15 })
  lu.assertEquals(r.drills, { name = "burner-mining-drill", count = 2 })
  lu.assertEquals(r.receivers, { name = "stone-furnace", count = 2 })
  lu.assertEquals(early.generate(args({ target = 31 })).pairs, 3)
  r = early.generate(args({ target = 45 }))
  lu.assertEquals(r.pairs, 3)
  lu.assertEquals({ count(r.entities, "burner-mining-drill"), count(r.entities, "stone-furnace") }, { 3, 3 })
  local north, south = 0, 0
  for _, d in ipairs(drills(r.entities)) do
    if d.direction == "north" then north = north + 1 else south = south + 1 end
  end
  lu.assertEquals({ north, south }, { 2, 1 })
end

TestEarly["test TC#287 철 광석은 드릴 출력 위치가 짝 건물 하나 안에 있고, 건물끼리 겹치지 않으며 위 줄은 북쪽·아래 줄은 남쪽이다"] = function()
  local out = args().drill.out
  for target = 1, 150, 7 do
    check_layout(early.generate(args({ target = target })), out)
  end
end

TestEarly["test TC#288 돌은 나무 상자로 받고 쌍당 생산이 드릴 채굴량이며, 용광로가 더 느리면 용광로 제련량이다"] = function()
  local r = early.generate(args({ resource = "stone", target = 30 }))
  lu.assertEquals({ r.pairs, r.per_pair }, { 2, 15 })
  lu.assertEquals(r.receivers, { name = "wooden-chest", count = 2 })
  lu.assertEquals(count(r.entities, "stone-furnace"), 0)
  check_layout(r, args().drill.out)
  r = early.generate(args({ resource = "copper-ore", target = 30, smelt = { energy = 6.4, amount = 1 } }))
  lu.assertEquals({ r.pairs, r.per_pair }, { 4, 9.375 })
  r = early.generate(args({ mining_time = 2, target = 30 }))
  lu.assertEquals({ r.pairs, r.per_pair }, { 4, 7.5 })
end

TestEarly["test TC#289 목표·자원·쌍 수 상한·원형 값 실패는 각 코드로 거부한다"] = function()
  for _, target in ipairs({ 0, -5, "abc", math.huge, 0 / 0 }) do
    local r, err = early.generate(args({ target = target }))
    lu.assertNil(r)
    lu.assertEquals(err, { code = "bad_target" })
  end
  local a = args()
  a.target = nil
  local _, err = early.generate(a)
  lu.assertEquals(err, { code = "bad_target" })
  _, err = early.generate(args({ resource = "uranium-ore" }))
  lu.assertEquals(err, { code = "unsupported_resource" })
  lu.assertEquals(early.generate(args({ target = 750 })).pairs, 50)
  _, err = early.generate(args({ target = 751 }))
  lu.assertEquals(err, { code = "early_too_many", max = 50 })
  for _, case in ipairs({
    { "iron-ore", "mining_time" }, { "iron-ore", "drill" }, { "copper-ore", "furnace" }, { "iron-ore", "smelt" },
    { "stone", "chest" }, { "coal", "fuel" },
  }) do
    a = args({ resource = case[1] })
    a[case[2]] = nil
    _, err = early.generate(a)
    lu.assertEquals(err, { code = "early_no_prototype" }, case[1] .. " " .. case[2])
  end
  for _, case in ipairs({ { "iron-ore", "out" }, { "coal", "energy" } }) do
    a = args({ resource = case[1] })
    a.drill[case[2]] = nil
    _, err = early.generate(a)
    lu.assertEquals(err, { code = "early_no_prototype" }, case[1] .. " drill." .. case[2])
  end
  a = args({ resource = "coal" })
  a.chest = nil
  lu.assertNotNil(early.generate(a))
  a = args()
  a.fuel, a.drill.energy = nil, nil
  lu.assertNotNil(early.generate(a))
  a = args({ resource = "coal" })
  a.furnace, a.smelt = nil, nil
  lu.assertNotNil(early.generate(a))
  a = args()
  a.chest = nil
  lu.assertNotNil(early.generate(a))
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

TestEarly["test TC#290 결과 줄은 드릴 수·받는 건물 이름·수·쌍당 생산이고, 실패 코드마다 안내 문구가 있으며, 문구 키가 en·ko 에 있다"] = function()
  local v = early.view(early.generate(args({ target = 45 })))
  lu.assertEquals(v, {
    "afl-early.result", 3, { "entity-name.burner-mining-drill" }, { "entity-name.stone-furnace" }, 3, 15,
  })
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "afl-early.result", "afl-gui.early-title", "afl-gui.early-target", "afl-gui.early-give",
      "afl-notice.bad_target", "afl-notice.unsupported_resource", "afl-notice.early_too_many",
      "afl-notice.early_no_prototype", "afl-notice.cursor-not-empty" }) do
      lu.assertTrue(keys[k], lang .. " " .. k)
    end
  end
  lu.assertEquals(notice.localise({ code = "early_too_many", max = 50 }), { "afl-notice.early_too_many", 50 })
end

TestEarly["test TC#415 가진 수를 넘기면 결과 줄 아래 가진/필요 줄이 붙고 모자라면 손 제작 안내 키다"] = function()
  local r = early.generate(args({ target = 30 }))
  local drill, furnace = { "entity-name.burner-mining-drill" }, { "entity-name.stone-furnace" }
  local result = { "afl-early.result", 2, drill, furnace, 2, 15 }
  lu.assertEquals(early.view(r, { drills = 1, receivers = 1 }),
    { "", result, "\n", { "afl-early.short", drill, 1, 2, furnace, 1, 2 } })
  lu.assertEquals(early.view(r, { drills = 2, receivers = 1 }),
    { "", result, "\n", { "afl-early.short", drill, 2, 2, furnace, 1, 2 } })
  lu.assertEquals(early.view(r, { drills = 3, receivers = 2 }),
    { "", result, "\n", { "afl-early.have", drill, 3, 2, furnace, 2, 2 } })
  lu.assertEquals(early.view(r), result)
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "afl-early.have", "afl-early.short" }) do lu.assertTrue(keys[k], lang .. " " .. k) end
  end
end

TestEarly["test TC#417 석탄은 마주 보는 드릴 두 대가 한 쌍이고 각 드릴 출력이 짝 드릴 안에 들며 받는 건물이 없다"] = function()
  local r = early.generate(args({ resource = "coal", target = 30 }))
  lu.assertEquals({ r.pairs, r.per_pair }, { 2, 25.5 })
  lu.assertEquals(r.drills, { name = "burner-mining-drill", count = 4 })
  lu.assertNil(r.receivers)
  lu.assertEquals(#r.entities, 4)
  local out = args().drill.out
  for target = 1, 150, 7 do
    r = early.generate(args({ resource = "coal", target = target }))
    lu.assertEquals(#r.entities, 2 * r.pairs)
    for i, a in ipairs(r.entities) do
      lu.assertEquals(a.name, "burner-mining-drill")
      for j = i + 1, #r.entities do lu.assertFalse(overlaps(a, r.entities[j]), i .. "/" .. j) end
    end
    for i = 1, #r.entities, 2 do
      local top, bottom = r.entities[i], r.entities[i + 1]
      lu.assertEquals({ top.direction, bottom.direction }, { "south", "north" })
      lu.assertEquals({ top.x, bottom.x, bottom.y }, { bottom.x, top.x, top.y + top.h })
      lu.assertTrue(inside(output_point(top, out), bottom))
      lu.assertTrue(inside(output_point(bottom, out), top))
    end
  end
end

TestEarly["test TC#418 석탄 결과 줄은 드릴 수·두 대당 생산이고 가진 수 줄은 드릴만이다"] = function()
  local r = early.generate(args({ resource = "coal", target = 30 }))
  local drill = { "entity-name.burner-mining-drill" }
  local result = { "afl-early.result-self", 4, drill, 25.5 }
  lu.assertEquals(early.view(r), result)
  lu.assertEquals(early.view(r, { drills = 1 }), { "", result, "\n", { "afl-early.short-self", drill, 1, 4 } })
  lu.assertEquals(early.view(r, { drills = 4 }), { "", result, "\n", { "afl-early.have-self", drill, 4, 4 } })
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "afl-early.result-self", "afl-early.have-self", "afl-early.short-self" }) do
      lu.assertTrue(keys[k], lang .. " " .. k)
    end
  end
end

TestEarly["test TC#419 원형 값 변환은 드릴 최대 소비 전력과 석탄 연료 값을 옮긴다"] = function()
  local a = early.inputs("coal", 30, {
    drill = { name = "burner-mining-drill", tile_width = 2, tile_height = 2, mining_speed = 0.25,
      vector_to_place_result = { -0.35, -1.3 }, max_energy_usage = 2500 },
    fuel = { fuel_value = 4000000 },
  })
  lu.assertEquals({ a.drill.energy, a.fuel }, { 150000, 4000000 })
end

TestEarly["test TC#421 철·구리·돌은 배치 전체의 분당 석탄 소비를 내고 석탄·값 없음은 내지 않는다"] = function()
  local furnace = { name = "stone-furnace", w = 2, h = 2, speed = 1, energy = 90000 }
  lu.assertEquals(early.generate(args({ furnace = furnace })).fuel_per_min, 7.2)
  lu.assertAlmostEquals(early.generate(args({ furnace = furnace, target = 45 })).fuel_per_min, 10.8, 1e-9)
  lu.assertEquals(early.generate(args({ resource = "stone" })).fuel_per_min, 4.5)
  lu.assertNil(early.generate(args({ resource = "coal", furnace = furnace })).fuel_per_min)
  lu.assertNil(early.generate(args()).fuel_per_min)
  local a = args({ furnace = furnace })
  a.fuel = nil
  lu.assertNil(early.generate(a).fuel_per_min)
  a = args({ resource = "stone" })
  a.drill.energy = nil
  lu.assertNil(early.generate(a).fuel_per_min)
end

TestEarly["test TC#422 연료 줄은 결과 줄과 가진 수 줄 사이에 오고 소수 둘째 자리로 반올림한다"] = function()
  local r = early.generate(args({ furnace = { name = "stone-furnace", w = 2, h = 2, speed = 1, energy = 90000 } }))
  local drill, furnace = { "entity-name.burner-mining-drill" }, { "entity-name.stone-furnace" }
  local result, fuel = { "afl-early.result", 2, drill, furnace, 2, 15 }, { "afl-early.fuel", 7.2 }
  lu.assertEquals(early.view(r), { "", result, "\n", fuel })
  lu.assertEquals(early.view(r, { drills = 1, receivers = 1 }),
    { "", result, "\n", fuel, "\n", { "afl-early.short", drill, 1, 2, furnace, 1, 2 } })
  r.fuel_per_min = 2.0 / 3
  lu.assertEquals(early.view(r), { "", result, "\n", { "afl-early.fuel", 0.67 } })
  for _, lang in ipairs({ "en", "ko" }) do lu.assertTrue(locale_keys(lang)["afl-early.fuel"], lang) end
end

TestEarly["test TC#423 원형 값 변환은 용광로 최대 소비 전력을 옮긴다"] = function()
  local a = early.inputs("iron-ore", 30, {
    furnace = { name = "stone-furnace", tile_width = 2, tile_height = 2, crafting_speed = 1, max_energy_usage = 1500 },
  })
  lu.assertEquals(a.furnace.energy, 90000)
end

local function slotted(over)
  local a = args(over)
  a.furnace.slots, a.chest.slots, a.drill.fuel_slots = a.furnace.slots or 1, 16, 1
  a.stack = ({ ["iron-ore"] = 100, ["copper-ore"] = 100, stone = 50, coal = 50 })[a.resource]
  return a
end

TestEarly["test TC#473 받는 건물 결과 칸과 석탄 드릴 연료 칸이 가득 차는 시간은 칸 용량을 받는 분당 양으로 나눈 값이다"] = function()
  lu.assertAlmostEquals(early.generate(slotted()).full_min, 100 / 15, 1e-9)
  lu.assertAlmostEquals(early.generate(slotted({ target = 45 })).full_min, 100 / 15, 1e-9)
  lu.assertAlmostEquals(early.generate(slotted({ resource = "stone" })).full_min, 800 / 15, 1e-9)
  lu.assertAlmostEquals(early.generate(slotted({ resource = "coal" })).full_min, 50 / 12.75, 1e-9)
  lu.assertAlmostEquals(early.generate(slotted({ resource = "copper-ore", furnace = {
    name = "stone-furnace", w = 2, h = 2, speed = 0.5, slots = 2 } })).full_min, 200 / 9.375, 1e-9)
  lu.assertNil(early.generate(args()).full_min)
  for _, case in ipairs({ { "iron-ore", "furnace" }, { "stone", "chest" }, { "coal", "drill" } }) do
    local a = slotted({ resource = case[1] })
    a.stack = nil
    lu.assertNil(early.generate(a).full_min, case[1] .. " stack")
    a = slotted({ resource = case[1] })
    a[case[2]][case[2] == "drill" and "fuel_slots" or "slots"] = nil
    lu.assertNil(early.generate(a).full_min, case[1] .. " slots")
  end
end

TestEarly["test TC#474 가득 참 줄은 결과 줄 바로 다음에 오고 소수 첫째 자리로 반올림한다"] = function()
  local a = slotted()
  a.furnace.energy = 90000
  local r = early.generate(a)
  local drill, furnace = { "entity-name.burner-mining-drill" }, { "entity-name.stone-furnace" }
  local result, full = { "afl-early.result", 2, drill, furnace, 2, 15 }, { "afl-early.full", furnace, 6.7 }
  local fuel = { "afl-early.fuel", 7.2 }
  lu.assertEquals(early.view(r), { "", result, "\n", full, "\n", fuel })
  lu.assertEquals(early.view(r, { drills = 2, receivers = 2 }),
    { "", result, "\n", full, "\n", fuel, "\n", { "afl-early.have", drill, 2, 2, furnace, 2, 2 } })
  r = early.generate(slotted({ resource = "stone" }))
  lu.assertEquals(early.view(r)[4], { "afl-early.full", { "entity-name.wooden-chest" }, 53.3 })
  r = early.generate(slotted({ resource = "coal" }))
  local self_result = { "afl-early.result-self", 4, drill, 25.5 }
  local self_full = { "afl-early.full-self", drill, 3.9 }
  lu.assertEquals(early.view(r), { "", self_result, "\n", self_full })
  lu.assertEquals(early.view(r, { drills = 1 }),
    { "", self_result, "\n", self_full, "\n", { "afl-early.short-self", drill, 1, 4 } })
  r.full_min = nil
  lu.assertEquals(early.view(r), self_result)
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "afl-early.full", "afl-early.full-self" }) do lu.assertTrue(keys[k], lang .. " " .. k) end
  end
end

TestEarly["test TC#475 원형 값 변환은 결과 칸·상자 칸·드릴 연료 칸 수와 받는 품목 한 칸 용량을 옮긴다"] = function()
  local a = early.inputs("iron-ore", 30, {
    drill = { name = "burner-mining-drill", tile_width = 2, tile_height = 2, mining_speed = 0.25,
      vector_to_place_result = { -0.35, -1.3 }, fuel_inventory_size = 1 },
    furnace = { name = "stone-furnace", tile_width = 2, tile_height = 2, crafting_speed = 1,
      result_inventory_size = 1 },
    chest = { name = "wooden-chest", inventory_size = 16 },
    item = { stack_size = 100 },
  })
  lu.assertEquals({ a.drill.fuel_slots, a.furnace.slots, a.chest.slots, a.stack }, { 1, 1, 16, 100 })
  lu.assertEquals(early.inputs("stone", 30, { chest = { name = "wooden-chest" } }).chest, { name = "wooden-chest" })
end

TestEarly["test TC#291 초반 배치 모듈은 게임 전역을 쓰지 않는다"] = function()
  local text = io.open("mod/core/early.lua"):read("*a")
  for _, name in ipairs({ "game", "defines", "prototypes", "storage", "helpers", "script" }) do
    lu.assertNil(text:find("%f[%w_]" .. name .. "%f[^%w_]"), name)
  end
  lu.assertTrue(#text > 0)
end

TestEarly["test TC#293 원형 값 표를 생성기 입력으로 옮기고, 원형이 없는 항목은 비운다"] = function()
  local protos = {
    resource = { mining_time = 1 },
    drill = { name = "burner-mining-drill", tile_width = 2, tile_height = 2, mining_speed = 0.25,
      vector_to_place_result = { x = -0.35, y = -1.3 }, max_energy_usage = 2500 },
    furnace = { name = "stone-furnace", tile_width = 2, tile_height = 2, crafting_speed = 1 },
    recipe = { energy = 3.2, products = { { name = "iron-plate", amount = 1 } } },
    chest = { name = "wooden-chest" },
    fuel = { fuel_value = 4000000 },
  }
  lu.assertEquals(early.inputs("iron-ore", 30, protos), args())
  protos.drill.vector_to_place_result = { -0.35, -1.3 }
  lu.assertEquals(early.inputs("iron-ore", 30, protos), args())
  local a = early.inputs("coal", 30, { resource = protos.resource, drill = protos.drill, chest = protos.chest })
  lu.assertEquals({ a.furnace, a.smelt, a.chest }, { nil, nil, { name = "wooden-chest" } })
  a = early.inputs("iron-ore", 30, {})
  lu.assertEquals({ a.mining_time, a.drill, a.furnace, a.smelt, a.chest, a.fuel }, {})
  lu.assertEquals(early.SMELT, { ["iron-ore"] = "iron-plate", ["copper-ore"] = "copper-plate" })
end

TestEarly["test TC#294 초반 배치 커서 결과는 종류 early 로 청사진 하나가 되고, 지연 틱 실패는 결과의 알림 자리로 간다"] = function()
  local r = early.generate(args())
  local result = early.cursor_result(r)
  lu.assertEquals(result.kind, "early")
  lu.assertEquals(result.where, "early_msg")
  local bp = export.cursor_result(result.plan, result.kind)
  lu.assertEquals(bp.type, "blueprint")
  lu.assertEquals(#bp.entities, #r.entities)
  local pending, seen, reported = {}, {}, {}
  cursor.defer(pending, 1, 10, result)
  cursor.step(pending, 11, function() return nil, { code = "x" } end, function(index, got)
    seen[#seen + 1] = { index, got.where }
    return function() end, function(e) reported[#reported + 1] = { got.where, e } end, function() return true end
  end)
  lu.assertEquals(seen, { { 1, "early_msg" } })
  lu.assertEquals(reported, { { "early_msg", { code = "x" } } })
  lu.assertNil(pending[1])
  cursor.defer(pending, 1, 20, result)
  local function on(index, got)
    seen[#seen + 1] = { index, got.where }
    return function() end, function() end, function() return true end
  end
  cursor.step(pending, 21, function() return { lists = { {} } } end, on)
  cursor.step(pending, 22, function() end, on)
  lu.assertEquals(seen, { { 1, "early_msg" }, { 1, "early_msg" }, { 1, "early_msg" } })
end
