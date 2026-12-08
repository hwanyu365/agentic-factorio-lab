local lu = require("luaunit")

TestControl = {}

TestControl["test TC#499 커서 대기열에는 offer 로만 넣고 그 자리는 블록 계획·초반 배치·증기 전력 셋이다"] = function()
  local defers, offers = 0, {}
  for line in io.lines("mod/control.lua") do
    if line:find("cursor.defer(", 1, true) then defers = defers + 1 end
    local where = line:match('gui%.message%(player, "([%w_]+)", cursor%.offer%(storage%.cursor_pending')
    if where then offers[#offers + 1] = where end
  end
  lu.assertEquals(defers, 0)
  table.sort(offers)
  lu.assertEquals(offers, { "early_msg", "plan_msg", "steam_msg" })
end

TestControl["test TC#519 지시서 실행 함수는 대기 지시서를 꺼낸 뒤 동작 실행 전에 메시지 줄을 비운다"] = function()
  local body, inside = {}, false
  for line in io.lines("mod/control.lua") do
    if line:find("^local function run_directive%(") then inside = true end
    if inside then
      body[#body + 1] = line
      if line == "end" then break end
    end
  end
  local function at(text)
    for i, line in ipairs(body) do
      if line:find(text, 1, true) then return i end
    end
  end
  local take, clear, run = at("bind.take("), at('gui.message(player, "directive_msg", nil)'), at("execute.run(")
  lu.assertNotNil(take)
  lu.assertNotNil(clear)
  lu.assertNotNil(run)
  lu.assertTrue(take < clear and clear < run)
end
