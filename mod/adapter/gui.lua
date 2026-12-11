local M = {}

-- 게임 mod-gui 와 같은 요소 이름·스타일이다 → 다른 모드 버튼·패널과 한 줄에 모인다.
-- core 라이브러리 require 는 TC#25 가 막는다.
local function button_flow(player)
  local top = player.gui.top
  local frame = top.mod_gui_top_frame
    or top.add({ type = "frame", name = "mod_gui_top_frame", direction = "horizontal", style = "slot_window_frame" })
  return frame.mod_gui_inner_frame
    or frame.add({ type = "frame", name = "mod_gui_inner_frame", style = "mod_gui_inside_deep_frame" })
end

local function frame_flow(player)
  local left = player.gui.left
  return left.mod_gui_frame_flow or left.add({
    type = "flow", name = "mod_gui_frame_flow", direction = "horizontal", style = "mod_gui_spacing_horizontal_flow",
  })
end

M.WINDOW = "afl-window"

local function alive(e) return e and e.valid end

local EARLY_RESOURCES = require("core.early").RESOURCES
local progress = require("core.progress")
local STAGES = progress.STAGES
local window = require("core.window")
local form = require("core.form")
local city_plan = require("core.city")
local notice = require("core.notice")

local function refs(player_index)
  storage.players[player_index] = storage.players[player_index] or {}
  local p = storage.players[player_index]
  p.refs = p.refs or {}
  return p.refs, p
end

local WIDTH = 460

local function content(pane, caption)
  local tab = pane.add({ type = "tab", caption = caption })
  local scroll = pane.add({ type = "scroll-pane", vertical_scroll_policy = "auto", horizontal_scroll_policy = "never" })
  scroll.style.maximal_height = window.MAX_HEIGHT
  scroll.style.horizontally_stretchable = true
  pane.add_tab(tab, scroll)
  local inner = scroll.add({ type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding" })
  inner.style.minimal_width = WIDTH
  inner.style.horizontally_stretchable = true
  inner.style.minimal_height = 300
  return inner
end

local function heading(parent, caption)
  parent.add({ type = "label", caption = caption, style = "caption_label" })
end

local function line_row(parent)
  local f = parent.add({ type = "flow", direction = "horizontal" })
  f.style.vertical_align = "center"
  return f
end

local function number(parent, name, text)
  local f = parent.add({ type = "textfield", name = name, text = text, numeric = true })
  f.style.width = 80
  return f
end

local function primary(parent, name, caption, tooltip)
  return parent.add({ type = "button", name = name, caption = caption, tooltip = tooltip, style = "green_button" })
end

local function wrap(label, width)
  label.style.single_line = false
  label.style.maximal_width = width
  return label
end

local function message(parent)
  return wrap(parent.add({ type = "label", visible = false }), WIDTH - 24)
end

local function say(label, caption)
  label.caption = caption or ""
  label.visible = caption ~= nil and caption ~= ""
end

local function progress_tab(pane, r)
  local flow = content(pane, { "afl-gui.tab-progress" })
  local row = line_row(flow)
  local stages = {}
  for i, s in ipairs(STAGES) do stages[i] = { "afl-progress.stage-" .. s.id } end
  r.stage_pick = row.add({
    type = "drop-down", name = "afl-progress-stage", items = stages, selected_index = 1,
    tooltip = { "afl-gui.progress-stage" },
  })
  row.add({
    type = "button", name = "afl-progress-refresh", caption = { "afl-gui.progress-refresh" },
    tooltip = { "afl-gui.progress-refresh-tip" },
  })
  row.add({
    type = "button", name = "afl-consult-export", caption = { "afl-gui.consult-export" },
    tooltip = { "afl-gui.consult-export-tip" },
  })
  r.consulted = message(flow)
  r.stage_title = flow.add({ type = "label", style = "caption_label" })
  r.stage_goals = flow.add({ type = "flow", direction = "vertical" })
  r.queue_msg = message(flow)
  r.stage_average = message(flow)
  r.stage_average.style.font = "default-small"
  r.stage_average.style.font_color = { 0.7, 0.7, 0.7 }
  r.stage_how = message(flow)
  r.stage_hint = message(flow)
  r.tools = {}
  local body = flow
  local function tool(id)
    local f = body.add({ type = "flow", direction = "vertical" })
    f.add({ type = "line" })
    r.tools[id] = f
    return f
  end
  flow = tool("early")
  heading(flow, { "afl-gui.early-title" })
  local early = line_row(flow)
  local items = {}
  for i, name in ipairs(EARLY_RESOURCES) do items[i] = { "item-name." .. name } end
  r.early_resource = early.add({ type = "drop-down", name = "afl-early-resource", items = items, selected_index = 1 })
  early.add({ type = "label", caption = { "afl-gui.early-target" } })
  r.early_target = number(early, "afl-early-target", "30")
  primary(early, "afl-early-give", { "afl-gui.early-give" }, { "afl-gui.early-give-tip" })
  r.early_msg = message(flow)
  flow = tool("steam")
  heading(flow, { "afl-gui.steam-title" })
  local steam = line_row(flow)
  steam.add({ type = "label", caption = { "afl-gui.steam-target" } })
  r.steam_target = number(steam, "afl-steam-target", "3")
  primary(steam, "afl-steam-give", { "afl-gui.steam-give" }, { "afl-gui.steam-give-tip" })
  r.steam_msg = message(flow)
  flow = tool("bus")
  heading(flow, { "afl-gui.bus-title" })
  local bus = line_row(flow)
  bus.add({ type = "label", caption = { "afl-gui.bus-target" } })
  r.bus_target = number(bus, "afl-bus-target", "30")
  primary(bus, "afl-bus-calc", { "afl-gui.bus-calc" })
  r.bus_msg = message(flow)
  flow = tool("oil")
  heading(flow, { "afl-gui.oil-title" })
  local oil = line_row(flow)
  oil.add({ type = "label", caption = { "afl-gui.oil-target" } })
  r.oil_target = number(oil, "afl-oil-target", "30")
  primary(oil, "afl-oil-calc", { "afl-gui.oil-calc" })
  r.oil_msg = message(flow)
  flow = tool("city")
  heading(flow, { "afl-gui.city-title" })
  local city = line_row(flow)
  city.add({ type = "label", caption = { "afl-gui.city-target" } })
  r.city_target = number(city, "afl-city-target", tostring(progress.city_target(1)))
  r.city_auto = r.city_target.text
  primary(city, "afl-city-calc", { "afl-gui.city-calc" })
  city.add({
    type = "button", name = "afl-pick-science",
    caption = { "afl-gui.pick-science" }, tooltip = { "afl-gui.pick-science-tip" },
  })
  local rail = line_row(flow)
  rail.add({ type = "label", caption = { "afl-gui.city-distance" } })
  r.city_distance = number(rail, "afl-city-distance", "400")
  rail.add({ type = "label", caption = { "afl-gui.city-fuel" } })
  r.city_fuel = rail.add({
    type = "choose-elem-button", name = "afl-city-fuel", elem_type = "item",
    elem_filters = { { filter = "fuel-category", ["fuel-category"] = "chemical" } },
    tooltip = { "afl-gui.city-fuel-tip" },
  })
  r.city_fuel.elem_value = prototypes.item["solid-fuel"] and "solid-fuel" or nil
  r.city_msg = message(flow)
  r.city_table = flow.add({ type = "table", column_count = 5 })
  r.city_table.style.horizontal_spacing = 12
  flow = tool("rail")
  heading(flow, { "afl-gui.rail-title" })
  local mine = line_row(flow)
  mine.add({
    type = "button", name = "afl-give-unload",
    caption = { "afl-gui.give-unload" }, tooltip = { "afl-gui.give-unload-tip" },
  })
  primary(mine, "afl-pick-outpost", { "afl-gui.pick-outpost" }, { "afl-gui.pick-outpost-tip" })
  mine.add({
    type = "button", name = "afl-pick-trunk",
    caption = { "afl-gui.pick-trunk" }, tooltip = { "afl-gui.pick-trunk-tip" },
  })
  mine.add({
    type = "button", name = "afl-pick-smelt",
    caption = { "afl-gui.pick-smelt" }, tooltip = { "afl-gui.pick-smelt-tip" },
  })
  local cityrow = line_row(flow)
  primary(cityrow, "afl-pick-city", { "afl-gui.pick-city" }, { "afl-gui.pick-city-tip" })
  cityrow.add({
    type = "button", name = "afl-pick-city-st6",
    caption = { "afl-gui.pick-city-st6" }, tooltip = { "afl-gui.pick-city-st6-tip" },
  })
  cityrow.add({
    type = "button", name = "afl-pick-city-st3",
    caption = { "afl-gui.pick-city-st3" }, tooltip = { "afl-gui.pick-city-st3-tip" },
  })
  cityrow.add({
    type = "button", name = "afl-pick-plate-unload",
    caption = { "afl-gui.pick-plate-unload" }, tooltip = { "afl-gui.pick-plate-unload-tip" },
  })
  local wallrow = line_row(flow)
  wallrow.add({
    type = "button", name = "afl-city-wall", caption = { "afl-gui.city-wall" }, tooltip = { "afl-gui.city-wall-tip" },
  })
  wallrow.add({
    type = "button", name = "afl-pick-city-line",
    caption = { "afl-gui.pick-city-line" }, tooltip = { "afl-gui.pick-city-line-tip" },
  })
  wallrow.add({
    type = "button", name = "afl-pick-city-trunk",
    caption = { "afl-gui.pick-city-trunk" }, tooltip = { "afl-gui.pick-city-trunk-tip" },
  })
  wallrow.add({
    type = "button", name = "afl-pick-plate-load",
    caption = { "afl-gui.pick-plate-load" }, tooltip = { "afl-gui.pick-plate-load-tip" },
  })
  wallrow.add({
    type = "button", name = "afl-pick-solar-cbb",
    caption = { "afl-gui.pick-solar-cbb" }, tooltip = { "afl-gui.pick-solar-cbb-tip" },
  })
  wallrow.add({
    type = "button", name = "afl-pick-solar-city",
    caption = { "afl-gui.pick-solar-city" }, tooltip = { "afl-gui.pick-solar-city-tip" },
  })
  r.rail_msg = message(flow)
  flow = tool("robots")
  heading(flow, { "afl-gui.robots-title" })
  local robots = line_row(flow)
  robots.add({ type = "label", caption = { "afl-gui.robots-target" } })
  r.robots_target = number(robots, "afl-robots-target", "600")
  robots.add({ type = "label", caption = { "afl-gui.robots-distance" } })
  r.robots_distance = number(robots, "afl-robots-distance", "50")
  primary(robots, "afl-robots-calc", { "afl-gui.robots-calc" })
  r.robots_msg = message(flow)
end

local function grid_tab(pane, r)
  local flow = content(pane, { "afl-gui.tab-grid" })
  r.grid_tab = #pane.tabs
  r.surface = flow.add({ type = "label" })
  r.origin = flow.add({ type = "label" })
  local row = line_row(flow)
  row.add({ type = "label", caption = { "afl-gui.pitch" } })
  r.pitch = number(row, "afl-pitch", "100")
  local buttons = line_row(flow)
  buttons.add({
    type = "button", name = "afl-pick-origin", caption = { "afl-gui.pick-origin" },
    tooltip = { "afl-gui.pick-origin-tip" },
  })
  primary(buttons, "afl-save-grid", { "afl-gui.save-grid" }, { "afl-gui.save-grid-tip" })
  buttons.add({
    type = "button", name = "afl-pick-rails", caption = { "afl-gui.pick-rails" },
    tooltip = { "afl-gui.pick-rails-tip" },
  })
  r.grid_msg = message(flow)
end

-- 재활용 범주는 recycler 모드가 있을 때만 있다 → 없는 범주로 거르면 오류다.
local function recipe_filters()
  local out = { { filter = "hidden", invert = true }, { filter = "is-parameter", invert = true, mode = "and" } }
  if prototypes.recipe_category["recycling"] then
    out[3] = { filter = "category", category = "recycling", invert = true, mode = "and" }
  end
  return out
end

local KINDS = { "production", "mining", "power", "nuclear", "depot" }
local KIND_INDEX = { production = 1, mining = 2, power = 3, nuclear = 4, depot = 5 }
local DEFAULT_TARGET = { depot = "3", mining = "" }
local DEFAULT_TARGETS = { ["60"] = true, ["3"] = true, [""] = true }

local function pick(row, r, key, spec)
  local box = line_row(row)
  box.add({ type = "label", caption = { "afl-gui." .. key } })
  r.picks[key] = box
  return box.add(spec)
end

local function place_caption(r)
  if not (alive(r.place) and alive(r.kind) and alive(r.delivery)) then return end
  local kind = KINDS[r.kind.selected_index]
  if alive(r.target_label) then r.target_label.caption = { "afl-gui.target-" .. form.target_unit(kind) } end
  local enabled = form.delivery_enabled(kind)
  r.delivery.enabled = enabled
  r.delivery.tooltip = { form.delivery_tip(kind) }
  local caption, tip = form.place_keys(kind, r.delivery.selected_index == 2)
  r.place.caption = { caption }
  r.place.tooltip = { tip }
end

local function show_picks(r)
  if not (alive(r.kind) and r.picks) then return end
  local inputs = form.inputs(KINDS[r.kind.selected_index])
  for key, box in pairs(r.picks) do
    if alive(box) then box.visible = inputs[key] == true end
  end
  place_caption(r)
end

local function plan_tab(pane, r)
  local flow = content(pane, { "afl-gui.tab-plan" })
  r.plan_tab = #pane.tabs
  local row = line_row(flow)
  r.kind = row.add({
    type = "drop-down", name = "afl-kind", selected_index = 1,
    items = {
      { "afl-gui.kind-production" }, { "afl-gui.kind-mining" }, { "afl-gui.kind-power" }, { "afl-gui.kind-nuclear" },
      { "afl-gui.kind-depot" },
    },
  })
  r.picks = {}
  r.recipe = pick(row, r, "recipe", {
    type = "choose-elem-button", name = "afl-recipe", elem_type = "recipe", elem_filters = recipe_filters(),
  })
  r.resource = pick(row, r, "resource", {
    type = "choose-elem-button", name = "afl-resource", elem_type = "entity",
    elem_filters = { { filter = "type", type = "resource" }, { filter = "type", type = "offshore-pump" } },
  })
  r.product = pick(row, r, "product", { type = "choose-elem-button", name = "afl-product", elem_type = "fluid" })
  row = line_row(flow)
  r.target_label = row.add({ type = "label", caption = { "afl-gui.target-rate" } })
  r.target = row.add({ type = "textfield", name = "afl-target", text = "60", numeric = true, allow_decimal = true })
  r.target.style.width = 80
  r.delivery = row.add({
    type = "drop-down", name = "afl-delivery", selected_index = 2,
    items = { { "afl-gui.delivery-ghost" }, { "afl-gui.delivery-cursor" } },
  })
  local buttons = line_row(flow)
  buttons.add({ type = "button", name = "afl-calc", caption = { "afl-gui.calc" } })
  r.place = primary(buttons, "afl-place", { "afl-gui.place-ghost" })
  buttons.add({
    type = "button", name = "afl-pick-clear", caption = { "afl-gui.pick-clear" },
    tooltip = { "afl-gui.pick-clear-tip" },
  })
  r.plan_msg = message(flow)
end

local function materials_tab(pane, r)
  local flow = content(pane, { "afl-gui.tab-materials" })
  local buttons = line_row(flow)
  buttons.add({
    type = "button", name = "afl-materials-refresh", caption = { "afl-gui.materials-refresh" },
    tooltip = { "afl-gui.materials-refresh-tip" },
  })
  r.guide = buttons.add({
    type = "button", name = "afl-guide-toggle", caption = { "afl-gui.guide-on" }, tooltip = { "afl-gui.guide-tip" },
  })
  r.guide_status = message(flow)
  r.materials_msg = message(flow)
  r.materials = flow.add({ type = "table", column_count = 4, style = "bordered_table" })
  r.materials_tab = #pane.tabs
end

function M.materials_open(player)
  local r = refs(player.index)
  return alive(r.pane) and r.pane.selected_tab_index == r.materials_tab
end

function M.fill_materials(player, rows)
  local r = refs(player.index)
  if not alive(r.materials) then return end
  r.materials.clear()
  r.materials.visible = #rows > 0
  if alive(r.materials_msg) then say(r.materials_msg, #rows == 0 and { "afl-gui.materials-none" } or nil) end
  if #rows == 0 then return end
  for _, h in ipairs({ "materials-item", "materials-required", "materials-have", "materials-short" }) do
    r.materials.add({ type = "label", caption = { "afl-gui." .. h }, style = "bold_label" })
  end
  for _, row in ipairs(rows) do
    r.materials.add({
      type = "label", caption = "[item=" .. row.name .. "]", elem_tooltip = form.elem_tip("item", row.name, prototypes),
    })
    r.materials.add({ type = "label", caption = tostring(row.required) })
    r.materials.add({ type = "label", caption = tostring(row.have) })
    r.materials.add({ type = "label", caption = tostring(row.short) })
  end
end

function M.materials_counting(player)
  local r = refs(player.index)
  if not alive(r.materials) then return end
  r.materials.clear()
  r.materials.visible = false
  if alive(r.materials_msg) then say(r.materials_msg, { "afl-gui.materials-counting" }) end
end

function M.guide_state(player, on, status)
  local r = refs(player.index)
  if alive(r.guide) then r.guide.caption = on and { "afl-gui.guide-off" } or { "afl-gui.guide-on" } end
  if alive(r.guide_status) then say(r.guide_status, status) end
end

local function upgrade_tab(pane, r)
  local flow = content(pane, { "afl-gui.tab-upgrade" })
  r.upgrade_msg = message(flow)
  r.upgrades = flow.add({ type = "table", column_count = 2 })
  r.upgrade_tab = #pane.tabs
end

local function sync_hint(r)
  if not alive(r.directive_hint) then return end
  local results = (alive(r.directive_msg) and r.directive_msg.visible)
    or (alive(r.preview) and #r.preview.children > 0)
    or (alive(r.results) and #r.results.children > 0)
  r.directive_hint.visible = form.directive_hint(alive(r.directive_text) and r.directive_text.text, results)
end

local function directive_tab(pane, r)
  local scroll = content(pane, { "afl-gui.tab-directive" })
  local row = line_row(scroll)
  row.add({ type = "button", name = "afl-export", caption = { "afl-gui.export" }, tooltip = { "afl-gui.export-tip" } })
  r.exported = message(row)
  r.directive_hint = message(scroll)
  r.directive_hint.caption = {
    "afl-gui.directive-hint", { "afl-gui.inspect" }, { "afl-gui.run" }, { "afl-gui.tab-progress" },
    { "afl-gui.consult-export" },
  }
  r.directive_text = scroll.add({ type = "text-box", name = "afl-directive-text" })
  r.directive_text.style.minimal_width = WIDTH - 24
  r.directive_text.style.horizontally_stretchable = true
  r.directive_text.style.height = 100
  row = line_row(scroll)
  row.add({
    type = "button", name = "afl-inspect", caption = { "afl-gui.inspect" }, tooltip = { "afl-gui.inspect-tip" },
  })
  r.run = primary(row, "afl-run", { "afl-gui.run" }, { "afl-gui.run-tip" })
  r.run.enabled = false
  r.udp_status = message(row)
  r.directive_msg = message(scroll)
  r.preview = scroll.add({ type = "table", column_count = 2 })
  r.results = scroll.add({ type = "table", column_count = 1 })
  scroll.add({ type = "line" })
  row = line_row(scroll)
  heading(row, { "afl-gui.todos" })
  row.add({
    type = "button", name = "afl-todo-clear", caption = { "afl-gui.todo-clear" },
    tooltip = { "afl-gui.todo-clear-tip" },
  })
  r.todos = scroll.add({ type = "table", column_count = 1 })
  sync_hint(r)
end

function M.directive_text_changed(player)
  sync_hint(refs(player.index))
end

-- 미리보기 아래 지난 결과 줄은 지금 미리보기의 결과처럼 읽힌다.
local function show_results(r)
  if alive(r.results) then r.results.visible = #r.preview.children == 0 end
end

function M.fill_preview(player, preview, seq)
  local r = refs(player.index)
  if not alive(r.preview) then return end
  r.preview.clear()
  r.run.enabled = preview ~= nil
  r.run.tags = { afl_seq = seq }
  for _, item in ipairs(preview or {}) do
    wrap(r.preview.add({ type = "label", caption = form.directive_item(item) }), WIDTH - 140)
    if item.approval == "item" then
      r.preview.add({
        type = "checkbox", state = false, caption = { "afl-gui.approve" }, tooltip = { "afl-gui.approve-tip" },
        tags = { afl_approve = item.index },
      })
    else
      r.preview.add({ type = "empty-widget" })
    end
  end
  show_results(r)
  sync_hint(r)
end

-- 거부 메시지 아래 지난 결과 줄은 거부된 지시서의 결과처럼 읽힌다.
function M.reject(player)
  M.fill_preview(player, nil)
  local r = refs(player.index)
  if alive(r.results) then r.results.visible = false end
  sync_hint(r)
end

function M.approved(player)
  local r = refs(player.index)
  local out = {}
  if not alive(r.preview) then return out end
  for _, c in pairs(r.preview.children) do
    if c.type == "checkbox" and c.state and c.tags.afl_approve then out[c.tags.afl_approve] = true end
  end
  return out
end

function M.fill_results(player, record, actions, reason_text)
  local r = refs(player.index)
  if not alive(r.results) then return end
  r.results.clear()
  if record.rejected then
    local e = record.rejected
    local reason = { "afl-reason." .. e.reason }
    say(r.directive_msg, { "", { "afl-gui.result-rejected" }, " ", e.path or "", " ", reason })
    return sync_hint(r)
  end
  for _, res in ipairs(record.results) do
    local head = res.index .. ". " .. tostring(actions[res.index]) .. " "
    local caption = { "", head, { "afl-gui.status-" .. res.status } }
    local reason = reason_text(res)
    if reason ~= "" then
      caption[#caption + 1] = ": "
      caption[#caption + 1] = reason
    end
    wrap(r.results.add({ type = "label", caption = caption }), WIDTH - 24)
  end
  show_results(r)
  sync_hint(r)
end

function M.fill_todos(player, todos)
  local r = refs(player.index)
  if not alive(r.todos) then return end
  r.todos.clear()
  for _, t in ipairs(todos) do wrap(r.todos.add({ type = "label", caption = t.text }), WIDTH - 24) end
end

function M.set_exported(player, tick, path)
  local r = refs(player.index)
  if not alive(r.exported) then return end
  say(r.exported, tick and { "afl-gui.exported", tick, path })
end

function M.set_udp(player, status)
  local r = refs(player.index)
  if not alive(r.udp_status) then return end
  say(r.udp_status, status and { "afl-gui.udp-" .. status })
end

function M.directive_raw(player)
  local r = refs(player.index)
  return alive(r.directive_text) and r.directive_text.text or ""
end

local function fmt(v) return v and notice.fmt(v) or "-" end

local function row_caption(row)
  local out = { "", { "afl-gui.upgrade-block", row.bx, row.by } }
  for _, c in ipairs(row.candidates) do
    out[#out + 1] = "  [entity=" .. c.from .. "]→[entity=" .. c.to .. "]"
    if c.rate_before or c.rate_after then
      out[#out + 1] = { "", " ", { "afl-gui.upgrade-rate", fmt(c.rate_before), fmt(c.rate_after) } }
    end
  end
  return out
end

function M.upgrade_open(player)
  local r = refs(player.index)
  return alive(r.pane) and r.pane.selected_tab_index == r.upgrade_tab
end

function M.fill_upgrades(player, surface_index, rows)
  local r = refs(player.index)
  if not alive(r.upgrades) then return end
  r.upgrades.clear()
  if #rows == 0 then
    r.upgrades.add({ type = "label", caption = { "afl-gui.upgrade-none" } })
    return
  end
  for _, row in ipairs(rows) do
    wrap(r.upgrades.add({ type = "label", caption = row_caption(row) }), WIDTH - 140)
    r.upgrades.add({
      type = "button", name = "afl-upgrade-" .. row.bx .. "_" .. row.by, caption = { "afl-gui.upgrade-approve" },
      tooltip = { "afl-gui.upgrade-approve-tip" },
      tags = { afl_upgrade = true, surface = surface_index, bx = row.bx, by = row.by },
    })
  end
end

local function restore(r, last)
  if not last then return end
  r.kind.selected_index = KIND_INDEX[last.kind] or 1
  if last.recipe and prototypes.recipe[last.recipe] then r.recipe.elem_value = last.recipe end
  if last.resource and prototypes.entity[last.resource] then r.resource.elem_value = last.resource end
  if last.product and prototypes.fluid[last.product] then r.product.elem_value = last.product end
  r.target.text = last.target and tostring(last.target) or DEFAULT_TARGET[last.kind] or "60"
  r.delivery.selected_index = last.cursor and 2 or 1
end

function M.window_closed(element)
  return element ~= nil and element.valid and element.name == M.WINDOW
end

function M.window_open(player)
  return player.gui.screen[M.WINDOW] ~= nil
end

function M.toggle(player)
  local screen = player.gui.screen
  if screen[M.WINDOW] then
    local r, p = refs(player.index)
    p.last_input = M.request(player)
    p.window_location = screen[M.WINDOW].location
    if alive(r.pane) then p.window_tab = r.pane.selected_tab_index end
    screen[M.WINDOW].destroy()
    return
  end
  local r, p = refs(player.index)
  local frame = screen.add({ type = "frame", name = M.WINDOW, direction = "vertical" })
  local bar = frame.add({ type = "flow", direction = "horizontal" })
  bar.drag_target = frame
  local title = bar.add({
    type = "label", caption = { "afl-gui.title" }, style = "frame_title", ignored_by_interaction = true,
  })
  title.drag_target = frame
  local handle = bar.add({ type = "empty-widget", style = "draggable_space_header", ignored_by_interaction = false })
  handle.drag_target = frame
  handle.style.horizontally_stretchable = true
  handle.style.height = 24
  handle.style.right_margin = 4
  bar.add({
    type = "sprite-button", name = "afl-window-close", sprite = "utility/close", style = "frame_action_button",
    tooltip = { "afl-gui.close-window" },
  })
  if p.window_location then
    frame.location = p.window_location
  else
    frame.auto_center = true
  end
  local pane = frame.add({ type = "tabbed-pane" })
  progress_tab(pane, r)
  grid_tab(pane, r)
  plan_tab(pane, r)
  materials_tab(pane, r)
  upgrade_tab(pane, r)
  directive_tab(pane, r)
  r.pane = pane
  pane.selected_tab_index = p.window_tab or 1
  restore(r, p.last_input)
  show_picks(r)
  r.progress = message(frame)
  M.refresh(player)
  M.fit(player)
  player.opened = frame
end

function M.fit(player)
  local frame = player.gui.screen[M.WINDOW]
  if not alive(frame) then return end
  local r = refs(player.index)
  if not alive(r.pane) then return end
  local location = frame.location
  local top = location and location.y or 0
  local height, moved = window.fit(player.display_resolution.height, player.display_scale, top)
  if location and moved ~= location.y then frame.location = { x = location.x, y = moved } end
  for _, t in ipairs(r.pane.tabs) do t.content.style.maximal_height = height end
end


function M.show_progress(player, view)
  local r = refs(player.index)
  if not alive(r.stage_title) then return end
  r.stage_title.caption = view.title
  r.stage_goals.clear()
  for i, line in ipairs(view.goals) do
    if i == view.next then
      local row = r.stage_goals
      if view.queue then row = r.stage_goals.add({ type = "flow", direction = "horizontal" }) end
      local label = row.add({ type = "label", caption = { "", { "afl-progress.next" }, " ", line } })
      label.style.font = "default-bold"
      if view.queue then
        row.add({
          type = "button", name = "afl-queue-research", caption = { "afl-gui.queue-research" },
          tooltip = { "afl-gui.queue-research-tip" }, tags = { tech = view.queue },
        })
      end
    else
      r.stage_goals.add({ type = "label", caption = line })
    end
  end
  if alive(r.stage_average) then say(r.stage_average, view.average) end
  say(r.stage_how, view.how)
  say(r.stage_hint, view.hint)
  if alive(r.stage_pick) then r.stage_pick.selected_index = view.shown end
  r.stage_current = view.current
  if alive(r.city_target) and view.city_target then
    r.city_target.text, r.city_auto = progress.city_text(r.city_target.text, r.city_auto, view.city_target)
  end
  for id, f in pairs(r.tools or {}) do
    if alive(f) then f.visible = id == view.tool end
  end
end

function M.ensure_button(player)
  local flow = button_flow(player)
  if flow["afl-open"] then return end
  flow.add({
    type = "sprite-button", name = "afl-open", sprite = "item/train-stop", style = "mod_gui_button",
    tooltip = { "afl-gui.open-window" },
  })
end

function M.show_hud(player, hud)
  local flow = frame_flow(player)
  local frame = flow["afl-hud"]
  if not hud then
    if frame then frame.destroy() end
    return
  end
  if not frame then
    frame = flow.add({ type = "frame", name = "afl-hud", direction = "vertical", style = "non_draggable_frame" })
    frame.style.maximal_width = 320
    frame.add({ type = "label", name = "title" }).style.font = "default-bold"
    local next_line = frame.add({ type = "label", name = "next" })
    next_line.style.single_line = false
  end
  local tip = { "afl-gui.hud-tip" }
  frame.tooltip = tip
  frame.title.tooltip = tip
  frame.next.tooltip = tip
  frame.title.caption = hud.title
  frame.next.caption = hud.next or ""
  frame.next.visible = hud.next ~= nil
end

function M.open_progress(player)
  local r = refs(player.index)
  if alive(r.pane) then r.pane.selected_tab_index = 1 end
end

function M.progress_shown(player)
  local r = refs(player.index)
  if not alive(r.stage_pick) then return nil end
  local index = r.stage_pick.selected_index
  if index == r.stage_current then return nil end
  return index
end

function M.progress_open(player)
  return alive(refs(player.index).stage_title) == true
end

function M.early_input(player)
  local r = refs(player.index)
  if not (alive(r.early_resource) and alive(r.early_target)) then return nil end
  return EARLY_RESOURCES[r.early_resource.selected_index], tonumber(r.early_target.text)
end

function M.steam_input(player)
  local r = refs(player.index)
  if not alive(r.steam_target) then return nil end
  return tonumber(r.steam_target.text)
end

function M.bus_input(player)
  local r = refs(player.index)
  if not alive(r.bus_target) then return nil end
  return tonumber(r.bus_target.text)
end

function M.oil_input(player)
  local r = refs(player.index)
  if not alive(r.oil_target) then return nil end
  return tonumber(r.oil_target.text)
end

function M.city_input(player)
  local r = refs(player.index)
  if not (alive(r.city_target) and alive(r.city_distance) and alive(r.city_fuel)) then return nil end
  return tonumber(r.city_target.text), tonumber(r.city_distance.text), r.city_fuel.elem_value
end

local DONE_COLOR = { 0.5, 1, 0.5 }

local function city_line(t, line)
  t.add({
    type = "label", caption = "[" .. line.kind .. "=" .. line.item .. "]",
    elem_tooltip = form.elem_tip(line.kind, line.item, prototypes),
  })
  t.add({ type = "label", caption = { "afl-bus.city-rate", line.rate } })
  local machine = t.add({
    type = "label",
    caption = line.machine and (line.placed
      and { "afl-bus.city-machine-placed", "[item=" .. line.machine .. "]", line.placed, line.machines }
      or { "afl-bus.city-machine", "[item=" .. line.machine .. "]", line.machines }) or "",
    elem_tooltip = line.machine and form.elem_tip("entity", line.machine, prototypes),
  })
  if line.placed and line.machines and line.placed >= line.machines then machine.style.font_color = DONE_COLOR end
  t.add({
    type = "label", caption = line.trains and { "afl-bus.city-trains", line.trains } or { "afl-bus.city-no-trains" },
  })
  if line.action then
    local a = line.action
    local b = t.add({
      type = "button", caption = a.kind == "mining" and { "afl-gui.city-mine" } or { "afl-gui.city-block" },
      tooltip = a.kind == "mining" and { "afl-gui.city-mine-tip" } or { "afl-gui.city-block-tip" },
      tags = {
        afl_city = a.kind, name = a.name, target = a.target, icon = "[" .. line.kind .. "=" .. line.item .. "]",
        product = a.product,
      },
    })
    b.style.height = 24
    b.style.minimal_width = 0
  else
    t.add({ type = "empty-widget" })
  end
end

function M.city_show(player, view)
  local r = refs(player.index)
  if not alive(r.city_table) then return end
  local t = r.city_table
  t.clear()
  for _, e in ipairs(city_plan.lines(view)) do
    if e.head then
      for _, k in ipairs(city_plan.HEAD) do
        t.add({ type = "label", caption = { "afl-bus." .. k }, style = "bold_label" })
      end
      t.add({ type = "empty-widget" })
    elseif e.section then
      t.add({ type = "label", caption = { "afl-bus.city-head-raw" }, style = "bold_label" })
      for _ = 1, 4 do t.add({ type = "empty-widget" }) end
    else
      city_line(t, e.line)
    end
  end
end

-- 버튼 태그는 계산 당시 원형 이름이다 → 모드가 바뀐 뒤 옛 표의 버튼일 수 있다.
function M.city_fill(player, tags)
  local r = refs(player.index)
  if not (alive(r.kind) and alive(r.pane)) then return false end
  local mining = tags.afl_city == "mining"
  local entity = mining and prototypes.entity[tags.name]
  if mining and not (entity and (entity.type == "resource" or entity.type == "offshore-pump")) then return false end
  if not mining and not prototypes.recipe[tags.name] then return false end
  if tags.product and not prototypes.fluid[tags.product] then return false end
  r.kind.selected_index = KIND_INDEX[tags.afl_city]
  show_picks(r)
  r.recipe.elem_value = not mining and tags.name or nil
  r.resource.elem_value = mining and tags.name or nil
  if alive(r.product) then r.product.elem_value = tags.product end
  r.target.text = tostring(tags.target)
  r.pane.selected_tab_index = r.plan_tab
  local icon = tags.icon or "[" .. (prototypes.item[tags.name] and "item" or "fluid") .. "=" .. tags.name .. "]"
  if entity and entity.type == "offshore-pump" then icon = "[entity=" .. tags.name .. "]" end
  say(r.plan_msg, { "afl-bus.city-filled", icon, tags.target })
  return true
end

function M.robots_input(player)
  local r = refs(player.index)
  if not (alive(r.robots_target) and alive(r.robots_distance)) then return nil end
  return tonumber(r.robots_target.text), tonumber(r.robots_distance.text)
end

function M.set_consulted(player, tick, path)
  local r = refs(player.index)
  if not alive(r.consulted) then return end
  say(r.consulted, tick and { "afl-gui.exported", tick, path })
end

-- 행성 표면은 게임이 surface.localised_name 을 무시할 수 있어 행성 원형 이름을 먼저 쓴다.
local function surface_name(surface)
  local planet = surface.planet
  return planet and planet.prototype.localised_name or surface.localised_name or surface.name
end

function M.refresh(player)
  local r, p = refs(player.index)
  if not alive(r.surface) then return end
  local surface = player.surface
  r.surface.caption = { "afl-gui.surface", surface_name(surface) }
  local cfg = storage.grids[surface.index]
  local origin = p.origin_pending or (cfg and cfg.origin)
  if origin then
    r.origin.caption = { "afl-gui.origin", origin.x, origin.y }
  else
    r.origin.caption = { "afl-gui.origin-unset" }
  end
  if cfg and not p.origin_pending then r.pitch.text = tostring(cfg.pitch) end
  M.update_place(player)
end

function M.update_place(player)
  place_caption(refs(player.index))
end

function M.message(player, where, text)
  local r = refs(player.index)
  local label = r[where]
  if alive(label) then say(label, text) end
  sync_hint(r)
end

function M.progress(player, text)
  local r = refs(player.index)
  if alive(r.progress) then say(r.progress, text) end
end

function M.pitch(player)
  local r = refs(player.index)
  return alive(r.pitch) and tonumber(r.pitch.text) or nil
end

function M.kind_changed(player)
  local r = refs(player.index)
  show_picks(r)
  if alive(r.target) and DEFAULT_TARGETS[r.target.text] then
    r.target.text = DEFAULT_TARGET[KINDS[r.kind.selected_index]] or "60"
  end
  M.message(player, "plan_msg", nil)
end

function M.request(player)
  local r = refs(player.index)
  if not alive(r.kind) then return nil end
  local kind = KINDS[r.kind.selected_index] or "production"
  local picks = kind == "production" or kind == "mining"
  return {
    kind = kind,
    recipe = picks and r.recipe.elem_value or nil,
    resource = picks and r.resource.elem_value or nil,
    product = kind == "production" and alive(r.product) and r.product.elem_value or nil,
    target = tonumber(r.target.text),
    cursor = r.delivery.selected_index == 2,
  }
end

return M
