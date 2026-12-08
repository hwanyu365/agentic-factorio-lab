local M = {}

M.MAX_PAIRS = 50
M.SMELT = { ["iron-ore"] = "iron-plate", ["copper-ore"] = "copper-plate" }
M.RESOURCES = { "iron-ore", "copper-ore", "coal", "stone" }

local CHEST = { stone = true }
local SELF = { coal = true }

local function vector(v)
  if not v then return nil end
  return { x = v.x or v[1], y = v.y or v[2] }
end

function M.inputs(resource, target, protos)
  local a = { resource = resource, target = target }
  if protos.resource then a.mining_time = protos.resource.mining_time end
  local d = protos.drill
  if d then
    a.drill = { name = d.name, w = d.tile_width, h = d.tile_height, speed = d.mining_speed,
      out = vector(d.vector_to_place_result), energy = d.max_energy_usage and d.max_energy_usage * 60,
      fuel_slots = d.fuel_inventory_size }
  end
  local f = protos.furnace
  if f then
    a.furnace = { name = f.name, w = f.tile_width, h = f.tile_height, speed = f.crafting_speed,
      energy = f.max_energy_usage and f.max_energy_usage * 60, slots = f.result_inventory_size }
  end
  local r = protos.recipe
  if r then a.smelt = { energy = r.energy, amount = r.products[1].amount } end
  if protos.chest then a.chest = { name = protos.chest.name, slots = protos.chest.inventory_size } end
  if protos.item then a.stack = protos.item.stack_size end
  if protos.fuel then a.fuel = protos.fuel.fuel_value end
  return a
end

local function valid_target(t)
  return type(t) == "number" and t > 0 and t < math.huge
end

local function rates(a)
  local drill = a.drill.speed * 60 / a.mining_time
  if SELF[a.resource] then return 2 * (drill - a.drill.energy * 60 / a.fuel) end
  if CHEST[a.resource] then return drill end
  return math.min(drill, a.furnace.speed * 60 * a.smelt.amount / a.smelt.energy)
end

local function fill_minutes(slots, stack, per_min)
  if slots and stack then return slots * stack / per_min end
end

local function receiver_at(a, d, south)
  local out = a.drill.out
  local px = d.x + d.w / 2 + (south and -out.x or out.x)
  local py = d.y + d.h / 2 + (south and -out.y or out.y)
  if CHEST[a.resource] then
    return { name = a.chest.name, x = math.floor(px), y = math.floor(py), w = 1, h = 1, direction = "north" }
  end
  local f = a.furnace
  local y = south and d.y + d.h or d.y - f.h
  return { name = f.name, x = d.x, y = y, w = f.w, h = f.h, direction = "north" }
end

local function layout(a, pairs)
  local entities = {}
  local top = math.ceil(pairs / 2)
  local dw, dh = a.drill.w, a.drill.h
  for i = 1, pairs do
    local south = i > top
    local col = south and i - top - 1 or i - 1
    local d = { name = a.drill.name, x = col * dw, y = south and dh or 0, w = dw, h = dh,
      direction = south and "south" or "north" }
    entities[#entities + 1] = d
    entities[#entities + 1] = receiver_at(a, d, south)
  end
  return entities
end

local function facing(a, pairs)
  local entities = {}
  local dw, dh = a.drill.w, a.drill.h
  for i = 1, pairs do
    local x = (i - 1) * dw
    entities[#entities + 1] = { name = a.drill.name, x = x, y = 0, w = dw, h = dh, direction = "south" }
    entities[#entities + 1] = { name = a.drill.name, x = x, y = dh, w = dw, h = dh, direction = "north" }
  end
  return entities
end

function M.generate(a)
  if not valid_target(a.target) then return nil, { code = "bad_target" } end
  local chest, self = CHEST[a.resource], SELF[a.resource]
  if not (chest or self or M.SMELT[a.resource]) then return nil, { code = "unsupported_resource" } end
  local missing = not (a.mining_time and a.drill and a.drill.out)
  if self then
    missing = missing or not (a.drill.energy and a.fuel)
  elseif chest then
    missing = missing or not a.chest
  else
    missing = missing or not (a.furnace and a.smelt)
  end
  if missing then return nil, { code = "early_no_prototype" } end
  local per_pair = rates(a)
  local pairs = math.ceil(a.target / per_pair)
  if pairs > M.MAX_PAIRS then return nil, { code = "early_too_many", max = M.MAX_PAIRS } end
  if self then
    return {
      pairs = pairs, per_pair = per_pair, full_min = fill_minutes(a.drill.fuel_slots, a.stack, per_pair / 2),
      drills = { name = a.drill.name, count = 2 * pairs },
      entities = facing(a, pairs),
    }
  end
  local receiver, slots = a.furnace and a.furnace.name, a.furnace and a.furnace.slots
  if chest then receiver, slots = a.chest.name, a.chest.slots end
  local receiver_energy = chest and 0 or a.furnace.energy
  local fuel_per_min
  if a.drill.energy and receiver_energy and a.fuel then
    fuel_per_min = pairs * (a.drill.energy + receiver_energy) * 60 / a.fuel
  end
  return {
    pairs = pairs, per_pair = per_pair, fuel_per_min = fuel_per_min,
    full_min = fill_minutes(slots, a.stack, per_pair),
    drills = { name = a.drill.name, count = pairs },
    receivers = { name = receiver, count = pairs },
    entities = layout(a, pairs),
  }
end

local function tenth(x)
  return math.floor(x * 10 + 0.5) / 10
end

local function view_self(r, have)
  local drill = { "entity-name." .. r.drills.name }
  local lines = { "", { "afl-early.result-self", r.drills.count, drill, r.per_pair } }
  if r.full_min then
    lines[#lines + 1] = "\n"
    lines[#lines + 1] = { "afl-early.full-self", drill, tenth(r.full_min) }
  end
  if have then
    local key = have.drills < r.drills.count and "afl-early.short-self" or "afl-early.have-self"
    lines[#lines + 1] = "\n"
    lines[#lines + 1] = { key, drill, have.drills, r.drills.count }
  end
  if #lines == 2 then return lines[2] end
  return lines
end

function M.view(r, have)
  if not r.receivers then return view_self(r, have) end
  local drill, receiver = { "entity-name." .. r.drills.name }, { "entity-name." .. r.receivers.name }
  local lines = { "", { "afl-early.result", r.drills.count, drill, receiver, r.receivers.count, r.per_pair } }
  if r.full_min then
    lines[#lines + 1] = "\n"
    lines[#lines + 1] = { "afl-early.full", receiver, tenth(r.full_min) }
  end
  if r.fuel_per_min then
    lines[#lines + 1] = "\n"
    lines[#lines + 1] = { "afl-early.fuel", math.floor(r.fuel_per_min * 100 + 0.5) / 100 }
  end
  if have then
    local short = have.drills < r.drills.count or have.receivers < r.receivers.count
    lines[#lines + 1] = "\n"
    lines[#lines + 1] = {
      short and "afl-early.short" or "afl-early.have",
      drill, have.drills, r.drills.count, receiver, have.receivers, r.receivers.count,
    }
  end
  if #lines == 2 then return lines[2] end
  return lines
end

function M.cursor_result(r)
  return { plan = { blocks = { { entities = r.entities } } }, kind = "early", where = "early_msg" }
end

return M
