local rails = require("core.rails")
local grid = require("core.grid")
local block = require("core.block")
local blocks = require("core.blocks")
local export = require("core.export")
local overlap = require("core.overlap")
local pieces = require("core.pieces")
local jobs = require("core.jobs")
local placement = require("core.placement")
local cursor = require("core.cursor")
local input = require("adapter.input")
local powerlink = require("core.powerlink")

local M = {}

local DIR = {
  north = defines.direction.north,
  east = defines.direction.east,
  south = defines.direction.south,
  west = defines.direction.west,
}

function M.bp_entity(i, e)
  local b = {
    entity_number = i, name = e.name, position = e.position, direction = export.direction(e.direction, DIR),
  }
  if e.recipe then b.recipe = e.recipe end
  if e.modules then
    local at = {}
    for k = 1, e.modules.count do at[k] = { inventory = defines.inventory.beacon_modules, stack = k - 1 } end
    b.items = { { id = { name = e.modules.name }, items = { in_inventory = at } } }
  end
  if e.type then b.type = e.type end
  if e.split_filter then
    b.filter = { name = e.split_filter }
    b.output_priority = e.output_priority
  end
  if e.filter then
    b.use_filters = true
    b.filters = { { index = 1, name = e.filter } }
  end
  if e.tags and e.tags.station then
    b.station = e.tags.station
    b.manual_trains_limit = e.tags.limit
  end
  b.tags = export.marker_tags(e.tags)
  return b
end

-- 쪽 목록 번호는 export.cursor_result 가 단 것과 같은 순서(쪽 목록이 처음 나온 순서)다.
function M.cursor_record(plan, base, request, force, g)
  local lists, seen = {}, {}
  for _, b in ipairs(plan.blocks) do
    if not seen[b.entities] then
      seen[b.entities] = true
      lists[#lists + 1] = {
        template = blocks.new_entry(base, request, force, nil, b.entities),
        markers = export.markers(b.entities, DIR),
        check = export.check(b.entities),
      }
    end
  end
  return { grid = g, lists = lists }
end

local function wire_reach(name)
  local proto = prototypes.entity[name]
  if proto and proto.type == "electric-pole" then return proto.get_max_wire_distance() end
end

local function with_wires(list)
  local copper = defines.wire_connector_id.pole_copper
  for _, w in ipairs(export.pole_wires(list, wire_reach)) do
    local src = list[w[1]]
    src.wires = src.wires or {}
    src.wires[#src.wires + 1] = { w[1], copper, w[2], copper }
  end
  return list
end

local function game_direction(d) return export.direction(d, DIR) or 0 end

local function pos_key(p) return p.x .. "," .. p.y end

local function grid2(name)
  local proto = prototypes.entity[name]
  return proto ~= nil and proto.build_grid_size == 2
end

local MISSING_BOXES = 100

-- forced 배치는 철거 표시할 수 없는 건물 자리에 유령을 만들지 않고 알려 주지도 않는다 → 같은 건물·유령도 없으면 막힌 것이다.
local function note_missing(job, item)
  local surface = game.surfaces[job.surface_index]
  local at = { position = item.position, force = job.force, limit = 1 }
  at.direction, at.name = export.direction(item.direction, DIR) or 0, item.name
  if surface.count_entities_filtered(at) > 0 then return end
  at.name, at.ghost_name = nil, item.name
  if surface.count_entities_filtered(at) > 0 then return end
  job.missing = (job.missing or 0) + 1
  job.missing_boxes = job.missing_boxes or {}
  if #job.missing_boxes < MISSING_BOXES then
    local w, h = item.w or 1, item.h or 1
    local p = item.position
    job.missing_boxes[#job.missing_boxes + 1] = { x = p.x - w / 2, y = p.y - h / 2, w = w, h = h }
  end
end

local function place_at(job, bp, position)
  return bp.build_blueprint({
    surface = job.surface_index,
    force = job.force,
    position = position,
    build_mode = defines.build_mode.forced,
  })
end

local function landed(built)
  local out = {}
  for _, g in pairs(built) do
    if g.valid then out[#out + 1] = { name = g.ghost_name, position = g.position, direction = g.direction } end
  end
  return out
end

local function clear(built)
  for _, g in pairs(built) do
    if g.valid then g.destroy() end
  end
end

local function build_one(job, bp, group)
  local list = {}
  for i, item in ipairs(group.items) do list[i] = M.bp_entity(i, item) end
  bp.set_blueprint_entities(with_wires(list), false)
  local built = place_at(job, bp, group.anchor)
  local shift = export.landing_shift(group.items, landed(built), game_direction)
  if shift and (shift.x ~= 0 or shift.y ~= 0) then
    clear(built)
    built = place_at(job, bp, { x = group.anchor.x - shift.x, y = group.anchor.y - shift.y })
    shift = export.landing_shift(group.items, landed(built), game_direction)
  end
  if not shift or shift.x ~= 0 or shift.y ~= 0 then
    log("afl: blueprint landed off its world position near " .. pos_key(group.anchor))
    clear(built)
    job.dropped = (job.dropped or 0) + #group.items
    return
  end
  for _, item in ipairs(pieces.missing(group.items, pieces.set(landed(built)), game_direction)) do
    note_missing(job, item)
  end
end

-- 청사진 아이템은 스크립트 인벤토리에 만들고 바로 없앤다 → 플레이어에게 남지 않는다 (FR#8).
local function build(job, batch)
  local inv = game.create_inventory(1)
  inv.insert({ name = "blueprint" })
  for _, group in ipairs(export.blueprints(batch, grid2)) do build_one(job, inv[1], group) end
  inv.destroy()
end

local function enqueue(job, kind, player, surface, cells)
  job.kind = kind
  job.player_index = player.index
  job.surface_index = surface.index
  job.force = player.force.name
  job.cells = cells or {}
  storage.jobs[#storage.jobs + 1] = job
  return job
end

function M.queue(kind, player, surface, items, cells)
  return enqueue(jobs.new(items), kind, player, surface, cells)
end

function M.step(tick)
  local batch = {}
  local job, done = jobs.advance(storage.jobs, tick, function(item) batch[#batch + 1] = item end)
  if #batch > 0 and job.kind == "landfill" then
    local surface = game.surfaces[job.surface_index]
    for _, t in ipairs(batch) do
      surface.create_entity({ name = "tile-ghost", inner_name = input.LANDFILL, position = t, force = job.force })
    end
  elseif #batch > 0 then
    build(job, batch)
  end
  return job, done
end

function M.busy(surface_index)
  return function(b) return jobs.covers(storage.jobs, surface_index, b) end
end

function M.surface_busy(surface_index)
  return jobs.on_surface(storage.jobs, surface_index)
end

local function signal_entity(sg)
  local name = sg.type == "chain" and input.CHAIN_SIGNAL or input.SIGNAL
  return { name = name, position = sg.position, direction = sg.direction }
end

local function pieces_present(surface, force, areas)
  local names = {
    input.RAIL, input.ELEVATED_RAIL, input.RAMP, input.SUPPORT, input.CURVED_A, input.CURVED_B,
    input.HALF_DIAGONAL, input.CHAIN_SIGNAL, input.SIGNAL,
  }
  local list = {}
  for _, b in ipairs(areas) do
    local area = { left_top = { x = b.x, y = b.y }, right_bottom = { x = b.x + b.w, y = b.y + b.h } }
    for _, e in pairs(surface.find_entities_filtered({ area = area, force = force, name = names })) do
      list[#list + 1] = { name = e.name, position = e.position, direction = e.direction }
    end
    for _, e in pairs(surface.find_entities_filtered({ area = area, force = force, ghost_name = names })) do
      list[#list + 1] = { name = e.ghost_name, position = e.position, direction = e.direction }
    end
  end
  return pieces.set(list)
end

local function generated(surface, areas)
  local ok = true
  for _, area in ipairs(areas) do
    for _, c in ipairs(grid.chunks(area)) do
      if not surface.is_chunk_generated(c) then
        ok = false
        surface.request_to_generate_chunks({ c.x * 32 + 16, c.y * 32 + 16 }, 0)
      end
    end
  end
  return ok
end

local function band_blocked(surface, areas)
  local blocked = {}
  local read, key = input.rail_tile_reader()
  for _, area in ipairs(areas) do read(surface, area, blocked) end
  for _, area in ipairs(areas) do
    for _, c in pairs(surface.find_entities_filtered({ area = area, type = "cliff" })) do
      local bb = c.bounding_box
      for x = math.floor(bb.left_top.x), math.ceil(bb.right_bottom.x) - 1 do
        for y = math.floor(bb.left_top.y), math.ceil(bb.right_bottom.y) - 1 do blocked[key(x, y)] = "cliff" end
      end
    end
  end
  return blocked
end

-- 매립 칸은 모두 띠·회전 영역 안에 있다 → 칸마다 세지 않고 영역마다 한 번 찾는다 (D#174).
local function tile_ghosts(surface, areas)
  local at = {}
  for _, area in ipairs(areas) do
    for _, g in pairs(surface.find_entities_filtered({ area = area, type = "tile-ghost" })) do
      local p = g.position
      local x = math.floor(p.x)
      at[x] = at[x] or {}
      at[x][math.floor(p.y)] = true
    end
  end
  return at
end

function M.rails(player, surface, cfg, list)
  local ri = input.rail_input(player.force)
  ri.origin, ri.pitch = cfg.origin, cfg.pitch
  ri.blocks = {}
  for _, b in ipairs(list) do ri.blocks[#ri.blocks + 1] = { b.bx, b.by } end
  ri.planet = input.planet(surface)
  ri.station_length = cfg.cars * cfg.car_gap
  local areas = rails.bands(ri)
  for _, a in ipairs(rails.turn_areas(ri)) do areas[#areas + 1] = a end
  local spans = {}
  for i, b in ipairs(areas) do
    spans[i] = { left_top = { x = b.x, y = b.y }, right_bottom = { x = b.x + b.w, y = b.y + b.h } }
  end
  if not generated(surface, spans) then return nil, { code = "rails_ungenerated" } end
  ri.blocked = band_blocked(surface, spans)
  local plan, err = rails.generate(ri)
  if not plan then return nil, err end
  local items = rails.items(plan, {
    rail = input.RAIL, elevated = input.ELEVATED_RAIL, ramp = input.RAMP, support = input.SUPPORT,
    curved_a = input.CURVED_A, curved_b = input.CURVED_B, half_diagonal = input.HALF_DIAGONAL,
  })
  for _, sg in ipairs(plan.signals) do items[#items + 1] = signal_entity(sg) end
  local fill = {}
  local ghosts = #plan.landfill > 0 and tile_ghosts(surface, spans) or {}
  for _, t in ipairs(plan.landfill) do
    if not (ghosts[t.x] and ghosts[t.x][t.y]) then fill[#fill + 1] = { x = t.x, y = t.y } end
  end
  if #fill > 0 then M.queue("landfill", player, surface, fill) end
  local todo = pieces.missing(items, pieces_present(surface, player.force, areas), game_direction)
  if #todo > 0 then M.queue("rails", player, surface, todo) end
  local boxes = { storage.rail_boxes[surface.index] }
  for _, b in ipairs(list) do boxes[#boxes + 1] = grid.block_area(cfg, b.bx, b.by) end
  storage.rail_boxes[surface.index] = grid.cover(boxes)
  return #todo, plan.skipped, #fill
end

-- 겹침 검사는 같은 계획 유령의 경계 상자를 쓰지 않는다 → 처음 쓸 때 읽어 남은 유령이 많은 재배치의 선택 틱을 줄인다 (NFR#4).
local entity_of = setmetatable({}, { __mode = "k" })
local BOUNDS = { x = true, y = true, w = true, h = true }
local LAZY_BOX = {
  __index = function(b, k)
    if not BOUNDS[k] then return nil end
    local bb = entity_of[b].bounding_box
    local x, y = math.floor(bb.left_top.x), math.floor(bb.left_top.y)
    setmetatable(b, nil)
    b.x, b.y, b.w, b.h = x, y, math.ceil(bb.right_bottom.x) - x, math.ceil(bb.right_bottom.y) - y
    return b[k]
  end,
}

local function box(ent)
  local t, pos = ent.type, ent.position
  local ghost = t == "entity-ghost"
  local b = {
    type = t,
    name = ghost and t or ent.name,
    ghost_name = ghost and ent.ghost_name or nil,
    cx = pos.x, cy = pos.y,
    direction = ent.direction,
  }
  entity_of[b] = ent
  return setmetatable(b, LAZY_BOX)
end

-- 중립 세력은 철거 표시할 수 없는 원형만 찾는다 → 숲·광맥 블록에서 나무·광석을 하나씩 꺼내지 않는다 (NFR#4).
local fixed_neutral_names
local function fixed_neutral()
  if not fixed_neutral_names then
    fixed_neutral_names = {}
    for name in pairs(prototypes.get_entity_filtered({ { filter = "flag", flag = "not-deconstructable" } })) do
      fixed_neutral_names[#fixed_neutral_names + 1] = name
    end
  end
  return fixed_neutral_names
end

local function found_boxes(surface, force, area)
  local out = {}
  for _, ent in pairs(surface.find_entities_filtered({ area = area, force = force })) do
    out[#out + 1] = box(ent)
  end
  local function add(ent, deconstructable)
    local b = box(ent)
    b.foreign, b.force, b.deconstructable = true, ent.force.name, deconstructable
    b.collides = next(ent.prototype.collision_mask.layers) ~= nil
    out[#out + 1] = b
  end
  local wrecks = fixed_neutral()
  if #wrecks > 0 then
    for _, ent in pairs(surface.find_entities_filtered({ area = area, force = "neutral", name = wrecks })) do
      add(ent, false)
    end
  end
  -- 절벽은 세력이 절벽 폭약을 연구했을 때만 forced 배치가 철거 표시한다 (설치본 관측).
  for _, ent in pairs(surface.find_entities_filtered({ area = area, force = "neutral", type = "cliff" })) do
    add(ent, force.cliff_deconstruction_enabled and ent.minable)
  end
  local others = {}
  for _, f in pairs(game.forces) do
    if f ~= force and f.name ~= "neutral" then others[#others + 1] = f end
  end
  if #others > 0 then
    for _, ent in pairs(surface.find_entities_filtered({ area = area, force = others })) do
      add(ent, false)
    end
  end
  return out
end

local function planned_boxes(entities, o)
  local out = {}
  for i, e in ipairs(entities) do
    out[i] = {
      name = e.name, x = o.x + e.x, y = o.y + e.y, w = e.w, h = e.h, direction = export.direction(e.direction, DIR),
    }
  end
  return out
end

local function check_targets(surface, force, cfg, targets)
  local list = {}
  for k, t in ipairs(targets) do
    local area, o = input.block_area(cfg, t.bx, t.by)
    t.origin = o
    local entities = t.entities
    list[k] = { planned = function() return planned_boxes(entities, o) end, found = found_boxes(surface, force, area) }
  end
  return overlap.check_all(list, input.TRACK)
end

local function resolve_targets(surface, cfg, base, list, plan)
  local map = storage.blocks[surface.index]
  if base.kind == "mining" then
    local picked, skipped = blocks.pick_mining(map, list, base.target, function(b, remaining)
      local i = input.for_block(base, surface, cfg, b.bx, b.by)
      i.target = remaining or math.huge
      return block.generate(i)
    end)
    if not picked then return nil, skipped end
    return blocks.mining_targets(picked), nil, skipped
  end
  local err
  if not plan then
    plan, err = block.generate(base)
    if not plan then return nil, err end
  end
  local picked, skipped
  picked, skipped = blocks.pick_production(map, list, plan.blocks_needed, function(b, k)
    return block.check_blocked(input.for_block(base, surface, cfg, b.bx, b.by), { plan.blocks[k] }) == nil
  end)
  if not picked then return nil, skipped end
  local out = {}
  for k, p in ipairs(picked) do out[k] = { bx = p.bx, by = p.by, entities = plan.blocks[k].entities } end
  return out, nil, skipped
end

local function big_count(surface, force, rect, side, big)
  local area = powerlink.strip(rect, side)
  return surface.count_entities_filtered({ area = area, name = big, force = force })
    + surface.count_entities_filtered({ area = area, ghost_name = big, force = force })
end

local function place_chain(surface, force, chain)
  for _, p in ipairs(chain) do
    local ok = surface.can_place_entity({
      name = p.name, position = { p.x, p.y }, force = force, build_check_type = defines.build_check_type.ghost_place,
    })
    if not ok then return false end
  end
  for _, p in ipairs(chain) do
    surface.create_entity({ name = "entity-ghost", inner_name = p.name, position = { p.x, p.y }, force = force })
  end
  return true
end

local function own_entry(surface, force_name, bx, by)
  local e = blocks.get(storage.blocks[surface.index] or {}, bx, by)
  return powerlink.own(e, force_name) and e or nil
end

function M.link_power(player, surface, force, small, cells)
  local list = powerlink.pairs(cells, function(bx, by) return own_entry(surface, force.name, bx, by) ~= nil end)
  if #list == 0 or not small then return nil end
  local big = input.big_pole(force)
  if not big then return { code = "power_link_locked" } end
  local queue = storage.power_links
  queue[#queue + 1] = powerlink.new_job(list, {
    player = player.index, surface = surface.index, force = force.name,
    small = { name = small.name, reach = small.wire }, big = big, reach = input.pole_reaches(),
  })
  return nil
end

function M.link_power_step(job)
  local surface = game.get_surface(job.surface)
  local force = game.forces[job.force]
  local cfg = surface and storage.grids[surface.index]
  local big = job.big
  if not (cfg and force) then
    job.next = #job.pairs + 1
    return true
  end
  local reach = job.reach
  local io = {
    L = cfg.pitch - grid.CONST.B, small = job.small, big = big,
    reach_of = function(name) return reach[name] end,
    entry = function(c) return own_entry(surface, job.force, c.bx, c.by) end,
    linked = function(a, b, side)
      return powerlink.linked_already(big_count(surface, force, a.rect, side, big.name),
        big_count(surface, force, b.rect, powerlink.BACK[side], big.name))
    end,
  }
  return powerlink.step(job, function(pr, taken)
    if not (job.cur and job.cur.index == job.next) then job.cur = { pr = pr, index = job.next } end
    io.taken = taken
    local outcome, chain = powerlink.work(job.cur, io)
    if outcome == "plan" then
      outcome = place_chain(surface, force, chain) and "linked" or "failed"
      if outcome == "linked" then
        for _, t in ipairs(powerlink.tiles(chain)) do taken[t] = true end
      end
    end
    if outcome then job.cur = nil end
    return outcome
  end)
end

function M.blocks(player, surface, cfg, base, request, list, confirmed, plan)
  storage.blocks[surface.index] = storage.blocks[surface.index] or {}
  local ready, waiting = {}, 0
  for _, b in ipairs(list) do
    if generated(surface, { (input.block_area(cfg, b.bx, b.by)) }) then
      ready[#ready + 1] = b
    else
      waiting = waiting + 1
    end
  end
  if #ready == 0 and waiting > 0 then return nil, { code = "blocks_ungenerated", count = waiting } end
  list = ready
  local targets, err, skipped = resolve_targets(surface, cfg, base, list, plan)
  if not targets then return nil, err end
  local judge = placement.in_territory(cfg.origin, cfg.pitch, function(c) return surface.get_territory_for_chunk(c) end,
    function(t) return #t.get_segmented_units() > 0 end)
  local _, warned = placement.targets(targets, judge, confirmed or {})
  if #warned > 0 then
    local boxes = {}
    for i, b in ipairs(warned) do
      local x, y = cfg.origin.x + b.bx * cfg.pitch, cfg.origin.y + b.by * cfg.pitch
      boxes[i] = { x = x, y = y, w = cfg.pitch, h = cfg.pitch }
    end
    return nil, { code = "demolisher_territory", count = #warned, boxes = boxes, blocks = warned }
  end
  local results = check_targets(surface, player.force, cfg, targets)
  local blocking = overlap.blockers(results)
  if #blocking > 0 then return nil, { code = "overlap", count = #blocking, boxes = blocking } end
  local map = storage.blocks[surface.index]
  blocks.reserve(map, targets, function(t)
    return blocks.new_entry(base, blocks.target_request(request, t), player.force.name, t.origin, t.entities)
  end)
  local parts, cells = {}, {}
  for k, t in ipairs(targets) do
    parts[k] = { entities = t.entities, origin = t.origin, skip = results[k].skip }
    cells[k] = { bx = t.bx, by = t.by }
  end
  enqueue(jobs.from_parts(parts, game.tick), "blocks", player, surface, cells)
  local linked = M.link_power(player, surface, player.force, base.pole, cells)
  return cells, nil, skipped, waiting, linked
end

function M.cursor_payload(plan, kind, cfg, id)
  local result, err = export.cursor_result(plan, kind, cfg, id)
  if not result then return nil, err end
  local function convert(entities)
    local list = {}
    for i, e in ipairs(entities) do list[i] = M.bp_entity(i, e) end
    return with_wires(list)
  end
  if result.type == "blueprint" then return { lists = { convert(result.entities) }, snap = result.snap } end
  local lists, pages, seen = {}, {}, {}
  for i, page in ipairs(result.pages) do
    if not seen[page.entities] then
      lists[#lists + 1] = convert(page.entities)
      seen[page.entities] = #lists
    end
    pages[i] = seen[page.entities]
  end
  return { lists = lists, pages = pages, snap = result.snap }
end

local function set_snap(bp, snap)
  if not snap then return end
  bp.blueprint_snap_to_grid = { x = snap.size, y = snap.size }
  bp.blueprint_absolute_snapping = true
  bp.blueprint_position_relative_to_grid = snap.offset
end

function M.fill_book(player, payload, rest)
  local book = player.cursor_stack.get_inventory(defines.inventory.item_main)
  for _, op in ipairs(cursor.fill(payload.pages, rest)) do
    if op.copy then
      book.insert(book[op.copy])
    else
      book.insert({ name = "blueprint" })
      book[op.index].set_blueprint_entities(payload.lists[op.list])
      set_snap(book[op.index], payload.snap)
    end
  end
  if not cursor.book_done(payload.pages, rest) then return rest end
end

function M.holds_book(player, item)
  local stack = player.cursor_stack
  return item ~= nil and stack ~= nil and stack.valid_for_read and stack.item_number == item
end

function M.cursor_setter(player, payload, out)
  local stack = player.cursor_stack
  return function()
    if not payload.pages then
      stack.set_stack({ name = "blueprint" })
      stack.set_blueprint_entities(payload.lists[1])
      set_snap(stack, payload.snap)
      return
    end
    stack.set_stack({ name = "blueprint-book" })
    out.rest = M.fill_book(player, payload, cursor.book_start(stack.item_number))
  end
end

return M
