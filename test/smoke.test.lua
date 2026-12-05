local lu = require("luaunit")

-- 첫 스펙의 TC 테스트가 생기면 지운다.
TestSmoke = {}

function TestSmoke.test_runner_runs_on_lua52()
  lu.assertEquals(_VERSION, "Lua 5.2")
end
