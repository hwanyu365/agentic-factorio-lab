local lu = require("luaunit")
local block = require("core.block")
local blocks = require("core.blocks")
local power = require("core.power")
local F = dofile("test/fixtures.lua")

TestPower = {}

local function named(plan, name)
  local out = {}
  for _, e in ipairs(plan.blocks[1].entities) do
    if e.name == name then out[#out + 1] = e end
  end
  return out
end

local function overlaps(a, b)
  return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

local function supplied(e, poles, supply)
  for _, p in ipairs(poles) do
    local cx, cy = p.x + p.w / 2, p.y + p.h / 2
    local area = { x = cx - supply, y = cy - supply, w = 2 * supply, h = 2 * supply }
    if overlaps(e, area) then return true end
  end
  return false
end

local function check_frame(plan, input)
  local L = input.pitch - 10
  local all = plan.blocks[1].entities
  for i, a in ipairs(all) do
    lu.assertTrue(a.x >= 0 and a.y >= 0 and a.x + a.w <= L and a.y + a.h <= L, a.name .. " at " .. a.x .. "," .. a.y)
    for j = i + 1, #all do
      lu.assertFalse(overlaps(a, all[j]), a.name .. " overlaps " .. all[j].name .. " at " .. a.x .. "," .. a.y)
    end
  end
  local poles = named(plan, input.power_pole.name)
  for _, e in ipairs(all) do
    if e.name ~= input.power_pole.name then
      lu.assertTrue(supplied(e, poles, input.power_pole.supply), e.name .. " unpowered at " .. e.x .. "," .. e.y)
    end
  end
end

TestPower["test TC#257 평균 일조 비율과 하루 부족분 비율을 낮밤 값으로 낸다"] = function()
  local a, d = power.day_fractions(F.DAY)
  lu.assertAlmostEquals(a, 0.7, 1e-9)
  lu.assertAlmostEquals(d, 0.168, 1e-9)
  a, d = power.day_fractions({ ticks = 100, dusk = 0.2, evening = 0.4, morning = 0.6, dawn = 0.8 })
  lu.assertAlmostEquals(a, 0.6, 1e-9)
  lu.assertAlmostEquals(d, 0.192, 1e-9)
end

TestPower["test TC#258 필요 축전지 수는 밤 부족분·방전 한도·충전 한도 중 큰 값의 올림이다"] = function()
  lu.assertEquals(power.accumulators_needed(F.power(), 100), 85)
  lu.assertEquals(power.accumulators_needed(F.power({ solar = 4, day = { ticks = 5400, dusk = 0.25, evening = 0.45,
    morning = 0.55, dawn = 0.75 } }), 100), 73)
  lu.assertEquals(power.accumulators_needed(F.power({ solar = 0.5, day = { ticks = 36000, dusk = 0.25, evening = 0.45,
    morning = 0.55, dawn = 0.75 } }), 100), 61)
  local big = { name = "accumulator", w = 2, h = 2, buffer = 5e9, input = 5000, output = 5000 }
  lu.assertEquals(power.accumulators_needed(F.power({ accumulator = big }), 100), 14)
  big.input = 1000
  lu.assertEquals(power.accumulators_needed(F.power({ accumulator = big }), 100), 30)
end

TestPower["test TC#259 변전소 전력 블록은 주기 18 격자 전주와 띠 축전지로 모든 건물을 덮는다"] = function()
  local input = F.power()
  local plan = assert(block.generate(input))
  local poles = named(plan, "substation")
  local at = {}
  for _, p in ipairs(poles) do at[p.x .. "," .. p.y] = true end
  lu.assertEquals(#poles, 25)
  for i = 0, 4 do
    for j = 0, 4 do lu.assertTrue(at[(8 + 18 * i) .. "," .. (8 + 18 * j)], "pole " .. i .. "," .. j) end
  end
  local band = 0
  for _, e in ipairs(named(plan, "accumulator")) do
    if e.y == 8 then band = band + 1 end
  end
  lu.assertEquals(band, 4 + 8 * 4 + 4)
  check_frame(plan, input)
end

TestPower["test TC#260 중형 전주 전력 블록은 띠에 축전지가 없고 이웃 전주 거리가 전선 거리 안이다"] = function()
  local input = F.power({ power_pole = F.MEDIUM_POLE })
  local plan = assert(block.generate(input))
  local poles = named(plan, "medium-electric-pole")
  lu.assertEquals(#poles, 13 * 13)
  lu.assertTrue(#named(plan, "accumulator") > 0)
  local rows = {}
  for _, p in ipairs(poles) do rows[p.y] = true end
  for _, e in ipairs(named(plan, "accumulator")) do
    lu.assertNil(rows[e.y], "accumulator in band at " .. e.x .. "," .. e.y)
  end
  for _, p in ipairs(poles) do
    local near = false
    for _, o in ipairs(poles) do
      local d = math.sqrt((p.x - o.x) ^ 2 + (p.y - o.y) ^ 2)
      if o ~= p and d <= F.MEDIUM_POLE.wire then near = true end
    end
    lu.assertTrue(near, "isolated pole at " .. p.x .. "," .. p.y)
  end
  check_frame(plan, input)
end

local function panel_rows(plan)
  local rows = {}
  for _, e in ipairs(named(plan, "solar-panel")) do rows[e.y] = true end
  return rows
end

TestPower["test TC#261 축전지는 필요 수 이상이고 모자라면 아래 구간부터 태양광 행을 줄인다"] = function()
  local counts = {}
  for name, over in pairs({
    nauvis = {},
    vulcanus = { solar = 4, day = { ticks = 5400, dusk = 0.25, evening = 0.45, morning = 0.55, dawn = 0.75 } },
    gleba = { solar = 0.5, day = { ticks = 36000, dusk = 0.25, evening = 0.45, morning = 0.55, dawn = 0.75 } },
  }) do
    local input = F.power(over)
    local plan = assert(block.generate(input))
    local panels, accs = #named(plan, "solar-panel"), #named(plan, "accumulator")
    lu.assertTrue(accs >= power.accumulators_needed(input, panels), name)
    counts[name] = panels
  end
  lu.assertTrue(counts.nauvis < counts.vulcanus, "nauvis < vulcanus")
  lu.assertTrue(counts.vulcanus < counts.gleba, "vulcanus < gleba")

  local rows = panel_rows(assert(block.generate(F.power())))
  local tops = { 0, 10, 28, 46, 64, 82 }
  local ends = { 8, 26, 44, 62, 80, 90 }
  local cut = {}
  for s = 1, #tops do
    local n = 0
    for y = tops[s], ends[s] - 1 do if rows[y] then n = n + 1 end end
    cut[s] = math.floor((ends[s] - tops[s]) / 3) - n
  end
  lu.assertTrue(cut[#cut] > 0, "bottom segment reduced")
  for s = 2, #cut do
    lu.assertTrue(cut[s] >= cut[s - 1], "segment " .. s .. " reduced no less than the one above")
    lu.assertTrue(cut[s] - cut[1] <= 1, "round robin at segment " .. s)
  end
end

TestPower["test TC#262 블록당 지속 출력은 평균 일조 비율 × 정격이고 모든 블록이 같은 틀이다"] = function()
  local input = F.power({ target = 500, solar = 4 })
  local plan = assert(block.generate(input))
  local panels = #named(plan, "solar-panel")
  lu.assertEquals(plan.panels, panels)
  lu.assertEquals(plan.accumulators, #named(plan, "accumulator"))
  lu.assertAlmostEquals(plan.capacity, 0.7 * panels * 1000 * 4 * 60, 1e-3)
  lu.assertEquals(plan.blocks_needed, math.ceil(500e6 / plan.capacity))
  lu.assertTrue(plan.blocks_needed > 1)
  lu.assertEquals(#plan.blocks, plan.blocks_needed)
  for k = 2, #plan.blocks do lu.assertIs(plan.blocks[k].entities, plan.blocks[1].entities) end
end

TestPower["test TC#263 전력 블록은 지원 행성·해금·태양광 자리가 없으면 거부한다"] = function()
  local space = F.power()
  space.planet = nil
  local _, nowhere = block.generate(space)
  lu.assertEquals(nowhere, { code = "unsupported_planet" })
  for _, planet in ipairs({ "fulgora", "aquilo" }) do
    local _, err = block.generate(F.power({ planet = planet }))
    lu.assertEquals(err, { code = "unsupported_planet", planet = planet })
  end
  local function locked(off)
    local input = F.power({ unlocked_by = {
      ["solar-panel"] = "solar-energy",
      accumulator = "electric-energy-accumulators",
      substation = "electric-energy-distribution-2",
    } })
    input.enabled = setmetatable({}, { __index = function(_, k) return not off[k] end })
    local _, err = block.generate(input)
    return err
  end
  lu.assertEquals(locked({ ["solar-panel"] = true, accumulator = true, substation = true }),
    { code = "locked", tech = "solar-energy" })
  lu.assertEquals(locked({ accumulator = true, substation = true }),
    { code = "locked", tech = "electric-energy-accumulators" })
  lu.assertEquals(locked({ substation = true }), { code = "locked", tech = "electric-energy-distribution-2" })
  local _, err = block.generate(F.power({ pitch = 12 }))
  lu.assertEquals(err, { code = "does_not_fit", reason = "no_panel" })
  _, err = block.generate(F.power({ solar = 0 }))
  lu.assertEquals(err, { code = "does_not_fit", reason = "no_sun" })
end

TestPower["test TC#264 전력 블록 항목은 종류 power 와 전주 해금 수준만 갖는다"] = function()
  local input = F.power()
  local plan = assert(block.generate(input))
  local e = blocks.new_entry(input, { kind = "power", target = 10 }, "player", { x = 0, y = 0 },
    plan.blocks[1].entities)
  lu.assertEquals(e.kind, "power")
  lu.assertEquals(e.level, { pole = "substation" })
  lu.assertEquals(e.machines, 0)
end

TestPower["test TC#266 건물은 해금된 것 중 점수가 가장 큰 것, 같으면 이름순, 없으면 원형 중 가장 작은 것을 고른다"] = function()
  local poles = {
    { name = "substation", score = 18 }, { name = "medium-electric-pole", score = 7 },
    { name = "small-electric-pole", score = 5 }, { name = "big-electric-pole", score = 4 },
  }
  local all = { substation = true, ["medium-electric-pole"] = true, ["small-electric-pole"] = true,
    ["big-electric-pole"] = true }
  lu.assertEquals(power.pick(poles, all).name, "substation")
  lu.assertEquals(power.pick(poles, { ["medium-electric-pole"] = true, ["small-electric-pole"] = true }).name,
    "medium-electric-pole")
  lu.assertEquals(power.pick(poles, {}).name, "big-electric-pole")
  local tie = { { name = "b-pole", score = 7 }, { name = "a-pole", score = 7 } }
  lu.assertEquals(power.pick(tie, { ["a-pole"] = true, ["b-pole"] = true }).name, "a-pole")
  lu.assertEquals(power.pick(tie, {}).name, "a-pole")
  lu.assertNil(power.pick({}, {}))
end

local PICK = { north = { 0, -1 }, south = { 0, 1 }, east = { 1, 0 }, west = { -1, 0 } }

local function key(x, y) return x .. "," .. y end

local function covering(entities, x, y)
  for _, e in ipairs(entities) do
    if x >= e.x and x < e.x + e.w and y >= e.y and y < e.y + e.h then return e end
  end
end

local function cells_of(entities, name)
  local at = {}
  for _, e in ipairs(entities) do
    if e.name == name then
      for x = e.x, e.x + e.w - 1 do
        for y = e.y, e.y + e.h - 1 do at[key(x, y)] = e end
      end
    end
  end
  return at
end

local function by_name(entities, name)
  local out = {}
  for _, e in ipairs(entities) do
    if e.name == name then out[#out + 1] = e end
  end
  return out
end

local function spine_of(input, entities)
  local r = by_name(entities, input.reactor.name)
  table.sort(r, function(a, b) return a.x < b.x end)
  return r, r[1].y + 2
end

TestPower["test TC#359 원자력 블록 출력은 원자로 열·열교환기·터빈 중 최소이고 비율은 원형 값으로 낸다"] = function()
  local input = F.nuclear({ target = 500 })
  local plan = assert(block.generate(input))
  lu.assertAlmostEquals(plan.capacity, 160e6, 1e-3)
  lu.assertEquals(plan.blocks_needed, 4)
  lu.assertEquals(#plan.blocks, 4)
  lu.assertEquals({ plan.reactors, plan.exchangers, plan.turbines }, { 2, 16, 32 })
  lu.assertAlmostEquals(plan.water, 16 * input.exchanger.water, 1e-6)
  lu.assertAlmostEquals(plan.water, 164.948, 1e-3)
  lu.assertAlmostEquals(plan.fuel, 0.6, 1e-9)
  local all = plan.blocks[1].entities
  lu.assertEquals(#by_name(all, "nuclear-reactor"), 2)
  lu.assertEquals(#by_name(all, "heat-exchanger"), 16)
  lu.assertEquals(#by_name(all, "steam-turbine"), 32)
  for i = 2, 4 do lu.assertIs(plan.blocks[i].entities, all) end
  local thin = F.nuclear({ turbine = { name = "steam-turbine", w = 3, h = 5, steam = 40, power = 40 * 485 * 200 } })
  local p2 = assert(block.generate(thin))
  lu.assertEquals(p2.turbines, 48)
  lu.assertEquals(#by_name(p2.blocks[1].entities, "steam-turbine"), 48)
end

TestPower["test TC#360 원자력 블록은 원자로가 열 축 끝에서 맞닿고 열교환기 열 입력이 열 축에, 증기가 터빈 기둥에 닿는다"] = function()
  for _, input in ipairs({ F.nuclear(), F.nuclear({ pitch = 120 }) }) do
    local all = assert(block.generate(input)).blocks[1].entities
    local L = input.pitch - 10
    for i, a in ipairs(all) do
      lu.assertTrue(a.band or (a.x >= 0 and a.y >= 0 and a.x + a.w <= L and a.y + a.h <= L),
        a.name .. " at " .. key(a.x, a.y))
      for j = i + 1, #all do
        lu.assertFalse(overlaps(a, all[j]), a.name .. " overlaps " .. all[j].name .. " at " .. key(a.x, a.y))
      end
    end
    local r, Y = spine_of(input, all)
    lu.assertEquals(#r, 2)
    lu.assertEquals({ r[2].x - r[1].x, r[2].y - r[1].y }, { 5, 0 })
    local heat = cells_of(all, "heat-pipe")
    local hx = by_name(all, "heat-exchanger")
    local west = math.huge
    for _, e in ipairs(hx) do west = math.min(west, e.x) end
    for x = west, r[1].x - 1 do lu.assertNotNil(heat[key(x, Y)], "spine " .. key(x, Y)) end
    for _, e in ipairs(hx) do
      local north = e.direction == "north"
      lu.assertEquals(e.y, north and Y - 2 or Y + 1)
      lu.assertNotNil(heat[key(e.x + 1, north and Y or Y)], "heat input " .. key(e.x, e.y))
      for k = 1, 2 do
        local ty = north and e.y - 5 * k or e.y + 2 + 5 * (k - 1)
        local t = covering(all, e.x + 1, ty + 2)
        lu.assertTrue(t ~= nil and t.name == "steam-turbine" and t.x == e.x and t.y == ty, "turbine " .. key(e.x, ty))
      end
    end
  end
end

local function belt_flow(input, entities, starts)
  local at = cells_of(entities, input.belt.name)
  local seen, queue = {}, {}
  for _, c in ipairs(starts) do
    local k = key(c[1], c[2])
    if at[k] and not seen[k] then seen[k] = true; queue[#queue + 1] = c end
  end
  local i = 1
  while queue[i] do
    local c = queue[i]
    i = i + 1
    local d = PICK[at[key(c[1], c[2])].direction]
    local n = { c[1] + d[1], c[2] + d[2] }
    local k = key(n[1], n[2])
    if at[k] and not seen[k] then seen[k] = true; queue[#queue + 1] = n end
  end
  return seen
end

TestPower["test TC#361 원자력 블록 정거장은 연료봉·물을 원자로·열교환기에, 사용 후 연료봉을 적재 정거장에 잇는다"] = function()
  local input = F.nuclear()
  local all = assert(block.generate(input)).blocks[1].entities
  local names = {}
  for _, e in ipairs(by_name(all, "train-stop")) do names[e.tags.station] = true end
  lu.assertEquals(names, { ["하역 [item=uranium-fuel-cell]"] = true, ["하역 [fluid=water]"] = true, ["적재"] = true })
  local pumps = by_name(all, "pump")
  lu.assertTrue(#pumps > 0)
  local pipes = cells_of(all, "pipe")
  local seen, queue = {}, {}
  for _, p in ipairs(pumps) do
    local k = key(p.x + p.w, p.y)
    lu.assertNotNil(pipes[k], "pump output " .. k)
    if not seen[k] then seen[k] = true; queue[#queue + 1] = { p.x + p.w, p.y } end
  end
  local i = 1
  while queue[i] do
    local c = queue[i]
    i = i + 1
    for _, d in pairs(PICK) do
      local k = key(c[1] + d[1], c[2] + d[2])
      if pipes[k] and not seen[k] then seen[k] = true; queue[#queue + 1] = { c[1] + d[1], c[2] + d[2] } end
    end
  end
  local west = math.huge
  for _, e in ipairs(by_name(all, "heat-exchanger")) do west = math.min(west, e.x) end
  local _, Y = spine_of(input, all)
  lu.assertTrue(seen[key(west - 1, Y - 1)] and seen[key(west - 1, Y + 1)], "water to both exchanger rows")
  for _, e in ipairs(by_name(all, "heat-exchanger")) do
    local wy = e.direction == "north" and Y - 1 or Y + 1
    local left = covering(all, e.x - 1, wy)
    local linked = left ~= nil and (left.name == "pipe" or left.name == "heat-exchanger")
    lu.assertTrue(linked, "water chain " .. key(e.x, e.y))
  end
  local unload, take, give, load = {}, {}, {}, {}
  for _, e in ipairs(by_name(all, input.inserter)) do
    local d = PICK[e.direction]
    local from = covering(all, e.x + d[1], e.y + d[2])
    local to = covering(all, e.x - d[1], e.y - d[2])
    if from and from.name == input.rail then unload[#unload + 1] = { e.x - d[1], e.y - d[2] }
    elseif to and to.name == input.rail then load[#load + 1] = { e.x + d[1], e.y + d[2] }
    elseif to and to.name == "nuclear-reactor" then take[#take + 1] = { e.x + d[1], e.y + d[2] }
    elseif from and from.name == "nuclear-reactor" then give[#give + 1] = { e.x - d[1], e.y - d[2] } end
  end
  lu.assertEquals({ #take, #give }, { 2, 2 })
  lu.assertTrue(#unload > 0 and #load > 0)
  local fuel = belt_flow(input, all, unload)
  for _, c in ipairs(take) do lu.assertTrue(fuel[key(c[1], c[2])], "fuel to " .. key(c[1], c[2])) end
  local spent = belt_flow(input, all, give)
  for _, c in ipairs(load) do lu.assertTrue(spent[key(c[1], c[2])], "spent to " .. key(c[1], c[2])) end
end

TestPower["test TC#362 원자력 블록의 인서터·펌프·터빈은 전주 공급 범위 안이고 전주는 한 망이다"] = function()
  local medium = { name = "medium-electric-pole", supply = 3.5, wire = 9 }
  for _, input in ipairs({ F.nuclear(), F.nuclear({ pole = medium }) }) do
    local all = assert(block.generate(input)).blocks[1].entities
    local poles = by_name(all, input.pole.name)
    for _, name in ipairs({ input.inserter, "pump", "steam-turbine" }) do
      for _, e in ipairs(by_name(all, name)) do
        lu.assertTrue(supplied(e, poles, input.pole.supply), name .. " unpowered at " .. key(e.x, e.y))
      end
    end
    local seen, queue = { [1] = true }, { 1 }
    local i = 1
    while queue[i] do
      local a = poles[queue[i]]
      i = i + 1
      for j, b in ipairs(poles) do
        if not seen[j] and (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 <= input.pole.wire ^ 2 then
          seen[j] = true
          queue[#queue + 1] = j
        end
      end
    end
    lu.assertEquals(#queue, #poles)
  end
end

TestPower["test TC#363 원자력 블록은 지원 행성·해금·틀 자리·블록 수 상한을 검사한다"] = function()
  local _, err = block.generate(F.nuclear({ planet = "fulgora" }))
  lu.assertEquals(err, { code = "unsupported_planet", planet = "fulgora" })
  local order = { "nuclear-reactor", "heat-exchanger", "steam-turbine", "heat-pipe", "pump", "pipe" }
  for i, name in ipairs(order) do
    local input = F.nuclear({ unlocked_by = { [name] = "tech-" .. name } })
    local off = {}
    for j = i, #order do off[order[j]] = true end
    input.enabled = setmetatable({}, { __index = function(_, k) return not off[k] end })
    _, err = block.generate(input)
    lu.assertEquals(err, { code = "locked", tech = "tech-" .. name })
  end
  _, err = block.generate(F.nuclear({ pitch = 60 }))
  lu.assertEquals(err, { code = "does_not_fit", reason = "no_unit" })
  _, err = block.generate(F.nuclear({ reactor = { name = "nuclear-reactor", w = 4, h = 4, power = 40e6, bonus = 1 } }))
  lu.assertEquals(err, { code = "does_not_fit", reason = "no_unit" })
  _, err = block.generate(F.nuclear({ target = 160 * 1001 }))
  lu.assertEquals(err.code, "too_many_blocks")
end

TestPower["test TC#364 원자력 블록 항목은 종류 nuclear 와 전주 해금 수준만 갖는다"] = function()
  local input = F.nuclear()
  local plan = assert(block.generate(input))
  local e = blocks.new_entry(input, { kind = "nuclear", target = 100 }, "player", { x = 0, y = 0 },
    plan.blocks[1].entities)
  lu.assertEquals(e.kind, "nuclear")
  lu.assertEquals(e.level, { pole = "small-electric-pole" })
  lu.assertEquals(e.machines, 0)
end
