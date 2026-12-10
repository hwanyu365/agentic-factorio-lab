local lu = require("luaunit")
local validate = require("directive.validate")

local function read_section(path, section)
  local entries, current = {}, nil
  for line in io.lines(path) do
    local name = line:match("^%[(.+)%]$")
    if name then
      current = name
    elseif current == section then
      local k, v = line:match("^([^=]+)=(.+)$")
      if k then entries[k] = v end
    end
  end
  return entries
end

TestLocale = {}

TestLocale["test TC#53 지시서 거부·실행 사유 키마다 en·ko 로캘 문구가 있다"] = function()
  local n = 0
  for _, lang in ipairs({ "en", "ko" }) do
    local entries = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-reason")
    for key in pairs(validate.REASONS) do
      n = n + 1
      lu.assertNotNil(entries[key], lang .. " has no text for " .. key)
    end
  end
  lu.assertTrue(n > 0)
end

TestLocale["test TC#53 지시서 코드가 내는 사유는 모두 사유 키 목록 안에 있다"] = function()
  local found = 0
  for _, path in ipairs({ "mod/directive/validate.lua", "mod/directive/execute.lua" }) do
    for line in io.lines(path) do
      for key in line:gmatch('fail%([^,]+,%s*"([^"]+)"') do
        found = found + 1
        lu.assertTrue(validate.REASONS[key], path .. ": " .. key)
      end
      for key in line:gmatch('reason%s*=%s*"([^"]+)"') do
        found = found + 1
        lu.assertTrue(validate.REASONS[key], path .. ": " .. key)
      end
    end
  end
  lu.assertTrue(found > 0)
end

TestLocale["test TC#515 미리보기 대상 로캘 키가 en·ko 에 있고 매개변수를 쓴다"] = function()
  for _, lang in ipairs({ "en", "ko" }) do
    local entries = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-gui")
    for _, key in ipairs({ "directive-rate", "directive-blocks" }) do
      lu.assertNotNil(entries[key], lang .. " has no text for " .. key)
      lu.assertStrContains(entries[key], "__1__", false, lang .. " " .. key)
    end
  end
end

local notice = require("core.notice")

TestLocale["test TC#80 안내 키마다 en·ko 로캘 문구가 있다"] = function()
  local n = 0
  for _, lang in ipairs({ "en", "ko" }) do
    local entries = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-notice")
    for key in pairs(notice.KEYS) do
      n = n + 1
      lu.assertNotNil(entries[key], lang .. " has no text for " .. key)
    end
  end
  lu.assertTrue(n > 0)
end

TestLocale["test TC#80 지시서 밖 모드 코드가 내는 안내 코드는 모두 안내 키 목록 안에 있다"] = function()
  local list = io.popen('git ls-files --cached --others --exclude-standard -- "mod/*.lua"')
  local found = 0
  for path in list:lines() do
    if not path:match("^mod/directive/") then
      for line in io.lines(path) do
        for _, pattern in ipairs({ 'code%s*=%s*"([^"]+)"', 'notice%s*=%s*"([^"]+)"', 'return nil,%s*"([^"]+)"' }) do
          for key in line:gmatch(pattern) do
            found = found + 1
            local ok = notice.KEYS[key] or key == "does_not_fit"
            lu.assertTrue(ok, path .. ": " .. key)
          end
        end
      end
    end
  end
  list:close()
  lu.assertTrue(found > 0)
end

TestLocale["test TC#80 안내는 코드별 로캘 키와 정한 순서의 값으로 만들어진다"] = function()
  lu.assertEquals(notice.localise({ code = "not_enough_blocks", needed = 3, candidates = 2 }),
    { "afl-notice.not_enough_blocks", 3, 2 })
  lu.assertEquals(notice.localise({ code = "not_enough_clear_blocks", needed = 3, candidates = 4, skipped = 2 }),
    { "afl-notice.not_enough_clear_blocks", 3, 4, 2 })
  lu.assertEquals(notice.localise({ code = "blocks_skipped", count = 2 }), { "afl-notice.blocks_skipped", 2 })
  lu.assertEquals(notice.localise({ code = "not_enough_capacity", target = 1000, total = 600, skipped = 1 }),
    { "afl-notice.not_enough_capacity", 1000, 600, 1 })
  lu.assertEquals(notice.localise({ code = "blocked_tiles", tiles = { "1,2", "3,4" } }),
    { "afl-notice.blocked_tiles", 2 })
  lu.assertEquals(notice.localise({ code = "upgrade_ordered", marked = 4, ghosts = 3, failed = 0 }),
    { "afl-notice.upgrade_ordered", 4, 3, 0 })
  lu.assertEquals(notice.localise({ code = "does_not_fit", reason = "fluid" }), { "afl-notice.does_not_fit-fluid" })
  lu.assertEquals(notice.localise({ code = "does_not_fit", reason = "inputs_pitch", min = 166 }),
    { "afl-notice.does_not_fit-inputs_pitch", 166 })
  lu.assertEquals(notice.localise("no-grid"), { "afl-notice.no-grid" })
  local reasons = {
    "fluid", "too_many_ingredients", "too_many_inputs", "too_many_results", "machine_too_big", "no_resource",
  }
  for _, reason in ipairs(reasons) do
    lu.assertTrue(notice.KEYS["does_not_fit-" .. reason], reason)
  end
end

TestLocale["test TC#433 해금 안내의 값은 해금 기술의 게임 기술 이름이고 기술을 모르면 - 다"] = function()
  lu.assertEquals(notice.localise({ code = "locked", tech = "engine" }),
    { "afl-notice.locked", { "technology-name.engine" } })
  lu.assertEquals(notice.localise({ code = "locked" }), { "afl-notice.locked", "-" })
end

local game_names = dofile("test/fixtures/game_names_ko.lua")
local REF = "__[A-Z]+__[%w_%-]+__"
local COMMON = {
  ["과학"] = true, ["철도"] = true, ["증기"] = true, ["절벽"] = true, ["매립"] = true, ["타일"] = true,
  ["용암"] = true, ["나무"] = true, ["다리"] = true, ["선택 도구"] = true, ["청사진"] = true,
}

local function ko_values()
  local out = {}
  for line in io.lines("mod/locale/ko/locale.cfg") do
    local k, v = line:match("^([^=%[]+)=(.*)$")
    if k then out[#out + 1] = { key = k, value = v } end
  end
  return out
end

local function chars(s)
  return select(2, s:gsub("[^\128-\191]", ""))
end

TestLocale["test TC#425 ko 문구는 참조·작은따옴표 밖에 게임 설비·품목·유체 이름을 글자로 쓰지 않는다"] = function()
  local names = {}
  for _, n in ipairs(game_names.names) do
    if chars(n) > 1 and not COMMON[n] then names[#names + 1] = n end
  end
  lu.assertTrue(#names > 400)
  local found = {}
  for _, e in ipairs(ko_values()) do
    local text = e.value:gsub(REF, ""):gsub("'[^']*'", "")
    for _, n in ipairs(names) do
      if text:find(n, 1, true) then found[#found + 1] = e.key .. ": " .. n end
    end
  end
  lu.assertEquals(found, {})
end

TestLocale["test TC#426 ko 문구의 작은따옴표 안은 게임 기술 이름이거나 참조 하나다"] = function()
  local techs = {}
  for _, n in ipairs(game_names.technologies) do techs[n] = true end
  local bad, seen = {}, 0
  for _, e in ipairs(ko_values()) do
    for q in e.value:gmatch("'([^']*)'") do
      seen = seen + 1
      if not (techs[q] or q:match("^" .. REF .. "$")) then bad[#bad + 1] = e.key .. ": " .. q end
    end
  end
  lu.assertTrue(seen > 0)
  lu.assertEquals(bad, {})
end

TestLocale["test TC#434 기술 이름 조회가 있으면 해금 안내는 조회한 로캘 이름이고 못 찾으면 technology-name 키다"] = function()
  local names = require("core.names")
  names.lookup = function(name)
    if name == "automation-2" then return { "", { "technology-name.automation" }, " 2" } end
  end
  local ok, err = pcall(function()
    lu.assertEquals(notice.localise({ code = "locked", tech = "automation-2" }),
      { "afl-notice.locked", { "", { "technology-name.automation" }, " 2" } })
    lu.assertEquals(notice.localise({ code = "locked", tech = "engine" }),
      { "afl-notice.locked", { "technology-name.engine" } })
  end)
  names.lookup = nil
  assert(ok, err)
end

TestLocale["test TC#491 재료 줄 문구는 라벨 뒤에 목록을 두고 재료마다 아이콘·양 뒤에 분당 단위를 붙인다"] = function()
  local want = {
    en = { ingredients = "Ingredients: __1__", ingredient_rate = "__1__ __2__/min" },
    ko = { ingredients = "재료: __1__", ingredient_rate = "__1__ __2__/분" },
  }
  for lang, texts in pairs(want) do
    local entries = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-notice")
    for key, text in pairs(texts) do lu.assertEquals(entries[key], text, lang .. " " .. key) end
  end
end

TestLocale["test TC#498 강제 놓기 안내는 en·ko 모두 강제 놓기 조작 매크로를 담고 매개변수가 없다"] = function()
  for _, lang in ipairs({ "en", "ko" }) do
    local text = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-notice").cursor_force_place
    lu.assertNotNil(text, lang)
    lu.assertStrContains(text, "__CONTROL__build-ghost__")
    lu.assertNil(text:find("__%d+__"), lang)
  end
  lu.assertEquals(notice.localise("cursor_force_place"), { "afl-notice.cursor_force_place" })
end

local LINE_COLUMNS = 60
-- cfg 값의 줄바꿈은 역슬래시와 n 두 글자이고 게임이 읽을 때 줄바꿈으로 바꾼다.
local CFG_NEWLINE = "\\n"
local WORST = {
  machines = "99999", per_machine = "99999.9", capacity = "99999.9", blocks = "1000",
  panels = "99999", accumulators = "99999", reactors = "9", exchangers = "999", turbines = "999",
  water = "99999.9", fuel = "99.99", waits = "99", fuels = "9",
}
-- 설치본 2.1.25 data/base/locale/ko/base.cfg 의 이름이다.
local KO_NAMES = {
  ["solar-panel"] = "태양 전지판", accumulator = "축전지", ["nuclear-reactor"] = "원자로",
  ["heat-exchanger"] = "열 교환기", ["steam-turbine"] = "증기 터빈", water = "물",
  ["uranium-fuel-cell"] = "우라늄 연료 전지",
}

local function columns(text)
  text = text:gsub("%[%a+=[^%]]+%]", "\1\1\1")
  local n = 0
  for i = 1, #text do
    local b = text:byte(i)
    if b < 0x80 then n = n + 1 elseif b >= 0xC0 then n = n + 2 end
  end
  return n
end

local function worst_text(entries, key)
  local n = { code = key }
  for field, v in pairs(WORST) do n[field] = v end
  local rate = entries.ingredient_rate:gsub("__1__", "[item=x]"):gsub("__2__", "99999.9")
  n.list = rate .. "  " .. rate
  local values = notice.localise(n)
  return (entries[key]:gsub("__(%a+)__([%w%-]+)__", function(_, name)
    return assert(KO_NAMES[name], name)
  end):gsub("__(%d)__", function(i)
    return values[tonumber(i) + 1]
  end))
end

TestLocale["test TC#501 계산 결과 값 목록 줄은 en·ko 모두 최악값에서도 줄마다 결과 라벨 폭 안이다"] = function()
  local keys = {
    "calculated", "power_calculated", "nuclear_calculated", "depot_calculated", "mining_calculated", "ingredients",
  }
  for _, lang in ipairs({ "en", "ko" }) do
    local entries = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-notice")
    for _, key in ipairs(keys) do
      local text = worst_text(entries, key)
      for line in (text .. CFG_NEWLINE):gmatch("(.-)" .. CFG_NEWLINE) do
        lu.assertTrue(columns(line) <= LINE_COLUMNS, lang .. " " .. key .. " " .. columns(line) .. ": " .. line)
      end
    end
  end
end

TestLocale["test TC#501 생산 계산 결과는 기계 수·기계당 양 줄과 블록 용량·블록 수 줄로 나뉜다"] = function()
  for _, lang in ipairs({ "en", "ko" }) do
    local text = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-notice").calculated
    local first, second = text:match("^(.-)" .. CFG_NEWLINE .. "(.*)$")
    lu.assertNotNil(first, lang)
    lu.assertStrContains(first, "__1__")
    lu.assertStrContains(first, "__2__")
    lu.assertStrContains(second, "__3__")
    lu.assertStrContains(second, "__4__")
    lu.assertNil(second:find(CFG_NEWLINE, 1, true), lang)
  end
end

TestLocale["test TC#539 한도 문구는 en·ko 에 있고 생산 결과 둘째 줄 끝에 붙여도 결과 라벨 폭 안이다"] = function()
  for _, lang in ipairs({ "en", "ko" }) do
    local entries = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-notice")
    local longest = ""
    for _, k in ipairs({ "machine", "inserter", "input", "output", "fluid", "station" }) do
      local text = entries["limit-" .. k]
      lu.assertNotNil(text, lang .. " limit-" .. k)
      if columns(text) > columns(longest) then longest = text end
    end
    local second = worst_text(entries, "calculated"):match(CFG_NEWLINE .. "(.*)$")
    local line = second .. " " .. longest
    lu.assertTrue(columns(line) <= LINE_COLUMNS, lang .. " " .. columns(line) .. ": " .. line)
  end
end

TestLocale["test TC#501 폭 판정은 한글을 2칸, 영문·숫자를 1칸, 아이콘을 3칸으로 센다"] = function()
  lu.assertEquals(columns("기계 12"), 7)
  lu.assertEquals(columns("[item=iron-plate] 5"), 5)
end

TestLocale["test TC#550 모드 설정마다 en·ko 이름과 설명이 있다"] = function()
  local names = {}
  for line in io.lines("mod/settings.lua") do
    local n = line:match('name%s*=%s*"(afl%-[^"]+)"')
    if n then names[#names + 1] = n end
  end
  lu.assertTrue(#names > 0)
  for _, lang in ipairs({ "en", "ko" }) do
    local path = "mod/locale/" .. lang .. "/locale.cfg"
    local title, desc = read_section(path, "mod-setting-name"), read_section(path, "mod-setting-description")
    for _, n in ipairs(names) do
      lu.assertNotNil(title[n], lang .. " has no name for " .. n)
      lu.assertNotNil(desc[n], lang .. " has no description for " .. n)
    end
  end
end

TestLocale["test TC#551 모드 아이템마다 en·ko 이름과 설명이 있다"] = function()
  local ITEM_TYPES = { item = true, ["selection-tool"] = true }
  local consts, names, kind = {}, {}, nil
  for line in io.lines("mod/data.lua") do
    local c, v = line:match('^local%s+([%w_]+)%s*=%s*"([^"]+)"')
    if c then consts[c] = v end
    kind = line:match('type%s*=%s*"([^"]+)"') or kind
    local ref = line:match("name%s*=%s*([%w_]+)%s*,")
    local lit = line:match('name%s*=%s*"([^"]+)"')
    local name = lit or (ref and consts[ref])
    if ITEM_TYPES[kind] and name then names[#names + 1] = name end
  end
  lu.assertTrue(#names > 0)
  for _, lang in ipairs({ "en", "ko" }) do
    local path = "mod/locale/" .. lang .. "/locale.cfg"
    local title, desc = read_section(path, "item-name"), read_section(path, "item-description")
    for _, n in ipairs(names) do
      lu.assertNotNil(title[n], lang .. " has no name for " .. n)
      lu.assertNotNil(desc[n], lang .. " has no description for " .. n)
    end
  end
end

TestLocale["test TC#554 선택 도구 버튼 툴팁 키가 en·ko 에 있고 같은 버튼 정의에 달린다"] = function()
  local pairs_ = {
    ["afl-pick-origin"] = "pick-origin", ["afl-pick-rails"] = "pick-rails", ["afl-pick-clear"] = "pick-clear",
  }
  local keys = { "pick-origin-tip", "pick-rails-tip", "place-ghost-tip", "place-cursor-tip", "pick-clear-tip" }
  for _, lang in ipairs({ "en", "ko" }) do
    local entries = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-gui")
    for _, k in ipairs(keys) do lu.assertNotNil(entries[k], lang .. " " .. k) end
  end
  local f = assert(io.open("mod/adapter/gui.lua", "r"))
  local code = f:read("*a")
  f:close()
  local found = 0
  for call in code:gmatch("%.add(%b())") do
    local name = call:match('name%s*=%s*"([^"]+)"')
    local base = name and pairs_[name]
    if base then
      found = found + 1
      lu.assertStrContains(call, 'caption = { "afl-gui.' .. base .. '" }')
      lu.assertStrContains(call, 'tooltip = { "afl-gui.' .. base .. '-tip" }')
    end
  end
  lu.assertEquals(found, 3)
end

local function button_tooltip(name, base, caption)
  caption = caption or base
  for _, lang in ipairs({ "en", "ko" }) do
    local entries = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-gui")
    lu.assertNotNil(entries[base .. "-tip"], lang .. " " .. base .. "-tip")
  end
  local f = assert(io.open("mod/adapter/gui.lua", "r"))
  local code = f:read("*a")
  f:close()
  local found = 0
  for call in code:gmatch("%.add(%b())") do
    if call:match('name%s*=%s*"([^"]+)"') == name then
      found = found + 1
      lu.assertStrContains(call, '{ "afl-gui.' .. caption .. '" }')
      lu.assertStrContains(call, 'tooltip = { "afl-gui.' .. base .. '-tip" }')
    end
  end
  for call in code:gmatch("primary(%b())") do
    if call:match('^%([^,]+,%s*"([^"]+)"') == name then
      found = found + 1
      lu.assertStrContains(call, '{ "afl-gui.' .. caption .. '" }, { "afl-gui.' .. base .. '-tip" }')
    end
  end
  lu.assertEquals(found, 1)
end

TestLocale["test TC#555 상담용 내보내기 버튼에 툴팁이 달린다"] = function()
  button_tooltip("afl-consult-export", "consult-export")
end

TestLocale["test TC#556 상태 내보내기 버튼에 툴팁이 달린다"] = function()
  button_tooltip("afl-export", "export")
end

TestLocale["test TC#557 격자 저장·손 배치 안내 버튼에 툴팁이 달린다"] = function()
  button_tooltip("afl-save-grid", "save-grid")
  button_tooltip("afl-guide-toggle", "guide", "guide-on")
end

TestLocale["test TC#558 지시서 검사·실행·할 일 비우기 버튼에 툴팁이 달린다"] = function()
  button_tooltip("afl-inspect", "inspect")
  button_tooltip("afl-run", "run")
  button_tooltip("afl-todo-clear", "todo-clear")
end

local function call_with(marker)
  local f = assert(io.open("mod/adapter/gui.lua", "r"))
  local code = f:read("*a")
  f:close()
  local found = {}
  for call in code:gmatch("%.add(%b())") do
    if call:find(marker, 1, true) then found[#found + 1] = call end
  end
  lu.assertEquals(#found, 1, marker)
  return found[1]
end

local function tip_keys(keys)
  for _, lang in ipairs({ "en", "ko" }) do
    local entries = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-gui")
    for _, key in ipairs(keys) do lu.assertNotNil(entries[key], lang .. " " .. key) end
  end
end

TestLocale["test TC#559 메가시티 표 블록·채굴 버튼에 툴팁이 달린다"] = function()
  tip_keys({ "city-block-tip", "city-mine-tip" })
  local call = call_with("afl_city = a.kind")
  local tip = 'tooltip = a.kind == "mining" and { "afl-gui.city-mine-tip" } or { "afl-gui.city-block-tip" }'
  lu.assertStrContains(call, tip)
end

TestLocale["test TC#560 업그레이드 승인 버튼에 툴팁이 달린다"] = function()
  tip_keys({ "upgrade-approve-tip" })
  local call = call_with('caption = { "afl-gui.upgrade-approve" }')
  lu.assertStrContains(call, 'tooltip = { "afl-gui.upgrade-approve-tip" }')
end

TestLocale["test TC#561 결과 제공 툴팁 키가 있고 드롭다운이 그 키를 쓴다"] = function()
  tip_keys({ "delivery-tip", "delivery-mining" })
  local f = assert(io.open("mod/adapter/gui.lua", "r"))
  local code = f:read("*a")
  f:close()
  lu.assertStrContains(code, "r.delivery.tooltip = { form.delivery_tip(kind) }")
end

TestLocale["test TC#562 메가시티 연료 고르기에 툴팁이 달린다"] = function()
  tip_keys({ "city-fuel-tip" })
  lu.assertStrContains(call_with('name = "afl-city-fuel"'), 'tooltip = { "afl-gui.city-fuel-tip" }')
end

TestLocale["test TC#563 초반 배치 커서에 쥐기 버튼에 툴팁이 달린다"] = function()
  button_tooltip("afl-early-give", "early-give")
end

TestLocale["test TC#564 증기 전력 커서에 쥐기 버튼에 툴팁이 달린다"] = function()
  button_tooltip("afl-steam-give", "steam-give")
end

TestLocale["test TC#566 진행 패널과 두 줄에 툴팁이 달린다"] = function()
  tip_keys({ "hud-tip" })
  local f = assert(io.open("mod/adapter/gui.lua", "r"))
  local code = f:read("*a")
  f:close()
  local body = code:match("function M%.show_hud%(player, hud%)(.-)\nend\n")
  lu.assertNotNil(body)
  lu.assertStrContains(body, 'frame.tooltip = tip')
  lu.assertStrContains(body, 'frame.title.tooltip = tip')
  lu.assertStrContains(body, 'frame.next.tooltip = tip')
  lu.assertStrContains(body, 'local tip = { "afl-gui.hud-tip" }')
end

TestLocale["test TC#568 진행 탭 새로 고침 버튼에 툴팁이 달린다"] = function()
  button_tooltip("afl-progress-refresh", "progress-refresh")
end

TestLocale["test TC#569 재료 탭 새로 고침 버튼에 툴팁이 달린다"] = function()
  button_tooltip("afl-materials-refresh", "materials-refresh")
end

TestLocale["test TC#570 지시서 승인 체크에 툴팁이 달린다"] = function()
  tip_keys({ "approve-tip" })
  lu.assertStrContains(call_with('caption = { "afl-gui.approve" }'), 'tooltip = { "afl-gui.approve-tip" }')
end

TestLocale["test TC#597 연구 대기열 버튼 문구가 en·ko 에 있다"] = function()
  for _, lang in ipairs({ "en", "ko" }) do
    local entries = read_section("mod/locale/" .. lang .. "/locale.cfg", "afl-gui")
    for _, k in ipairs({ "queue-research", "queue-research-tip" }) do lu.assertNotNil(entries[k], lang .. " " .. k) end
  end
end
