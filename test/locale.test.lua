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
