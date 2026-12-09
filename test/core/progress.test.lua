local lu = require("luaunit")
local progress = require("core.progress")

local SCIENCE = {
  "automation-science-pack", "logistic-science-pack", "chemical-science-pack",
  "production-science-pack", "utility-science-pack",
}

local function all_done()
  local researched, production = {}, {}
  for _, stage in ipairs(progress.STAGES) do
    for _, t in ipairs(stage.techs) do researched[t] = true end
    for _, g in ipairs(stage.items) do
      production[g.name] = math.max(production[g.name] or 0, g.target)
    end
  end
  return researched, production, { grid = true, done = 3 }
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

TestProgress = {}

TestProgress["test TC#269 단계 표는 8단계 순서와 단계마다 기술·생산 목표를 갖는다"] = function()
  local ids = {}
  for i, s in ipairs(progress.STAGES) do ids[i] = s.id end
  lu.assertEquals(ids, { "start", "power", "logistics", "oil", "robots", "rail", "science", "megabase" })
  local s = progress.STAGES
  lu.assertEquals(s[1].techs, { "steam-power", "electronics" })
  lu.assertEquals(s[1].items, { { name = "iron-plate", target = 30 }, { name = "copper-plate", target = 15 } })
  lu.assertEquals(s[2].techs, { "automation-science-pack", "automation" })
  lu.assertEquals(s[2].items, { { name = "automation-science-pack", target = 5 } })
  lu.assertEquals(s[3].techs, { "logistic-science-pack", "steel-processing", "electric-mining-drill" })
  lu.assertEquals(s[3].items, {
    { name = "automation-science-pack", target = 30 }, { name = "logistic-science-pack", target = 30 },
  })
  lu.assertEquals(s[4].techs, {
    "oil-processing", "plastics", "advanced-circuit", "sulfur-processing", "engine", "chemical-science-pack",
  })
  lu.assertEquals(s[4].items, { { name = "chemical-science-pack", target = 30 } })
  lu.assertEquals(s[5].techs, { "construction-robotics", "solar-energy", "electric-energy-accumulators" })
  lu.assertEquals(s[5].items, {})
  lu.assertEquals(s[6].techs, { "railway", "automated-rail-transportation" })
  lu.assertEquals(s[6].items, {})
  lu.assertEquals(s[7].techs, { "production-science-pack", "utility-science-pack" })
  lu.assertEquals(s[8].techs, {})
  for i, name in ipairs(SCIENCE) do
    lu.assertEquals(s[7].items[i], { name = name, target = 60 })
    lu.assertEquals(s[8].items[i], { name = name, target = 1000 })
  end
  lu.assertEquals(#s[7].items, 5)
  lu.assertEquals(#s[8].items, 5)
end

TestProgress["test TC#270 연구·생산이 없으면 1단계이고 목표가 모두 미달성이다"] = function()
  local r = progress.evaluate({}, {})
  lu.assertEquals({ r.index, r.stage, r.count, r.complete }, { 1, "start", 8, false })
  lu.assertEquals(r.goals, {
    { kind = "tech", name = "steam-power", done = false },
    { kind = "tech", name = "electronics", done = false },
    { kind = "item", name = "iron-plate", target = 30, current = 0, done = false },
    { kind = "item", name = "copper-plate", target = 15, current = 0, done = false },
  })
end

TestProgress["test TC#271 기술을 다 연구해도 생산 목표 미만이면 그 단계에 머문다"] = function()
  local r = progress.evaluate(
    { ["steam-power"] = true, electronics = true },
    { ["iron-plate"] = 12.5, ["copper-plate"] = 15 }
  )
  lu.assertEquals({ r.index, r.stage }, { 1, "start" })
  lu.assertEquals(r.goals[1].done, true)
  lu.assertEquals(r.goals[2].done, true)
  lu.assertEquals(r.goals[3], { kind = "item", name = "iron-plate", target = 30, current = 12.5, done = false })
  lu.assertEquals(r.goals[4], { kind = "item", name = "copper-plate", target = 15, current = 15, done = true })
end

TestProgress["test TC#272 앞 단계를 채우면 다음 단계, 뒤 단계를 먼저 채워도 채우지 못한 첫 단계다"] = function()
  local researched = { ["steam-power"] = true, electronics = true }
  local production = { ["iron-plate"] = 30, ["copper-plate"] = 20 }
  local r = progress.evaluate(researched, production)
  lu.assertEquals({ r.index, r.stage }, { 2, "power" })
  researched.railway, researched["automated-rail-transportation"] = true, true
  researched["automation-science-pack"], researched.automation = true, true
  production["automation-science-pack"] = 5
  r = progress.evaluate(researched, production)
  lu.assertEquals({ r.index, r.stage }, { 3, "logistics" })
  production["iron-plate"] = 29
  r = progress.evaluate(researched, production)
  lu.assertEquals({ r.index, r.stage }, { 1, "start" })
end

TestProgress["test TC#273 모든 단계를 채우면 마지막 단계·complete 이고 목표가 모두 달성이다"] = function()
  local r = progress.evaluate(all_done())
  lu.assertEquals({ r.index, r.stage, r.complete }, { 8, "megabase", true })
  lu.assertEquals(#r.goals, 5)
  for _, g in ipairs(r.goals) do lu.assertTrue(g.done) end
  local researched, production, built = all_done()
  production["utility-science-pack"] = 999
  r = progress.evaluate(researched, production, built)
  lu.assertEquals({ r.index, r.complete }, { 8, false })
end

TestProgress["test TC#274 진행 탭 줄은 단계 번호·이름, 목표 달성 표시와 이름·현재/목표, 안내 키로 만든다"] = function()
  local v = progress.view(progress.evaluate({ electronics = true }, { ["iron-plate"] = 12.9 }))
  lu.assertEquals(v.title, { "afl-progress.title", 1, 8, { "afl-progress.stage-start" } })
  lu.assertEquals(v.goals[1], { "afl-progress.goal-tech", { "afl-progress.todo" }, { "technology-name.steam-power" } })
  lu.assertEquals(v.goals[2], { "afl-progress.goal-tech", { "afl-progress.done" }, { "technology-name.electronics" } })
  lu.assertEquals(v.goals[3], {
    "afl-progress.goal-item", { "afl-progress.todo" }, { "item-name.iron-plate" }, 12, 30,
  })
  lu.assertEquals(v.hint, { "afl-progress.hint-start" })
  v = progress.view(progress.evaluate(all_done()))
  lu.assertEquals(v.title, { "afl-progress.title-complete", 8, 8, { "afl-progress.stage-megabase" } })
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "title", "title-complete", "goal-tech", "goal-item", "done", "todo" }) do
      lu.assertTrue(keys["afl-progress." .. k], lang .. " " .. k)
    end
    for _, s in ipairs(progress.STAGES) do
      lu.assertTrue(keys["afl-progress.stage-" .. s.id], lang .. " stage " .. s.id)
      lu.assertTrue(keys["afl-progress.hint-" .. s.id], lang .. " hint " .. s.id)
    end
    lu.assertTrue(keys["afl-gui.tab-progress"], lang .. " tab")
    lu.assertTrue(keys["afl-gui.progress-refresh"], lang .. " refresh")
  end
end

TestProgress["test TC#442 생산 목표가 있는 단계만 10분 평균 안내를 낸다"] = function()
  local result = progress.evaluate({}, {})
  lu.assertEquals(progress.view(result).average, { "afl-progress.average" })
  local rail = progress.goals_at(6, {}, {})
  rail.index = 6
  lu.assertNil(progress.view(result, rail).average)
  for _, lang in ipairs({ "en", "ko" }) do
    lu.assertTrue(locale_keys(lang)["afl-progress.average"], lang .. " average")
  end
end

TestProgress["test TC#444 단계 알림은 기록보다 높은 단계에서만 한 번 나온다"] = function()
  local stage3 = { index = 3, count = 8, complete = false }
  local msg, best = progress.advance(nil, stage3)
  lu.assertNil(msg)
  lu.assertEquals(best, 3)
  msg, best = progress.advance(2, stage3)
  lu.assertEquals(msg, { "afl-progress.advanced", 3, 8, { "afl-progress.stage-logistics" } })
  lu.assertEquals(best, 3)
  msg, best = progress.advance(3, { index = 2, count = 8, complete = false })
  lu.assertNil(msg)
  lu.assertEquals(best, 3)
  msg, best = progress.advance(3, stage3)
  lu.assertNil(msg)
  lu.assertEquals(best, 3)
  local done = progress.evaluate(all_done())
  msg, best = progress.advance(8, done)
  lu.assertEquals(msg, { "afl-progress.advanced-all" })
  lu.assertEquals(best, 9)
  msg, best = progress.advance(9, done)
  lu.assertNil(msg)
  lu.assertEquals(best, 9)
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    lu.assertTrue(keys["afl-progress.advanced"], lang .. " advanced")
    lu.assertTrue(keys["afl-progress.advanced-all"], lang .. " advanced-all")
  end
end

local function through_oil()
  local researched, production = {}, {}
  for i = 1, 4 do
    local stage = progress.STAGES[i]
    for _, t in ipairs(stage.techs) do researched[t] = true end
    for _, g in ipairs(stage.items) do production[g.name] = math.max(production[g.name] or 0, g.target) end
  end
  return researched, production
end

TestProgress["test TC#478 4단계를 마친 세력의 다음 단계는 건설 로봇이고 철도는 그 다음이다"] = function()
  local researched, production = through_oil()
  local built = { grid = true, done = 3 }
  local r = progress.evaluate(researched, production)
  lu.assertEquals({ r.index, r.stage }, { 5, "robots" })
  researched.railway, researched["automated-rail-transportation"] = true, true
  r = progress.evaluate(researched, production)
  lu.assertEquals({ r.index, r.stage }, { 5, "robots" })
  researched["construction-robotics"], researched["solar-energy"] = true, true
  researched["electric-energy-accumulators"] = true
  r = progress.evaluate(researched, production, built)
  lu.assertEquals({ r.index, r.stage }, { 7, "science" })
  researched.railway = nil
  r = progress.evaluate(researched, production, built)
  lu.assertEquals({ r.index, r.stage }, { 6, "rail" })
end

TestProgress["test TC#479 단계 번호 기록은 1~4단계를 마친 기록 6 이어도 내려가지 않고 7단계에서 알린다"] = function()
  local researched, production = through_oil()
  local built = { grid = true, done = 3 }
  researched.railway, researched["automated-rail-transportation"] = true, true
  local msg, best = progress.advance(6, progress.evaluate(researched, production, built))
  lu.assertNil(msg)
  lu.assertEquals(best, 6)
  researched["construction-robotics"], researched["solar-energy"] = true, true
  researched["electric-energy-accumulators"] = true
  msg, best = progress.advance(best, progress.evaluate(researched, production, built))
  lu.assertEquals(msg, { "afl-progress.advanced", 7, 8, { "afl-progress.stage-science" } })
  lu.assertEquals(best, 7)
  researched.railway, researched["automated-rail-transportation"] = nil, nil
  msg, best = progress.advance(5, progress.evaluate(researched, production, built))
  lu.assertEquals(msg, { "afl-progress.advanced", 6, 8, { "afl-progress.stage-rail" } })
  lu.assertEquals(best, 6)
end

TestProgress["test TC#276 어댑터 변환은 연구 완료 기술만, 생산 목표 품목마다 통계 값을 담고 통계가 없으면 0 이다"] = function()
  local techs = {
    automation = { researched = true }, railway = { researched = false }, ["steam-power"] = { researched = true },
  }
  lu.assertEquals(progress.researched(techs), { automation = true, ["steam-power"] = true })
  local asked = {}
  local out = progress.production(function(name)
    asked[#asked + 1] = name
    return name == "iron-plate" and 42 or 0
  end)
  local names = {}
  for _, stage in ipairs(progress.STAGES) do
    for _, g in ipairs(stage.items) do names[g.name] = true end
  end
  local expected = {}
  for name in pairs(names) do expected[name] = name == "iron-plate" and 42 or 0 end
  lu.assertEquals(out, expected)
  lu.assertEquals(#asked, 7)
  local zero = progress.production(nil)
  for name in pairs(names) do lu.assertEquals(zero[name], 0) end
  lu.assertEquals(zero["iron-plate"], 0)
end

TestProgress["test TC#337 단계 도구는 §4.1 대로이고 science·megabase 는 메가시티, rail 은 시티블록이다"] = function()
  local tools = {}
  for _, s in ipairs(progress.STAGES) do tools[s.id] = s.tool or false end
  lu.assertEquals(tools, {
    start = "early", power = "steam", logistics = "bus", oil = "oil", rail = "rail", robots = "robots",
    science = "city", megabase = "city",
  })
end

TestProgress["test TC#338 판정은 첫 미달성 목표 순번을 next 로 내고 goals_at 은 다른 단계도 같은 규칙이다"] = function()
  local r = progress.evaluate({ ["steam-power"] = true }, {})
  lu.assertEquals(r.index, 1)
  lu.assertEquals(r.next, 2)
  r = progress.evaluate({ ["steam-power"] = true, electronics = true }, { ["iron-plate"] = 30 })
  lu.assertEquals(r.next, 4)
  lu.assertNil(progress.evaluate(all_done()).next)
  local oil = progress.goals_at(4, { ["oil-processing"] = true, plastics = true }, {})
  lu.assertEquals(#oil.goals, 7)
  lu.assertTrue(oil.goals[1].done)
  lu.assertEquals(oil.next, 3)
  local researched, production, built = all_done()
  lu.assertNil(progress.goals_at(4, researched, production, built).next)
  lu.assertEquals(progress.goals_at(1, {}, {}).goals, progress.evaluate({}, {}).goals)
end

TestProgress["test TC#339 보기는 보이는 단계 제목·다음 할 일 순번·목표 종류별 방법 안내·도구를 담고 로캘 키가 있다"] = function()
  local researched = { ["steam-power"] = true }
  local result = progress.evaluate(researched, {})
  local v = progress.view(result)
  lu.assertEquals(v.title, { "afl-progress.title", 1, 8, { "afl-progress.stage-start" } })
  lu.assertEquals(v.next, 2)
  lu.assertEquals(v.how, { "afl-progress.how-start-tech-electronics" })
  lu.assertEquals(v.tool, "early")
  lu.assertEquals(v.shown, 1)
  local shown = progress.goals_at(4, researched, {})
  shown.index = 4
  v = progress.view(result, shown)
  lu.assertEquals(v.title, { "afl-progress.title-view", 4, 8, { "afl-progress.stage-oil" }, 1 })
  lu.assertEquals(v.next, 1)
  lu.assertEquals(v.how, { "afl-progress.how-oil-tech-oil-processing" })
  lu.assertEquals(v.hint, { "afl-progress.hint-oil" })
  lu.assertEquals(v.tool, "oil")
  lu.assertEquals(v.shown, 4)
  local first = { "afl-progress.goal-tech", { "afl-progress.todo" }, { "technology-name.oil-processing" } }
  lu.assertEquals(v.goals[1], first)
  local power = progress.goals_at(2, { ["automation-science-pack"] = true, automation = true }, {})
  power.index = 2
  lu.assertEquals(progress.view(result, power).how, { "afl-progress.how-power-item-automation-science-pack" })
  local megabase = progress.goals_at(8, researched, {})
  megabase.index = 8
  lu.assertEquals(progress.view(result, megabase).next, 1)
  lu.assertNil(progress.view(result, megabase).how)
  local rail = progress.goals_at(6, researched, {})
  rail.index = 6
  lu.assertEquals(progress.view(result, rail).tool, "rail")
  v = progress.view(progress.evaluate(all_done()))
  lu.assertNil(v.next)
  lu.assertNil(v.how)
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    lu.assertTrue(keys["afl-progress.title-view"], lang .. " title-view")
    lu.assertTrue(keys["afl-progress.next"], lang .. " next")
    lu.assertTrue(keys["afl-gui.progress-stage"], lang .. " progress-stage")
    for i = 1, 7 do
      local s = progress.STAGES[i]
      for _, g in ipairs(progress.goals_at(i, {}, {}).goals) do
        local key = "afl-progress.how-" .. s.id .. "-" .. g.kind .. "-" .. g.name
        lu.assertTrue(keys[key], lang .. " " .. key)
      end
    end
  end
end

TestProgress["test TC#341 패널 보기는 현재 단계 제목과 다음 할 일 줄이고 다음 할 일이 없으면 그 줄이 없다"] = function()
  local h = progress.hud(progress.evaluate({ ["steam-power"] = true }, {}))
  lu.assertEquals(h.title, { "afl-progress.title", 1, 8, { "afl-progress.stage-start" } })
  local line = { "afl-progress.goal-tech", { "afl-progress.todo" }, { "technology-name.electronics" } }
  lu.assertEquals(h.next, { "", { "afl-progress.next" }, " ", line })
  h = progress.hud(progress.evaluate(all_done()))
  lu.assertEquals(h.title, { "afl-progress.title-complete", 8, 8, { "afl-progress.stage-megabase" } })
  lu.assertNil(h.next)
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    lu.assertTrue(keys["mod-setting-name.afl-hud"], lang .. " setting")
    lu.assertTrue(keys["afl-gui.open-window"], lang .. " open-window")
    lu.assertTrue(keys["afl-gui.close-window"], lang .. " close-window")
  end
end

TestProgress["test TC#435 기술 이름 조회가 있으면 목표 줄은 조회한 로캘 이름이고 없으면 technology-name 키다"] = function()
  local names = require("core.names")
  local shown = progress.goals_at(5, {}, {})
  shown.index = 5
  names.lookup = function(name)
    if name == "electric-energy-accumulators" then return { "technology-name.electric-energy-accumulators-1" } end
  end
  local ok, err = pcall(function()
    local v = progress.view(progress.evaluate({}, {}), shown)
    lu.assertEquals(v.goals[3][3], { "technology-name.electric-energy-accumulators-1" })
    lu.assertEquals(v.goals[1][3], { "technology-name.construction-robotics" })
  end)
  names.lookup = nil
  assert(ok, err)
end

local function locale_value(lang, section, key)
  local current
  for line in io.lines("mod/locale/" .. lang .. "/locale.cfg") do
    local name = line:match("^%[(.+)%]$")
    if name then
      current = name
    elseif current == section then
      local k, v = line:match("^([^=]+)=(.*)$")
      if k == key then return v end
    end
  end
end

TestProgress["test TC#477 1단계 안내는 결과 칸이 차기 전에 꺼내라는 구절을 담고 시간 숫자는 담지 않는다"] = function()
  local phrase = { en = "before its output fills up", ko = "결과 칸이 차서 멈추기 전에 손으로 꺼내세요" }
  for lang, want in pairs(phrase) do
    local v = locale_value(lang, "afl-progress", "hint-start")
    lu.assertNotNil(v, lang)
    lu.assertStrContains(v, want, false)
    lu.assertNil(v:match("%d"), lang)
  end
end

TestProgress["test TC#480 건설 로봇 단계 안내는 다음 단계 철도·블록 유령을, 철도 단계 안내는 로봇이 유령을 짓는다는 구절을 담는다"] = function()
  local phrase = {
    en = {
      ["hint-robots"] = "the next stage's rail and block ghosts",
      ["how-robots-tech-solar-energy"] = "in the next stage",
      ["hint-rail"] = "Construction robots build the ghosts",
    },
    ko = {
      ["hint-robots"] = "다음 단계의 철도·블록 유령도 로봇이 짓고",
      ["how-robots-tech-solar-energy"] = "다음 단계에서 시티블록 격자를 정한 뒤",
      ["hint-rail"] = "놓은 유령은 __ENTITY__construction-robot__이 짓습니다",
    },
  }
  for lang, keys in pairs(phrase) do
    for key, want in pairs(keys) do
      local v = locale_value(lang, "afl-progress", key)
      lu.assertNotNil(v, lang .. " " .. key)
      lu.assertStrContains(v, want, false)
    end
  end
end

TestProgress["test TC#525 7단계 기술 목표 방법 안내는 목표 밖 선행 기술과 팩 재료를 담는다"] = function()
  local science = progress.goals_at(7, {}, {})
  science.index = 7
  local how = progress.view(progress.evaluate({}, {}), science).how
  lu.assertEquals(how, { "afl-progress.how-science-tech-production-science-pack" })
  local production, utility = "how-science-tech-production-science-pack", "how-science-tech-utility-science-pack"
  local phrase = {
    en = {
      [production] = { "Productivity module", "Advanced material processing 2", "electric furnaces" },
      [utility] = { "Robotics", "Processing unit", "Low density structure", "flying robot frames" },
    },
    ko = {
      [production] = { "'생산 모듈'", "'고급 원료 가공' 2단계", "__ENTITY__electric-furnace__" },
      [utility] = { "'로봇 공학'", "'처리 유닛'", "'저밀도 구조물'", "__ITEM__flying-robot-frame__" },
    },
  }
  for lang, keys in pairs(phrase) do
    for key, wants in pairs(keys) do
      local v = locale_value(lang, "afl-progress", key)
      lu.assertNotNil(v, lang .. " " .. key)
      for _, want in ipairs(wants) do lu.assertStrContains(v, want, false) end
    end
  end
end

TestProgress["test TC#493 메가시티 목표 기본값은 보이는 단계의 과학 팩 목표다"] = function()
  local want = { 60, 60, 60, 60, 60, 60, 60, 1000 }
  for i, v in ipairs(want) do lu.assertEquals(progress.city_target(i), v, "stage " .. i) end
  for i, stage in ipairs(progress.STAGES) do
    if stage.tool == "city" then
      for _, g in ipairs(stage.items) do lu.assertEquals(g.target, progress.city_target(i), stage.id) end
    end
  end
  local researched, production = {}, {}
  local result = progress.evaluate(researched, production)
  lu.assertEquals(progress.view(result).city_target, 60)
  local shown = progress.goals_at(8, researched, production)
  shown.index = 8
  lu.assertEquals(progress.view(result, shown).city_target, 1000)
end

TestProgress["test TC#494 목표 입력은 모드가 마지막으로 넣은 글자 그대로일 때만 바뀐다"] = function()
  lu.assertEquals({ progress.city_text("60", "60", 1000) }, { "1000", "1000" })
  lu.assertEquals({ progress.city_text("1000", "1000", 60) }, { "60", "60" })
  lu.assertEquals({ progress.city_text("250", "60", 1000) }, { "250", "60" })
  lu.assertEquals({ progress.city_text("", "60", 1000) }, { "", "60" })
  lu.assertEquals({ progress.city_text("60", nil, 1000) }, { "60", nil })
end

TestProgress["test TC#565 패널 클릭 판정은 패널과 그 두 줄만 참이다"] = function()
  lu.assertTrue(progress.hud_part("afl-hud", "left"))
  lu.assertTrue(progress.hud_part("title", "afl-hud"))
  lu.assertTrue(progress.hud_part("next", "afl-hud"))
  lu.assertFalse(progress.hud_part("title", "afl-window"))
  lu.assertFalse(progress.hud_part("afl-open", "mod_gui_button_flow"))
  lu.assertFalse(progress.hud_part("", nil))
end

local function through_robots()
  local researched, production = through_oil()
  for i = 5, 6 do
    for _, t in ipairs(progress.STAGES[i].techs) do researched[t] = true end
  end
  return researched, production
end

TestProgress["test TC#574 6단계는 격자와 다 지은 블록 3개를 채워야 끝난다"] = function()
  local researched, production = through_robots()
  local r = progress.evaluate(researched, production)
  lu.assertEquals({ r.index, r.stage, r.next }, { 6, "rail", 3 })
  lu.assertEquals(r.goals[3], { kind = "grid", name = "grid", done = false })
  lu.assertEquals(r.goals[4], { kind = "blocks", name = "blocks", target = 3, current = 0, done = false })
  r = progress.evaluate(researched, production, { grid = false, done = 3 })
  lu.assertEquals({ r.index, r.next }, { 6, 3 })
  r = progress.evaluate(researched, production, { grid = true, done = 2 })
  lu.assertEquals({ r.index, r.next }, { 6, 4 })
  lu.assertEquals(r.goals[4], { kind = "blocks", name = "blocks", target = 3, current = 2, done = false })
  r = progress.evaluate(researched, production, { grid = true, done = 3 })
  lu.assertEquals({ r.index, r.stage }, { 7, "science" })
  r = progress.evaluate(researched, production, { grid = true, done = 4 })
  lu.assertEquals(r.index, 7)
  researched.railway = nil
  r = progress.evaluate(researched, production, { grid = true, done = 3 })
  lu.assertEquals({ r.index, r.next }, { 6, 1 })
  local kinds = {}
  for _, g in ipairs(progress.goals_at(6, {}, {}).goals) do kinds[#kinds + 1] = g.kind end
  lu.assertEquals(kinds, { "tech", "tech", "grid", "blocks" })
  lu.assertEquals(#progress.goals_at(5, {}, {}).goals, 3)
end

TestProgress["test TC#575 격자·블록 목표 줄과 방법 안내 키"] = function()
  local researched, production = through_robots()
  local v = progress.view(progress.evaluate(researched, production))
  lu.assertEquals(v.goals[3], { "afl-progress.goal-grid", { "afl-progress.todo" } })
  lu.assertEquals(v.goals[4], { "afl-progress.goal-blocks", { "afl-progress.todo" }, 0, 3 })
  lu.assertEquals(v.how, { "afl-progress.how-rail-grid-grid" })
  lu.assertNil(v.average)
  v = progress.view(progress.evaluate(researched, production, { grid = true, done = 1 }))
  lu.assertEquals(v.goals[3], { "afl-progress.goal-grid", { "afl-progress.done" } })
  lu.assertEquals(v.goals[4], { "afl-progress.goal-blocks", { "afl-progress.todo" }, 1, 3 })
  lu.assertEquals(v.how, { "afl-progress.how-rail-blocks-blocks" })
end

TestProgress["test TC#576 시티블록 상태는 종류마다 done 수를 더한다"] = function()
  lu.assertEquals(progress.built(nil, false), { grid = false, done = 0, building = 0 })
  lu.assertEquals(progress.built({}, true), { grid = true, done = 0, building = 0 })
  local summary = {
    production = { done = 2, planned = 1 }, mining = { done = 1, building = 4 }, depot = { planned = 1 },
  }
  lu.assertEquals(progress.built(summary, true), { grid = true, done = 3, building = 6 })
end

TestProgress["test TC#578 격자·블록 목표 로캘 키"] = function()
  for _, lang in ipairs({ "en", "ko" }) do
    local keys = locale_keys(lang)
    for _, k in ipairs({ "goal-grid", "goal-blocks", "how-rail-grid-grid", "how-rail-blocks-blocks" }) do
      lu.assertTrue(keys["afl-progress." .. k], lang .. " " .. k)
    end
  end
end

TestProgress["test TC#580 보기의 current 는 판정의 현재 단계다"] = function()
  local result = progress.evaluate({ ["steam-power"] = true }, {})
  lu.assertEquals(progress.view(result).current, 1)
  local shown = progress.goals_at(4, {}, {})
  shown.index = 4
  local v = progress.view(result, shown)
  lu.assertEquals({ v.shown, v.current }, { 4, 1 })
end

TestProgress["test TC#584 짓는 중 블록은 표시만 하고 판정에 넣지 않는다"] = function()
  local summary = {
    production = { done = 1, building = 1, empty = 2 }, depot = { planned = 1 }, mining = { done = 1 },
  }
  lu.assertEquals(progress.built(summary, true), { grid = true, done = 2, building = 2 })
  lu.assertEquals(progress.built(nil, false), { grid = false, done = 0, building = 0 })
  local researched, production = through_robots()
  local r = progress.evaluate(researched, production, { grid = true, done = 2, building = 5 })
  lu.assertEquals(r.index, 6)
  lu.assertEquals(r.goals[4], { kind = "blocks", name = "blocks", target = 3, current = 2, building = 5, done = false })
end

TestProgress["test TC#585 블록 목표 줄은 짓는 중이 있으면 그 수를 함께 보인다"] = function()
  local researched, production = through_robots()
  local v = progress.view(progress.evaluate(researched, production, { grid = true, done = 1, building = 2 }))
  lu.assertEquals(v.goals[4], { "afl-progress.goal-blocks-building", { "afl-progress.todo" }, 1, 3, 2 })
  v = progress.view(progress.evaluate(researched, production, { grid = true, done = 1, building = 0 }))
  lu.assertEquals(v.goals[4], { "afl-progress.goal-blocks", { "afl-progress.todo" }, 1, 3 })
  for _, lang in ipairs({ "en", "ko" }) do
    lu.assertTrue(locale_keys(lang)["afl-progress.goal-blocks-building"], lang)
  end
end

TestProgress["test TC#592 갱신 표시는 나우비스 표면의 세력만 표시한다"] = function()
  local dirty = {}
  progress.mark(dirty, "nauvis", { "player", "enemy" })
  lu.assertEquals(dirty, { player = true, enemy = true })
  dirty = {}
  progress.mark(dirty, "vulcanus", { "player" })
  lu.assertEquals(dirty, {})
  progress.mark(dirty, "platform-1", { "player" })
  lu.assertEquals(dirty, {})
end

TestProgress["test TC#593 갱신 대상 꺼내기는 표시된 세력을 한 번씩 이름순으로 내고 표시를 비운다"] = function()
  local dirty = {}
  progress.mark(dirty, "nauvis", { "player", "enemy", "player" })
  lu.assertEquals(progress.take(dirty), { "enemy", "player" })
  lu.assertEquals(dirty, {})
  lu.assertEquals(progress.take(dirty), {})
end
