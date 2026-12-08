local F = {}

function F.gear()
  return {
    name = "iron-gear-wheel",
    energy = 0.5,
    ingredients = { { type = "item", name = "iron-plate", amount = 2 } },
    results = { { type = "item", name = "iron-gear-wheel", amount = 1 } },
  }
end

function F.am2()
  return { name = "assembling-machine-2", w = 3, speed = 0.75, base_productivity = 0 }
end

function F.production(overrides)
  local input = {
    pitch = 100,
    cars = 5,
    car_gap = 7,
    kind = "production",
    planet = "nauvis",
    recipe = F.gear(),
    target = 60,
    research_prod = 0,
    enabled = setmetatable({}, { __index = function() return true end }),
    unlocked_by = {},
    machine = F.am2(),
    belt = { name = "transport-belt", speed = 0.03125 },
    splitter = "splitter",
    inserter = "inserter",
    pole = { name = "small-electric-pole", supply = 2.5, wire = 7.5 },
    rail = "straight-rail",
    stop = "train-stop",
    signal = "rail-signal",
    curved_a = "curved-rail-a",
    curved_b = "curved-rail-b",
    half_diagonal = "half-diagonal-rail",
    rod = { name = "lightning-rod", range = 15 },
  }
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

function F.plastic()
  return {
    name = "plastic-bar",
    energy = 1,
    ingredients = {
      { type = "item", name = "coal", amount = 1 }, { type = "fluid", name = "petroleum-gas", amount = 20 },
    },
    results = { { type = "item", name = "plastic-bar", amount = 2 } },
  }
end

function F.solid_fuel()
  return {
    name = "solid-fuel-from-petroleum-gas",
    energy = 2,
    ingredients = { { type = "fluid", name = "petroleum-gas", amount = 20 } },
    results = { { type = "item", name = "solid-fuel", amount = 1 } },
  }
end

function F.lubricant()
  return {
    name = "lubricant",
    energy = 1,
    ingredients = { { type = "fluid", name = "heavy-oil", amount = 10 } },
    results = { { type = "fluid", name = "lubricant", amount = 10 } },
  }
end

function F.sulfur()
  return {
    name = "sulfur",
    energy = 1,
    ingredients = {
      { type = "fluid", name = "water", amount = 30 },
      { type = "fluid", name = "petroleum-gas", amount = 30 },
    },
    results = { { type = "item", name = "sulfur", amount = 2 } },
  }
end

function F.cracking()
  return {
    name = "heavy-oil-cracking",
    energy = 2,
    ingredients = {
      { type = "fluid", name = "water", amount = 30 },
      { type = "fluid", name = "heavy-oil", amount = 40 },
    },
    results = { { type = "fluid", name = "light-oil", amount = 30 } },
  }
end

function F.light_cracking()
  return {
    name = "light-oil-cracking",
    energy = 2,
    ingredients = {
      { type = "fluid", name = "water", amount = 30 },
      { type = "fluid", name = "light-oil", amount = 30 },
    },
    results = { { type = "fluid", name = "petroleum-gas", amount = 20 } },
  }
end

function F.advanced_oil()
  return {
    name = "advanced-oil-processing",
    energy = 5,
    ingredients = {
      { type = "fluid", name = "water", amount = 50 },
      { type = "fluid", name = "crude-oil", amount = 100 },
    },
    results = {
      { type = "fluid", name = "heavy-oil", amount = 25 },
      { type = "fluid", name = "light-oil", amount = 45 },
      { type = "fluid", name = "petroleum-gas", amount = 55 },
    },
  }
end

function F.basic_oil()
  return {
    name = "basic-oil-processing",
    energy = 5,
    ingredients = { { type = "fluid", name = "crude-oil", amount = 100, box = 2 } },
    results = { { type = "fluid", name = "petroleum-gas", amount = 45, box = 3 } },
  }
end

function F.refinery()
  return {
    name = "oil-refinery", w = 5, speed = 1, base_productivity = 0,
    fluid_inputs = { { x = -1, y = 2, dir = 8 }, { x = 1, y = 2, dir = 8 } },
    fluid_outputs = { { x = -2, y = -2, dir = 0 }, { x = 0, y = -2, dir = 0 }, { x = 2, y = -2, dir = 0 } },
  }
end

function F.coal_liquefaction()
  return {
    name = "simple-coal-liquefaction", energy = 5,
    ingredients = {
      { type = "item", name = "coal", amount = 10 }, { type = "item", name = "calcite", amount = 2 },
      { type = "fluid", name = "sulfuric-acid", amount = 25 },
    },
    results = { { type = "fluid", name = "heavy-oil", amount = 50, box = 1 } },
  }
end

function F.explosives()
  return {
    name = "explosives",
    energy = 2.5,
    ingredients = {
      { type = "item", name = "coal", amount = 1 },
      { type = "item", name = "sulfur", amount = 1 },
      { type = "fluid", name = "water", amount = 10 },
    },
    results = { { type = "item", name = "explosives", amount = 2 } },
  }
end

function F.sulfuric_acid()
  return {
    name = "sulfuric-acid",
    energy = 1,
    ingredients = {
      { type = "item", name = "sulfur", amount = 5 },
      { type = "item", name = "iron-plate", amount = 1 },
      { type = "fluid", name = "water", amount = 100 },
    },
    results = { { type = "fluid", name = "sulfuric-acid", amount = 50 } },
  }
end

function F.casting_iron()
  return {
    name = "casting-iron",
    energy = 3.2,
    ingredients = { { type = "fluid", name = "molten-iron", amount = 20 } },
    results = { { type = "item", name = "iron-plate", amount = 2 } },
  }
end

function F.iron_ore_melting()
  return {
    name = "iron-ore-melting",
    energy = 32,
    ingredients = {
      { type = "item", name = "iron-ore", amount = 50 }, { type = "item", name = "calcite", amount = 1 },
    },
    results = { { type = "fluid", name = "molten-iron", amount = 500 } },
  }
end

function F.tungsten_plate()
  return {
    name = "tungsten-plate",
    energy = 10,
    ingredients = {
      { type = "item", name = "tungsten-ore", amount = 4 }, { type = "fluid", name = "molten-iron", amount = 10 },
    },
    results = { { type = "item", name = "tungsten-plate", amount = 1 } },
  }
end

function F.concrete()
  return {
    name = "concrete-from-molten-iron",
    energy = 10,
    ingredients = {
      { type = "fluid", name = "molten-iron", amount = 20 }, { type = "fluid", name = "water", amount = 100 },
      { type = "item", name = "stone-brick", amount = 5 },
    },
    results = { { type = "item", name = "concrete", amount = 10 } },
  }
end

function F.metallurgic()
  return {
    name = "metallurgic-science-pack",
    energy = 10,
    ingredients = {
      { type = "item", name = "tungsten-carbide", amount = 3 }, { type = "item", name = "tungsten-plate", amount = 2 },
      { type = "fluid", name = "molten-copper", amount = 200 },
    },
    results = { { type = "item", name = "metallurgic-science-pack", amount = 1 } },
  }
end

function F.rocket_fuel()
  return {
    name = "rocket-fuel",
    energy = 15,
    ingredients = {
      { type = "item", name = "solid-fuel", amount = 10 }, { type = "fluid", name = "light-oil", amount = 10 },
    },
    results = { { type = "item", name = "rocket-fuel", amount = 1 } },
  }
end

function F.electric_engine()
  return {
    name = "electric-engine-unit",
    energy = 10,
    ingredients = {
      { type = "item", name = "engine-unit", amount = 1 }, { type = "fluid", name = "lubricant", amount = 15 },
      { type = "item", name = "electronic-circuit", amount = 2 },
    },
    results = { { type = "item", name = "electric-engine-unit", amount = 1 } },
  }
end

function F.am3()
  return {
    name = "assembling-machine-3", w = 3, speed = 1.25, base_productivity = 0,
    fluid_inputs = { { x = 0, y = -1, dir = 0 } },
    fluid_outputs = { { x = 0, y = 1, dir = 8 } },
  }
end

function F.foundry()
  return {
    name = "foundry", w = 5, speed = 4, base_productivity = 0.5,
    fluid_inputs = { { x = -1, y = 2, dir = 8 }, { x = 1, y = 2, dir = 8 } },
    fluid_outputs = { { x = -1, y = -2, dir = 0 }, { x = 1, y = -2, dir = 0 } },
  }
end

function F.chem()
  return {
    name = "chemical-plant", w = 3, speed = 1, base_productivity = 0,
    fluid_inputs = { { x = -1, y = -1, dir = 0 }, { x = 1, y = -1, dir = 0 } },
    fluid_outputs = { { x = -1, y = 1, dir = 8 }, { x = 1, y = 1, dir = 8 } },
  }
end

function F.fluid(overrides)
  local input = F.production({
    recipe = F.plastic(),
    machine = F.chem(),
    target = 2000,
    underground = { name = "underground-belt", max = 5 },
    pump = { name = "pump", speed = 1200 },
    pipe = "pipe",
    pipe_to_ground = { name = "pipe-to-ground", max = 10 },
  })
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

function F.oil(overrides)
  local input = F.fluid({
    recipe = F.advanced_oil(),
    machine = F.refinery(),
    target = 100000,
    cracking = {
      { recipe = F.light_cracking(), machine = F.chem() },
      { recipe = F.cracking(), machine = F.chem() },
    },
  })
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

function F.chemical_science()
  return {
    name = "chemical-science-pack",
    energy = 24,
    ingredients = {
      { type = "item", name = "engine-unit", amount = 2 },
      { type = "item", name = "advanced-circuit", amount = 3 },
      { type = "item", name = "sulfur", amount = 1 },
    },
    results = { { type = "item", name = "chemical-science-pack", amount = 2 } },
  }
end

function F.three(overrides)
  local input = F.production({
    recipe = F.chemical_science(),
    target = 2000,
    underground = { name = "underground-belt", max = 5 },
    long_inserter = { name = "long-handed-inserter", rotation = 0.02, hand = 1 },
  })
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

function F.flying_robot_frame()
  return {
    name = "flying-robot-frame",
    energy = 20,
    ingredients = {
      { type = "item", name = "electric-engine-unit", amount = 1 },
      { type = "item", name = "battery", amount = 2 },
      { type = "item", name = "electronic-circuit", amount = 3 },
      { type = "item", name = "steel-plate", amount = 1 },
    },
    results = { { type = "item", name = "flying-robot-frame", amount = 1 } },
  }
end

function F.four(overrides)
  local input = F.three({ recipe = F.flying_robot_frame(), pitch = 166, target = 600 })
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

function F.mining(overrides)
  local tiles = {}
  for x = 14, 75 do
    for y = 14, 40 do tiles[#tiles + 1] = { x = x, y = y } end
  end
  local input = F.production({
    kind = "mining",
    recipe = nil,
    machine = nil,
    target = 120,
    drill = { name = "electric-mining-drill", w = 3, speed = 0.5, radius = 2.49 },
    resource = { name = "iron-ore", mining_time = 1, tiles = tiles },
    mining_prod = 0,
  })
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

function F.wells(list)
  local tiles = {}
  for i, w in ipairs(list) do tiles[i] = { x = w[1], y = w[2], amount = w[3] or 300000 } end
  return tiles
end

function F.crude_mining(overrides)
  local input = F.mining({
    target = 100000,
    drill = { name = "pumpjack", w = 3, speed = 1, radius = 0.49 },
    resource = {
      name = "crude-oil", mining_time = 1, fluid = true, per_cycle = 10, infinite = true,
      normal = 300000, minimum = 60000,
      tiles = F.wells({ { 20, 20, 600000 }, { 40, 30 }, { 60, 50, 150000 }, { 30, 70, 30000 } }),
    },
    pump = { name = "pump", speed = 1200 },
    pipe = "pipe",
    pipe_to_ground = { name = "pipe-to-ground", max = 10 },
  })
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

function F.lake(x1, y1, x2, y2, fluid)
  local tiles = {}
  for x = x1, x2 do
    for y = y1, y2 do tiles[#tiles + 1] = { x = x, y = y, fluid = fluid or "water" } end
  end
  return tiles
end

function F.offshore(overrides, tiles)
  tiles = tiles or F.lake(40, 30, 60, 50)
  local blocked = {}
  for _, t in ipairs(tiles) do blocked[t.x .. "," .. t.y] = "water" end
  local input = F.mining({
    target = 100000,
    drill = { name = "offshore-pump", w = 1, speed = 1200 },
    resource = { name = "offshore-pump", offshore = true, fluid = true, mining_time = 1, per_cycle = 1, tiles = tiles },
    blocked_tiles = blocked,
    pump = { name = "pump", speed = 1200 },
    pipe = "pipe",
    pipe_to_ground = { name = "pipe-to-ground", max = 10 },
  })
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

function F.consumers()
  return {
    ["assembling-machine-2"] = true,
    ["assembling-machine-3"] = true,
    ["inserter"] = true,
    ["long-handed-inserter"] = true,
    ["electric-mining-drill"] = true,
    ["pumpjack"] = true,
    ["chemical-plant"] = true,
    ["oil-refinery"] = true,
    ["foundry"] = true,
    ["pump"] = true,
    ["beacon"] = true,
  }
end

F.SUBSTATION = { name = "substation", size = 2, supply = 9, wire = 18 }
F.MEDIUM_POLE = { name = "medium-electric-pole", size = 1, supply = 3.5, wire = 9 }

F.DAY = { ticks = 25200, dusk = 0.25, evening = 0.45, morning = 0.55, dawn = 0.75 }

function F.power(overrides)
  local input = F.production({
    kind = "power",
    target = 10,
    panel = { name = "solar-panel", w = 3, h = 3, power = 1000 },
    accumulator = { name = "accumulator", w = 2, h = 2, buffer = 5000000, input = 5000, output = 5000 },
    power_pole = F.SUBSTATION,
    solar = 1,
    day = F.DAY,
  })
  input.recipe, input.machine = nil, nil
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

function F.nuclear(overrides)
  local input = F.production({
    kind = "nuclear",
    target = 100,
    reactor = { name = "nuclear-reactor", w = 5, h = 5, power = 40e6, bonus = 1 },
    exchanger = {
      name = "heat-exchanger", w = 3, h = 2, power = 10e6, steam = 10e6 / (485 * 200), water = 10e6 / (485 * 2000),
    },
    turbine = { name = "steam-turbine", w = 3, h = 5, steam = 60, power = 60 * 485 * 200 },
    heat_pipe = "heat-pipe",
    fuel = { name = "uranium-fuel-cell", burnt = "depleted-uranium-fuel-cell", value = 8e9 },
    pump = { name = "pump", speed = 1200 },
    pipe = "pipe",
  })
  input.recipe, input.machine = nil, nil
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

function F.depot(overrides)
  local input = F.production({
    kind = "depot",
    target = 6,
    chest = "iron-chest",
    fuel_inserter = "burner-inserter",
  })
  input.recipe, input.machine = nil, nil
  for k, v in pairs(overrides or {}) do input[k] = v end
  return input
end

return F
