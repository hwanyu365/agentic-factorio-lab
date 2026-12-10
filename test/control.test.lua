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

TestControl["test TC#593 블록 칸 다시 그리기는 한 함수만 하고 그 함수가 진행 갱신을 표시하며 틱이 꺼내 갱신한다"] = function()
  local cell = body_of("local function cell_changed(surface, cfg, bx, by)")
  lu.assertTrue(has_line(cell, "  render.cell(surface.index, cfg, bx, by)"))
  lu.assertTrue(has_line(cell, "  progress.mark(storage.progress_dirty, surface.name, force_names())"))
  local direct = 0
  for line in io.lines("mod/control.lua") do
    if line:find("render.cell(", 1, true) then direct = direct + 1 end
  end
  lu.assertEquals(direct, 1)
  for _, path in ipairs({ "mod/adapter/place.lua", "mod/adapter/gui.lua" }) do
    for line in io.lines(path) do lu.assertNil(line:find("render.cell(", 1, true), path) end
  end
  lu.assertTrue(has_line(body_of("local function save_grid(player)"),
    "  progress.mark(storage.progress_dirty, surface.name, force_names())"))
  lu.assertTrue(has_line(body_of("local function refresh_progress()"),
    "  for _, name in ipairs(progress.take(storage.progress_dirty)) do"))
  lu.assertTrue(has_line(body_of("script.on_event(defines.events.on_tick, function()"),
    "  if next(storage.progress_dirty) then refresh_progress() end"))
end

TestControl["test TC#597 연구 대기열 버튼 클릭 배선과 진행 탭 버튼 대상 배선"] = function()
  lu.assertTrue(has_line(body_of("local CLICKS = {"), '  ["afl-queue-research"] = queue_research,'))
  lu.assertTrue(has_line(body_of("local function queue_research(player, element)"),
    "  local plan = tech_queue.plan(element.tags.tech, tech_lookup(force), queued)"))
  lu.assertTrue(has_line(body_of("local function show_progress(player, keep)"),
    "  view.queue = tech_queue.button(judged.goals[judged.next], tech_lookup(player.force))"))
end

TestControl["test TC#602 블록 배치가 예약 뒤 전력 잇기를 부르고 두 배치 경로가 결과를 안내한다"] = function()
  local place = {}
  for line in io.lines("mod/adapter/place.lua") do place[#place + 1] = line end
  lu.assertTrue(has_line(place, "  local linked = M.link_power(player, surface, player.force, base.pole, cells)"))
  lu.assertTrue(has_line(place, "  return cells, nil, skipped, waiting, linked"))
  local run = body_of("function RUN.place(")
  lu.assertTrue(has_line(run, "  if linked then notify(player, nil, linked) end"))
  local directive = body_of("local function directive_handlers(")
  lu.assertTrue(has_line(directive, "      if linked then notify(player, nil, linked) end"))
end

TestControl["test TC#604 틱마다 전력 잇기 대기열 앞 작업을 한 쌍 처리하고 끝나면 안내한다"] = function()
  lu.assertTrue(has_line(body_of("script.on_event(defines.events.on_tick, function()"),
    "  if storage.power_links[1] then step_power_links() end"))
  local step = body_of("local function step_power_links()")
  lu.assertTrue(has_line(step, "  if not place.link_power_step(job) then return end"))
  lu.assertTrue(has_line(step, "  local n = powerlink.result(job.linked, job.failed)"))
end

TestControl["test TC#608 채굴 배치는 고른 블록을 채굴 대상으로 바꾸고 항목 요청을 대상마다 정한다"] = function()
  local place = {}
  for line in io.lines("mod/adapter/place.lua") do place[#place + 1] = line end
  lu.assertTrue(has_line(place, "      i.target = remaining or math.huge"))
  lu.assertTrue(has_line(place, "    return blocks.mining_targets(picked), nil, skipped"))
  lu.assertTrue(has_line(place,
    "    return blocks.new_entry(base, blocks.target_request(request, t), player.force.name, t.origin, t.entities)"))
end

TestControl["test TC#613 정거장 건설·제거는 표면을 1초 판정에 넣고 10초 주기는 블록 항목 표면 전체를 판정한다"] = function()
  local mark = body_of("local function mark_loads(entity)")
  lu.assertTrue(has_line(mark,
    "  if entity.valid and entity.type == \"train-stop\" then storage.loads_dirty[entity.surface.index] = true end"))
  local forget = body_of("local function forget_load(entity)")
  lu.assertTrue(has_line(forget,
    "  if entity.valid and entity.type == \"train-stop\" then storage.closed_loads[entity.unit_number] = nil end"))
  local marks, gone, every, second = 0, false, false, false
  for line in io.lines("mod/control.lua") do
    if line == "  mark_loads(e.entity)" then marks = marks + 1 end
    if line == "  forget_load(e.entity)" then gone = true end
    if line == "  for index in pairs(storage.blocks) do check_loads(index) end" then every = true end
    if line == "  for index in pairs(storage.loads_dirty) do check_loads(index) end" then second = true end
  end
  lu.assertEquals(marks, 2)
  lu.assertTrue(gone)
  lu.assertTrue(every)
  lu.assertTrue(second)
end

TestControl["test TC#632 격자 저장 함수는 저장 안내를 block.saved_notice 로 정한다"] = function()
  local body, inside = {}, false
  for line in io.lines("mod/control.lua") do
    if line:find("^local function save_grid%(") then inside = true end
    if inside then
      body[#body + 1] = line
      if line == "end" then break end
    end
  end
  local wired, plain = false, false
  for _, line in ipairs(body) do
    if line == '  notify(player, "grid_msg", block.saved_notice(cfg))' then wired = true end
    if line:find('code = "grid_saved"', 1, true) then plain = true end
  end
  lu.assertTrue(wired)
  lu.assertFalse(plain)
end

TestControl["test TC#634 청사진이 한 거리만큼 어긋나면 그만큼 옮겨 한 번 다시 놓고 그래도 어긋나면 지운다"] = function()
  local place = {}
  for line in io.lines("mod/adapter/place.lua") do place[#place + 1] = line end
  lu.assertTrue(has_line(place, "  local shift = export.landing_shift(group.items, landed(built), game_direction)"))
  local again = "    built = place_at(job, bp, { x = group.anchor.x - shift.x, y = group.anchor.y - shift.y })"
  lu.assertTrue(has_line(place, again))
  lu.assertTrue(has_line(place, "  if not shift or shift.x ~= 0 or shift.y ~= 0 then"))
end
