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

TestControl["test TC#571 게임 창 닫기 알림은 창 판정이 참일 때 닫기 버튼과 같은 닫기를 부른다"] = function()
  local handler
  for line in io.lines("mod/control.lua") do
    if line:find("on_gui_closed", 1, true) then handler = line end
    if handler and line:find("gui.window_closed(e.element)", 1, true) then
      lu.assertStrContains(line, "then toggle(e) end")
      return
    end
  end
  lu.fail("on_gui_closed 처리에 gui.window_closed 판정이 없다")
end

TestControl["test TC#573 툴바 단축 버튼 처리기는 창 단축 버튼이면 창을 여닫는다"] = function()
  local inside = false
  for line in io.lines("mod/control.lua") do
    if line:find("defines.events.on_lua_shortcut", 1, true) then inside = true end
    if inside and line:find("e.prototype_name == WINDOW", 1, true) then
      lu.assertStrContains(line, "then toggle(e) end")
      return
    end
  end
  lu.fail("on_lua_shortcut 처리에 창 단축 버튼 분기가 없다")
end

TestControl["test TC#577 진행 판정 호출 자리는 모두 시티블록 상태를 넘긴다"] = function()
  local n = 0
  for line in io.lines("mod/control.lua") do
    if line:find("progress.evaluate(", 1, true) or line:find("progress.goals_at(", 1, true) then
      n = n + 1
      lu.assertTrue(line:find("progress_inputs(", 1, true) ~= nil or line:find(", built)", 1, true) ~= nil, line)
    end
  end
  lu.assertEquals(n, 5)
end

TestControl["test TC#582 패널 다시 판정은 진행 탭이 열린 플레이어의 진행 탭도 다시 판정한다"] = function()
  local inside, found = false, false
  for line in io.lines("mod/control.lua") do
    if line:find("^local function update_huds") then inside = true end
    if inside and line:find("gui.progress_open(player)", 1, true) then
      lu.assertStrContains(line, "then show_progress(player, true) end")
      found = true
    end
    if inside and line == "end" then break end
  end
  lu.assertTrue(found)
end

TestControl["test TC#587 창 여닫기는 단축 버튼 켜짐을 창 열림 조회로 맞춘다"] = function()
  local inside, toggled, found = false, false, false
  for line in io.lines("mod/control.lua") do
    if line:find("^local function toggle%(e%)") then inside = true end
    if inside and line == "  gui.toggle(player)" then toggled = true end
    if inside and line:find("set_shortcut_toggled", 1, true) then
      lu.assertEquals(line, "  player.set_shortcut_toggled(WINDOW, gui.window_open(player))")
      lu.assertTrue(toggled, "set_shortcut_toggled must come after gui.toggle")
      found = true
    end
    if inside and line == "end" then break end
  end
  lu.assertTrue(found)
end

TestControl["test TC#589 모드 추가·변경 때 플레이어마다 단축 버튼 켜짐을 창 열림으로 맞춘다"] = function()
  local inside, found = false, false
  for line in io.lines("mod/control.lua") do
    if line:find("^local function start%(%)") then inside = true end
    if inside and line:find("set_shortcut_toggled", 1, true) then
      lu.assertStrContains(line, "player.set_shortcut_toggled(WINDOW, gui.window_open(player))")
      found = true
    end
    if inside and line == "end" then break end
  end
  lu.assertTrue(found)
end

TestControl["test TC#590 시티블록 줄 버튼 클릭은 탭 바꾸기를 부른다"] = function()
  local found = {}
  for line in io.lines("mod/control.lua") do
    for _, name in ipairs({ "afl-rail-grid", "afl-rail-plan" }) do
      if line:find('["' .. name .. '"]', 1, true) then
        lu.assertStrContains(line, 'gui.go_tab(player, "' .. name .. '")')
        found[name] = true
      end
    end
  end
  lu.assertEquals(found, { ["afl-rail-grid"] = true, ["afl-rail-plan"] = true })
end

local function body_of(header)
  local lines, inside = {}, false
  for line in io.lines("mod/control.lua") do
    if line:find(header, 1, true) == 1 then inside = true end
    if inside then lines[#lines + 1] = line end
    if inside and line == "end" then break end
  end
  return lines
end

local function has_line(lines, text)
  for _, line in ipairs(lines) do
    if line == text then return true end
  end
  return false
end

TestControl["test TC#593 블록 항목·상태를 바꾸는 자리마다 진행 갱신을 표시하고 틱이 꺼내 갱신한다"] = function()
  local mark = "progress.mark(storage.progress_dirty, surface.name, "
  local sites = {
    { "local function save_grid(player)", "  " .. mark .. "force_names())" },
    { "local function recount_queued(item)", "  if changed then " .. mark .. "{ entry.force }) end" },
    { "local function upgrade_block(player, surface, bx, by)", "  " .. mark .. "{ entry.force })" },
    { "function RUN.clear(player, surface, _, list)", "  " .. mark .. "force_names())" },
    { "local function claim_placed(e)", "  " .. mark .. "{ entity.force.name })" },
  }
  for _, site in ipairs(sites) do lu.assertTrue(has_line(body_of(site[1]), site[2]), site[1]) end
  local place = {}
  for line in io.lines("mod/adapter/place.lua") do place[#place + 1] = line end
  lu.assertTrue(has_line(place, "  " .. mark .. "{ player.force.name })"))
  lu.assertTrue(has_line(body_of("local function refresh_progress()"),
    "  for _, name in ipairs(progress.take(storage.progress_dirty)) do"))
  lu.assertTrue(has_line(body_of("script.on_event(defines.events.on_tick, function()"),
    "  if next(storage.progress_dirty) then refresh_progress() end"))
end
