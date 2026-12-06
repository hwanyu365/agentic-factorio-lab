local grid = require("core.grid")
local rails = require("core.rails")
local block = require("core.block")
local blocks = require("core.blocks")
local export = require("core.export")
local overlap = require("core.overlap")
local jobs = require("core.jobs")
local placement = require("core.placement")
local input = require("adapter.input")

local M = {}

local DIR = {
  north = defines.direction.north,
  east = defines.direction.east,
  south = defines.direction.south,
  west = defines.direction.west,
}

function M.bp_entity(i, e)
  local b = { entity_number = i, name = e.name, position = e.position, direction = DIR[e.direction] }
  if e.recipe then b.recipe = e.recipe end
  if e.tags and e.tags.station then
    b.station = e.tags.station
    b.manual_trains_limit = e.tags.limit
  end
  return b
end

local function pos_key(p) return p.x .. "," .. p.y end

local function grid2(name)
  local proto = prototypes.entity[name]
  return proto ~= nil and proto.build_grid_size == 2
end

local function build_one(job, bp, group)
  local list, wanted = {}, {}
  for i, item in ipairs(group.items) do
    list[i] = M.bp_entity(i, item)
    wanted[pos_key(item.position)] = true
  end
  bp.set_blueprint_entities(list, false)
  local built = bp.build_blueprint({
    surface = job.surface_index,
    force = job.force,
    position = group.anchor,
    build_mode = defines.build_mode.forced,
  })
  for _, g in pairs(built) do
    if g.valid and not wanted[pos_key(g.position)] then
      log("afl: blueprint landed off its world position at " .. pos_key(g.position))
      for _, other in pairs(built) do
        if other.valid then other.destroy() end
      end
      job.dropped = (job.dropped or 0) + #group.items
      return
    end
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
  if #batch > 0 then build(job, batch) end
  return job, done
end

function M.busy(surface_index)
  return function(b) return jobs.covers(storage.jobs, surface_index, b) end
end

function M.surface_busy(surface_index)
  return jobs.on_surface(storage.jobs, surface_index)
end

-- 신호는 진행 방향 오른쪽, 선로 중심에서 1.5칸 옆 칸 가운데에 선다.
local function signal_entity(sg, edge_dir)
  local p = sg.position
  local forward = (edge_dir == "h" and sg.track == 2) or (edge_dir == "v" and sg.track == 1)
  local name = sg.type == "chain" and input.CHAIN_SIGNAL or input.SIGNAL
  if edge_dir == "h" then
    local side = forward and 1.5 or -1.5
    local x = p.x + (p.x % 2 == 0 and 0.5 or -0.5)
    return { name = name, position = { x = x, y = p.y + side }, direction = forward and "east" or "west" }
  end
  local side = forward and -1.5 or 1.5
  local y = p.y + (p.y % 2 == 0 and 0.5 or -0.5)
  return { name = name, position = { x = p.x + side, y = y }, direction = forward and "south" or "north" }
end

local function edge_has_rail(surface, cfg, key)
  local dir, i, j = key:match("^([hv]):(-?%d+),(-?%d+)$")
  local n = rails.node_position({ origin = cfg.origin, pitch = cfg.pitch }, tonumber(i), tonumber(j))
  local B, p = grid.CONST.B, cfg.pitch
  local area
  if dir == "h" then
    area = { left_top = { x = n.x + B, y = n.y }, right_bottom = { x = n.x + p, y = n.y + B } }
  else
    area = { left_top = { x = n.x, y = n.y + B }, right_bottom = { x = n.x + B, y = n.y + p } }
  end
  if surface.count_entities_filtered({ area = area, name = input.RAIL }) > 0 then return true end
  return surface.count_entities_filtered({ area = area, ghost_name = input.RAIL }) > 0
end

local function band_blocked(surface, bands)
  local blocked = {}
  local areas = {}
  for i, b in ipairs(bands) do
    areas[i] = { left_top = { x = b.x, y = b.y }, right_bottom = { x = b.x + b.w, y = b.y + b.h } }
    for k, v in pairs(input.rail_tiles(surface, areas[i])) do blocked[k] = v end
  end
  for _, area in ipairs(areas) do
    for _, c in pairs(surface.find_entities_filtered({ area = area, type = "cliff" })) do
      local bb = c.bounding_box
      for x = math.floor(bb.left_top.x), math.ceil(bb.right_bottom.x) - 1 do
        for y = math.floor(bb.left_top.y), math.ceil(bb.right_bottom.y) - 1 do blocked[x .. "," .. y] = "cliff" end
      end
    end
  end
  return blocked
end

function M.rails(player, surface, cfg, list)
  local ri = input.rail_input(player.force)
  ri.origin, ri.pitch, ri.existing = cfg.origin, cfg.pitch, {}
  ri.blocks = {}
  for _, b in ipairs(list) do ri.blocks[#ri.blocks + 1] = { b.bx, b.by } end
  ri.planet = input.planet(surface)
  for _, b in ipairs(rails.bands(ri)) do ri.existing[b.edge] = edge_has_rail(surface, cfg, b.edge) end
  ri.blocked = band_blocked(surface, rails.bands(ri))
  local plan, err = rails.generate(ri)
  if not plan then return nil, err end
  local items = rails.items(plan, {
    rail = input.RAIL, elevated = input.ELEVATED_RAIL, ramp = input.RAMP, support = input.SUPPORT,
  })
  for _, sg in ipairs(plan.signals) do items[#items + 1] = signal_entity(sg, sg.edge:sub(1, 1)) end
  if #items > 0 then M.queue("rails", player, surface, items) end
  return #items, plan.skipped
end

local function found_boxes(surface, force, area)
  local out = {}
  for _, ent in pairs(surface.find_entities_filtered({ area = area, force = force })) do
    local bb = ent.bounding_box
    local x, y = math.floor(bb.left_top.x), math.floor(bb.left_top.y)
    out[#out + 1] = {
      type = ent.type,
      ghost_name = ent.type == "entity-ghost" and ent.ghost_name or nil,
      x = x, y = y, w = math.ceil(bb.right_bottom.x) - x, h = math.ceil(bb.right_bottom.y) - y,
      direction = ent.direction,
    }
  end
  return out
end

local function planned_boxes(entities, o)
  local out = {}
  for i, e in ipairs(entities) do
    out[i] = { name = e.name, x = o.x + e.x, y = o.y + e.y, w = e.w, h = e.h, direction = DIR[e.direction] }
  end
  return out
end

local function check_target(surface, force, cfg, t)
  local area, o = input.interior_area(cfg, t.bx, t.by)
  local found = found_boxes(surface, force, area)
  if #found == 0 then return { blocking = {}, skip = {} }, o end
  return overlap.check(planned_boxes(t.entities, o), found), o
end

local function resolve_targets(surface, cfg, base, list)
  local map = storage.blocks[surface.index]
  if base.kind == "mining" then
    local picked, err = blocks.pick_mining(map, list, base.target, function(b, remaining)
      local i = input.for_block(base, surface, cfg, b.bx, b.by)
      i.target = remaining
      return block.generate(i)
    end)
    if not picked then return nil, err end
    local out = {}
    for k, p in ipairs(picked) do out[k] = { bx = p.bx, by = p.by, entities = p.plan.blocks[1].entities } end
    return out
  end
  local plan, err = block.generate(base)
  if not plan then return nil, err end
  local picked
  picked, err = blocks.pick_production(map, list, plan.blocks_needed)
  if not picked then return nil, err end
  local out = {}
  for k, p in ipairs(picked) do
    local i = input.for_block(base, surface, cfg, p.bx, p.by)
    local blocked = block.check_blocked(i, { plan.blocks[k] })
    if blocked then return nil, blocked end
    out[k] = { bx = p.bx, by = p.by, entities = plan.blocks[k].entities }
  end
  return out
end

function M.blocks(player, surface, cfg, base, request, list, confirmed)
  storage.blocks[surface.index] = storage.blocks[surface.index] or {}
  local targets, err = resolve_targets(surface, cfg, base, list)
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
  local blocking, results = {}, {}
  for k, t in ipairs(targets) do
    local result, o = check_target(surface, player.force, cfg, t)
    for _, b in ipairs(result.blocking) do blocking[#blocking + 1] = b.found end
    results[k], t.origin = result, o
  end
  if #blocking > 0 then return nil, { code = "overlap", count = #blocking, boxes = blocking } end
  local map = storage.blocks[surface.index]
  blocks.reserve(map, targets, function(t)
    return blocks.new_entry(base, request, player.force.name, t.origin, t.entities)
  end)
  local parts, cells = {}, {}
  for k, t in ipairs(targets) do
    parts[k] = { entities = t.entities, origin = t.origin, skip = results[k].skip }
    cells[k] = { bx = t.bx, by = t.by }
  end
  enqueue(jobs.from_parts(parts, game.tick), "blocks", player, surface, cells)
  return cells
end

function M.cursor_payload(plan, kind)
  local result, err = export.cursor_result(plan, kind)
  if not result then return nil, err end
  local function convert(entities)
    local list = {}
    for i, e in ipairs(entities) do list[i] = M.bp_entity(i, e) end
    return list
  end
  if result.type == "blueprint" then return { lists = { convert(result.entities) } } end
  local lists, pages, seen = {}, {}, {}
  for i, page in ipairs(result.pages) do
    if not seen[page.entities] then
      lists[#lists + 1] = convert(page.entities)
      seen[page.entities] = #lists
    end
    pages[i] = seen[page.entities]
  end
  return { lists = lists, pages = pages }
end

function M.cursor_setter(player, payload)
  local stack = player.cursor_stack
  return function()
    if not payload.pages then
      stack.set_stack({ name = "blueprint" })
      stack.set_blueprint_entities(payload.lists[1])
      return
    end
    stack.set_stack({ name = "blueprint-book" })
    local book = stack.get_inventory(defines.inventory.item_main)
    local filled = {}
    for i, l in ipairs(payload.pages) do
      if filled[l] then
        book.insert(book[filled[l]])
      else
        book.insert({ name = "blueprint" })
        book[i].set_blueprint_entities(payload.lists[l])
        filled[l] = i
      end
    end
  end
end

return M
