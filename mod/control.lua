local grid = require("core.grid")
local blocks = require("core.blocks")
local jobs = require("core.jobs")
local block = require("core.block")
local calc = require("core.calc")
local purpose = require("core.purpose")
local cursor = require("core.cursor")
local station = require("core.station")
local unlock = require("core.unlock")
local materials = require("core.materials")
local handplace = require("core.handplace")
local notice = require("core.notice")
local tech_names = require("core.names")
local placement = require("core.placement")
local memo = require("core.memo")
local preview = require("core.preview")
local input = require("adapter.input")
local place = require("adapter.place")
local outposts = require("adapter.outpost")
local trunks = require("adapter.trunk")
local walls = require("adapter.citywall")
local smelts = require("adapter.smelt")
local plates = require("adapter.plate")
local solars = require("adapter.solar")
local sciences = require("adapter.science")
local sciencebelts = require("adapter.sciencebelt")
local smelt_core = require("core.smelt")
local cities = require("adapter.cityblock")
local bp = require("adapter.bp")
local outpost_core = require("core.outpost")

local render = require("adapter.render")
local gui = require("adapter.gui")
local validate = require("directive.validate")
local execute = require("directive.execute")
local state = require("directive.state")
local udp = require("directive.udp")
local bind = require("directive.bind")
local progress = require("core.progress")
local tech_queue = require("core.research")
local form = require("core.form")
local powerlink = require("core.powerlink")
local consult = require("core.consult")
local early = require("core.early")
local steam = require("core.steam")
local robots = require("core.robots")
local bus = require("core.bus")
local oil = require("core.oil")
local city = require("core.city")

tech_names.lookup = function(name)
  local t = prototypes.technology[name]
  return t and t.localised_name
end

local TOOL = "afl-block-selector"
local STATE_FILE = "agentic-factorio-lab/state.json"
local CONSULT_FILE = "agentic-factorio-lab/consult.json"
local WINDOW = "afl-toggle-window"

local function init()
  storage.grids = storage.grids or {}
  storage.blocks = storage.blocks or {}
  storage.jobs = storage.jobs or {}
  storage.players = storage.players or {}
  storage.renders = storage.renders or {}
  storage.cursor_pending = storage.cursor_pending or {}
  storage.city_pending = storage.city_pending or {}
  storage.material_jobs = storage.material_jobs or {}
  storage.rail_boxes = storage.rail_boxes or {}
  storage.stage_best = storage.stage_best or {}
  storage.recounts = storage.recounts or blocks.new_queue()
  storage.plan_epoch = storage.plan_epoch or {}
  storage.consult = storage.consult or {}
  storage.cursor_plans = storage.cursor_plans or {}
  storage.cursor_plan_next = storage.cursor_plan_next or 0
  storage.claim_notes = storage.claim_notes or {}
  storage.power_links = storage.power_links or {}
  storage.progress_dirty = storage.progress_dirty or {}
  storage.closed_loads = storage.closed_loads or {}
  storage.loads_dirty = storage.loads_dirty or {}
  blocks.drop_index(storage.blocks)
  for name, n in pairs(storage.plan_epoch) do storage.plan_epoch[name] = n + 1 end
end

-- 생성 결과 재사용은 storage 밖에 둔다 → 생성이 결정적이라 참여·불러오기 뒤 다시 생성해도 같다.
local plan_cache = {}

-- 다른 모드의 구성 변경 처리가 이 모드의 init 보다 먼저 연구를 끝내 이 이벤트를 낼 수 있다.
local function bump_epoch(force)
  storage.plan_epoch = storage.plan_epoch or {}
  storage.plan_epoch[force.name] = (storage.plan_epoch[force.name] or 0) + 1
end

local update_hud

local function start()
  init()
  for _, player in pairs(game.players) do
    update_hud(player)
    player.set_shortcut_toggled(WINDOW, gui.window_open(player))
  end
end

local function train_fuel()
  local name = settings.global["afl-train-fuel"].value
  return prototypes.item[name] and name or station.DEFAULT_FUEL
end

local function schedule_state(schedule)
  local current = { records = schedule.get_record_count() or 0, names = {} }
  local interrupts = schedule.get_interrupts()
  current.interrupts = #interrupts
  for i, it in ipairs(interrupts) do current.names[i] = it.name end
  return current
end

local function refresh_fuel()
  local fuel = train_fuel()
  local seen = {}
  for _, surface in pairs(game.surfaces) do
    for _, loco in pairs(surface.find_entities_filtered({ type = "locomotive" })) do
      local train = loco.train
      if train and not seen[train.id] then
        seen[train.id] = true
        local schedule = train.get_schedule()
        if station.universal(schedule_state(schedule)) then
          local kind = station.schedule_kind(#train.cargo_wagons, #train.fluid_wagons)
          schedule.set_interrupts(station.schedule_data(kind, fuel).interrupts)
        end
      end
    end
  end
end

script.on_init(start)
script.on_configuration_changed(function()
  start()
  refresh_fuel()
end)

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
  local ok, err = cursor.give(function() return player.cursor_stack ~= nil end,
    function() return player.clear_cursor() end, set)
  if not ok then notify(player, where, err) end
  return ok
end

local function cancel_cursor(player, where)
  local err = cursor.cancel(storage.cursor_pending, player.index)
  if err then notify(player, where, err) end
end

local function give_tool(player, where, name)
  cancel_cursor(player, where)
  if give(player, where, function() player.cursor_stack.set_stack({ name = TOOL }) end) then
    purpose.set(storage.players, player.index, name)
  end
end

local fmt = notice.fmt

local function read_input(force, surface, cfg, request)
  if request.kind == "mining" then
    if not request.resource then return nil, { code = "no_resource_selected" } end
    return input.mining(force, surface, cfg, request)
  end
  if request.kind == "power" then return input.power(force, surface, cfg, request) end
  if request.kind == "nuclear" then return input.nuclear(force, surface, cfg, request) end
  if request.kind == "depot" then return input.depot(force, surface, cfg, request) end
  if not request.recipe then return nil, { code = "no_recipe" } end
  return input.production(force, surface, cfg, request)
end

local input_cache = {}

-- 입력 읽기도 생성 결과와 같은 열쇠로 다시 쓴다 → 버튼 뒤 선택 틱이 원형 조회를 다시 하지 않는다 (D#52).
local function base_input(player, request, surface)
  surface = surface or player.surface
  local cfg = storage.grids[surface.index]
  if not cfg then return nil, "no-grid" end
  local bad = form.target_error(request.kind, request.target)
  if bad then return nil, bad end
  local force = player.force
  local key = memo.plan_key(request, surface.index, force.name, storage.plan_epoch[force.name] or 0, cfg)
  return memo.get(input_cache, key, function() return read_input(force, surface, cfg, request) end)
end

local function production_plan(player, request, base)
  local surface = player.surface
  local force = player.force.name
  local key = memo.plan_key(request, surface.index, force, storage.plan_epoch[force] or 0, storage.grids[surface.index])
  return memo.get(plan_cache, key, function() return block.generate(base) end)
end

local function stage_line(plan)
  if plan.byproduct_east then
    return { "", "\n", notice.localise({
      code = "byproduct_east", item = plan.byproduct_east.icon, rate = fmt(plan.byproduct_east.rate),
    }) }
  end
  if plan.byproduct then
    return { "", "\n", notice.localise({
      code = "byproduct", item = plan.byproduct.icon, rate = fmt(plan.byproduct.rate),
    }) }
  end
  if plan.beacon then
    local b = plan.beacon
    return { "", "\n", notice.localise({
      code = "beacons", beacon = "[item=" .. b.name .. "]", count = b.count, module = "[item=" .. b.module .. "]",
      modules = b.count * prototypes.entity[b.name].module_inventory_size,
    }) }
  end
  if not plan.stage then return "" end
  return { "", "\n", notice.localise({
    code = "two_stage", item = "[item=" .. plan.stage.item .. "]", machines = plan.stage.machines,
  }) }
end

local function calculate(player)
  local request = gui.request(player)
  local base, err = base_input(player, request)
  if not base then return notify(player, "plan_msg", err) end
  if base.kind == "mining" then
    local locked = block.unlock_error(base)
    if locked then return notify(player, "plan_msg", locked) end
    local per = block.drill_rate(base)
    return gui.message(player, "plan_msg", notice.localise({ code = "mining_calculated", per_machine = fmt(per) }))
  end
  local plan
  plan, err = production_plan(player, request, base)
  if not plan then return notify(player, "plan_msg", err) end
  if base.kind == "power" then
    return gui.message(player, "plan_msg", notice.localise({
      code = "power_calculated", capacity = fmt(plan.capacity / 1e6), panels = plan.panels,
      accumulators = plan.accumulators, blocks = plan.blocks_needed,
    }))
  end
  if base.kind == "nuclear" then
    return gui.message(player, "plan_msg", notice.localise({
      code = "nuclear_calculated", capacity = fmt(plan.capacity / 1e6), reactors = plan.reactors,
      exchangers = plan.exchangers, turbines = plan.turbines, water = fmt(plan.water),
      fuel = string.format("%.2f", plan.fuel), blocks = plan.blocks_needed,
    }))
  end
  if base.kind == "depot" then
    return gui.message(player, "plan_msg", notice.localise({
      code = "depot_calculated", waits = plan.per_block, fuels = 1, blocks = plan.blocks_needed,
    }))
  end
  local list = plan.ingredients or calc.ingredient_lines(base.recipe, base.machine, base.research_prod, base.target)
  local ingredients = notice.ingredients(list)
  local limit = plan.limits and block.limiting(plan.limits)
  local limit_text = limit and { "", " ", { "afl-notice.limit-" .. limit } } or ""
  gui.message(player, "plan_msg", { "", notice.localise({
    code = "calculated", machines = plan.machines, per_machine = fmt(plan.per_machine),
    capacity = fmt(plan.capacity), blocks = plan.blocks_needed,
  }), limit_text, ingredients and { "", "\n", ingredients } or "", stage_line(plan) })
end

local function place_button(player)
  cancel_cursor(player, "plan_msg")
  local request = gui.request(player)
  if not request.cursor or request.kind == "mining" then
    storage.players[player.index] = storage.players[player.index] or {}
    storage.players[player.index].request = request
    storage.players[player.index].needed = nil
    -- 선택 틱이 생성 결과를 재사용하도록 버튼 틱에 미리 만든다 → 두 틱을 각각 4ms 안에 둔다 (NFR#4).
    if request.kind ~= "mining" then
      local base = base_input(player, request)
      local plan = base and production_plan(player, request, base)
      if plan then
        local surface, force = player.surface, player.force.name
        local cfg = storage.grids[surface.index]
        storage.players[player.index].needed = {
          count = plan.blocks_needed, epoch = storage.plan_epoch[force] or 0, surface = surface.index,
          origin = { x = cfg.origin.x, y = cfg.origin.y }, pitch = cfg.pitch,
        }
      end
    end
    return give_tool(player, "plan_msg", "place")
  end
  local base, err = base_input(player, request)
  if not base then return notify(player, "plan_msg", err) end
  local plan
  plan, err = production_plan(player, request, base)
  if not plan then return notify(player, "plan_msg", err) end
  local cfg = storage.grids[player.surface.index]
  local g = { origin = cfg.origin, pitch = cfg.pitch }
  storage.cursor_plan_next = (storage.cursor_plan_next or 0) + 1
  local id = storage.cursor_plan_next
  storage.cursor_plans = storage.cursor_plans or {}
  local record = place.cursor_record(plan, base, request, player.force.name, g)
  blocks.remember(storage.cursor_plans, player.force.name, id, record)
  gui.message(player, "plan_msg", cursor.offer(storage.cursor_pending, player.index, game.tick, {
    plan = plan, kind = request.kind, grid = g, id = id,
  }))
end

local function give_pending()
  cursor.step(storage.cursor_pending, game.tick, place.cursor_payload, function(index, result)
    local player = game.get_player(index)
    if not (player and player.valid) then return nil end
    if not player.connected then return false end
    local where = result.where or "plan_msg"
    return function(payload, rest)
      if rest then return place.fill_book(player, payload, rest) end
      local out = {}
      give(player, where, place.cursor_setter(player, payload, out))
      return out.rest
    end,
      function(err) notify(player, where, err) end,
      function(item) return place.holds_book(player, item) end
  end)
end

local function force_names()
  local out = {}
  for name in pairs(game.forces) do out[#out + 1] = name end
  return out
end

local function cell_changed(surface, cfg, bx, by)
  render.cell(surface.index, cfg, bx, by)
  progress.mark(storage.progress_dirty, surface.name, force_names())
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
  if grid.changed(current, cfg) then storage.rail_boxes[surface.index] = nil end
  p.origin_pending = nil
  render.grid(surface.index, storage.grids[surface.index])
  progress.mark(storage.progress_dirty, surface.name, force_names())
  notify(player, "grid_msg", block.saved_notice(cfg))
  gui.refresh(player)
end

local function is_built_on(surface, force)
  return function(name, pos)
    local found = surface.find_entity(name, pos)
    return found ~= nil and found.force.name == force
  end
end

local function upgrade_rows(player)
  local map = storage.blocks[player.surface.index] or {}
  return unlock.rows(map, player.force.name, input.upgrade_view(player.force))
end

local function show_upgrades(player)
  if gui.upgrade_open(player) then gui.fill_upgrades(player, player.surface.index, upgrade_rows(player)) end
end

local function ghost_filters(ghost)
  if ghost.ghost_type == "splitter" then
    if not ghost.splitter_filter then return nil end
    return { split = ghost.splitter_filter, priority = ghost.splitter_output_priority }
  end
  if ghost.ghost_type ~= "inserter" or not ghost.use_filters then return nil end
  local out = {}
  for i = 1, ghost.filter_slot_count do out[i] = ghost.get_filter(i) end
  return out
end

local function set_filters(e, filters)
  if not (e and filters) then return e end
  if filters.split then
    e.splitter_filter = filters.split
    e.splitter_output_priority = filters.priority
    return e
  end
  e.use_filters = true
  for i, f in pairs(filters) do e.set_filter(i, f) end
  return e
end

local function replace_ghost(surface, ghost, mark, force, player, recipe)
  local spec = {
    name = "entity-ghost", inner_name = mark.to, position = ghost.position, direction = ghost.direction,
    force = force, player = player, recipe = recipe, type = mark.type,
  }
  local old = { name = "entity-ghost", inner_name = ghost.ghost_name, position = ghost.position,
    direction = ghost.direction, force = force, recipe = recipe, type = mark.type }
  local filters = ghost_filters(ghost)
  ghost.destroy()
  if set_filters(surface.create_entity(spec), filters) then return true end
  set_filters(surface.create_entity(old), filters)
  return false
end

local function apply_marks(player, surface, entry, marks)
  local force = entry.force
  local recipe = entry.kind == "production" and entry.request.recipe or nil
  local marked, ghosts, failed = 0, 0, 0
  for _, m in ipairs(marks) do
    local pos = { x = entry.origin.x + m.position.x, y = entry.origin.y + m.position.y }
    local e = surface.find_entity(m.from, pos)
    if e and e.force.name == force then
      if e.order_upgrade({ force = force, target = m.to, player = player }) then
        marked = marked + 1
      else
        failed = failed + 1
      end
    else
      local g = surface.find_entities_filtered({ position = pos, ghost_name = m.from, force = force, limit = 1 })[1]
      if g then
        if replace_ghost(surface, g, m, force, player, recipe) then ghosts = ghosts + 1 else failed = failed + 1 end
      end
    end
  end
  return marked, ghosts, failed
end

local function upgrade_block(player, surface, bx, by)
  local cfg = storage.grids[surface.index]
  local entry = cfg and blocks.get(storage.blocks[surface.index] or {}, bx, by)
  local candidates = entry and entry.force == player.force.name and input.upgrade_view(player.force)(entry) or {}
  local refused = unlock.refusal(candidates, place.busy(surface.index)({ bx = bx, by = by }))
  if refused then return nil, refused end
  local marks = unlock.approve(entry, candidates, is_built_on(surface, entry.force))
  local marked, ghosts, failed = apply_marks(player, surface, entry, marks)
  cell_changed(surface, cfg, bx, by)
  return { code = "upgrade_ordered", marked = marked, ghosts = ghosts, failed = failed }
end

local function approve_upgrade(player, element)
  local surface = game.get_surface(element.tags.surface)
  if not surface then return notify(player, "upgrade_msg", { code = "no_upgrade" }) end
  local done, refused = upgrade_block(player, surface, element.tags.bx, element.tags.by)
  notify(player, "upgrade_msg", done or refused)
  show_upgrades(player)
end

local function player_data(player)
  storage.players[player.index] = storage.players[player.index] or {}
  return storage.players[player.index]
end

local function surface_list()
  local out = {}
  for _, s in pairs(game.surfaces) do
    out[#out + 1] = {
      index = s.index, name = s.name, planet = input.planet(s),
      grid = storage.grids[s.index], blocks = storage.blocks[s.index],
    }
  end
  table.sort(out, function(a, b) return a.index < b.index end)
  return out
end

local function directive_context(player)
  return bind.context(surface_list(), player.force.name)
end

local function parse_json(raw)
  local ok, t = pcall(helpers.json_to_table, raw)
  if ok then return t end
  return nil
end

local function udp_on(player)
  return settings.get_player_settings(player)["afl-udp-receive"].value == true
end

local function show_directive(player)
  local p = player_data(player)
  gui.set_exported(player, p.exported, STATE_FILE)
  gui.fill_preview(player, p.directive and p.directive.preview, p.directive and p.directive.seq)
  if p.directive_result then gui.fill_results(player, p.directive_result, p.result_actions or {}, bind.reason_text) end
  gui.fill_todos(player, p.todos or {})
  gui.set_udp(player, udp_on(player) and (p.udp and p.udp.status or "on") or nil)
end

local function export_state(player)
  local force = player.force
  local list = bind.export_surfaces(surface_list(), force.name)
  for _, s in ipairs(list) do
    local stats = force.get_item_production_statistics(s.index)
    s.production = bind.production(stats.input_counts, stats.output_counts, function(name, category)
      return stats.get_flow_count({
        name = name, category = category, precision_index = defines.flow_precision_index.ten_minutes,
      })
    end)
  end
  local p = player_data(player)
  local data = state.serialize({
    tick = game.tick, surfaces = list, unlocked = bind.unlocked(input.recipe_flags(force), force.technologies),
    last_directive = p.directive_result,
  })
  helpers.write_file(STATE_FILE, helpers.table_to_json(data), false, player.index)
  p.exported = game.tick
  gui.set_exported(player, p.exported, STATE_FILE)
end

local function inspect_directive(player, raw, source)
  local result = validate.inspect(raw, parse_json, directive_context(player))
  if not result.ok then
    bind.drop(player_data(player))
    gui.reject(player)
    local e = result.error
    local msg = { "", e.path ~= "" and (e.path .. " ") or "", { "afl-reason." .. e.reason } }
    gui.message(player, "directive_msg", msg)
    return false, msg
  end
  local seq = bind.pend(player_data(player), result.directive, result.preview, source)
  gui.message(player, "directive_msg", notice.localise({ code = "directive_ready", count = #result.preview }))
  gui.fill_preview(player, result.preview, seq)
  return true
end

local function as_notice(err)
  if type(err) == "table" then return err end
  return { code = tostring(err) }
end

local function directive_handlers(player)
  local p = player_data(player)
  local function target(a)
    local surface = game.get_surface(a.surface)
    return surface, storage.grids[surface.index]
  end
  return {
    place_block = function(a)
      local surface, cfg = target(a)
      local request = {
        kind = a.kind, recipe = a.recipe, resource = a.resource, target = a.per_minute, product = a.product,
      }
      local base, err = base_input(player, request, surface)
      if not base then return false, as_notice(err) end
      local cells
      local placed = { place.blocks(player, surface, cfg, base, request, { { bx = a.bx, by = a.by } }, {}) }
      local linked
      cells, err, linked = placed[1], placed[2], placed[5]
      if not cells then
        for _, box in ipairs(type(err) == "table" and err.boxes or {}) do render.marker(surface.index, box) end
        return false, as_notice(err)
      end
      for _, c in ipairs(cells) do cell_changed(surface, cfg, c.bx, c.by) end
      if linked then notify(player, nil, linked) end
      return true
    end,
    place_rails = function(a)
      local surface, cfg = target(a)
      local count, skipped = place.rails(player, surface, cfg, a.blocks)
      if not count then return false, as_notice(skipped) end
      return true
    end,
    mark_upgrade = function(a)
      local surface = target(a)
      local done, refused = upgrade_block(player, surface, a.bx, a.by)
      if not done then return false, refused end
      return true
    end,
    map_pin = function(a)
      local surface = target(a)
      if not player.force.add_chart_tag(surface, { position = a.position, text = a.text }) then
        return false, { code = "pin_invalid" }
      end
      return true
    end,
    todo = function(a)
      p.todos = bind.add_todo(p.todos or {}, a.text, game.tick)
      gui.fill_todos(player, p.todos)
      return true
    end,
    alert = function(a)
      player.print(a.text)
      gui.message(player, "directive_msg", a.text)
      return true
    end,
    mark_deconstruct = function(a)
      local surface, cfg = target(a)
      local area = input.interior_area(cfg, a.bx, a.by)
      local found = surface.find_entities_filtered({ area = area, force = player.force })
      local destroy, order = bind.deconstruct_targets(found, area, player.force)
      for _, e in ipairs(destroy) do e.destroy() end
      for _, e in ipairs(order) do e.order_deconstruction(player.force) end
      return true
    end,
  }
end

local function run_directive(player, element)
  local p = player_data(player)
  local approved = gui.approved(player)
  local pending = bind.take(p, element.tags.afl_seq)
  if not pending then
    gui.fill_preview(player, p.directive and p.directive.preview, p.directive and p.directive.seq)
    return gui.message(player, "directive_msg", notice.localise({ code = "directive_replaced" }))
  end
  local d = pending.directive
  gui.message(player, "directive_msg", nil)
  local record = execute.run(d, approved, directive_handlers(player), directive_context(player))
  local actions = {}
  for i, a in ipairs(type(d.actions) == "table" and d.actions or {}) do actions[i] = a.type end
  p.directive_result, p.result_actions = record, actions
  gui.fill_preview(player, nil)
  gui.fill_results(player, record, actions, bind.reason_text)
end

local function clear_todos(player)
  local p = player_data(player)
  p.todos = bind.clear_todos(p.todos)
  gui.fill_todos(player, p.todos)
end

local function place_item(name)
  local p = prototypes.entity[name]
  local it = p and p.items_to_place_this and p.items_to_place_this[1]
  return it and { name = it.name, count = it.count }
end

local MATERIAL_BLOCKS = 8
local MATERIAL_RAILS = 1

local function finish_materials(player, job)
  local items = {}
  local modules = {}
  for name in pairs(job.counts) do
    items[name] = place_item(name)
    local it = prototypes.item[name]
    if it and it.type == "module" then modules[name] = true end
  end
  local required = materials.items(job.counts, items, modules)
  local inv = player.get_main_inventory()
  local have = {}
  for name in pairs(required) do have[name] = inv and inv.get_item_count(name) or 0 end
  gui.fill_materials(player, materials.shortage(required, have))
end

-- 유령을 하나씩 읽지 않고 블록·계획 이름별로 엔진이 센다. 블록이 많으면 한 틱 비용을 넘으므로 여러 틱에 나눈다.
local function show_materials(player)
  if not gui.materials_open(player) then return end
  local surface, force = player.surface, player.force
  local cfg = storage.grids[surface.index]
  local cells = {}
  for bx, column in pairs(cfg and storage.blocks[surface.index] or {}) do
    for by, entry in pairs(column) do
      if entry.force == force.name then cells[#cells + 1] = { bx = bx, by = by } end
    end
  end
  local boxes = { storage.rail_boxes[surface.index] }
  for _, c in ipairs(cells) do boxes[#boxes + 1] = grid.block_area(cfg, c.bx, c.by) end
  local area = cfg and grid.cover(boxes)
  local job = materials.new_count(cells, area and input.rail_names() or {})
  job.surface, job.rail_area = surface.index, area
  storage.material_jobs[player.index] = job
  gui.materials_counting(player)
end

-- 계획 이름 목록은 결과에 영향이 없는 계산 캐시라 storage 밖에 둔다.
local planned_names = setmetatable({}, { __mode = "k" })
local planned_modules = setmetatable({}, { __mode = "k" })

local function count_block(surface, cfg, force)
  return function(cell)
    local entry = blocks.get(storage.blocks[surface.index] or {}, cell.bx, cell.by)
    if not entry then return {} end
    local names = planned_names[entry.entities] or materials.planned_names(entry.entities)
    planned_names[entry.entities] = names
    -- 영역 조회는 상자 교차로 고르므로, 띠에 놓여 경계에 닿기만 한 유령을 빼려고 안쪽으로 줄인다.
    local area = input.interior_area(cfg, cell.bx, cell.by)
    area.left_top.x, area.left_top.y = area.left_top.x + 0.1, area.left_top.y + 0.1
    area.right_bottom.x, area.right_bottom.y = area.right_bottom.x - 0.1, area.right_bottom.y - 0.1
    local needs = planned_modules[entry.entities] or materials.module_needs(entry.entities)
    planned_modules[entry.entities] = needs
    local out = {}
    for _, name in ipairs(names) do
      local n = surface.count_entities_filtered({ area = area, ghost_name = name, force = force })
      if n > 0 then
        out[name] = n
        local need = needs[name]
        if need then out[need.name] = (out[need.name] or 0) + n * need.count end
      end
    end
    return out
  end
end

local function count_rail(surface, area, force)
  return function(name)
    return surface.count_entities_filtered({ area = area, ghost_name = name, force = force })
  end
end

local function step_materials()
  for index, job in pairs(storage.material_jobs) do
    local player = game.get_player(index)
    local surface = game.get_surface(job.surface)
    local cfg = surface and storage.grids[surface.index]
    if not (player and player.valid) then
      storage.material_jobs[index] = nil
    elseif not cfg then
      storage.material_jobs[index] = nil
      finish_materials(player, job)
    elseif materials.step_count(job, MATERIAL_BLOCKS, count_block(surface, cfg, player.force), MATERIAL_RAILS,
      count_rail(surface, job.rail_area, player.force)) then
      storage.material_jobs[index] = nil
      finish_materials(player, job)
    end
  end
end

local GUIDE_RADIUS = 32
local GUIDE_COLOR = { r = 1, g = 0.6, b = 0, a = 1 }

local function guide_of(player)
  storage.players[player.index] = storage.players[player.index] or {}
  local p = storage.players[player.index]
  p.guide = p.guide or { on = false, renders = {} }
  return p.guide
end

local function clear_guide(guide)
  for _, r in ipairs(guide.renders) do
    if r.valid then r.destroy() end
  end
  guide.renders, guide.target = {}, nil
end

local function guide_status(player, guide)
  if not guide.on then return gui.guide_state(player, false, "") end
  local t = guide.target
  if t and t.valid then
    return gui.guide_state(player, true,
      { "afl-gui.guide-target", "[entity=" .. t.ghost_name .. "]", t.position.x, t.position.y })
  end
  gui.guide_state(player, true, { "afl-gui.guide-none" })
end

local function guide_step(player, guide)
  local surface = player.physical_surface
  local here = { surface_index = surface.index, position = player.physical_position }
  if handplace.keep(guide.target, here, GUIDE_RADIUS, handplace.own_force(player.force.name)) then return end
  clear_guide(guide)
  local near = surface.find_entities_filtered({
    position = here.position, radius = GUIDE_RADIUS, type = "entity-ghost", force = player.force,
  })
  local g = handplace.next_ghost(near, here.position)
  if g then
    local box = g.selection_box
    guide.target = g
    guide.renders[1] = rendering.draw_rectangle({
      color = GUIDE_COLOR, width = 3, filled = false, left_top = box.left_top, right_bottom = box.right_bottom,
      surface = surface, players = { player },
    })
    if player.character then
      guide.renders[2] = rendering.draw_line({
        color = GUIDE_COLOR, width = 2, from = player.character, to = g, surface = surface, players = { player },
      })
    end
  end
  guide_status(player, guide)
end

local function toggle_guide(player)
  local guide = guide_of(player)
  guide.on = not guide.on
  clear_guide(guide)
  if guide.on then return guide_step(player, guide) end
  guide_status(player, guide)
end

script.on_nth_tick(30, function()
  for index, p in pairs(storage.players) do
    if p.guide and p.guide.on then
      local player = game.get_player(index)
      if player and player.valid and player.connected then guide_step(player, p.guide) end
    end
  end
end)

local function nauvis_stats(force)
  local nauvis = game.get_surface("nauvis")
  if not nauvis then return nil end
  local stats = force.get_item_production_statistics(nauvis)
  local function flow(name, category)
    return stats.get_flow_count({
      name = name, category = category or "input", precision_index = defines.flow_precision_index.ten_minutes,
    })
  end
  return nauvis, stats, flow
end

local function train_stations(surface, force)
  local names = {}
  for _, e in ipairs(surface.find_entities_filtered({ type = "train-stop", force = force })) do
    names[#names + 1] = e.backer_name
  end
  local r = progress.stations(names, trunks.stop_names("mining"), trunks.stop_names("unload"))
  r.citygrid = storage.cityblock ~= nil and storage.cityblock[surface.index] ~= nil
  return r
end

local function progress_inputs(force)
  local nauvis, _, flow = nauvis_stats(force)
  local built = progress.built(nauvis and train_stations(nauvis, force))
  return progress.researched(force.technologies), progress.production(flow), built
end

local function tech_lookup(force)
  local techs = force.technologies
  return function(name)
    local t = techs[name]
    if not t then return nil end
    local pre = {}
    for n in pairs(t.prerequisites) do pre[#pre + 1] = n end
    return { researched = t.researched, trigger = t.prototype.research_trigger ~= nil, prerequisites = pre }
  end
end

local function show_progress(player, keep)
  local researched, production, built = progress_inputs(player.force)
  local result = progress.evaluate(researched, production, built)
  local index = keep and gui.progress_shown(player)
  local shown
  if index and index ~= result.index then
    shown = progress.goals_at(index, researched, production, built)
    shown.index = index
  end
  local view = progress.view(result, shown)
  local judged = shown or result
  view.queue = tech_queue.button(judged.goals[judged.next], tech_lookup(player.force))
  gui.show_progress(player, view)
  gui.set_consulted(player, player_data(player).consulted, CONSULT_FILE)
end

update_hud = function(player)
  if not (player and player.valid) then return end
  gui.ensure_button(player)
  if not settings.get_player_settings(player)["afl-hud"].value then return gui.show_hud(player, nil) end
  local result = progress.evaluate(progress_inputs(player.force))
  gui.show_hud(player, progress.hud(result))
end

local function update_huds(players)
  for _, player in pairs(players) do
    if player.connected then
      update_hud(player)
      if gui.progress_open(player) then show_progress(player, true) end
    end
  end
end

local function check_stage(force)
  if #force.connected_players == 0 then return end
  local result = progress.evaluate(progress_inputs(force))
  local message, best = progress.advance(storage.stage_best[force.name], result)
  storage.stage_best[force.name] = best
  if message then force.print(message) end
end

local function refresh_progress()
  for _, name in ipairs(progress.take(storage.progress_dirty)) do
    local force = game.forces[name]
    if force then
      update_huds(force.players)
      check_stage(force)
    end
  end
end

local function export_consult(player)
  local force = player.force
  local nauvis, stats, flow = nauvis_stats(force)
  local researched = progress.researched(force.technologies)
  local produced = {}
  if stats then
    for name, v in pairs(bind.production(stats.input_counts, stats.output_counts, flow)) do
      produced[name] = v.produced
    end
  end
  storage.consult = storage.consult or {}
  local current = force.current_research
  local data, snapshot = consult.build({
    tick = game.tick, progress = progress.evaluate(progress_inputs(force)),
    researched = researched, snapshot = storage.consult[force.name], current = current and current.name,
    produced = produced, force = force.name,
    blocks = nauvis and storage.blocks[nauvis.index], has_grid = nauvis ~= nil and storage.grids[nauvis.index] ~= nil,
  })
  helpers.write_file(CONSULT_FILE, helpers.table_to_json(data), false, player.index)
  storage.consult[force.name] = snapshot
  local p = player_data(player)
  p.consulted = game.tick
  gui.set_consulted(player, p.consulted, CONSULT_FILE)
end

local function early_protos(resource)
  local entity = prototypes.entity
  local out = {}
  local ore = entity[resource]
  if ore and ore.mineable_properties then out.resource = { mining_time = ore.mineable_properties.mining_time } end
  local d = entity["burner-mining-drill"]
  if d then
    out.drill = {
      name = d.name, tile_width = d.tile_width, tile_height = d.tile_height, mining_speed = d.mining_speed,
      vector_to_place_result = d.vector_to_place_result, max_energy_usage = d.get_max_energy_usage(),
      fuel_inventory_size = d.burner_prototype and d.burner_prototype.fuel_inventory_size,
    }
  end
  local f = entity["stone-furnace"]
  if f then
    out.furnace = {
      name = f.name, tile_width = f.tile_width, tile_height = f.tile_height, crafting_speed = f.get_crafting_speed(),
      max_energy_usage = f.get_max_energy_usage(),
      result_inventory_size = f.get_inventory_size(defines.inventory.crafter_output),
    }
  end
  local recipe = early.SMELT[resource] and prototypes.recipe[early.SMELT[resource]]
  if recipe then out.recipe = { energy = recipe.energy, products = recipe.products } end
  local chest = entity["wooden-chest"]
  if chest then
    out.chest = { name = chest.name, inventory_size = chest.get_inventory_size(defines.inventory.chest) }
  end
  local item = prototypes.item[recipe and recipe.products[1].name or resource]
  if item then out.item = { stack_size = item.stack_size } end
  local coal = prototypes.item["coal"]
  if coal then out.fuel = { fuel_value = coal.fuel_value } end
  return out
end

local function early_give(player)
  cancel_cursor(player, "early_msg")
  local resource, target = gui.early_input(player)
  local r, err = early.generate(early.inputs(resource, target, early_protos(resource or "")))
  if not r then return notify(player, "early_msg", err) end
  local have = player.character and {
    drills = player.get_item_count(r.drills.name), receivers = r.receivers and player.get_item_count(r.receivers.name),
  }
  gui.message(player, "early_msg", cursor.offer(storage.cursor_pending, player.index, game.tick,
    early.cursor_result(r), early.view(r, have)))
end

local function steam_protos()
  local entity, out = prototypes.entity, {}
  local pump = entity["offshore-pump"]
  if pump then out.pump = { name = pump.name, pumping_speed = pump.get_pumping_speed() } end
  local b = entity["boiler"]
  if b then
    out.boiler = {
      name = b.name, tile_width = b.tile_width, tile_height = b.tile_height,
      max_energy_usage = b.get_max_energy_usage(), target_temperature = b.target_temperature,
    }
  end
  local e = entity["steam-engine"]
  if e then
    out.engine = {
      name = e.name, tile_width = e.tile_width, tile_height = e.tile_height,
      fluid_usage_per_tick = e.get_fluid_usage_per_tick(), maximum_temperature = e.maximum_temperature,
      effectivity = e.effectivity,
    }
  end
  local water, vapor = prototypes.fluid["water"], prototypes.fluid["steam"]
  if water and vapor then
    out.water_temperature, out.steam_heat_capacity = water.default_temperature, vapor.heat_capacity
    out.water_heat_capacity = water.heat_capacity
  end
  local pole = entity["small-electric-pole"]
  if pole then
    out.pole = {
      name = pole.name, supply_area_distance = pole.get_supply_area_distance(),
      max_wire_distance = pole.get_max_wire_distance(),
    }
  end
  if entity["pipe"] then out.pipe = "pipe" end
  local coal = prototypes.item["coal"]
  if coal then out.fuel_value = coal.fuel_value end
  return out
end

local function steam_give(player)
  cancel_cursor(player, "steam_msg")
  local researched = {}
  for _, tech in ipairs(steam.TECHS) do
    local t = player.force.technologies[tech]
    researched[tech] = t ~= nil and t.researched
  end
  local r, err = steam.generate(steam.inputs(gui.steam_input(player), researched, steam_protos()))
  if not r then return notify(player, "steam_msg", err) end
  gui.message(player, "steam_msg", cursor.offer(storage.cursor_pending, player.index, game.tick,
    steam.cursor_result(r), steam.view(r)))
end

local function robots_protos()
  local out = {}
  local r, p = prototypes.entity["logistic-robot"], prototypes.entity["roboport"]
  if r then
    out.robot = {
      speed = r.speed, energy_per_move = r.energy_per_move, energy_per_tick = r.energy_per_tick,
      max_payload_size = r.max_payload_size,
    }
  end
  local params = p and p.logistic_parameters
  if params then
    out.roboport = {
      charging_energy = params.charging_energy, charging_station_count = params.charging_station_count,
      logistic_radius = p.logistic_radius,
    }
  end
  return out
end

local function robots_calc(player)
  local force = player.force
  local t = force.technologies[robots.TECH]
  local cfg = storage.grids[player.surface.index]
  local target, distance = gui.robots_input(player)
  local bonus = { speed = force.worker_robots_speed_modifier, cargo = force.worker_robots_storage_bonus }
  local r, err = robots.plan(robots.inputs(target, distance, { [robots.TECH] = t ~= nil and t.researched },
    robots_protos(), bonus, cfg and cfg.pitch))
  if not r then return notify(player, "robots_msg", err) end
  gui.message(player, "robots_msg", robots.view(r))
end

local function bus_calc(player)
  local r, err = bus.plan(bus.inputs(gui.bus_input(player), input.bus(player.force)))
  if not r then return notify(player, "bus_msg", err) end
  gui.message(player, "bus_msg", bus.view(r))
end

local function oil_calc(player)
  local r, err = oil.plan(oil.inputs(gui.oil_input(player), input.bus(player.force)))
  if not r then return notify(player, "oil_msg", err) end
  gui.message(player, "oil_msg", oil.view(r))
end

local city_protos_cache, city_trains_cache = {}, {}

local function city_protos(force)
  local key = memo.key({ force = force.name, epoch = storage.plan_epoch[force.name] or 0 })
  return memo.get(city_protos_cache, key, function()
    local crafting = input.crafting(force)
    return { crafting = crafting, refinery = memo.each(input.refinery(force, crafting.items)) }
  end)
end

local function city_trains(force, distance, fuel)
  local epoch = storage.plan_epoch[force.name] or 0
  local key = memo.key({ force = force.name, epoch = epoch, distance = distance, fuel = fuel })
  return memo.get(city_trains_cache, key, function() return input.trains(force, distance, fuel) end)
end

local function city_calc(player)
  local target, distance, fuel = gui.city_input(player)
  local protos = city_protos(player.force)
  local r, err = city.plan(city.inputs(target, protos.crafting))
  gui.city_show(player, nil)
  storage.city_pending = storage.city_pending or {}
  if not r then
    city.defer_show(storage.city_pending, player.index, game.tick, nil)
    return notify(player, "city_msg", err)
  end
  local trains, terr = city_trains(player.force, distance, fuel)
  if trains then gui.message(player, "city_msg", nil) else notify(player, "city_msg", terr) end
  local placed = city.placed(storage.blocks[player.surface.index], player.force.name)
  city.defer_show(storage.city_pending, player.index, game.tick,
    city.view(r, input.resource, trains, protos.refinery, placed))
end

local function show_city_pending()
  for _, d in ipairs(cursor.due(storage.city_pending, game.tick)) do
    local player = game.get_player(d.player_index)
    if player and player.valid then gui.city_show(player, d.result) end
  end
end

local function city_fill(player, element)
  if gui.city_fill(player, element.tags) then return gui.message(player, "city_msg", nil) end
  local text = { "afl-bus.city-missing" }
  player.print(text)
  gui.message(player, "city_msg", text)
end

local function queue_research(player, element)
  local force = player.force
  local queued = {}
  for _, t in ipairs(force.research_queue or {}) do queued[t.name] = true end
  local plan = tech_queue.plan(element.tags.tech, tech_lookup(force), queued)
  local added = 0
  for _, name in ipairs(plan.order) do
    if not force.add_research(name) then break end
    added = added + 1
  end
  local text = { "" }
  for i, n in ipairs(tech_queue.notices(plan, added)) do
    local line = notice.localise(n)
    player.print(line)
    text[#text + 1] = i > 1 and { "", "\n", line } or line
  end
  gui.message(player, "queue_msg", text)
end

local CLICKS = {
  ["afl-queue-research"] = queue_research,
  ["afl-pick-origin"] = function(player) give_tool(player, "grid_msg", "origin") end,
  ["afl-save-grid"] = save_grid,
  ["afl-pick-rails"] = function(player) give_tool(player, "grid_msg", "rails") end,
  ["afl-calc"] = calculate,
  ["afl-place"] = place_button,
  ["afl-pick-clear"] = function(player) give_tool(player, "plan_msg", "clear") end,
  ["afl-materials-refresh"] = show_materials,
  ["afl-guide-toggle"] = toggle_guide,
  ["afl-export"] = export_state,
  ["afl-inspect"] = function(player) inspect_directive(player, gui.directive_raw(player), "paste") end,
  ["afl-run"] = run_directive,
  ["afl-todo-clear"] = clear_todos,
  ["afl-progress-refresh"] = function(player) show_progress(player, true) end,
  ["afl-pick-outpost"] = function(player) give_tool(player, "rail_msg", "outpost") end,
  ["afl-pick-trunk"] = function(player) give_tool(player, "rail_msg", "trunk") end,
  ["afl-pick-city"] = function(player) give_tool(player, "rail_msg", "city") end,
  ["afl-pick-city-st6"] = function(player) give_tool(player, "rail_msg", "city_st6") end,
  ["afl-pick-city-st3"] = function(player) give_tool(player, "rail_msg", "city_st3") end,
  ["afl-city-wall"] = function(player)
    local r, err = walls.wall(player, player.surface)
    local msg = r and {
      code = r.arty > 0 and "wall_placed" or "wall_placed_no_arty",
      tiles = r.tiles, maint = r.maint, arty = r.arty, placed = r.placed, failed = r.failed,
    }
    notify(player, "rail_msg", msg or err)
  end,
  ["afl-pick-city-line"] = function(player) give_tool(player, "rail_msg", "city_line") end,
  ["afl-pick-city-trunk"] = function(player) give_tool(player, "rail_msg", "city_trunk") end,
  ["afl-pick-plate-unload"] = function(player) give_tool(player, "rail_msg", "plate_unload") end,
  ["afl-pick-plate-load"] = function(player) give_tool(player, "rail_msg", "plate_load") end,
  ["afl-pick-smelt"] = function(player) give_tool(player, "rail_msg", "smelt") end,
  ["afl-pick-solar-cbb"] = function(player) give_tool(player, "rail_msg", "solar_cbb") end,
  ["afl-pick-solar-city"] = function(player) give_tool(player, "rail_msg", "solar_city") end,
  ["afl-pick-science"] = function(player) give_tool(player, "city_msg", "science") end,
  ["afl-give-unload"] = function(player)
    cancel_cursor(player, "rail_msg")
    give(player, "rail_msg", function()
      local label = "Unload, smelting & ore trains (City Block Base)"
      bp.give_book(player.cursor_stack, smelt_core.BOOK, label, train_fuel())
    end)
  end,
  ["afl-consult-export"] = export_consult,
  ["afl-early-give"] = early_give,
  ["afl-steam-give"] = steam_give,
  ["afl-robots-calc"] = robots_calc,
  ["afl-bus-calc"] = bus_calc,
  ["afl-oil-calc"] = oil_calc,
  ["afl-city-calc"] = city_calc,
}

local open_progress

script.on_event(defines.events.on_gui_click, function(e)
  if not e.element.valid then return end
  local player = game.get_player(e.player_index)
  if e.element.tags.afl_upgrade then return approve_upgrade(player, e.element) end
  if e.element.tags.afl_city then return city_fill(player, e.element) end
  local parent = e.element.parent
  if e.element.get_mod() == script.mod_name and progress.hud_part(e.element.name, parent and parent.name) then
    return open_progress(player)
  end
  local handler = CLICKS[e.element.name]
  if handler then handler(player, e.element) end
end)

script.on_event(defines.events.on_gui_text_changed, function(e)
  if not (e.element.valid and e.element.name == "afl-directive-text") then return end
  gui.directive_text_changed(game.get_player(e.player_index))
end)

script.on_event(defines.events.on_gui_selected_tab_changed, function(e)
  if not (e.element.valid and e.element.get_mod() == script.mod_name) then return end
  local player = game.get_player(e.player_index)
  show_upgrades(player)
  show_materials(player)
end)

script.on_event(defines.events.on_research_finished, function(e)
  local research = e.research
  local force = research.force
  bump_epoch(force)
  update_huds(force.players)
  check_stage(force)
  local unlocked = input.unlocked_entities(research)
  local count = 0
  if next(unlocked) then
    local view = input.upgrade_view(force)
    local all = {}
    for _, map in pairs(storage.blocks) do
      for _, row in ipairs(unlock.rows(map, force.name, view)) do all[#all + 1] = row end
    end
    count = unlock.newly_upgradable(all, unlocked)
  end
  for _, player in pairs(force.connected_players) do
    if count > 0 then notify(player, nil, { code = "upgrade_available", count = count }) end
    show_upgrades(player)
  end
end)

script.on_event(defines.events.on_research_reversed, function(e) bump_epoch(e.research.force) end)
script.on_event({ defines.events.on_technology_effects_reset, defines.events.on_force_reset }, function(e)
  bump_epoch(e.force)
end)
script.on_event(defines.events.on_forces_merged, function(e) bump_epoch(e.destination) end)

script.on_event(defines.events.on_gui_selection_state_changed, function(e)
  if e.element.name == "afl-delivery" then gui.update_place(game.get_player(e.player_index)) end
  if e.element.name == "afl-kind" then gui.kind_changed(game.get_player(e.player_index)) end
  if e.element.name == "afl-progress-stage" then show_progress(game.get_player(e.player_index), true) end
end)

local function toggle(e)
  local player = game.get_player(e.player_index)
  gui.toggle(player)
  player.set_shortcut_toggled(WINDOW, gui.window_open(player))
  show_progress(player)
  local p = storage.players[player.index]
  if p and p.guide then guide_status(player, p.guide) end
  show_directive(player)
end

CLICKS["afl-open"] = function(player) toggle({ player_index = player.index }) end

script.on_event(defines.events.on_gui_closed, function(e)
  if gui.window_closed(e.element) then toggle(e) end
end)

function open_progress(player)
  if not player.gui.screen[gui.WINDOW] then toggle({ player_index = player.index }) end
  gui.open_progress(player)
  show_progress(player)
end
CLICKS["afl-window-close"] = CLICKS["afl-open"]

script.on_event({ defines.events.on_player_created, defines.events.on_player_joined_game }, function(e)
  update_hud(game.get_player(e.player_index))
end)
local function unload_names(surface, force)
  local out = {}
  local stops = game.train_manager.get_train_stops({ surface = surface, force = force })
  for _, s in ipairs(stops) do out[s.backer_name] = true end
  return out
end

local function check_load(surface, entry, l, has_unload)
  local pos = { x = entry.origin.x + l.position.x, y = entry.origin.y + l.position.y }
  local stop = surface.find_entities_filtered({ position = pos, name = l.name, force = entry.force, limit = 1 })[1]
  if not stop then return end
  local cb = stop.get_control_behavior()
  local id = stop.unit_number
  local limit, closed = station.load_limit(has_unload, storage.closed_loads[id] or false,
    stop.trains_limit, cb and cb.set_trains_limit)
  if limit then stop.trains_limit = limit end
  storage.closed_loads[id] = closed or nil
end

local function check_loads(index)
  storage.loads_dirty[index] = nil
  local surface = game.get_surface(index)
  local map = storage.blocks[index]
  if not (surface and map) then return end
  local enabled = settings.global["afl-universal-schedule"].value
  local names = {}
  for _, column in pairs(map) do
    for _, entry in pairs(column) do
      if entry.origin and entry.entities then
        entry.loads = entry.loads or blocks.load_stops(entry.entities)
        if entry.loads[1] then
          if enabled and not names[entry.force] then names[entry.force] = unload_names(surface, entry.force) end
          local have = names[entry.force] or {}
          for _, l in ipairs(entry.loads) do
            check_load(surface, entry, l, station.has_unload(enabled, have, l.unload))
          end
        end
      end
    end
  end
end

script.on_nth_tick(600, function()
  for index in pairs(storage.blocks) do check_loads(index) end
  update_huds(game.players)
  for _, force in pairs(game.forces) do check_stage(force) end
end)

script.on_event(WINDOW, toggle)
script.on_event(defines.events.on_gui_location_changed, function(e)
  if e.element.name == gui.WINDOW then gui.fit(game.get_player(e.player_index)) end
end)
script.on_event({
  defines.events.on_player_display_resolution_changed, defines.events.on_player_display_scale_changed,
}, function(e) gui.fit(game.get_player(e.player_index)) end)
script.on_event(defines.events.on_lua_shortcut, function(e)
  if e.prototype_name == WINDOW then toggle(e) end
end)

local function preview_step(e, ev)
  local p = storage.players[e.player_index]
  local action = preview.step(p and p.preview and p.preview.key, ev)
  if action == "clear" then render.clear_preview(e.player_index) end
  return action
end

local function preview_area(e, kind)
  if e.item ~= TOOL then return end
  local p = storage.players[e.player_index] or {}
  local surface = e.surface
  local map = storage.blocks[surface.index] or {}
  local model = preview.model(p.purpose, {
    surface = surface.index, grid = storage.grids[surface.index], area = e.area,
    epoch = storage.plan_epoch[game.get_player(e.player_index).force.name] or 0,
    entry = function(bx, by) return blocks.get(map, bx, by) end, busy = place.busy(surface.index), needed = p.needed,
  })
  local select = e.selection_mode == defines.selection_mode.select
  local ev = { kind = kind, tool = true, select = select, key = model and model.key }
  if preview_step(e, ev) == "draw" then render.preview(e.player_index, surface.index, model) end
end

script.on_event(defines.events.on_player_changed_surface, function(e)
  local player = game.get_player(e.player_index)
  preview_step(e, { kind = "surface" })
  gui.refresh(player)
  show_upgrades(player)
  storage.material_jobs[player.index] = nil
  show_materials(player)
end)

local RUN = {}

function RUN.origin(player, _, area)
  local o = grid.origin_from_area(area)
  storage.players[player.index].origin_pending = o
  notify(player, "grid_msg", { code = "origin_set", x = o.x, y = o.y })
  gui.refresh(player)
  return true
end

function RUN.rails(player, surface, _, list)
  local count, skipped, filled = place.rails(player, surface, storage.grids[surface.index], list)
  if not count then
    notify(player, "grid_msg", skipped)
    return false
  end
  notify(player, "grid_msg", { code = "rails_placed", count = count })
  if filled > 0 then notify(player, nil, { code = "rails_landfill", count = filled }) end
  if #skipped > 0 then
    notify(player, nil, { code = "rails_skipped", count = #skipped })
    for _, s in ipairs(skipped) do notify(player, nil, { code = s.reason, edge = s.edge, node = s.node }) end
  end
  return true
end

function RUN.place(player, surface, _, list)
  local cfg = storage.grids[surface.index]
  local request = (storage.players[player.index] or {}).request
  if not request then
    notify(player, "plan_msg", "choose-purpose")
    return false
  end
  local base, err = base_input(player, request)
  if not base then
    notify(player, "plan_msg", err)
    return false
  end
  local p = storage.players[player.index]
  local cells
  local confirmed = placement.confirmed(p.territory, surface.index, cfg)
  local plan
  if base.kind ~= "mining" then
    plan, err = production_plan(player, request, base)
    if not plan then
      notify(player, "plan_msg", err)
      return false
    end
  end
  local skipped, waiting, linked
  cells, err, skipped, waiting, linked = place.blocks(player, surface, cfg, base, request, list, confirmed, plan)
  p.territory = placement.settle(p.territory, surface.index, cfg, err)
  if not cells then
    for _, box in ipairs(err.boxes or {}) do render.marker(surface.index, box) end
    notify(player, "plan_msg", err)
    return false
  end
  for _, c in ipairs(cells) do cell_changed(surface, cfg, c.bx, c.by) end
  notify(player, "plan_msg", { code = "blocks_queued", count = #cells })
  if (skipped or 0) > 0 then notify(player, nil, { code = "blocks_skipped", count = skipped }) end
  if waiting > 0 then notify(player, nil, { code = "blocks_ungenerated", count = waiting }) end
  if linked then notify(player, nil, linked) end
  return true
end

local function connect_trunk(player, surface, stop)
  local t, err = trunks.connect(player, surface, stop)
  notify(player, "rail_msg", t and { code = "trunk_placed", length = t.length } or err)
  return t ~= nil
end

function RUN.outpost(player, surface, area)
  local r, err = outposts.place(player, surface, area)
  if not r then
    notify(player, "rail_msg", err)
    return false
  end
  if r.ore == "water" then
    local msg = { code = "waterfield_placed", covered = r.covered, pipes = r.pipes, lowered = r.lowered }
    notify(player, "rail_msg", msg)
  elseif r.ore == "crude-oil" then
    notify(player, "rail_msg", {
      code = "oilfield_placed", covered = r.covered, total = r.total,
      pipes = r.pipes, subs = r.subs, lowered = r.lowered,
    })
  else
    notify(player, "rail_msg", { code = "outpost_placed", covered = r.covered, total = r.total, lowered = r.lowered })
  end
  local stop
  for _, s in ipairs(r.cand.entry.info.stops) do
    if s.name ~= "Mining Base Supply" then
      local w = outpost_core.place(r.at, r.cand.center, s)
      stop = surface.find_entities_filtered({ position = { w.x, w.y }, radius = 0.5, ghost_type = "train-stop" })[1]
    end
  end
  if stop then connect_trunk(player, surface, stop) end
  return true
end

function RUN.city(player, surface, area)
  local r, err = cities.lay(player, surface, area)
  notify(player, "rail_msg", r and {
    code = r.unwalled > 0 and "city_placed_unwalled" or "city_placed",
    cells = r.cells, skipped = r.skipped, ports = r.ports, blocked = r.blocked,
  } or err)
  if r then progress.mark(storage.progress_dirty, surface.name, force_names()) end
  return r ~= nil
end

local function city_station(player, surface, area, name)
  local r, err = cities.station(player, surface, area, name)
  notify(player, "rail_msg", r and { code = "city_station", stops = r.stops, blocked = r.blocked } or err)
  return r ~= nil
end

function RUN.city_st6(player, surface, area) return city_station(player, surface, area, "city_st6") end
function RUN.city_st3(player, surface, area) return city_station(player, surface, area, "city_st3") end

function RUN.city_line(player, surface, area)
  local r, err = walls.line(player, surface, area)
  notify(player, "rail_msg", r and { code = "wall_lines", lines = r.lines, failed = r.failed } or err)
  return r ~= nil
end

function RUN.city_trunk(player, surface, area)
  local r, err = walls.trunk(player, surface, area)
  notify(player, "rail_msg", r and { code = "wall_trunk", failed = r.failed, length = r.length } or err)
  return r ~= nil
end

local function science_fluids(player, surface)
  local f = sciences.fluids(player, surface)
  if f.fed + f.lost > 0 then notify(player, nil, {
    code = "science_fluid", fed = f.fed, lost = f.lost, pumps = f.pumps, unpowered = f.unpowered,
  }) end
end

local function science_belts(player, surface)
  local f = sciencebelts.feed(player, surface)
  local seen, icons = {}, {}
  for _, item in ipairs(f.missing) do
    if not seen[item] then
      seen[item] = true
      icons[#icons + 1] = "[item=" .. item .. "]"
    end
  end
  if f.fed + f.lost + #icons > 0 then
    notify(player, nil, { code = "science_belt", fed = f.fed, lost = f.lost, items = table.concat(icons, " ") })
  end
end

function RUN.plate_unload(player, surface, area)
  local r, err = plates.unload(player, surface, area)
  notify(player, "rail_msg", r and { code = "plate_unload_placed", item = r.icon, missing = r.missing } or err)
  if r and r.icon:find("^%[fluid=") then science_fluids(player, surface) end
  if r and r.icon:find("^%[item=") then science_belts(player, surface) end
  return r ~= nil
end

function RUN.plate_load(player, surface, area)
  local r, err = plates.load(player, surface, area)
  notify(player, "rail_msg", r or err)
  return r ~= nil
end

function RUN.smelt(player, surface, area)
  local r, err = smelts.attach(player, surface, area)
  notify(player, "rail_msg", r and {
    code = "smelt_placed", cells = r.cells, placed = r.placed, failed = r.failed, none = r.none,
  } or err)
  return r ~= nil
end

function RUN.solar_cbb(player, surface, area)
  local r = solars.cbb(player, surface, area)
  notify(player, "rail_msg", {
    code = "solar_cbb_placed", cells = r.cells, skipped = r.skipped, placed = r.placed, failed = r.failed,
  })
  return r.cells > 0
end

function RUN.solar_city(player, surface, area)
  local r, err = solars.city(player, surface, area)
  notify(player, "rail_msg", r and {
    code = r.linked and "solar_city_placed" or "solar_city_unlinked",
    tiles = r.tiles, placed = r.placed, failed = r.failed,
  } or err)
  return r ~= nil
end

function RUN.science(player, surface, area)
  local spm = gui.city_input(player)
  local r, err = sciences.district(player, surface, area, spm)
  notify(player, "city_msg", r and {
    code = r.unpowered > 0 and "science_unpowered" or "science_placed",
    cells = r.cells, modules = r.modules, labs = r.labs, short = r.short, placed = r.placed, failed = r.failed,
    unpowered = r.unpowered,
  } or err)
  if r and r.lacking[1] then
    local icons = {}
    for _, item in ipairs(r.lacking) do
      icons[#icons + 1] = (prototypes.item[item] and "[item=" or "[fluid=") .. item .. "]"
    end
    notify(player, nil, { code = "science_lacking", items = table.concat(icons, " ") })
  end
  if r then
    science_fluids(player, surface)
    science_belts(player, surface)
  end
  return r ~= nil
end

function RUN.trunk(player, surface, area)
  local stop = trunks.outpost_stop(surface, area)
  if not stop then
    notify(player, "rail_msg", { code = "trunk_no_outpost" })
    return false
  end
  return connect_trunk(player, surface, stop)
end

function RUN.clear(player, surface, _, list)
  local cfg = storage.grids[surface.index]
  local removed, err = blocks.clear(storage.blocks[surface.index] or {}, list, place.busy(surface.index))
  if not removed then
    notify(player, "plan_msg", err)
    return false
  end
  for _, b in ipairs(removed) do cell_changed(surface, cfg, b.bx, b.by) end
  notify(player, "plan_msg", { code = "blocks_cleared", count = #removed })
  return true
end

script.on_event(defines.events.on_player_start_selected_area, function(e) preview_area(e, "start") end)
script.on_event(defines.events.on_player_change_selected_area, function(e) preview_area(e, "change") end)
script.on_event(defines.events.on_player_cancel_selected_area, function(e)
  preview_step(e, { kind = "cancel", tool = e.item == TOOL })
end)
script.on_event(defines.events.on_player_left_game, function(e) preview_step(e, { kind = "left" }) end)

script.on_event(defines.events.on_player_selected_area, function(e)
  if e.item ~= TOOL then return end
  preview_step(e, { kind = "selected", tool = true })
  local player = game.get_player(e.player_index)
  local surface = e.surface
  local cfg = storage.grids[surface.index]
  local list = cfg and grid.blocks_in_area(cfg, e.area) or {}
  local r = purpose.selected(storage.players, player.index, { has_grid = cfg ~= nil, blocks = list })
  if r.notice then return notify(player, nil, r.notice) end
  purpose.finish(storage.players, player.index, RUN[r.run](player, surface, e.area, list))
end)

script.on_event(defines.events.on_player_alt_selected_area, function(e)
  if e.item ~= TOOL then return end
  preview_step(e, { kind = "alt_selected", tool = true })
  purpose.alt_selected(storage.players, e.player_index)
end)

script.on_event(defines.events.on_player_cursor_stack_changed, function(e)
  local holding = holding_tool(game.get_player(e.player_index))
  preview_step(e, { kind = "cursor", holding = holding })
  purpose.cursor_changed(storage.players, e.player_index, holding)
end)

local function each_player_progress(text)
  for _, player in pairs(game.players) do gui.progress(player, text) end
end

local function recount_queued(item)
  local surface = game.surfaces[item.surface]
  local cfg = storage.grids[item.surface]
  local map = storage.blocks[item.surface]
  if not (surface and surface.valid and cfg and map) then return false end
  local entry = blocks.get(map, item.bx, item.by)
  if not entry then return false end
  local counted, changed = blocks.recount(map, item.bx, item.by, is_built_on(surface, entry.force))
  if changed then cell_changed(surface, cfg, changed.bx, changed.by) end
  return counted
end

local function step_power_links()
  local job = storage.power_links[1]
  if not place.link_power_step(job) then return end
  table.remove(storage.power_links, 1)
  local player = game.get_player(job.player)
  local n = powerlink.result(job.linked, job.failed)
  if n and player and player.valid then notify(player, nil, n) end
end

local function claim_notices()
  for _, n in ipairs(blocks.flush_claims(storage.claim_notes, game.tick)) do
    local player = game.get_player(n.player)
    if player and player.valid then notify(player, nil, n.notice) end
  end
end

local apply_new_trains

script.on_event(defines.events.on_tick, function()
  if storage.new_trains and storage.new_trains[1] then apply_new_trains() end
  if storage.claim_notes[1] then claim_notices() end
  if next(storage.cursor_pending) then give_pending() end
  if storage.city_pending and next(storage.city_pending) then show_city_pending() end
  if next(storage.material_jobs) then step_materials() end
  if storage.power_links[1] then step_power_links() end
  if storage.recounts.items[1] then blocks.drain(storage.recounts, game.tick, recount_queued) end
  if next(storage.progress_dirty) then refresh_progress() end
  jobs.gc_step(storage.jobs, collectgarbage)
  local job, done = place.step(game.tick)
  if not job then return end
  if done and job.dropped then
    local player = game.get_player(job.player_index)
    if player and player.valid then notify(player, "plan_msg", { code = "blueprint_dropped", count = job.dropped }) end
  end
  if done and job.missing then
    for _, box in ipairs(job.missing_boxes) do render.marker(job.surface_index, box) end
    local player = game.get_player(job.player_index)
    local where = job.kind == "rails" and "grid_msg" or "plan_msg"
    if player and player.valid then notify(player, where, { code = "ghosts_blocked", count = job.missing }) end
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
  storage.recounts = storage.recounts or blocks.new_queue()
  local ctx = { rq = storage.recounts, tick = game.tick, surface = surface.index }
  local changed = blocks.refresh(map, cfg, ev, is_built_on(surface, force), ctx)
  if changed then cell_changed(surface, cfg, changed.bx, changed.by) end
end

local BUILT = {
  defines.events.on_built_entity, defines.events.on_robot_built_entity,
  defines.events.script_raised_built, defines.events.script_raised_revive,
}
local GONE = {
  defines.events.on_player_mined_entity, defines.events.on_robot_mined_entity,
  defines.events.on_entity_died, defines.events.script_raised_destroy,
}
local function claim_placed(e)
  local entity = e.entity
  local tags = e.tags or (entity.valid and entity.type == "entity-ghost" and entity.tags) or nil
  if not (tags and tags.afl_plan) then return end
  local surface = entity.surface
  storage.blocks[surface.index] = storage.blocks[surface.index] or {}
  local cfg = storage.grids[surface.index]
  local r = blocks.claim(storage.blocks[surface.index], storage.cursor_plans or {}, cfg, {
    force = entity.force.name, tags = tags, position = entity.position, direction = entity.direction,
  })
  if r and r.bx then
    local entry = blocks.get(storage.blocks[surface.index], r.bx, r.by)
    local tiles = input.water_tiles(surface, input.block_area(cfg, r.bx, r.by), entry.origin)
    local hit = block.check_blocked({ blocked_tiles = tiles }, { entry })
    r.tiles = hit and hit.tiles
  end
  if e.player_index then blocks.note_claim(storage.claim_notes, e.player_index, game.tick, r) end
  if not r or r.notice then return end
  storage.recounts = storage.recounts or blocks.new_queue()
  local items = storage.recounts.items
  items[#items + 1] = { surface = surface.index, bx = r.bx, by = r.by }
  cell_changed(surface, cfg, r.bx, r.by)
end

local function mark_loads(entity)
  if entity.valid and entity.type == "train-stop" then storage.loads_dirty[entity.surface.index] = true end
end

local function forget_load(entity)
  if entity.valid and entity.type == "train-stop" then storage.closed_loads[entity.unit_number] = nil end
end

script.on_event(BUILT, function(e)
  if e.name == defines.events.on_built_entity then claim_placed(e) end
  refresh_state(e.entity, false)
  mark_loads(e.entity)
end)
script.on_event(GONE, function(e)
  refresh_state(e.entity, true)
  mark_loads(e.entity)
  forget_load(e.entity)
end)

local function apply_schedule(train)
  local schedule = train.get_schedule()
  local current = schedule_state(schedule)
  local kind = station.schedule_kind(#train.cargo_wagons, #train.fluid_wagons)
  local action = station.schedule_action(settings.global["afl-universal-schedule"].value, current, kind)
  if not action then return end
  if action == "replace" then
    schedule.clear_records()
    schedule.set_interrupts({})
  end
  local data = station.schedule_data(kind, train_fuel())
  for _, r in ipairs(data.records) do schedule.add_record(r) end
  for _, i in ipairs(data.interrupts) do schedule.add_interrupt(i) end
end

function apply_new_trains()
  for _, id in ipairs(station.take_new_trains(storage.new_trains)) do
    local train = game.train_manager.get_train_by_id(id)
    if train and train.valid then apply_schedule(train) end
  end
end

-- 로봇이 청사진 유령으로 지은 열차는 생긴 뒤에 청사진 일정이 들어간다.
script.on_event(defines.events.on_train_created, function(e)
  storage.new_trains = storage.new_trains or {}
  storage.new_trains[#storage.new_trains + 1] = e.train.id
end)

script.on_nth_tick(60, function()
  for index in pairs(storage.loads_dirty) do check_loads(index) end
  for _, player in pairs(game.players) do
    if player.connected and udp_on(player) then
      local p = player_data(player)
      p.udp = p.udp or udp.new()
      local before = p.udp.status
      udp.poll(p.udp, function() helpers.recv_udp(player.index) end)
      if p.udp.status ~= before then gui.set_udp(player, p.udp.status) end
    end
  end
end)

script.on_event(defines.events.on_udp_packet_received, function(e)
  local player = bind.udp_receiver(e.player_index, game.get_player, udp_on)
  if not player then return end
  local ok, reason = inspect_directive(player, e.payload, "udp")
  if ok then return player.print(notice.localise({ code = "directive_received" })) end
  player.print({ "", notice.localise({ code = "directive_received_rejected" }), " ", reason })
end)

script.on_event(defines.events.on_runtime_mod_setting_changed, function(e)
  if e.setting == "afl-hud" and e.player_index then return update_hud(game.get_player(e.player_index)) end
  if e.setting == "afl-train-fuel" then return refresh_fuel() end
  if e.setting ~= "afl-udp-receive" or not e.player_index then return end
  local player = game.get_player(e.player_index)
  if not player then return end
  player_data(player).udp = nil
  show_directive(player)
end)
