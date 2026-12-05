local grid = require("core.grid")
local blocks = require("core.blocks")
local jobs = require("core.jobs")
local block = require("core.block")
local calc = require("core.calc")
local purpose = require("core.purpose")
local cursor = require("core.cursor")
local station = require("core.station")
local notice = require("core.notice")
local input = require("adapter.input")
local place = require("adapter.place")
local render = require("adapter.render")
local gui = require("adapter.gui")

local TOOL = "afl-block-selector"
local WINDOW = "afl-toggle-window"

local function init()
  storage.grids = storage.grids or {}
  storage.blocks = storage.blocks or {}
  storage.jobs = storage.jobs or {}
  storage.players = storage.players or {}
  storage.renders = storage.renders or {}
  storage.cursor_pending = storage.cursor_pending or {}
end

script.on_init(init)
script.on_configuration_changed(init)

local function notify(player, where, n)
  local text = notice.localise(n)
  player.print(text)
  if where then gui.message(player, where, text) end
end

local function holding_tool(player)
  local stack = player.cursor_stack
  return stack ~= nil and stack.valid_for_read and stack.name == TOOL
end

local function give(player, where, set)
  local ok, err = cursor.give(function() return player.clear_cursor() end, set)
  if not ok then notify(player, where, err) end
  return ok
end

local function give_tool(player, where, name)
  cursor.cancel(storage.cursor_pending, player.index)
  if give(player, where, function() player.cursor_stack.set_stack({ name = TOOL }) end) then
    purpose.set(storage.players, player.index, name)
  end
end

local function fmt(v) return string.format("%.1f", v) end

local function base_input(player, request)
  local surface = player.surface
  local cfg = storage.grids[surface.index]
  if not cfg then return nil, "no-grid" end
  if not request.target or request.target <= 0 then return nil, { code = "bad_target" } end
  if request.kind == "mining" then
    if not request.resource then return nil, { code = "no_resource_selected" } end
    return input.mining(player.force, surface, cfg, request)
  end
  if not request.recipe then return nil, { code = "no_recipe" } end
  return input.production(player.force, surface, cfg, request)
end

local function calculate(player)
  local request = gui.request(player)
  local base, err = base_input(player, request)
  if not base then return notify(player, "plan_msg", err) end
  if base.kind == "mining" then
    local per = base.drill.speed * (1 + (base.mining_prod or 0)) / base.resource.mining_time * 60
    return gui.message(player, "plan_msg", notice.localise({ code = "mining_calculated", per_machine = fmt(per) }))
  end
  local plan
  plan, err = block.generate(base)
  if not plan then return notify(player, "plan_msg", err) end
  local lines = {}
  local rates = calc.ingredient_rates(base.recipe, base.machine, base.research_prod, base.target)
  local names = {}
  for name in pairs(rates) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do lines[#lines + 1] = "[item=" .. name .. "] " .. fmt(rates[name]) end
  gui.message(player, "plan_msg", { "", notice.localise({
    code = "calculated", machines = math.ceil(base.target / plan.per_machine), per_machine = fmt(plan.per_machine),
    capacity = fmt(plan.capacity), blocks = plan.blocks_needed,
  }), "\n", table.concat(lines, "  ") })
end

local function place_button(player)
  cursor.cancel(storage.cursor_pending, player.index)
  local request = gui.request(player)
  if not request.cursor then
    storage.players[player.index] = storage.players[player.index] or {}
    storage.players[player.index].request = request
    return give_tool(player, "plan_msg", "place")
  end
  if request.kind == "mining" then return notify(player, "plan_msg", { code = "no_cursor_for_mining" }) end
  local base, err = base_input(player, request)
  if not base then return notify(player, "plan_msg", err) end
  local plan
  plan, err = block.generate(base)
  if not plan then return notify(player, "plan_msg", err) end
  local payload
  payload, err = place.cursor_payload(plan, request.kind)
  if not payload then return notify(player, "plan_msg", err) end
  cursor.defer(storage.cursor_pending, player.index, game.tick, payload)
end

local function give_pending()
  for _, d in ipairs(cursor.due(storage.cursor_pending, game.tick)) do
    local player = game.get_player(d.player_index)
    if player and player.valid and player.connected then
      give(player, "plan_msg", place.cursor_setter(player, d.result))
    end
  end
end

local function save_grid(player)
  local surface = player.surface
  local p = storage.players[player.index] or {}
  local current = storage.grids[surface.index]
  local origin = p.origin_pending or (current and current.origin)
  if not origin then return notify(player, "grid_msg", { code = "no_origin" }) end
  local cfg = { origin = origin, pitch = gui.pitch(player) or 0, cars = input.CARS, car_gap = input.car_gap() }
  local busy = place.surface_busy(surface.index)
  local ok, err = grid.set(storage.grids, surface.index, cfg, storage.blocks[surface.index], busy)
  if not ok then return notify(player, "grid_msg", err) end
  p.origin_pending = nil
  render.grid(surface.index, storage.grids[surface.index])
  notify(player, "grid_msg", { code = "grid_saved" })
  gui.refresh(player)
end

local CLICKS = {
  ["afl-pick-origin"] = function(player) give_tool(player, "grid_msg", "origin") end,
  ["afl-save-grid"] = save_grid,
  ["afl-pick-rails"] = function(player) give_tool(player, "grid_msg", "rails") end,
  ["afl-calc"] = calculate,
  ["afl-place"] = place_button,
  ["afl-pick-clear"] = function(player) give_tool(player, "plan_msg", "clear") end,
}

script.on_event(defines.events.on_gui_click, function(e)
  local handler = e.element.valid and CLICKS[e.element.name]
  if handler then handler(game.get_player(e.player_index)) end
end)

script.on_event(defines.events.on_gui_selection_state_changed, function(e)
  if e.element.name == "afl-delivery" then gui.update_place(game.get_player(e.player_index)) end
end)

local function toggle(e)
  local player = game.get_player(e.player_index)
  gui.toggle(player)
end

script.on_event(WINDOW, toggle)
script.on_event(defines.events.on_lua_shortcut, function(e)
  if e.prototype_name == WINDOW then toggle(e) end
end)

script.on_event(defines.events.on_player_changed_surface, function(e)
  gui.refresh(game.get_player(e.player_index))
end)

local RUN = {}

function RUN.origin(player, _, area)
  local o = grid.origin_from_area(area)
  storage.players[player.index].origin_pending = o
  notify(player, "grid_msg", { code = "origin_set", x = o.x, y = o.y })
  gui.refresh(player)
end

function RUN.rails(player, surface, _, list)
  local count, skipped = place.rails(player, surface, storage.grids[surface.index], list)
  if not count then return notify(player, "grid_msg", skipped) end
  notify(player, "grid_msg", { code = "rails_placed", count = count })
  if #skipped > 0 then
    notify(player, nil, { code = "rails_skipped", count = #skipped })
    for _, s in ipairs(skipped) do notify(player, nil, { code = s.reason, edge = s.edge }) end
  end
end

function RUN.place(player, surface, _, list)
  local cfg = storage.grids[surface.index]
  local request = (storage.players[player.index] or {}).request
  if not request then return notify(player, "plan_msg", "choose-purpose") end
  local base, err = base_input(player, request)
  if not base then return notify(player, "plan_msg", err) end
  local cells
  cells, err = place.blocks(player, surface, cfg, base, request, list)
  if not cells then
    for _, box in ipairs(err.boxes or {}) do render.marker(surface.index, box) end
    return notify(player, "plan_msg", err)
  end
  for _, c in ipairs(cells) do render.cell(surface.index, cfg, c.bx, c.by) end
  notify(player, "plan_msg", { code = "blocks_queued", count = #cells })
end

function RUN.clear(player, surface, _, list)
  local cfg = storage.grids[surface.index]
  local removed, err = blocks.clear(storage.blocks[surface.index] or {}, list, place.busy(surface.index))
  if not removed then return notify(player, "plan_msg", err) end
  for _, b in ipairs(removed) do render.cell(surface.index, cfg, b.bx, b.by) end
  notify(player, "plan_msg", { code = "blocks_cleared", count = #removed })
end

script.on_event(defines.events.on_player_selected_area, function(e)
  if e.item ~= TOOL then return end
  local player = game.get_player(e.player_index)
  local surface = e.surface
  local cfg = storage.grids[surface.index]
  local list = cfg and grid.blocks_in_area(cfg, e.area) or {}
  local r = purpose.selected(storage.players, player.index, { has_grid = cfg ~= nil, blocks = list })
  if r.notice then return notify(player, nil, r.notice) end
  RUN[r.run](player, surface, e.area, list)
end)

script.on_event(defines.events.on_player_alt_selected_area, function(e)
  if e.item == TOOL then purpose.alt_selected(storage.players, e.player_index) end
end)

script.on_event(defines.events.on_player_cursor_stack_changed, function(e)
  purpose.cursor_changed(storage.players, e.player_index, holding_tool(game.get_player(e.player_index)))
end)

local function each_player_progress(text)
  for _, player in pairs(game.players) do gui.progress(player, text) end
end

script.on_event(defines.events.on_tick, function()
  if next(storage.cursor_pending) then give_pending() end
  local job, done = place.step(game.tick)
  if not job then return end
  if done and job.dropped then
    local player = game.get_player(job.player_index)
    if player and player.valid then notify(player, "plan_msg", { code = "blueprint_dropped", count = job.dropped }) end
  end
  if done and #storage.jobs == 0 then
    each_player_progress("")
  elseif game.tick % 30 == 0 then
    local current = storage.jobs[1] or job
    each_player_progress({ "afl-gui.progress", #storage.jobs, math.floor(jobs.progress(current) * 100) })
  end
end)

local function refresh_state(entity, removed)
  if not (entity and entity.valid) then return end
  local surface = entity.surface
  local cfg = storage.grids[surface.index]
  local map = storage.blocks[surface.index]
  if not (cfg and map) then return end
  local force = entity.force.name
  local ev = { name = entity.name, type = entity.type, force = force, position = entity.position, removed = removed }
  local changed = blocks.refresh(map, cfg, ev, function(name, pos)
    local found = surface.find_entity(name, pos)
    return found ~= nil and found.force.name == force
  end)
  if changed then render.cell(surface.index, cfg, changed.bx, changed.by) end
end

local BUILT = {
  defines.events.on_built_entity, defines.events.on_robot_built_entity,
  defines.events.script_raised_built, defines.events.script_raised_revive,
}
local GONE = {
  defines.events.on_player_mined_entity, defines.events.on_robot_mined_entity,
  defines.events.on_entity_died, defines.events.script_raised_destroy,
}
script.on_event(BUILT, function(e) refresh_state(e.entity, false) end)
script.on_event(GONE, function(e) refresh_state(e.entity, true) end)

script.on_event(defines.events.on_train_created, function(e)
  local train = e.train
  local schedule = train.get_schedule()
  local current = { records = schedule.get_record_count() or 0, interrupts = #schedule.get_interrupts() }
  if not station.should_apply(settings.global["afl-universal-schedule"].value, current) then return end
  local data = station.schedule_data()
  for _, r in ipairs(data.records) do schedule.add_record(r) end
  for _, i in ipairs(data.interrupts) do schedule.add_interrupt(i) end
end)
