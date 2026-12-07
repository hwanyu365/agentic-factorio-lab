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
local STAGES = require("core.progress").STAGES

local function refs(player_index)
  storage.players[player_index] = storage.players[player_index] or {}
  local p = storage.players[player_index]
  p.refs = p.refs or {}
  return p.refs, p
end

local function progress_tab(pane, r)
  local tab = pane.add({ type = "tab", caption = { "afl-gui.tab-progress" } })
  local flow = pane.add({ type = "flow", direction = "vertical" })
  pane.add_tab(tab, flow)
  local row = flow.add({ type = "flow", direction = "horizontal" })
  local stages = {}
  for i, s in ipairs(STAGES) do stages[i] = { "afl-progress.stage-" .. s.id } end
  r.stage_pick = row.add({
    type = "drop-down", name = "afl-progress-stage", items = stages, selected_index = 1,
    tooltip = { "afl-gui.progress-stage" },
  })
  row.add({ type = "button", name = "afl-progress-refresh", caption = { "afl-gui.progress-refresh" } })
  row.add({ type = "button", name = "afl-consult-export", caption = { "afl-gui.consult-export" } })
  r.consulted = flow.add({ type = "label" })
  r.stage_title = flow.add({ type = "label" })
  r.stage_title.style.font = "default-bold"
  r.stage_goals = flow.add({ type = "flow", direction = "vertical" })
  r.stage_how = flow.add({ type = "label" })
  r.stage_how.style.single_line = false
  r.stage_how.style.maximal_width = 420
  r.stage_hint = flow.add({ type = "label" })
  r.stage_hint.style.single_line = false
  r.stage_hint.style.maximal_width = 420
  r.tools = {}
  local body = flow
  local function tool(id)
    local f = body.add({ type = "flow", direction = "vertical" })
    r.tools[id] = f
    return f
  end
  flow = tool("early")
  flow.add({ type = "label", caption = { "afl-gui.early-title" } }).style.font = "default-bold"
  local early = flow.add({ type = "flow", direction = "horizontal" })
  local items = {}
  for i, name in ipairs(EARLY_RESOURCES) do items[i] = { "item-name." .. name } end
  r.early_resource = early.add({ type = "drop-down", name = "afl-early-resource", items = items, selected_index = 1 })
  early.add({ type = "label", caption = { "afl-gui.early-target" } })
  r.early_target = early.add({ type = "textfield", name = "afl-early-target", text = "30", numeric = true })
  r.early_target.style.width = 60
  early.add({ type = "button", name = "afl-early-give", caption = { "afl-gui.early-give" } })
  r.early_msg = flow.add({ type = "label" })
  flow = tool("steam")
  flow.add({ type = "label", caption = { "afl-gui.steam-title" } }).style.font = "default-bold"
  local steam = flow.add({ type = "flow", direction = "horizontal" })
  steam.add({ type = "label", caption = { "afl-gui.steam-target" } })
  r.steam_target = steam.add({ type = "textfield", name = "afl-steam-target", text = "3", numeric = true })
  r.steam_target.style.width = 60
  steam.add({ type = "button", name = "afl-steam-give", caption = { "afl-gui.steam-give" } })
  r.steam_msg = flow.add({ type = "label" })
  flow = tool("bus")
  flow.add({ type = "label", caption = { "afl-gui.bus-title" } }).style.font = "default-bold"
  local bus = flow.add({ type = "flow", direction = "horizontal" })
  bus.add({ type = "label", caption = { "afl-gui.bus-target" } })
  r.bus_target = bus.add({ type = "textfield", name = "afl-bus-target", text = "30", numeric = true })
  r.bus_target.style.width = 60
  bus.add({ type = "button", name = "afl-bus-calc", caption = { "afl-gui.bus-calc" } })
  r.bus_msg = flow.add({ type = "label" })
  r.bus_msg.style.single_line = false
  r.bus_msg.style.maximal_width = 420
  flow = tool("oil")
  flow.add({ type = "label", caption = { "afl-gui.oil-title" } }).style.font = "default-bold"
  local oil = flow.add({ type = "flow", direction = "horizontal" })
  oil.add({ type = "label", caption = { "afl-gui.oil-target" } })
  r.oil_target = oil.add({ type = "textfield", name = "afl-oil-target", text = "30", numeric = true })
  r.oil_target.style.width = 60
  oil.add({ type = "button", name = "afl-oil-calc", caption = { "afl-gui.oil-calc" } })
  r.oil_msg = flow.add({ type = "label" })
  r.oil_msg.style.single_line = false
  r.oil_msg.style.maximal_width = 420
  flow = tool("robots")
  flow.add({ type = "label", caption = { "afl-gui.robots-title" } }).style.font = "default-bold"
  local robots = flow.add({ type = "flow", direction = "horizontal" })
  robots.add({ type = "label", caption = { "afl-gui.robots-target" } })
  r.robots_target = robots.add({ type = "textfield", name = "afl-robots-target", text = "600", numeric = true })
  r.robots_target.style.width = 60
  robots.add({ type = "label", caption = { "afl-gui.robots-distance" } })
  r.robots_distance = robots.add({ type = "textfield", name = "afl-robots-distance", text = "50", numeric = true })
  r.robots_distance.style.width = 60
  robots.add({ type = "button", name = "afl-robots-calc", caption = { "afl-gui.robots-calc" } })
  r.robots_msg = flow.add({ type = "label" })
end

local function grid_tab(pane, r)
  local tab = pane.add({ type = "tab", caption = { "afl-gui.tab-grid" } })
  local flow = pane.add({ type = "flow", direction = "vertical" })
  pane.add_tab(tab, flow)
  r.surface = flow.add({ type = "label" })
  r.origin = flow.add({ type = "label" })
  local row = flow.add({ type = "flow", direction = "horizontal" })
  row.add({ type = "label", caption = { "afl-gui.pitch" } })
  r.pitch = row.add({ type = "textfield", name = "afl-pitch", text = "100", numeric = true })
  r.pitch.style.width = 60
  local buttons = flow.add({ type = "flow", direction = "horizontal" })
  buttons.add({ type = "button", name = "afl-pick-origin", caption = { "afl-gui.pick-origin" } })
  buttons.add({ type = "button", name = "afl-save-grid", caption = { "afl-gui.save-grid" } })
  buttons.add({ type = "button", name = "afl-pick-rails", caption = { "afl-gui.pick-rails" } })
  r.grid_msg = flow.add({ type = "label" })
  r.grid_msg.style.single_line = false
end

-- 재활용 범주는 recycler 모드가 있을 때만 있다 → 없는 범주로 거르면 오류다.
local function recipe_filters()
  local out = { { filter = "hidden", invert = true }, { filter = "is-parameter", invert = true, mode = "and" } }
  if prototypes.recipe_category["recycling"] then
    out[3] = { filter = "category", category = "recycling", invert = true, mode = "and" }
  end
  return out
end

local KINDS = { "production", "mining", "power" }
local KIND_INDEX = { production = 1, mining = 2, power = 3 }

local function plan_tab(pane, r)
  local tab = pane.add({ type = "tab", caption = { "afl-gui.tab-plan" } })
  local flow = pane.add({ type = "flow", direction = "vertical" })
  pane.add_tab(tab, flow)
  local row = flow.add({ type = "flow", direction = "horizontal" })
  r.kind = row.add({
    type = "drop-down", name = "afl-kind", selected_index = 1,
    items = { { "afl-gui.kind-production" }, { "afl-gui.kind-mining" }, { "afl-gui.kind-power" } },
  })
  r.recipe = row.add({
    type = "choose-elem-button", name = "afl-recipe", elem_type = "recipe", elem_filters = recipe_filters(),
  })
  r.resource = row.add({
    type = "choose-elem-button", name = "afl-resource", elem_type = "entity",
    elem_filters = { { filter = "type", type = "resource" } },
  })
  row = flow.add({ type = "flow", direction = "horizontal" })
  row.add({ type = "label", caption = { "afl-gui.target" } })
  r.target = row.add({ type = "textfield", name = "afl-target", text = "60", numeric = true, allow_decimal = true })
  r.target.style.width = 80
  r.delivery = row.add({
    type = "drop-down", name = "afl-delivery", selected_index = 2,
    items = { { "afl-gui.delivery-ghost" }, { "afl-gui.delivery-cursor" } },
  })
  local buttons = flow.add({ type = "flow", direction = "horizontal" })
  buttons.add({ type = "button", name = "afl-calc", caption = { "afl-gui.calc" } })
  r.place = buttons.add({ type = "button", name = "afl-place", caption = { "afl-gui.place-ghost" } })
  buttons.add({ type = "button", name = "afl-pick-clear", caption = { "afl-gui.pick-clear" } })
  r.plan_msg = flow.add({ type = "label" })
  r.plan_msg.style.single_line = false
end

local function materials_tab(pane, r)
  local tab = pane.add({ type = "tab", caption = { "afl-gui.tab-materials" } })
  local flow = pane.add({ type = "flow", direction = "vertical" })
  pane.add_tab(tab, flow)
  local buttons = flow.add({ type = "flow", direction = "horizontal" })
  buttons.add({ type = "button", name = "afl-materials-refresh", caption = { "afl-gui.materials-refresh" } })
  r.guide = buttons.add({ type = "button", name = "afl-guide-toggle", caption = { "afl-gui.guide-on" } })
  r.guide_status = flow.add({ type = "label" })
  local scroll = flow.add({ type = "scroll-pane", vertical_scroll_policy = "auto" })
  scroll.style.maximal_height = 400
  r.materials = scroll.add({ type = "table", column_count = 4 })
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
  if #rows == 0 then
    r.materials.add({ type = "label", caption = { "afl-gui.materials-none" } })
    return
  end
  for _, h in ipairs({ "materials-item", "materials-required", "materials-have", "materials-short" }) do
    r.materials.add({ type = "label", caption = { "afl-gui." .. h } })
  end
  for _, row in ipairs(rows) do
    r.materials.add({ type = "label", caption = "[item=" .. row.name .. "]" })
    r.materials.add({ type = "label", caption = tostring(row.required) })
    r.materials.add({ type = "label", caption = tostring(row.have) })
    r.materials.add({ type = "label", caption = tostring(row.short) })
  end
end

function M.materials_counting(player)
  local r = refs(player.index)
  if not alive(r.materials) then return end
  r.materials.clear()
  r.materials.add({ type = "label", caption = { "afl-gui.materials-counting" } })
end

function M.guide_state(player, on, status)
  local r = refs(player.index)
  if alive(r.guide) then r.guide.caption = on and { "afl-gui.guide-off" } or { "afl-gui.guide-on" } end
  if alive(r.guide_status) then r.guide_status.caption = status or "" end
end

local function upgrade_tab(pane, r)
  local tab = pane.add({ type = "tab", caption = { "afl-gui.tab-upgrade" } })
  local scroll = pane.add({ type = "scroll-pane", vertical_scroll_policy = "auto" })
  scroll.style.maximal_height = 400
  pane.add_tab(tab, scroll)
  r.upgrade_msg = scroll.add({ type = "label" })
  r.upgrade_msg.style.single_line = false
  r.upgrades = scroll.add({ type = "table", column_count = 2 })
  r.upgrade_tab = #pane.tabs
end

local function directive_tab(pane, r)
  local tab = pane.add({ type = "tab", caption = { "afl-gui.tab-directive" } })
  local scroll = pane.add({ type = "scroll-pane", vertical_scroll_policy = "auto" })
  scroll.style.maximal_height = 500
  pane.add_tab(tab, scroll)
  local row = scroll.add({ type = "flow", direction = "horizontal" })
  row.add({ type = "button", name = "afl-export", caption = { "afl-gui.export" } })
  r.exported = row.add({ type = "label" })
  r.directive_text = scroll.add({ type = "text-box", name = "afl-directive-text" })
  r.directive_text.style.width = 420
  r.directive_text.style.height = 100
  row = scroll.add({ type = "flow", direction = "horizontal" })
  row.add({ type = "button", name = "afl-inspect", caption = { "afl-gui.inspect" } })
  r.run = row.add({ type = "button", name = "afl-run", caption = { "afl-gui.run" }, enabled = false })
  r.udp_status = row.add({ type = "label" })
  r.directive_msg = scroll.add({ type = "label" })
  r.directive_msg.style.single_line = false
  r.preview = scroll.add({ type = "table", column_count = 2 })
  r.results = scroll.add({ type = "table", column_count = 2 })
  row = scroll.add({ type = "flow", direction = "horizontal" })
  row.add({ type = "label", caption = { "afl-gui.todos" } })
  row.add({ type = "button", name = "afl-todo-clear", caption = { "afl-gui.todo-clear" } })
  r.todos = scroll.add({ type = "table", column_count = 1 })
end

local function action_caption(index, item)
  local out = { "", index .. ". " .. item.type }
  if item.surface then out[#out + 1] = " " .. item.surface end
  if item.bx then out[#out + 1] = " (" .. item.bx .. ", " .. item.by .. ")" end
  return out
end

function M.fill_preview(player, preview, seq)
  local r = refs(player.index)
  if not alive(r.preview) then return end
  r.preview.clear()
  r.run.enabled = preview ~= nil
  r.run.tags = { afl_seq = seq }
  for _, item in ipairs(preview or {}) do
    r.preview.add({ type = "label", caption = action_caption(item.index, item) })
    if item.approval == "item" then
      r.preview.add({
        type = "checkbox", state = false, caption = { "afl-gui.approve" }, tags = { afl_approve = item.index },
      })
    else
      r.preview.add({ type = "empty-widget" })
    end
  end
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
    r.directive_msg.caption = { "", { "afl-gui.result-rejected" }, " ", e.path or "", " ", reason }
    return
  end
  for _, res in ipairs(record.results) do
    local head = res.index .. ". " .. tostring(actions[res.index])
    r.results.add({ type = "label", caption = { "", head, " ", { "afl-gui.status-" .. res.status } } })
    r.results.add({ type = "label", caption = reason_text(res) })
  end
end

function M.fill_todos(player, todos)
  local r = refs(player.index)
  if not alive(r.todos) then return end
  r.todos.clear()
  for _, t in ipairs(todos) do r.todos.add({ type = "label", caption = t.text }) end
end

function M.set_exported(player, tick, path)
  local r = refs(player.index)
  if not alive(r.exported) then return end
  r.exported.caption = tick and { "afl-gui.exported", tick, path } or ""
end

function M.set_udp(player, status)
  local r = refs(player.index)
  if not alive(r.udp_status) then return end
  r.udp_status.caption = status and { "afl-gui.udp-" .. status } or ""
end

function M.directive_raw(player)
  local r = refs(player.index)
  return alive(r.directive_text) and r.directive_text.text or ""
end

local function fmt(v) return v and string.format("%.1f", v) or "-" end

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
    r.upgrades.add({ type = "label", caption = row_caption(row) })
    r.upgrades.add({
      type = "button", name = "afl-upgrade-" .. row.bx .. "_" .. row.by, caption = { "afl-gui.upgrade-approve" },
      tags = { afl_upgrade = true, surface = surface_index, bx = row.bx, by = row.by },
    })
  end
end

local function restore(r, last)
  if not last then return end
  r.kind.selected_index = KIND_INDEX[last.kind] or 1
  if last.recipe and prototypes.recipe[last.recipe] then r.recipe.elem_value = last.recipe end
  if last.resource and prototypes.entity[last.resource] then r.resource.elem_value = last.resource end
  if last.target then r.target.text = tostring(last.target) end
  r.delivery.selected_index = last.cursor and 2 or 1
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
  r.progress = frame.add({ type = "label" })
  M.refresh(player)
end


function M.show_progress(player, view)
  local r = refs(player.index)
  if not alive(r.stage_title) then return end
  r.stage_title.caption = view.title
  r.stage_goals.clear()
  for i, line in ipairs(view.goals) do
    if i == view.next then
      local label = r.stage_goals.add({ type = "label", caption = { "", { "afl-progress.next" }, " ", line } })
      label.style.font = "default-bold"
    else
      r.stage_goals.add({ type = "label", caption = line })
    end
  end
  r.stage_how.caption = view.how or ""
  r.stage_how.visible = view.how ~= nil
  r.stage_hint.caption = view.hint
  if alive(r.stage_pick) then r.stage_pick.selected_index = view.shown end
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
  frame.title.caption = hud.title
  frame.next.caption = hud.next or ""
  frame.next.visible = hud.next ~= nil
end

function M.progress_shown(player)
  local r = refs(player.index)
  return alive(r.stage_pick) and r.stage_pick.selected_index or nil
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

function M.robots_input(player)
  local r = refs(player.index)
  if not (alive(r.robots_target) and alive(r.robots_distance)) then return nil end
  return tonumber(r.robots_target.text), tonumber(r.robots_distance.text)
end

function M.set_consulted(player, tick, path)
  local r = refs(player.index)
  if not alive(r.consulted) then return end
  r.consulted.caption = tick and { "afl-gui.exported", tick, path } or ""
end

function M.refresh(player)
  local r, p = refs(player.index)
  if not alive(r.surface) then return end
  local surface = player.surface
  r.surface.caption = { "afl-gui.surface", surface.name }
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
  local r = refs(player.index)
  if not alive(r.place) then return end
  local cursor = r.delivery.selected_index == 2
  r.place.caption = cursor and { "afl-gui.place-cursor" } or { "afl-gui.place-ghost" }
end

function M.message(player, where, text)
  local r = refs(player.index)
  local label = r[where]
  if alive(label) then label.caption = text end
end

function M.progress(player, text)
  local r = refs(player.index)
  if alive(r.progress) then r.progress.caption = text end
end

function M.pitch(player)
  local r = refs(player.index)
  return alive(r.pitch) and tonumber(r.pitch.text) or nil
end

function M.request(player)
  local r = refs(player.index)
  if not alive(r.kind) then return nil end
  local kind = KINDS[r.kind.selected_index] or "production"
  return {
    kind = kind,
    recipe = kind ~= "power" and r.recipe.elem_value or nil,
    resource = kind ~= "power" and r.resource.elem_value or nil,
    target = tonumber(r.target.text),
    cursor = r.delivery.selected_index == 2,
  }
end

return M
