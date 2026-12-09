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

TestControl["test TC#533 지시서 검사 함수는 거부 분기에서 메시지 전에 대기 지시서를 버리고 창 미리보기를 비운다"] = function()
  local body, inside = {}, false
  for line in io.lines("mod/control.lua") do
    if line:find("^local function inspect_directive%(") then inside = true end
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
  local fail, drop, reject = at("if not result.ok then"), at("bind.drop("), at("gui.reject(")
  local msg, pend = at('gui.message(player, "directive_msg", msg)'), at("bind.pend(")
  lu.assertNotNil(fail)
  lu.assertNotNil(drop)
  lu.assertNotNil(reject)
  lu.assertNotNil(msg)
  lu.assertTrue(fail < drop and drop < msg and fail < reject and reject < msg and msg < pend)
end

TestControl["test TC#571 메가시티 창의 닫기 알림은 닫기 버튼과 같은 닫기를 부른다"] = function()
  local body, inside = {}, false
  for line in io.lines("mod/control.lua") do
    if line:find("on_gui_closed", 1, true) then inside = true end
    if inside then
      body[#body + 1] = line
      if line == "end)" then break end
    end
  end
  local text = table.concat(body, "\n")
  lu.assertStrContains(text, "e.element.name == gui.WINDOW")
  lu.assertStrContains(text, "toggle(")
end
