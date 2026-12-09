local lu = require("luaunit")

TestInfo = {}

TestInfo["test TC#26 mod/info.json 이 factorio_version 2.1 과 space-age 의존성을 가진다"] = function()
  local f = assert(io.open("mod/info.json", "r"))
  local text = f:read("*a")
  f:close()
  lu.assertStrContains(text, '"factorio_version": "2.1"')
  local deps = text:match('"dependencies"%s*:%s*(%b[])')
  lu.assertNotNil(deps)
  local found = false
  for dep in deps:gmatch('"([^"]*)"') do
    if dep:match("^space%-age") then found = true end
  end
  lu.assertTrue(found)
end

local function section(path, name)
  local out, current = {}, nil
  for line in io.lines(path) do
    current = line:match("^%[(.+)%]$") or current
    local k, v = line:match("^([^=%[]+)=(.+)$")
    if k and current == name then out[k] = v end
  end
  return out
end

TestInfo["test TC#552 모드 이름·설명 로캘이 en·ko 에 있고 info.json 이 en 값과 같다"] = function()
  local f = assert(io.open("mod/info.json", "r"))
  local text = f:read("*a")
  f:close()
  local mod = text:match('"name"%s*:%s*"([^"]+)"')
  for _, lang in ipairs({ "en", "ko" }) do
    local path = "mod/locale/" .. lang .. "/locale.cfg"
    lu.assertNotNil(section(path, "mod-name")[mod], lang)
    lu.assertNotNil(section(path, "mod-description")[mod], lang)
  end
  local en = "mod/locale/en/locale.cfg"
  lu.assertEquals(text:match('"title"%s*:%s*"([^"]+)"'), section(en, "mod-name")[mod])
  lu.assertEquals(text:match('"description"%s*:%s*"([^"]+)"'), section(en, "mod-description")[mod])
end
