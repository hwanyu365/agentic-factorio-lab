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
