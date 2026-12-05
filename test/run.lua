package.path = "mod/?.lua;test/vendor/?.lua;" .. package.path

local lu = require("luaunit")

-- 순수 Lua 에는 디렉터리 목록 API 가 없다 → git 으로 찾고, 커밋 전(Red) 테스트도 돌도록 미추적 파일을 포함한다.
local list = io.popen('git ls-files --cached --others --exclude-standard -- "test/*.test.lua"')
local count = 0
for path in list:lines() do
  dofile(path)
  count = count + 1
end
list:close()

if count == 0 then
  io.stderr:write("test/**/*.test.lua 를 찾지 못함\n")
  os.exit(1)
end

os.exit(lu.LuaUnit.run())
