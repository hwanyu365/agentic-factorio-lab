local lu = require("luaunit")

TestGui = {}

local element

local function child(parent, spec)
  local e = element(spec)
  e.parent = parent
  local kids = rawget(parent, "children")
  kids[#kids + 1] = e
  return e
end

function element(spec)
  local e = { children = {}, valid = true, tabs = {} }
  for k, v in pairs(spec) do e[k] = v end
  e.style = { name = spec.style }
  e.add = function(s) return child(e, s) end
  e.add_tab = function(tab, content) e.tabs[#e.tabs + 1] = { tab = tab, content = content } end
  e.clear = function() e.children = {} end
  e.destroy = function()
    e.valid = false
    for _, c in ipairs(rawget(e, "children")) do c.destroy() end
  end
  return setmetatable(e, {
    __index = function(self, name)
      for _, c in ipairs(rawget(self, "children")) do
        if c.name == name and c.valid then return c end
      end
    end,
  })
end

local function open_window(setup)
  local env = setmetatable({
    storage = { players = {}, grids = {} },
    prototypes = { item = {}, recipe = {}, entity = {}, fluid = {}, recipe_category = {} },
  }, { __index = _G })
  local gui = assert(loadfile("mod/adapter/gui.lua", "t", env))()
  local player = {
    index = 1,
    gui = { screen = element({}), top = element({}), left = element({}) },
    display_resolution = { width = 1920, height = 1009 },
    display_scale = 1,
    surface = { name = "nauvis", index = 1 },
  }
  if setup then setup(env) end
  gui.toggle(player)
  return player.gui.screen[gui.WINDOW], env.storage.players[1].refs, gui, player, env
end

local function scroll_ancestor(e)
  local p = e.parent
  while p do
    if p.type == "scroll-pane" then return p end
    p = p.parent
  end
end

local function each(e, fn)
  fn(e)
  for _, c in ipairs(rawget(e, "children")) do each(c, fn) end
end

TestGui["test TC#470 창 안에는 스크롤 창 안의 스크롤 창이 없고, 메가시티 결과 표는 진행 탭 내용 스크롤 안에 있다"] = function()
  local frame, r = open_window()
  local scrolls = 0
  each(frame, function(e)
    if e.type == "scroll-pane" then
      scrolls = scrolls + 1
      lu.assertTrue(scroll_ancestor(e) == nil, "scroll-pane inside scroll-pane")
    end
  end)
  lu.assertEquals(scrolls, #r.pane.tabs)
  lu.assertTrue(scroll_ancestor(r.city_table) == r.pane.tabs[1].content, "city table outside progress tab scroll")
end

local function shown(e)
  while e do
    if e.visible == false then return false end
    e = e.parent
  end
  return true
end

local function find(root, pred)
  local found
  each(root, function(e) if not found and pred(e) then found = e end end)
  return found
end

local PICKS = { recipe = "afl-recipe", resource = "afl-resource", product = "afl-product" }
local LABELS = { recipe = "afl-gui.recipe", resource = "afl-gui.resource", product = "afl-gui.product" }

local function visible_picks(frame)
  local out = {}
  for key, name in pairs(PICKS) do
    local input = find(frame, function(e) return e.name == name end)
    local label = find(frame, function(e)
      return e.type == "label" and type(e.caption) == "table" and e.caption[1] == LABELS[key]
    end)
    lu.assertNotNil(input, name)
    lu.assertNotNil(label, LABELS[key])
    lu.assertEquals(shown(label), shown(input), key .. " label and input differ")
    if shown(input) then out[key] = true end
  end
  return out
end

TestGui["test TC#482 블록 계획 탭 고르기와 라벨은 종류에 맞게 보이고 숨긴 값은 그대로다"] = function()
  local frame, r, gui, player = open_window()
  lu.assertEquals(visible_picks(frame), { recipe = true, product = true })
  r.recipe.elem_value = "iron-gear-wheel"
  r.product.elem_value = "heavy-oil"
  r.kind.selected_index = 2
  gui.kind_changed(player)
  lu.assertEquals(visible_picks(frame), { resource = true })
  r.kind.selected_index = 5
  gui.kind_changed(player)
  lu.assertEquals(visible_picks(frame), {})
  r.kind.selected_index = 1
  gui.kind_changed(player)
  lu.assertEquals(visible_picks(frame), { recipe = true, product = true })
  lu.assertEquals(r.recipe.elem_value, "iron-gear-wheel")
  lu.assertEquals(r.product.elem_value, "heavy-oil")
end

TestGui["test TC#482 마지막 입력 채굴로 열거나 진행 탭 채굴 버튼으로 채우면 자원만 보인다"] = function()
  local frame = open_window(function(env)
    env.storage.players[1] = { last_input = { kind = "mining", target = 30 } }
  end)
  lu.assertEquals(visible_picks(frame), { resource = true })
  local frame2, _, gui, player = open_window(function(env)
    env.prototypes.entity["iron-ore"] = { type = "resource" }
  end)
  lu.assertTrue(gui.city_fill(player, { afl_city = "mining", name = "iron-ore", target = 60 }))
  lu.assertEquals(visible_picks(frame2), { resource = true })
end

TestGui["test TC#482 레시피·자원 라벨 키는 en·ko 로캘에 있다"] = function()
  for _, lang in ipairs({ "en", "ko" }) do
    local keys, current = {}, nil
    for line in io.lines("mod/locale/" .. lang .. "/locale.cfg") do
      local section = line:match("^%[(.+)%]$")
      if section then current = section elseif current == "afl-gui" then
        local k = line:match("^([^=]+)=.+$")
        if k then keys[k] = true end
      end
    end
    lu.assertTrue(keys.recipe, lang .. " recipe")
    lu.assertTrue(keys.resource, lang .. " resource")
  end
end

local function hint_shown(r)
  return shown(r.directive_hint)
end

TestGui["test TC#485 붙여넣기 안내는 글상자 입력과 메시지·미리보기·결과 줄에 따라 보이고 숨는다"] = function()
  local _, r, gui, player = open_window()
  lu.assertNotNil(r.directive_hint)
  lu.assertTrue(hint_shown(r))
  r.directive_text.text = "{ \"schema\""
  gui.directive_text_changed(player)
  lu.assertFalse(hint_shown(r))
  r.directive_text.text = "  "
  gui.directive_text_changed(player)
  lu.assertTrue(hint_shown(r))
  gui.message(player, "directive_msg", "bad-json")
  lu.assertFalse(hint_shown(r))
  gui.message(player, "directive_msg", nil)
  lu.assertTrue(hint_shown(r))
  gui.fill_preview(player, { { index = 1, type = "todo" } }, 1)
  lu.assertFalse(hint_shown(r))
  gui.fill_preview(player, nil)
  lu.assertTrue(hint_shown(r))
  gui.fill_preview(player, { { index = 1, type = "todo" } }, 2)
  gui.fill_preview(player, nil)
  gui.fill_results(player, { results = { { index = 1, status = "ok" } } }, { "todo" }, function() return "" end)
  lu.assertFalse(hint_shown(r))
end

TestGui["test TC#485 마지막 결과가 있는 채로 창을 다시 열면 안내가 숨어 있다"] = function()
  local _, r, gui, player = open_window()
  gui.fill_results(player, { rejected = { path = "", reason = "bad-json" } }, {}, function() return "" end)
  lu.assertFalse(hint_shown(r))
  gui.toggle(player)
  gui.toggle(player)
  gui.fill_preview(player, nil)
  gui.fill_results(player, { results = { { index = 1, status = "ok" } } }, { "todo" }, function() return "" end)
  lu.assertFalse(hint_shown(r))
end

TestGui["test TC#514 미리보기는 항목마다 줄 문구 함수 결과를 승인 칸을 뺀 폭에서 감고 비가역 항목만 승인 체크를 둔다"] = function()
  local form = require("core.form")
  local _, r, gui, player = open_window()
  local text = string.rep("가", 66)
  local items = {
    { index = 1, type = "todo", approval = "button", text = text },
    { index = 2, type = "mark_deconstruct", surface = "nauvis", bx = 1, by = 2, approval = "item" },
  }
  gui.fill_preview(player, items, 1)
  local kids = r.preview.children
  lu.assertEquals(#kids, 4)
  for i, item in ipairs(items) do
    local label = kids[i * 2 - 1]
    lu.assertEquals(label.type, "label")
    lu.assertEquals(label.caption, form.directive_item(item))
    lu.assertFalse(label.style.single_line)
    lu.assertTrue(label.style.maximal_width <= 460 - 24 - 100)
    lu.assertTrue(label.style.maximal_width >= 200)
  end
  lu.assertEquals(kids[2].type, "empty-widget")
  lu.assertEquals(kids[4].type, "checkbox")
  lu.assertEquals(kids[4].tags, { afl_approve = 2 })
end

TestGui["test TC#486 안내는 버튼·탭 로캘 키를 매개변수로 넣고 en·ko 문구가 매개변수 4개를 쓴다"] = function()
  local _, r = open_window()
  lu.assertEquals(r.directive_hint.caption, {
    "afl-gui.directive-hint", { "afl-gui.inspect" }, { "afl-gui.run" }, { "afl-gui.tab-progress" },
    { "afl-gui.consult-export" },
  })
  for _, lang in ipairs({ "en", "ko" }) do
    local text, current
    for line in io.lines("mod/locale/" .. lang .. "/locale.cfg") do
      local section = line:match("^%[(.+)%]$")
      if section then current = section elseif current == "afl-gui" then
        text = text or line:match("^directive%-hint=(.+)$")
      end
    end
    lu.assertNotNil(text, lang)
    for i = 1, 4 do lu.assertStrContains(text, "__" .. i .. "__", false, lang .. " __" .. i .. "__") end
  end
end

local function city_cells(t)
  local out = {}
  for _, c in ipairs(rawget(t, "children")) do
    out[#out + 1] = { type = c.type, caption = c.caption, style = c.style.name, tags = c.tags }
  end
  return out
end

local function city_line(item, action)
  return { kind = "item", item = item, rate = 10, machine = "assembling-machine-2", machines = 1, trains = 1,
    action = action }
end

TestGui["test TC#488 메가시티 표는 굵은 머리 줄과 원료 구분 줄을 두고 버튼 태그는 그 줄의 값이며 보기가 없으면 비운다"] = function()
  local _, r, gui, player = open_window()
  local gear = city_line("iron-gear-wheel", { kind = "production", name = "iron-gear-wheel", target = 10 })
  local ore = city_line("iron-ore", { kind = "mining", name = "iron-ore", target = 20 })
  ore.machine = nil
  gui.city_show(player, { rows = { gear, city_line("copper-cable") }, raw = { ore } })
  local cells = city_cells(r.city_table)
  lu.assertEquals(#cells, 5 * (1 + 2 + 1 + 1))
  local head = { "afl-bus.city-head-item", "afl-bus.city-head-rate", "afl-bus.city-head-machine",
    "afl-bus.city-head-trains" }
  for i, key in ipairs(head) do
    lu.assertEquals(cells[i].type, "label")
    lu.assertEquals(cells[i].caption, { key })
    lu.assertEquals(cells[i].style, "bold_label")
  end
  lu.assertEquals(cells[5].type, "empty-widget")
  lu.assertEquals(cells[6].caption, "[item=iron-gear-wheel]")
  lu.assertEquals(cells[11].caption, "[item=copper-cable]")
  lu.assertEquals(cells[16].caption, { "afl-bus.city-head-raw" })
  lu.assertEquals(cells[16].style, "bold_label")
  for i = 17, 20 do lu.assertEquals(cells[i].type, "empty-widget") end
  lu.assertEquals(cells[21].caption, "[item=iron-ore]")
  local buttons = {}
  for _, c in ipairs(cells) do if c.type == "button" then buttons[#buttons + 1] = c.tags end end
  lu.assertEquals(buttons, {
    { afl_city = "production", name = "iron-gear-wheel", target = 10, icon = "[item=iron-gear-wheel]" },
    { afl_city = "mining", name = "iron-ore", target = 20, icon = "[item=iron-ore]" },
  })
  gui.city_show(player, { rows = { gear }, raw = {} })
  cells = city_cells(r.city_table)
  lu.assertEquals(#cells, 5 * 2)
  for _, c in ipairs(cells) do lu.assertNotEquals(c.caption, { "afl-bus.city-head-raw" }) end
  gui.city_show(player, nil)
  lu.assertEquals(#rawget(r.city_table, "children"), 0)
end

TestGui["test TC#495 메가시티 목표 입력은 보이는 단계 목표를 따르고 플레이어가 고친 값은 남는다"] = function()
  local _, r, gui, player = open_window()
  local function show(target)
    gui.show_progress(player, { title = "", goals = {}, shown = 7, tool = "city", city_target = target })
  end
  show(60)
  lu.assertEquals(r.city_target.text, "60")
  show(1000)
  lu.assertEquals(r.city_target.text, "1000")
  r.city_target.text = "250"
  show(60)
  lu.assertEquals(r.city_target.text, "250")
  show(1000)
  lu.assertEquals(r.city_target.text, "250")
end

local function protos(env, kind, names)
  for _, n in ipairs(names) do env.prototypes[kind][n] = {} end
end

TestGui["test TC#505 재료 표 품목 칸은 원형이 있으면 게임 품목 툴팁을 달고 칸 구성은 그대로다"] = function()
  local _, r, gui, player = open_window(function(env) protos(env, "item", { "rail", "transport-belt" }) end)
  gui.fill_materials(player, {
    { name = "rail", required = 10, have = 4, short = 6 },
    { name = "transport-belt", required = 3, have = 3, short = 0 },
    { name = "gone-item", required = 1, have = 0, short = 1 },
  })
  local cells = rawget(r.materials, "children")
  lu.assertEquals(#cells, 4 * 4)
  for i = 1, 4 do lu.assertNil(cells[i].elem_tooltip) end
  lu.assertEquals(cells[5].caption, "[item=rail]")
  lu.assertEquals(cells[5].elem_tooltip, { type = "item", name = "rail" })
  lu.assertEquals({ cells[6].caption, cells[7].caption, cells[8].caption }, { "10", "4", "6" })
  for i = 6, 8 do lu.assertNil(cells[i].elem_tooltip) end
  lu.assertEquals(cells[9].caption, "[item=transport-belt]")
  lu.assertEquals(cells[9].elem_tooltip, { type = "item", name = "transport-belt" })
  lu.assertEquals(cells[13].caption, "[item=gone-item]")
  lu.assertNil(cells[13].elem_tooltip)
end

TestGui["test TC#506 메가시티 표 품목·기계 칸은 원형이 있으면 게임 툴팁을 달고 칸·버튼 태그는 그대로다"] = function()
  local _, r, gui, player = open_window(function(env)
    protos(env, "item", { "iron-gear-wheel", "iron-ore" })
    protos(env, "fluid", { "water" })
    protos(env, "entity", { "assembling-machine-2" })
  end)
  local gear = city_line("iron-gear-wheel", { kind = "production", name = "iron-gear-wheel", target = 10 })
  local gone = city_line("gone-item")
  gone.machine = "gone-machine"
  local ore = city_line("iron-ore", { kind = "mining", name = "iron-ore", target = 20 })
  ore.machine = nil
  local water = { kind = "fluid", item = "water", rate = 5, trains = 1 }
  gui.city_show(player, { rows = { gear, gone }, raw = { ore, water } })
  local cells = rawget(r.city_table, "children")
  lu.assertEquals(#cells, 5 * (1 + 2 + 1 + 2))
  for i = 1, 5 do lu.assertNil(cells[i].elem_tooltip) end
  lu.assertEquals(cells[6].caption, "[item=iron-gear-wheel]")
  lu.assertEquals(cells[6].elem_tooltip, { type = "item", name = "iron-gear-wheel" })
  lu.assertEquals(cells[8].elem_tooltip, { type = "entity", name = "assembling-machine-2" })
  lu.assertNil(cells[7].elem_tooltip)
  lu.assertNil(cells[9].elem_tooltip)
  lu.assertNil(cells[11].elem_tooltip)
  lu.assertNil(cells[13].elem_tooltip)
  lu.assertEquals(cells[21].caption, "[item=iron-ore]")
  lu.assertEquals(cells[21].elem_tooltip, { type = "item", name = "iron-ore" })
  lu.assertEquals(cells[23].caption, "")
  lu.assertNil(cells[23].elem_tooltip)
  lu.assertEquals(cells[26].caption, "[fluid=water]")
  lu.assertEquals(cells[26].elem_tooltip, { type = "fluid", name = "water" })
  lu.assertEquals(cells[10].tags,
    { afl_city = "production", name = "iron-gear-wheel", target = 10, icon = "[item=iron-gear-wheel]" })
  lu.assertEquals(cells[25].tags, { afl_city = "mining", name = "iron-ore", target = 20, icon = "[item=iron-ore]" })
end

TestGui["test TC#529 메가시티 표 레시피 줄 기계 칸은 놓은 수가 있으면 놓음/필요로 보인다"] = function()
  local _, r, gui, player = open_window()
  local gear = city_line("iron-gear-wheel", { kind = "production", name = "iron-gear-wheel", target = 10 })
  gear.machines, gear.placed = 39, 12
  local rail = city_line("rail", { kind = "production", name = "rail", target = 10 })
  gui.city_show(player, { rows = { gear, rail }, raw = {} })
  local cells = rawget(r.city_table, "children")
  lu.assertEquals(cells[8].caption, { "afl-bus.city-machine-placed", "[item=assembling-machine-2]", 12, 39 })
  lu.assertEquals(cells[13].caption, { "afl-bus.city-machine", "[item=assembling-machine-2]", 1 })
  for _, lang in ipairs({ "en", "ko" }) do
    local found = false
    for line in io.lines("mod/locale/" .. lang .. "/locale.cfg") do
      if line:match("^city%-machine%-placed=.*__2__.*__3__") then found = true end
    end
    lu.assertTrue(found, lang)
  end
end

TestGui["test TC#531 메가시티 표는 놓은 기계가 필요 수 이상인 레시피 줄 기계 칸만 초록 글자다"] = function()
  local _, r, gui, player = open_window()
  local full = city_line("iron-gear-wheel", { kind = "production", name = "iron-gear-wheel", target = 10 })
  full.machines, full.placed = 4, 4
  local short = city_line("rail", { kind = "production", name = "rail", target = 10 })
  short.machines, short.placed = 4, 3
  local none = city_line("pipe", { kind = "production", name = "pipe", target = 10 })
  local zero = city_line("stone-brick", { kind = "production", name = "stone-brick", target = 10 })
  zero.machines, zero.placed = 0, 0
  gui.city_show(player, { rows = { full, short, none, zero }, raw = {} })
  local cells = rawget(r.city_table, "children")
  lu.assertEquals(cells[8].style.font_color, { 0.5, 1, 0.5 })
  lu.assertNil(cells[13].style.font_color)
  lu.assertNil(cells[18].style.font_color)
  lu.assertEquals(cells[23].style.font_color, { 0.5, 1, 0.5 })
end

TestGui["test TC#518 결과 목록은 결과마다 라벨 하나에 번호·종류·상태·사유를 담아 창 내용 폭에서 감는다"] = function()
  local _, r, gui, player = open_window()
  local reasons = { [1] = { "afl-reason.no-block" }, [2] = "" }
  gui.fill_results(player, {
    results = { { index = 1, status = "failed" }, { index = 2, status = "ok" } },
  }, { "place_block", "todo" }, function(res) return reasons[res.index] end)
  local kids = r.results.children
  lu.assertEquals(#kids, 2)
  lu.assertEquals(kids[1].caption,
    { "", "1. place_block ", { "afl-gui.status-failed" }, ": ", { "afl-reason.no-block" } })
  lu.assertEquals(kids[2].caption, { "", "2. todo ", { "afl-gui.status-ok" } })
  for _, label in ipairs(kids) do
    lu.assertEquals(label.type, "label")
    lu.assertFalse(label.style.single_line)
    lu.assertEquals(label.style.maximal_width, 460 - 24)
  end
end

TestGui["test TC#520 결과 줄은 미리보기 항목이 없을 때만 보인다"] = function()
  local _, r, gui, player = open_window()
  local record = { results = { { index = 1, status = "ok" } } }
  local function reason() return "" end
  gui.fill_results(player, record, { "todo" }, reason)
  lu.assertTrue(r.results.visible ~= false)
  gui.fill_preview(player, { { index = 1, type = "alert", approval = "button", text = "x" } }, 2)
  lu.assertFalse(r.results.visible)
  lu.assertEquals(#r.results.children, 1)
  gui.fill_results(player, record, { "todo" }, reason)
  lu.assertFalse(r.results.visible)
  gui.fill_preview(player, nil)
  lu.assertTrue(r.results.visible)
end

TestGui["test TC#534 검사 거부는 미리보기를 비우고 실행 버튼을 끄며 지난 결과 줄을 숨긴다"] = function()
  local _, r, gui, player = open_window()
  local record = { results = { { index = 1, status = "ok" } } }
  local function reason() return "" end
  gui.fill_results(player, record, { "todo" }, reason)
  gui.fill_preview(player, { { index = 1, type = "alert", approval = "button", text = "x" } }, 2)
  gui.reject(player)
  lu.assertEquals(#r.preview.children, 0)
  lu.assertFalse(r.run.enabled)
  lu.assertFalse(r.results.visible)
  gui.fill_results(player, record, { "todo" }, reason)
  lu.assertTrue(r.results.visible)
end

TestGui["test TC#521 재료 탭 빈 상태·세는 중 문구는 표 밖 한 줄이고 그동안 표는 숨는다"] = function()
  local _, r, gui, player = open_window()
  gui.fill_materials(player, {})
  lu.assertFalse(r.materials.visible)
  lu.assertTrue(r.materials_msg.visible)
  lu.assertEquals(r.materials_msg.caption, { "afl-gui.materials-none" })
  gui.materials_counting(player)
  lu.assertFalse(r.materials.visible)
  lu.assertEquals(r.materials_msg.caption, { "afl-gui.materials-counting" })
  gui.fill_materials(player, { { name = "rail", required = 1, have = 0, short = 1 } })
  lu.assertTrue(r.materials.visible)
  lu.assertFalse(r.materials_msg.visible)
  lu.assertEquals(#rawget(r.materials, "children"), 8)
  r.materials_msg = nil
  gui.materials_counting(player)
  gui.fill_materials(player, {})
  lu.assertFalse(r.materials.visible)
end

TestGui["test TC#522 종류를 바꾸면 기본값인 목표만 새 종류의 기본값으로 바뀐다"] = function()
  local _, r, gui, player = open_window()
  lu.assertEquals(r.target.text, "60")
  r.kind.selected_index = 5
  gui.kind_changed(player)
  lu.assertEquals(r.target.text, "3")
  r.kind.selected_index = 1
  gui.kind_changed(player)
  lu.assertEquals(r.target.text, "60")
  r.kind.selected_index = 3
  gui.kind_changed(player)
  lu.assertEquals(r.target.text, "60")
  r.target.text = "25"
  r.kind.selected_index = 5
  gui.kind_changed(player)
  lu.assertEquals(r.target.text, "25")
end

TestGui["test TC#606 채굴 기본 목표는 빈 값이고 종류를 바꾸면 기본값끼리 바뀐다"] = function()
  local _, r, gui, player = open_window()
  r.kind.selected_index = 2
  gui.kind_changed(player)
  lu.assertEquals(r.target.text, "")
  r.kind.selected_index = 5
  gui.kind_changed(player)
  lu.assertEquals(r.target.text, "3")
  r.kind.selected_index = 2
  gui.kind_changed(player)
  lu.assertEquals(r.target.text, "")
  r.kind.selected_index = 1
  gui.kind_changed(player)
  lu.assertEquals(r.target.text, "60")
  r.target.text = "900"
  r.kind.selected_index = 2
  gui.kind_changed(player)
  lu.assertEquals(r.target.text, "900")
  local function opened(last)
    local _, o = open_window(function(env) env.storage.players[1] = { last_input = last } end)
    return o.target.text
  end
  lu.assertEquals(opened({ kind = "mining" }), "")
end

TestGui["test TC#523 마지막 입력에 목표가 없으면 저장된 종류의 기본 목표로 연다"] = function()
  local function opened(last)
    local _, r = open_window(function(env) env.storage.players[1] = { last_input = last } end)
    return r.target.text
  end
  lu.assertEquals(opened({ kind = "depot" }), "3")
  lu.assertEquals(opened({ kind = "production" }), "60")
  lu.assertEquals(opened({ kind = "depot", target = 5 }), "5")
end

TestGui["test TC#524 종류를 바꾸면 블록 계획 메시지 줄을 비운다"] = function()
  local _, r, gui, player = open_window()
  gui.message(player, "plan_msg", "blocks 1")
  lu.assertTrue(r.plan_msg.visible)
  r.kind.selected_index = 5
  gui.kind_changed(player)
  lu.assertEquals(r.plan_msg.caption, "")
  lu.assertFalse(r.plan_msg.visible)
end

TestGui["test TC#526 격자 탭 표면 줄은 행성 로캘 이름, 행성이 아니면 표면 로캘 이름, 둘 다 없으면 내부 이름이다"] = function()
  local _, r, gui, player = open_window()
  local planet_name = { "space-location-name.nauvis" }
  player.surface = { name = "nauvis", index = 1, planet = { prototype = { localised_name = planet_name } } }
  gui.refresh(player)
  lu.assertEquals(r.surface.caption, { "afl-gui.surface", planet_name })
  player.surface = { name = "custom", index = 2, localised_name = "My surface" }
  gui.refresh(player)
  lu.assertEquals(r.surface.caption, { "afl-gui.surface", "My surface" })
  player.surface = { name = "custom", index = 2 }
  gui.refresh(player)
  lu.assertEquals(r.surface.caption, { "afl-gui.surface", "custom" })
end

TestGui["test TC#571 창을 열면 플레이어가 연 게임 창으로 등록된다"] = function()
  local frame, _, gui, player = open_window()
  lu.assertTrue(player.opened == frame)
  gui.toggle(player)
  lu.assertFalse(frame.valid)
end

TestGui["test TC#571 닫기 알림 판정은 유효한 메가시티 창만 참이다"] = function()
  local frame, _, gui = open_window()
  lu.assertTrue(gui.window_closed(frame))
  lu.assertFalse(gui.window_closed(nil))
  lu.assertFalse(gui.window_closed({ valid = true, name = "other" }))
  lu.assertFalse(gui.window_closed({ valid = false, name = gui.WINDOW }))
end

TestGui["test TC#580 보던 단계 조회는 직전 보기의 현재 단계를 보던 중이면 없다"] = function()
  local _, r, gui, player = open_window()
  local function show(index, current)
    gui.show_progress(player, { title = "", goals = {}, shown = index, current = current })
  end
  show(6, 6)
  lu.assertNil(gui.progress_shown(player))
  show(4, 6)
  lu.assertEquals(gui.progress_shown(player), 4)
  show(6, 6)
  r.stage_pick.selected_index = 3
  lu.assertEquals(gui.progress_shown(player), 3)
end

TestGui["test TC#581 진행 탭 열림 조회는 창이 열려 있을 때만 참이다"] = function()
  local _, _, gui, player = open_window()
  lu.assertTrue(gui.progress_open(player))
  gui.toggle(player)
  lu.assertFalse(gui.progress_open(player))
end

TestGui["test TC#586 창 열림 조회는 창이 열려 있을 때만 참이다"] = function()
  local _, _, gui, player = open_window()
  lu.assertTrue(gui.window_open(player))
  gui.toggle(player)
  lu.assertFalse(gui.window_open(player))
  gui.toggle(player)
  lu.assertTrue(gui.window_open(player))
end

TestGui["test TC#590 6단계 시티블록 줄의 두 버튼이 격자·블록 계획 탭을 고른다"] = function()
  local _, r, gui, player = open_window()
  local tool = r.tools.rail
  lu.assertNotNil(tool)
  local grid = find(tool, function(e) return e.name == "afl-rail-grid" end)
  local plan = find(tool, function(e) return e.name == "afl-rail-plan" end)
  lu.assertEquals(grid.tooltip, { "afl-gui.rail-grid-tip" })
  lu.assertEquals(plan.tooltip, { "afl-gui.rail-plan-tip" })
  lu.assertTrue(gui.go_tab(player, "afl-rail-plan"))
  lu.assertEquals(r.pane.selected_tab_index, r.plan_tab)
  lu.assertEquals(r.pane.tabs[r.plan_tab].tab.caption, { "afl-gui.tab-plan" })
  lu.assertTrue(gui.go_tab(player, "afl-rail-grid"))
  lu.assertEquals(r.pane.tabs[r.pane.selected_tab_index].tab.caption, { "afl-gui.tab-grid" })
  lu.assertFalse(gui.go_tab(player, "afl-progress-refresh"))
  gui.show_progress(player, { title = "", goals = {}, shown = 6, tool = "rail" })
  lu.assertTrue(r.tools.rail.visible)
  lu.assertFalse(r.tools.city.visible)
end

TestGui["test TC#597 다음 할 일 줄 옆 연구 대기열 버튼은 view.queue 가 있을 때만 있다"] = function()
  local _, r, gui, player = open_window()
  local function buttons()
    local out = {}
    local function walk(e)
      for _, c in ipairs(rawget(e, "children") or {}) do
        if c.name == "afl-queue-research" then out[#out + 1] = c end
        walk(c)
      end
    end
    walk(r.stage_goals)
    return out
  end
  gui.show_progress(player, { title = "", goals = { "g1", "g2" }, next = 2, shown = 7, queue = "railway" })
  local found = buttons()
  lu.assertEquals(#found, 1)
  lu.assertEquals(found[1].tags, { tech = "railway" })
  lu.assertEquals(found[1].caption, { "afl-gui.queue-research" })
  lu.assertEquals(found[1].tooltip, { "afl-gui.queue-research-tip" })
  gui.show_progress(player, { title = "", goals = { "g1", "g2" }, next = 2, shown = 7 })
  lu.assertEquals(#buttons(), 0)
end
