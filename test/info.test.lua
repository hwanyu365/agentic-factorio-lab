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
