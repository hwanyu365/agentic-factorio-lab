local grid = require("core.grid")
local rails = require("core.rails")
local unlock = require("core.unlock")
local calc = require("core.calc")
local bus = require("core.bus")
local blocks = require("core.blocks")
local block = require("core.block")
local power = require("core.power")
local trains = require("core.trains")
local city = require("core.city")

local M = {}

M.CARS = 5
M.RAIL = "straight-rail"
M.ELEVATED_RAIL = "elevated-straight-rail"
M.RAMP = "rail-ramp"
M.SUPPORT = "rail-support"
M.LANDFILL = "landfill"
M.STOP = "train-stop"
M.CHAIN_SIGNAL = "rail-chain-signal"
M.SIGNAL = "rail-signal"
M.CURVED_A = "curved-rail-a"
M.CURVED_B = "curved-rail-b"
M.HALF_DIAGONAL = "half-diagonal-rail"
M.PUMP = "pump"
M.PIPE = "pipe"
M.PIPE_TO_GROUND = "pipe-to-ground"
M.REACTOR = "nuclear-reactor"
M.EXCHANGER = "heat-exchanger"
M.TURBINE = "steam-turbine"
M.HEAT_PIPE = "heat-pipe"
M.FUEL_CELL = "uranium-fuel-cell"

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

local function crafts(proto, enabled)
  local r = { enabled = enabled, hidden = proto.hidden, parameter = proto.parameter, categories = proto.categories }
  return unlock.crafts(r)
end

local function placeable_items(force)
  local cache = {}
  return function(item)
    if cache[item] == nil then
      cache[item] = false
      for name, proto in pairs(recipes_making(item)) do
        if crafts(proto, force.recipes[name].enabled) then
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
    for name, recipe in pairs(recipes_making(it.name)) do
      local tech = crafts(recipe, true) and unlocking_tech(name)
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
  input.landfill_unlocked = placeable_items(force)(M.LANDFILL)
  input.ramp_range = ramp and ramp.support_range or 0
  input.support_range = support and support.support_range or 0
  return input
end

local function electric(p) return p.electric_energy_source_prototype ~= nil end
local function burner_watts(p) return p.burner_prototype and p.get_max_energy_usage() * 60 or nil end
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

-- 해금된 것이 없으면 원형 중 가장 낮은 등급을 고른다 → 해금 검사가 다음에 연구할 기술을 알린다 (D#76).
local function any(item) return item ~= nil end

local function best_or_any(filters, items, ok, score)
  return best(filters, items, ok, score) or best(filters, any, ok, function(e) return -score(e) end)
end

local function spoils(p)
  return p.type == "item" and prototypes.item[p.name].get_spoil_ticks() > 0
end

-- 상함 여부는 블록 생성기만 읽고 아이템마다 원형 조회가 든다 → 계획기·모양 판정용 표는 읽지 않는다 (D#170).
local function recipe_table(proto, no_spoils)
  local ingredients, results = {}, {}
  for _, i in pairs(proto.ingredients) do
    ingredients[#ingredients + 1] = {
      type = i.type, name = i.name, amount = i.amount, spoils = not no_spoils and spoils(i) or nil,
      box = i.fluidbox_index,
    }
  end
  for _, p in pairs(proto.products) do
    results[#results + 1] = {
      type = p.type, name = p.name, amount = calc.product_amount(p), spoils = not no_spoils and spoils(p) or nil,
      box = p.fluidbox_index,
    }
  end
  return { name = proto.name, energy = proto.energy, ingredients = ingredients, results = results }
end

-- 북향 기준 유체 연결 칸 → 유체 생산 블록 기계 판정 (§6.4).
local function fluid_connections(p, production_type)
  local out = {}
  for _, fb in pairs(p.fluidbox_prototypes or {}) do
    if fb.production_type == production_type then
      for _, c in pairs(fb.pipe_connections) do
        local at = c.positions and c.positions[1]
        if at and c.connection_type == "normal" then
          out[#out + 1] = { x = at.x, y = at.y, dir = c.direction }
        end
      end
    end
  end
  return out
end

local function machine_view(p)
  return {
    name = p.name, w = p.tile_width, speed = p.get_crafting_speed(), proto = p,
    fluid_inputs = fluid_connections(p, "input"), fluid_outputs = fluid_connections(p, "output"),
  }
end

local function machine_cands(proto, pool, views)
  local cands = {}
  for _, cat in pairs(proto.categories) do
    local filters = { { filter = "crafting-category", crafting_category = cat } }
    for name in pairs(prototypes.get_entity_filtered(filters)) do
      local e = prototypes.entity[name]
      if not cands[name] and unlocked(e, pool) and square(e) and electric(e) then
        if views then
          views[name] = views[name] or machine_view(e)
          cands[name] = views[name]
        else
          cands[name] = machine_view(e)
        end
      end
    end
  end
  local list = {}
  for _, c in pairs(cands) do list[#list + 1] = c end
  table.sort(list, function(a, b)
    if a.speed ~= b.speed then return a.speed < b.speed end
    return a.name < b.name
  end)
  return list
end

-- 해금된 기계가 없으면 받아들이는 원형 중 가장 느린 것 → 해금 검사가 다음에 연구할 기술을 알린다 (D#76).
local function machine(proto, items, recipe, views)
  local chosen = block.choose_machine(machine_cands(proto, items, views), recipe)
  if not chosen then
    for _, c in ipairs(machine_cands(proto, any, views)) do
      chosen = block.choose_machine({ c }, recipe)
      if chosen then break end
    end
  end
  if not chosen then return nil end
  local p = chosen.proto
  local er = p.effect_receiver
  local prod = er and er.base_effect and er.base_effect.productivity or 0
  return {
    name = p.name, w = p.tile_width, speed = p.get_crafting_speed(), base_productivity = prod,
    fluid_inputs = chosen.fluid_inputs,
    fluid_outputs = chosen.fluid_outputs,
  }
end

local function underground_for(speed)
  local names = {}
  for name, p in pairs(prototypes.get_entity_filtered({ { filter = "type", type = "underground-belt" } })) do
    if p.belt_speed == speed then names[#names + 1] = name end
  end
  table.sort(names)
  local p = names[1] and prototypes.entity[names[1]]
  return p and { name = p.name, max = p.max_underground_distance }
end

local function underground_reach(p)
  for _, fb in pairs(p and p.fluidbox_prototypes or {}) do
    for _, c in pairs(fb.pipe_connections) do
      if c.connection_type == "underground" then return c.max_underground_distance end
    end
  end
  return 0
end

-- 유체 생산 블록 건물은 해금 검사(§6.4)가 거부할 수 있게 해금 여부와 무관하게 채운다.
local function fluid_buildings(input, items)
  local pump, ptg = prototypes.entity[M.PUMP], prototypes.entity[M.PIPE_TO_GROUND]
  local under = underground_for(input.belt.speed)
  if not (pump and ptg and prototypes.entity[M.PIPE] and under) then return false end
  input.pump = { name = M.PUMP, speed = pump.get_pumping_speed() * 60 }
  input.pipe = M.PIPE
  input.pipe_to_ground = { name = M.PIPE_TO_GROUND, max = underground_reach(ptg) }
  input.underground = under
  add_buildings(input, { M.PUMP, M.PIPE, M.PIPE_TO_GROUND, under.name }, items)
  return true
end

-- 같은 이름의 레시피로 만드는 재료는 블록 안에서 만들 수 있는지 생성기가 판정한다 (D#128).
local function intermediates(force, recipe, m)
  local out = {}
  for _, ing in ipairs(recipe.ingredients) do
    local proto = ing.type == "item" and prototypes.recipe[ing.name]
    if proto then
      local ok = false
      for _, cat in pairs(proto.categories) do
        if prototypes.entity[m.name].crafting_categories[cat] then ok = true end
      end
      local r = force.recipes[ing.name]
      out[ing.name] = {
        recipe = recipe_table(proto), research_prod = r.productivity_bonus, enabled = r.enabled, machine_ok = ok,
      }
    end
  end
  return out
end

local function has_fluid(recipe)
  for _, list in ipairs({ recipe.ingredients, recipe.results }) do
    for _, i in ipairs(list) do
      if i.type == "fluid" then return true end
    end
  end
  return false
end

local function near(v) return v ~= nil and math.abs(v[1]) <= 1.5 and math.abs(v[2]) <= 1.5 end

local function far(v)
  return v ~= nil and math.max(math.abs(v[1]), math.abs(v[2])) > 1.5 and math.abs(v[1]) <= 2.5 and math.abs(v[2]) <= 2.5
end

-- 해금된 롱 인서터가 없어도 원형을 넣는다 → 해금 검사가 그 건물의 기술을 알린다.
local function long_inserter(force, items)
  local filters = { { filter = "type", type = "inserter" } }
  local function ok(e) return electric(e) and far(e.inserter_pickup_position) and far(e.inserter_drop_position) end
  local function rate(e) return e.get_inserter_rotation_speed() end
  local p = best(filters, items, ok, rate) or best(filters, function() return true end, ok, rate)
  if not p then return nil end
  return { name = p.name, rotation = rate(p), hand = 1 + p.inserter_stack_size_bonus + force.inserter_stack_size_bonus }
end

local function speed_allowed(allowed) return allowed == nil or allowed.speed == true end

-- 모듈은 블록 밖에서 만들어 넣으므로 레시피가 해금된 모듈만 쓴다 (D#129).
local function beacon_for(force, items, proto, machine_name)
  if not (speed_allowed(prototypes.entity[machine_name].allowed_effects) and speed_allowed(proto.allowed_effects)) then
    return nil
  end
  local b = best({ { filter = "type", type = "beacon" } }, items,
    function(e) return electric(e) and square(e) and speed_allowed(e.allowed_effects) end,
    function(e) return e.distribution_effectivity * e.module_inventory_size end)
  if not b then return nil end
  local names = {}
  local modules = prototypes.get_item_filtered({ { filter = "type", type = "module" } })
  for name in pairs(modules) do names[#names + 1] = name end
  table.sort(names)
  local module, speed
  for _, name in ipairs(names) do
    local it, r = prototypes.item[name], force.recipes[name]
    local s = it.category == "speed" and it.module_effects and it.module_effects.speed or 0
    if r and r.enabled and s > 0 and (not speed or s > speed) then module, speed = name, s end
  end
  if not module then return nil end
  return {
    name = b.name, w = b.tile_width, slots = b.module_inventory_size, effectivity = b.distribution_effectivity,
    profile = b.profile, module = { name = module, speed = speed },
  }
end

local function splitter_for(items, speed)
  return best({ { filter = "type", type = "splitter" } }, items,
    function(e) return e.belt_speed == speed end, function() return 0 end)
end

local function common(surface, cfg, items)
  local function belt_ok(pool)
    return function(e) return splitter_for(pool, e.belt_speed) ~= nil end
  end
  local belt_filter = { { filter = "type", type = "transport-belt" } }
  local function speed(e) return e.belt_speed end
  local belt = best(belt_filter, items, belt_ok(items), speed)
    or best(belt_filter, any, belt_ok(any), function(e) return -speed(e) end)
  local inserter = best_or_any({ { filter = "type", type = "inserter" } }, items,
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
  if not pole then
    for _, p in ipairs(poles) do
      if p.size == 1 and (not pole or p.supply < pole.supply) then pole = p end
    end
  end
  if not (belt and inserter and pole) then return nil end
  local splitter = splitter_for(items, belt.belt_speed) or splitter_for(any, belt.belt_speed)
  local rod = prototypes.entity["lightning-rod"]
  local out = {
    pitch = cfg.pitch,
    cars = cfg.cars,
    car_gap = cfg.car_gap,
    planet = M.planet(surface),
    belt = { name = belt.name, speed = belt.belt_speed },
    splitter = splitter.name,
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
  local names = { belt.name, splitter.name, inserter.name, pole.name, M.RAIL, M.STOP, M.SIGNAL, rod and rod.name }
  add_buildings(out, names, items)
  return out
end

function M.water_tiles(surface, area, origin)
  local out = {}
  for _, t in pairs(surface.find_tiles_filtered({ area = area, collision_mask = "water_tile" })) do
    out[(t.position.x - origin.x) .. "," .. (t.position.y - origin.y)] = "water"
  end
  return out
end

local function fill_tiles()
  local item = prototypes.item[M.LANDFILL]
  local result = item and item.place_as_tile_result
  local names = {}
  for _, t in pairs(result and result.tile_condition or {}) do names[#names + 1] = t.name end
  return names
end

local function tile_layers()
  local mask = { layers = { water_tile = true, lava_tile = true } }
  local filter = { { filter = "collision-mask", mask = mask, mask_mode = "contains-any" } }
  local out = {}
  for name, p in pairs(prototypes.get_tile_filtered(filter)) do out[name] = p.collision_mask.layers end
  local deep = prototypes.tile["oil-ocean-deep"]
  if deep then out[deep.name] = deep.collision_mask.layers end
  return out
end

-- 용암도 물 충돌 층을 가져 물로 잡히지만, 지지대는 용암에 놓이지 않고 깊은 원유 바다는 기술 뒤에만 놓인다.
-- 매립 조건 타일에는 철도를 그냥 놓을 수 있는 얕은 물·습지도 있다 → 물 층으로 막힌 칸만 매립 칸으로 바꾼다.
-- 영역마다 한 번 찾고 타일 이름으로 종류를 가른다 → 찾기 횟수와 타일 객체 수가 종류 수에 비례하지 않는다 (D#174).
function M.rail_tile_reader()
  local kinds = rails.tile_kinds(tile_layers(), fill_tiles())
  local names = {}
  for name in pairs(kinds) do names[#names + 1] = name end
  local key = rails.key_maker()
  return function(surface, area, out)
    if #names == 0 then return out end
    for _, t in pairs(surface.find_tiles_filtered({ area = area, name = names })) do
      local p = t.position
      out[key(p.x, p.y)] = kinds[t.name]
    end
    return out
  end, key
end

local RAIL_TYPES = {
  "straight-rail", "half-diagonal-rail", "curved-rail-a", "curved-rail-b", "elevated-straight-rail",
  "elevated-half-diagonal-rail", "elevated-curved-rail-a", "elevated-curved-rail-b", "legacy-straight-rail",
  "legacy-curved-rail", "rail-ramp", "rail-support", "rail-signal", "rail-chain-signal",
}

function M.rail_names()
  local out = {}
  for name, p in pairs(prototypes.get_entity_filtered({ { filter = "type", type = RAIL_TYPES } })) do
    if p.items_to_place_this and #p.items_to_place_this > 0 then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

function M.interior_area(cfg, bx, by)
  local o = grid.interior_origin(cfg, bx, by)
  local L = cfg.pitch - grid.CONST.B
  return { left_top = { x = o.x, y = o.y }, right_bottom = { x = o.x + L, y = o.y + L } }, o
end

M.block_area = grid.block_area

-- 정유 결과를 원료로 받는 분해 레시피 후보다. 고르는 것은 생성기가 한다 (D#81).
local function cracking(force, recipe, items, keep, views)
  local seen, names = {}, {}
  for _, r in ipairs(recipe.results) do
    if r.type == "fluid" then
      local filters = { { filter = "has-ingredient-fluid", elem_filters = { { filter = "name", name = r.name } } } }
      for name, p in pairs(prototypes.get_recipe_filtered(filters)) do
        if not seen[name] and not p.hidden and not p.parameter then
          seen[name] = true
          names[#names + 1] = name
        end
      end
    end
  end
  table.sort(names)
  local out = {}
  for _, name in ipairs(names) do
    local p = prototypes.recipe[name]
    local t = (not keep or keep(recipe_table(p, true))) and recipe_table(p)
    local m = t and machine(p, items, t, views)
    if m then
      local fr = force.recipes[name]
      out[#out + 1] = { recipe = t, machine = m, research_prod = fr.productivity_bonus, enabled = fr.enabled }
    end
  end
  return out
end

local function inserter_speed(input, force)
  local ins = prototypes.entity[input.inserter]
  local bonus = ins.bulk and force.bulk_inserter_capacity_bonus or force.inserter_stack_size_bonus
  input.inserter_rotation = ins.get_inserter_rotation_speed()
  input.inserter_hand = 1 + ins.inserter_stack_size_bonus + bonus
  input.inserter_belt_stack = force.belt_stack_size_bonus > 0 and (ins.inserter_max_belt_stack_size or 1) > 1
end

function M.production(force, surface, cfg, request)
  local proto = prototypes.recipe[request.recipe]
  if not proto then return nil, { code = "no_recipe" } end
  local items = placeable_items(force)
  local input = common(surface, cfg, items)
  local recipe = recipe_table(proto)
  local m = machine(proto, items, recipe)
  if not (input and m) then return nil, { code = "no_machine" } end
  local r = force.recipes[proto.name]
  input.kind = "production"
  input.recipe = recipe
  input.intermediates = intermediates(force, recipe, m)
  input.beacon = beacon_for(force, items, proto, m.name)
  if input.beacon then add_buildings(input, { input.beacon.name }, items) end
  if not fluid_buildings(input, items) and has_fluid(recipe) then return nil, { code = "no_machine" } end
  input.target = request.target
  input.product = request.product
  input.machine = m
  add_buildings(input, { m.name }, items)
  input.research_prod = r.productivity_bonus
  inserter_speed(input, force)
  input.long_inserter = long_inserter(force, items)
  if input.long_inserter then add_buildings(input, { input.long_inserter.name }, items) end
  input.enabled[proto.name] = r.enabled
  if not r.enabled then input.unlocked_by[proto.name] = unlocking_tech(proto.name) end
  local fluids = 0
  for _, it in ipairs(recipe.results) do
    if it.type == "fluid" then fluids = fluids + 1 end
  end
  if fluids >= 2 then
    input.cracking = cracking(force, recipe, items)
    for _, c in ipairs(input.cracking) do
      input.enabled[c.recipe.name] = c.enabled
      if not c.enabled then input.unlocked_by[c.recipe.name] = unlocking_tech(c.recipe.name) end
      add_buildings(input, { c.machine.name }, items)
    end
  end
  return input
end

local function offshore(input, res, request, items)
  if not fluid_buildings(input, items) then return nil, { code = "no_machine" } end
  input.kind = "mining"
  input.target = request.target
  input.drill = { name = res.name, w = 1, speed = res.get_pumping_speed() * 60 }
  add_buildings(input, { res.name }, items)
  input.resource = { name = res.name, offshore = true, fluid = true, mining_time = 1, per_cycle = 1, tiles = {} }
  input.mining_prod = 0
  return input
end

local function mined(res)
  local r = { name = res.name, mining_time = res.mineable_properties.mining_time, tiles = {} }
  local mp = res.mineable_properties
  if mp.required_fluid then r.fluid_input = { name = mp.required_fluid, amount = mp.fluid_amount } end
  local product = (mp.products or {})[1]
  if product and product.type == "fluid" then
    r.fluid, r.per_cycle, r.infinite = true, product.amount or 1, res.infinite_resource
    r.normal, r.minimum = res.normal_resource_amount, res.minimum_resource_amount
  end
  return r
end

function M.mining(force, surface, cfg, request)
  local res = prototypes.entity[request.resource]
  if not res then return nil, { code = "no_resource_selected" } end
  local items = placeable_items(force)
  local input = common(surface, cfg, items)
  if res.type == "offshore-pump" then
    if not input then return nil, { code = "no_machine" } end
    return offshore(input, res, request, items)
  end
  local category = res.resource_category
  local drill = best_or_any({ { filter = "type", type = "mining-drill" } }, items,
    function(e) return square(e) and electric(e) and e.resource_categories[category] end,
    function(e) return e.mining_speed end)
  if not (input and drill) then return nil, { code = "no_machine" } end
  input.kind = "mining"
  input.target = request.target
  input.drill = {
    name = drill.name, w = drill.tile_width, speed = drill.mining_speed, radius = drill.mining_drill_radius,
  }
  add_buildings(input, { drill.name }, items)
  input.resource = mined(res)
  input.mining_prod = force.mining_drill_productivity_bonus
  inserter_speed(input, force)
  if (input.resource.fluid or input.resource.fluid_input) and not fluid_buildings(input, items) then
    return nil, { code = "no_machine" }
  end
  return input
end

local function candidates(kind, items, ok, score)
  local list, enabled = {}, {}
  for name, p in pairs(prototypes.get_entity_filtered({ { filter = "type", type = kind } })) do
    if ok(p) then
      list[#list + 1] = { name = name, score = score(p) }
      enabled[name] = unlocked(p, items)
    end
  end
  local c = power.pick(list, enabled)
  return c and prototypes.entity[c.name]
end

local function pole_period(p)
  return math.min(math.floor(2 * p.get_supply_area_distance()), math.floor(p.get_max_wire_distance()))
end

function M.power(force, surface, cfg, request)
  local items = placeable_items(force)
  local input = common(surface, cfg, items)
  local panel = candidates("solar-panel", items, function() return true end,
    function(e) return e.get_max_energy_production() end)
  local acc = candidates("accumulator", items, electric,
    function(e) return e.electric_energy_source_prototype.buffer_capacity end)
  local pole = candidates("electric-pole", items, square, pole_period)
  if not (input and panel and acc and pole) then return nil, { code = "no_machine" } end
  local es = acc.electric_energy_source_prototype
  local property = panel.solar_panel_solar_coefficient_property
  input.kind = "power"
  input.target = request.target
  input.panel = {
    name = panel.name, w = panel.tile_width, h = panel.tile_height, power = panel.get_max_energy_production(),
  }
  input.accumulator = {
    name = acc.name, w = acc.tile_width, h = acc.tile_height, buffer = es.buffer_capacity,
    input = es.get_input_flow_limit(), output = es.get_output_flow_limit(),
  }
  input.power_pole = {
    name = pole.name, size = pole.tile_width, supply = pole.get_supply_area_distance(),
    wire = pole.get_max_wire_distance(),
  }
  input.solar = (property and surface.get_property(property.name) or 100) / 100 * surface.solar_power_multiplier
  input.day = {
    ticks = surface.ticks_per_day, dusk = surface.dusk, evening = surface.evening, morning = surface.morning,
    dawn = surface.dawn,
  }
  add_buildings(input, { panel.name, acc.name, pole.name }, items)
  return input
end

local function burner(p) return p.burner_prototype ~= nil end

function M.depot(force, surface, cfg, request)
  local items = placeable_items(force)
  local input = common(surface, cfg, items)
  local chest = candidates("container", items, function(e) return e.tile_width == 1 and e.tile_height == 1 end,
    function(e) return e.get_inventory_size(defines.inventory.chest) end)
  local fuel = candidates("inserter", items,
    function(e) return burner(e) and near(e.inserter_pickup_position) and near(e.inserter_drop_position) end,
    function(e) return e.get_inserter_rotation_speed() end)
  if not (input and chest and fuel) then return nil, { code = "no_machine" } end
  input.kind = "depot"
  input.target = request.target
  input.chest = chest.name
  input.fuel_inserter = fuel.name
  add_buildings(input, { chest.name, fuel.name }, items)
  return input
end

-- 원자력 건물은 등급이 하나라 이름으로 고르고, 해금 검사가 거부할 수 있게 해금 여부와 무관하게 채운다 (D#130).
function M.nuclear(force, surface, cfg, request)
  local items = placeable_items(force)
  local input = common(surface, cfg, items)
  local entity = prototypes.entity
  local r, x, t = entity[M.REACTOR], entity[M.EXCHANGER], entity[M.TURBINE]
  local fuel = prototypes.item[M.FUEL_CELL]
  local water, steam = prototypes.fluid["water"], prototypes.fluid["steam"]
  if not (input and r and x and t and entity[M.HEAT_PIPE] and fuel and fuel.burnt_result and water and steam
    and fluid_buildings(input, items)) then
    return nil, { code = "no_machine" }
  end
  local cold, heat = water.default_temperature, steam.heat_capacity
  local rise = x.target_temperature - cold
  local hx_power = x.get_max_energy_usage() * 60
  local turbine_steam = t.get_fluid_usage_per_tick() * 60
  input.kind = "nuclear"
  input.target = request.target
  input.reactor = {
    name = r.name, w = r.tile_width, h = r.tile_height, power = r.get_max_energy_usage() * 60,
    bonus = r.neighbour_bonus,
  }
  input.exchanger = {
    name = x.name, w = x.tile_width, h = x.tile_height, power = hx_power,
    steam = hx_power / (rise * heat), water = hx_power / (rise * water.heat_capacity),
  }
  input.turbine = {
    name = t.name, w = t.tile_width, h = t.tile_height, steam = turbine_steam,
    power = turbine_steam * (t.maximum_temperature - cold) * heat * t.effectivity,
  }
  input.heat_pipe = M.HEAT_PIPE
  input.fuel = { name = fuel.name, burnt = fuel.burnt_result.name, value = fuel.fuel_value }
  add_buildings(input, { r.name, x.name, t.name, M.HEAT_PIPE }, items)
  return input
end

-- 채굴 입력은 블록마다 그 블록 안 자원 칸으로 채운다 (D#26).
function M.for_block(base, surface, cfg, bx, by)
  local area, o = M.interior_area(cfg, bx, by)
  local input = {}
  for k, v in pairs(base) do input[k] = v end
  input.blocked_tiles = M.water_tiles(surface, M.block_area(cfg, bx, by), o)
  if base.kind == "mining" and base.resource.offshore then
    local tiles = {}
    for _, t in pairs(surface.find_tiles_filtered({ area = area, collision_mask = "water_tile" })) do
      local fluid = t.prototype.fluid
      if fluid then
        tiles[#tiles + 1] = { x = t.position.x - o.x, y = t.position.y - o.y, fluid = fluid.name }
      end
    end
    input.resource = {}
    for k, v in pairs(base.resource) do input.resource[k] = v end
    input.resource.tiles = tiles
  elseif base.kind == "mining" then
    local tiles = {}
    for _, e in pairs(surface.find_entities_filtered({ area = area, type = "resource", name = base.resource.name })) do
      tiles[#tiles + 1] = {
        x = math.floor(e.position.x - o.x), y = math.floor(e.position.y - o.y),
        amount = base.resource.fluid and e.amount or nil,
      }
    end
    input.resource = {}
    for k, v in pairs(base.resource) do input.resource[k] = v end
    input.resource.tiles = tiles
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
  if entry.kind == "power" or entry.kind == "nuclear" or entry.kind == "depot" then return {} end
  if entry.kind == "mining" then
    local res = prototypes.entity[entry.request.resource]
    if not (res and res.type == "resource") then return {} end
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
  local views, entries = {}, {}
  for _, f in ipairs(filters) do
    for _, p in pairs(prototypes.get_entity_filtered({ f })) do
      if not entries[p.name] and square(p) and electric(p) then
        entries[p.name] = entry_of(p, p.get_crafting_speed())
        views[#views + 1] = machine_view(p)
      end
    end
  end
  local out = {}
  for _, v in ipairs(block.machine_candidates(views, recipe_table(proto))) do out[#out + 1] = entries[v.name] end
  return out
end

local function machine_rate(force, entry, name)
  local p = prototypes.entity[name]
  if entry.kind == "mining" then
    local res = prototypes.entity[entry.request.resource]
    if not (res and res.type == "resource") then return nil end
    return block.drill_rate({
      resource = mined(res), drill = { speed = p.mining_speed }, mining_prod = force.mining_drill_productivity_bonus,
    })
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
    underground = listed({ { filter = "type", type = "underground-belt" } }, function() return true end,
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
    local count = entry.machines or blocks.machine_count(entry.entities, current, entry.request.recipe)
    return unlock.upgrade_candidates({ level = entry.level, rates = r, machines = count }, tiers, on)
  end
end

function M.recipe_flags(force)
  local out = {}
  for name, r in pairs(force.recipes) do
    local p = r.prototype
    out[name] = { enabled = r.enabled, hidden = p.hidden, parameter = p.parameter, categories = p.categories }
  end
  return out
end

function M.pole_reaches()
  local out = {}
  for name, p in pairs(prototypes.get_entity_filtered({ { filter = "type", type = "electric-pole" } })) do
    out[name] = p.get_max_wire_distance()
  end
  return out
end

function M.big_pole(force)
  local items = placeable_items(force)
  local chosen
  for name, p in pairs(prototypes.get_entity_filtered({ { filter = "type", type = "electric-pole" } })) do
    if p.tile_width == 2 and p.tile_height == 2 and unlocked(p, items) then
      local reach = p.get_max_wire_distance()
      if not chosen or reach > chosen.reach or (reach == chosen.reach and name < chosen.name) then
        chosen = { name = name, reach = reach }
      end
    end
  end
  return chosen
end

function M.unlocked_entities(research)
  local out = {}
  for _, e in pairs(research.prototype.effects or {}) do
    if e.type == "unlock-recipe" then
      local recipe = prototypes.recipe[e.recipe]
      local made = recipe and crafts(recipe, true)
      for _, p in pairs(made and recipe.products or {}) do
        local item = p.type == "item" and prototypes.item[p.name]
        local place = item and item.place_result
        if place then out[place.name] = true end
      end
    end
  end
  return out
end

local function offshore_for(fluid)
  local found = false
  for _, t in pairs(prototypes.tile) do
    if t.fluid and t.fluid.name == fluid then found = true break end
  end
  if not found then return nil end
  local names = {}
  for name in pairs(prototypes.get_entity_filtered({ { filter = "type", type = "offshore-pump" } })) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names[1]
end

function M.resource(item)
  local p = prototypes.entity[item]
  if p and p.type == "resource" and p.mineable_properties then
    for _, product in ipairs(p.mineable_properties.products or {}) do
      if product.name == item then return item end
    end
    return nil
  end
  -- 해양 펌프 블록은 퍼 올릴 유체를 고르지 않고 블록 안 타일을 따른다 → 다른 유체 줄에 두면 그 줄과 다른 유체 블록이 나온다.
  if item == "water" then return offshore_for(item) end
  return nil
end

function M.crafting(force)
  local items = placeable_items(force)
  local by_category = {}
  local function category_best(cat)
    if by_category[cat] == nil then
      local chosen = false
      local filters = { { filter = "crafting-category", crafting_category = cat } }
      for name in pairs(prototypes.get_entity_filtered(filters)) do
        local e = prototypes.entity[name]
        if unlocked(e, items) then
          local er = e.effect_receiver
          local m = {
            name = name, speed = e.get_crafting_speed(),
            base_productivity = er and er.base_effect and er.base_effect.productivity or 0, burner = burner_watts(e),
          }
          if bus.better(m, chosen) then chosen = m end
        end
      end
      by_category[cat] = chosen
    end
    return by_category[cat]
  end
  local recipes = {}
  return {
    items = items,
    recipe = function(item)
      if recipes[item] == nil then
        local p = prototypes.recipe[item]
        local t = false
        if p and not p.hidden and not p.parameter then
          t = recipe_table(p, true)
          t.categories = p.categories
          t.enabled = force.recipes[item].enabled
          if not t.enabled then t.tech = unlocking_tech(item) end
        end
        recipes[item] = t
      end
      return recipes[item] or nil
    end,
    machine = function(recipe)
      local chosen = false
      for _, cat in pairs(recipe.categories) do
        local m = category_best(cat)
        if m and bus.better(m, chosen) then chosen = m end
      end
      return chosen or nil
    end,
  }
end

function M.bus(force)
  local out = M.crafting(force)
  local belt = best({ { filter = "type", type = "transport-belt" } }, out.items, function() return true end,
    function(p) return p.belt_speed end)
  out.belt = belt and { name = belt.name, speed = belt.belt_speed }
  out.miner = function(item)
    local res = prototypes.entity[item]
    if not (res and res.type == "resource") then return nil end
    local made = false
    for _, p in pairs(res.mineable_properties.products or {}) do
      if p.type == "item" and p.name == item then made = true end
    end
    if not made then return nil end
    local category = res.resource_category
    local drill = best({ { filter = "type", type = "mining-drill" } }, out.items,
      function(e) return e.resource_categories[category] end, function(e) return e.mining_speed end)
    return drill and {
      name = drill.name, speed = drill.mining_speed, mining_time = res.mineable_properties.mining_time,
      burner = burner_watts(drill),
    }
  end
  local coal = prototypes.item["coal"]
  out.fuel = coal and coal.fuel_value
  return out
end

local function rolling(name)
  local p = prototypes.entity[name]
  if not p then return nil end
  return {
    weight = p.weight, friction = p.friction_force, air = p.air_resistance, braking = p.braking_force,
    max_speed = p.get_max_speed(),
  }, p
end

function M.trains(force, distance, fuel_name)
  local loco = rolling("locomotive")
  local wagon, cargo = rolling("cargo-wagon")
  local fluid_wagon, tank = rolling("fluid-wagon")
  if wagon then wagon.slots = cargo.get_inventory_size(defines.inventory.cargo_wagon) end
  if fluid_wagon then fluid_wagon.capacity = tank.fluid_capacity end
  local f = fuel_name and prototypes.item[fuel_name]
  return trains.calculator({
    distance = distance, brake_bonus = force.train_braking_force_bonus, loco = loco, wagon = wagon,
    fluid_wagon = fluid_wagon,
    fuel = f and { accel = f.fuel_acceleration_multiplier, top = f.fuel_top_speed_multiplier },
    stack = function(item)
      local i = prototypes.item[item]
      return i and i.stack_size
    end,
  })
end

function M.refinery(force, items)
  local tables, cracks, machines, views = {}, {}, {}, {}
  local function table_of(name)
    tables[name] = tables[name] or recipe_table(prototypes.recipe[name])
    return tables[name]
  end
  local function cracking_of(t)
    items = items or placeable_items(force)
    cracks[t.name] = cracks[t.name] or cracking(force, t, items, block.crack_shape, views)
    return cracks[t.name]
  end
  return function(fluid)
    local filters = { { filter = "has-product-fluid", elem_filters = { { filter = "name", name = fluid } } } }
    local list = {}
    for name, p in pairs(prototypes.get_recipe_filtered(filters)) do
      if not p.hidden and not p.parameter then list[#list + 1] = table_of(name) end
    end
    local name, chain, product = city.refinery(fluid, list, cracking_of)
    if not name then return nil end
    items = items or placeable_items(force)
    local t = table_of(name)
    if machines[name] == nil then machines[name] = machine(prototypes.recipe[name], items, t, views) or false end
    local m = machines[name]
    if not m then return { recipe = name, product = product } end
    chain.heavy = product ~= nil
    local input = { recipe = t, machine = m, research_prod = force.recipes[name].productivity_bonus }
    return { recipe = name, product = product, feed = block.refinery_feed(input, chain) }
  end
end

return M
