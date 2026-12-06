local grid = require("core.grid")
local unlock = require("core.unlock")
local calc = require("core.calc")
local blocks = require("core.blocks")

local M = {}

M.CARS = 5
M.RAIL = "straight-rail"
M.ELEVATED_RAIL = "elevated-straight-rail"
M.RAMP = "rail-ramp"
M.SUPPORT = "rail-support"
M.STOP = "train-stop"
M.CHAIN_SIGNAL = "rail-chain-signal"
M.SIGNAL = "rail-signal"
M.CURVED_A = "curved-rail-a"
M.CURVED_B = "curved-rail-b"
M.HALF_DIAGONAL = "half-diagonal-rail"

M.TRACK = {
  [M.RAIL] = true, [M.CURVED_A] = true, [M.CURVED_B] = true, [M.HALF_DIAGONAL] = true,
  [M.SIGNAL] = true, [M.CHAIN_SIGNAL] = true,
}

function M.car_gap()
  local wagon = prototypes.entity["cargo-wagon"]
  return math.floor(wagon.joint_distance + wagon.connection_distance + 0.5)
end

function M.planet(surface)
  return surface.planet and surface.planet.name
end

-- 건물 해금은 그 건물을 놓는 아이템을 만드는 레시피가 하나라도 켜져 있는지로 본다 (§6.3).
-- 세력의 레시피 전체를 훑지 않고 후보 건물의 아이템만 조회한다 → 선택·버튼 틱 비용 (NFR#4).
local function recipes_making(item)
  local by_name = { { filter = "name", name = item } }
  return prototypes.get_recipe_filtered({ { filter = "has-product-item", elem_filters = by_name } })
end

local function placeable_items(force)
  local cache = {}
  return function(item)
    if cache[item] == nil then
      cache[item] = false
      for name, proto in pairs(recipes_making(item)) do
        local r = { enabled = force.recipes[name].enabled, hidden = proto.hidden, parameter = proto.parameter }
        r.categories = proto.categories
        if unlock.crafts(r) then
          cache[item] = true
          break
        end
      end
    end
    return cache[item]
  end
end

local function unlocked(proto, items)
  for _, it in pairs(proto.items_to_place_this or {}) do
    if items(it.name) then return true end
  end
  return false
end

local function unlocking_tech(recipe)
  for name, t in pairs(prototypes.technology) do
    for _, e in pairs(t.effects or {}) do
      if e.type == "unlock-recipe" and e.recipe == recipe then return name end
    end
  end
end

local function building_tech(proto)
  for _, it in pairs(proto.items_to_place_this or {}) do
    for name in pairs(recipes_making(it.name)) do
      local tech = unlocking_tech(name)
      if tech then return tech end
    end
  end
end

local function add_buildings(input, names, items)
  for _, name in ipairs(names) do
    local proto = prototypes.entity[name]
    local ok = proto ~= nil and unlocked(proto, items)
    input.enabled[name] = ok
    if not ok and proto then input.unlocked_by[name] = building_tech(proto) end
  end
end

function M.rail_input(force)
  local input = { rail = M.RAIL, chain_signal = M.CHAIN_SIGNAL, signal = M.SIGNAL, enabled = {}, unlocked_by = {} }
  add_buildings(input, { M.RAIL, M.CHAIN_SIGNAL, M.SIGNAL, M.RAMP, M.SUPPORT }, placeable_items(force))
  local ramp, support = prototypes.entity[M.RAMP], prototypes.entity[M.SUPPORT]
  input.elevated_unlocked = ramp ~= nil and support ~= nil and input.enabled[M.RAMP] and input.enabled[M.SUPPORT]
  input.foundations_unlocked = force.rail_support_on_deep_oil_ocean
  input.ramp_range = ramp and ramp.support_range or 0
  input.support_range = support and support.support_range or 0
  return input
end

local function electric(p) return p.electric_energy_source_prototype ~= nil end
local function square(p) return p.tile_width == p.tile_height end

local function best(filters, items, ok, score)
  local names = {}
  for name in pairs(prototypes.get_entity_filtered(filters)) do names[#names + 1] = name end
  table.sort(names)
  local chosen, chosen_score
  for _, name in ipairs(names) do
    local p = prototypes.entity[name]
    if unlocked(p, items) and ok(p) then
      local s = score(p)
      if not chosen or s > chosen_score then chosen, chosen_score = p, s end
    end
  end
  return chosen
end

local function amount(p)
  local a = p.amount or ((p.amount_min + p.amount_max) / 2)
  return a * (p.probability or 1)
end

local function spoils(p)
  return p.type == "item" and prototypes.item[p.name].get_spoil_ticks() > 0
end

local function recipe_table(proto)
  local ingredients, results = {}, {}
  for _, i in pairs(proto.ingredients) do
    ingredients[#ingredients + 1] = { type = i.type, name = i.name, amount = i.amount, spoils = spoils(i) }
  end
  for _, p in pairs(proto.products) do
    results[#results + 1] = { type = p.type, name = p.name, amount = amount(p), spoils = spoils(p) }
  end
  return { name = proto.name, energy = proto.energy, ingredients = ingredients, results = results }
end

local function machine(proto, items)
  local filters = {}
  for _, cat in pairs(proto.categories) do
    filters[#filters + 1] = { filter = "crafting-category", crafting_category = cat }
  end
  local p = best(filters, items, function(e) return square(e) and electric(e) end,
    function(e) return e.get_crafting_speed() end)
  if not p then return nil end
  local er = p.effect_receiver
  local prod = er and er.base_effect and er.base_effect.productivity or 0
  return { name = p.name, w = p.tile_width, speed = p.get_crafting_speed(), base_productivity = prod }
end

local function near(v) return v ~= nil and math.abs(v[1]) <= 1.5 and math.abs(v[2]) <= 1.5 end

local function splitter_for(items, speed)
  return best({ { filter = "type", type = "splitter" } }, items,
    function(e) return e.belt_speed == speed end, function() return 0 end)
end

local function common(surface, cfg, items)
  local belt = best({ { filter = "type", type = "transport-belt" } }, items,
    function(e) return splitter_for(items, e.belt_speed) ~= nil end, function(e) return e.belt_speed end)
  local inserter = best({ { filter = "type", type = "inserter" } }, items,
    function(e) return electric(e) and near(e.inserter_pickup_position) and near(e.inserter_drop_position) end,
    function(e) return e.get_inserter_rotation_speed() end)
  local poles = {}
  for name, p in pairs(prototypes.get_entity_filtered({ { filter = "type", type = "electric-pole" } })) do
    local size = (p.tile_width == 1 and p.tile_height == 1) and 1 or 2
    poles[#poles + 1] = {
      name = name, size = size, supply = p.get_supply_area_distance(), wire = p.get_max_wire_distance(),
    }
  end
  table.sort(poles, function(a, b) return a.name < b.name end)
  local enabled = {}
  for _, p in ipairs(poles) do enabled[p.name] = unlocked(prototypes.entity[p.name], items) end
  local pole = unlock.best_pole(poles, enabled)
  if not (belt and inserter and pole) then return nil end
  local rod = prototypes.entity["lightning-rod"]
  local out = {
    pitch = cfg.pitch,
    cars = cfg.cars,
    car_gap = cfg.car_gap,
    planet = M.planet(surface),
    belt = { name = belt.name, speed = belt.belt_speed },
    splitter = splitter_for(items, belt.belt_speed).name,
    inserter = inserter.name,
    pole = { name = pole.name, supply = pole.supply, wire = pole.wire },
    rail = M.RAIL,
    stop = M.STOP,
    signal = M.SIGNAL,
    curved_a = M.CURVED_A,
    curved_b = M.CURVED_B,
    half_diagonal = M.HALF_DIAGONAL,
    rod = rod and { name = rod.name, range = rod.get_attraction_range_elongation() },
    enabled = {},
    unlocked_by = {},
  }
  add_buildings(out, { M.RAIL, M.STOP, M.SIGNAL, rod and rod.name }, items)
  return out
end

function M.water_tiles(surface, area, origin)
  local out = {}
  for _, t in pairs(surface.find_tiles_filtered({ area = area, collision_mask = "water_tile" })) do
    out[(t.position.x - origin.x) .. "," .. (t.position.y - origin.y)] = "water"
  end
  return out
end

-- 용암도 물 충돌 층을 가져 물로 잡히지만, 지지대는 용암에 놓이지 않고 깊은 원유 바다는 기술 뒤에만 놓인다.
function M.rail_tiles(surface, area)
  local out = M.water_tiles(surface, area, { x = 0, y = 0 })
  for _, t in pairs(surface.find_tiles_filtered({ area = area, name = "oil-ocean-deep" })) do
    out[t.position.x .. "," .. t.position.y] = "deep"
  end
  for _, t in pairs(surface.find_tiles_filtered({ area = area, collision_mask = "lava_tile" })) do
    out[t.position.x .. "," .. t.position.y] = "lava"
  end
  return out
end

function M.interior_area(cfg, bx, by)
  local o = grid.interior_origin(cfg, bx, by)
  local L = cfg.pitch - grid.CONST.B
  return { left_top = { x = o.x, y = o.y }, right_bottom = { x = o.x + L, y = o.y + L } }, o
end

-- 정거장 분기 선로·신호는 블록 위아래 철도 띠에 놓인다.
function M.block_area(cfg, bx, by)
  local area, o = M.interior_area(cfg, bx, by)
  local B = grid.CONST.B
  area.left_top.y, area.right_bottom.y = area.left_top.y - B, area.right_bottom.y + B
  return area, o
end

function M.production(force, surface, cfg, request)
  local proto = prototypes.recipe[request.recipe]
  if not proto then return nil, { code = "no_recipe" } end
  local items = placeable_items(force)
  local input = common(surface, cfg, items)
  local m = machine(proto, items)
  if not (input and m) then return nil, { code = "no_machine" } end
  local r = force.recipes[proto.name]
  input.kind = "production"
  input.recipe = recipe_table(proto)
  input.target = request.target
  input.machine = m
  input.research_prod = r.productivity_bonus
  local ins = prototypes.entity[input.inserter]
  local bonus = ins.bulk and force.bulk_inserter_capacity_bonus or force.inserter_stack_size_bonus
  input.inserter_rotation = ins.get_inserter_rotation_speed()
  input.inserter_hand = 1 + ins.inserter_stack_size_bonus + bonus
  input.inserter_belt_stack = force.belt_stack_size_bonus > 0 and (ins.inserter_max_belt_stack_size or 1) > 1
  input.enabled[proto.name] = r.enabled
  if not r.enabled then input.unlocked_by[proto.name] = unlocking_tech(proto.name) end
  return input
end

function M.mining(force, surface, cfg, request)
  local res = prototypes.entity[request.resource]
  if not res then return nil, { code = "no_resource_selected" } end
  local items = placeable_items(force)
  local input = common(surface, cfg, items)
  local category = res.resource_category
  local drill = best({ { filter = "type", type = "mining-drill" } }, items,
    function(e) return square(e) and electric(e) and e.resource_categories[category] end,
    function(e) return e.mining_speed end)
  if not (input and drill) then return nil, { code = "no_machine" } end
  input.kind = "mining"
  input.target = request.target
  input.drill = {
    name = drill.name, w = drill.tile_width, speed = drill.mining_speed, radius = drill.mining_drill_radius,
  }
  input.resource = { name = res.name, mining_time = res.mineable_properties.mining_time, tiles = {} }
  input.mining_prod = force.mining_drill_productivity_bonus
  return input
end

-- 채굴 입력은 블록마다 그 블록 안 자원 칸으로 채운다 (D#26).
function M.for_block(base, surface, cfg, bx, by)
  local area, o = M.interior_area(cfg, bx, by)
  local input = {}
  for k, v in pairs(base) do input[k] = v end
  input.blocked_tiles = M.water_tiles(surface, M.block_area(cfg, bx, by), o)
  if base.kind == "mining" then
    local tiles = {}
    for _, e in pairs(surface.find_entities_filtered({ area = area, type = "resource", name = base.resource.name })) do
      tiles[#tiles + 1] = { x = math.floor(e.position.x - o.x), y = math.floor(e.position.y - o.y) }
    end
    input.resource = { name = base.resource.name, mining_time = base.resource.mining_time, tiles = tiles }
  end
  return input
end

local function entry_of(p, score)
  return {
    name = p.name, type = p.type, group = p.fast_replaceable_group, w = p.tile_width, h = p.tile_height, score = score,
  }
end

local function listed(filters, ok, score)
  local out = {}
  for _, p in pairs(prototypes.get_entity_filtered(filters)) do
    if ok(p) then out[#out + 1] = entry_of(p, score(p)) end
  end
  return out
end

local function inserter_ok(e)
  return electric(e) and near(e.inserter_pickup_position) and near(e.inserter_drop_position)
end

local function machine_list(entry)
  if entry.kind == "mining" then
    local res = prototypes.entity[entry.request.resource]
    if not res then return {} end
    local category = res.resource_category
    return listed({ { filter = "type", type = "mining-drill" } },
      function(e) return square(e) and electric(e) and e.resource_categories[category] end,
      function(e) return e.mining_speed end)
  end
  local proto = prototypes.recipe[entry.request.recipe]
  if not proto then return {} end
  local filters = {}
  for _, cat in pairs(proto.categories) do
    filters[#filters + 1] = { filter = "crafting-category", crafting_category = cat }
  end
  return listed(filters, function(e) return square(e) and electric(e) end,
    function(e) return e.get_crafting_speed() end)
end

local function machine_rate(force, entry, name)
  local p = prototypes.entity[name]
  if entry.kind == "mining" then
    local res = prototypes.entity[entry.request.resource]
    if not res then return nil end
    return p.mining_speed * (1 + force.mining_drill_productivity_bonus) / res.mineable_properties.mining_time * 60
  end
  local er = p.effect_receiver
  local prod = er and er.base_effect and er.base_effect.productivity or 0
  local m = { speed = p.get_crafting_speed(), base_productivity = prod }
  local recipe = prototypes.recipe[entry.request.recipe]
  if not recipe then return nil end
  return calc.machine_rate(recipe_table(recipe), m, force.recipes[recipe.name].productivity_bonus)
end

-- 같은 레시피·자원의 블록이 많으므로 역할별 건물 목록과 해금 여부를 한 번만 만든다.
function M.upgrade_view(force)
  local items = placeable_items(force)
  local shared = {
    belt = listed({ { filter = "type", type = "transport-belt" } }, function() return true end,
      function(e) return e.belt_speed end),
    splitter = listed({ { filter = "type", type = "splitter" } }, function() return true end,
      function(e) return e.belt_speed end),
    inserter = listed({ { filter = "type", type = "inserter" } }, inserter_ok,
      function(e) return e.get_inserter_rotation_speed() end),
    pole = listed({ { filter = "type", type = "electric-pole" } }, function() return true end,
      function(e) return e.get_supply_area_distance() end),
  }
  local machines, enabled, rates, tiers_of = {}, {}, {}, {}
  local function is_enabled(name)
    if enabled[name] == nil then
      local p = prototypes.entity[name]
      enabled[name] = p ~= nil and unlocked(p, items)
    end
    return enabled[name]
  end
  local function tiers_for(key, level)
    local sig = unlock.level_key(key, level)
    if not tiers_of[sig] then
      local tiers, on = {}, {}
      for role, current in pairs(level) do
        tiers[role] = unlock.tier(role == "machine" and machines[key] or shared[role] or {}, current)
        for _, name in ipairs(tiers[role]) do on[name] = is_enabled(name) end
      end
      tiers_of[sig] = { tiers = tiers, on = on }
    end
    return tiers_of[sig].tiers, tiers_of[sig].on
  end
  return function(entry)
    local key = entry.kind .. ":" .. tostring(entry.request.recipe or entry.request.resource)
    machines[key] = machines[key] or machine_list(entry)
    local tiers, on = tiers_for(key, entry.level)
    rates[key] = rates[key] or {}
    local r = rates[key]
    for _, name in ipairs(tiers.machine or {}) do
      if on[name] and r[name] == nil then r[name] = machine_rate(force, entry, name) end
    end
    local current = entry.level.machine
    if current and r[current] == nil and prototypes.entity[current] then
      r[current] = machine_rate(force, entry, current)
    end
    local count = entry.machines or blocks.machine_count(entry.entities, current)
    return unlock.upgrade_candidates({ level = entry.level, rates = r, machines = count }, tiers, on)
  end
end

function M.unlocked_entities(research)
  local out = {}
  for _, e in pairs(research.prototype.effects or {}) do
    if e.type == "unlock-recipe" then
      local recipe = prototypes.recipe[e.recipe]
      local made = recipe and unlock.crafts({
        enabled = true, hidden = recipe.hidden, parameter = recipe.parameter, categories = recipe.categories,
      })
      for _, p in pairs(made and recipe.products or {}) do
        local item = p.type == "item" and prototypes.item[p.name]
        local place = item and item.place_result
        if place then out[place.name] = true end
      end
    end
  end
  return out
end

return M
