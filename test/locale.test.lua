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
