local lu = require("luaunit")

TestInput = {}

TestInput["test TC#616 채굴 블록 입력은 생산 블록과 같은 함수로 인서터 회전 속도·손 크기를 읽는다"] = function()
  local calls, defined = 0, false
  for line in io.lines("mod/adapter/input.lua") do
    if line == "local function inserter_speed(input, force)" then defined = true end
    if line == "  inserter_speed(input, force)" then calls = calls + 1 end
  end
  lu.assertTrue(defined)
  lu.assertEquals(calls, 2)
end
