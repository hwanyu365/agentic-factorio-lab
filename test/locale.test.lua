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
  for _, reason in ipairs({ "fluid", "too_many_ingredients", "too_many_inputs", "machine_too_big", "no_resource" }) do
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
