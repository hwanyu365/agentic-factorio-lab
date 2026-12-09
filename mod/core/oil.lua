local bus = require("core.bus")

local M = {}

M.TARGET = "chemical-science-pack"
M.BASIC = "basic-oil-processing"
M.ADVANCED = "advanced-oil-processing"
M.HEAVY_CRACK = "heavy-oil-cracking"
M.LIGHT_CRACK = "light-oil-cracking"
local HEAVY, LIGHT, GAS, WATER, CRUDE = "heavy-oil", "light-oil", "petroleum-gas", "water", "crude-oil"

function M.inputs(target, protos)
  return {
    target = target, recipe = protos.recipe, machine = protos.machine, belt = protos.belt, miner = protos.miner,
    fuel = protos.fuel,
  }
end

local function amount(list, name)
  for _, e in ipairs(list) do
    if e.name == name then return e.amount end
  end
  return 0
end

local function enabled(r)
  return r ~= nil and r.enabled
end

local function runs_per_machine(recipe, machine)
  return 60 * machine.speed / recipe.energy
end

local function bonus(machine)
  return 1 + (machine and machine.base_productivity or 0)
end

local function up(v)
  return math.max(1, math.ceil(v - 1e-9))
end

-- 분해 레시피 하나의 결과/원료 비율이다. 꺼져 있으면 0 → 하한 식에서 그 분해 항이 빠진다.
local function ratio(a, r, from, to)
  if not enabled(r) then return 0 end
  return amount(r.results, to) * bonus(a.machine(r)) / amount(r.ingredients, from)
end

local function runs(a, use, refinery, H, L, P)
  local p = bonus(refinery)
  if use.name ~= M.ADVANCED then return P / (amount(use.results, GAS) * p), 0, 0 end
  local h, l, g = amount(use.results, HEAVY) * p, amount(use.results, LIGHT) * p, amount(use.results, GAS) * p
  local rh = ratio(a, a.recipe(M.HEAVY_CRACK), HEAVY, LIGHT)
  local rl = ratio(a, a.recipe(M.LIGHT_CRACK), LIGHT, GAS)
  local light_need, light_per = L + rh * H, l + rh * h
  local x = math.max(H / h, light_need / light_per, (P + rl * light_need) / (g + rl * light_per))
  local light_in = rl > 0 and math.max(0, P - g * x) / rl or 0
  local heavy_in = rh > 0 and math.max(0, L + light_in - l * x) / rh or 0
  return x, heavy_in, light_in
end

function M.plan(a)
  local r, err = bus.plan({ target = a.target, targets = { M.TARGET }, recipe = a.recipe, machine = a.machine,
    belt = a.belt, miner = a.miner, fuel = a.fuel })
  if not r then return nil, err end
  local demand, raw = { [HEAVY] = 0, [LIGHT] = 0, [GAS] = 0, [WATER] = 0 }, {}
  for _, e in ipairs(r.raw) do
    if e.kind == "fluid" and demand[e.item] then demand[e.item] = e.rate else raw[#raw + 1] = e end
  end
  local basic, advanced = a.recipe(M.BASIC), a.recipe(M.ADVANCED)
  local use = enabled(advanced) and advanced or enabled(basic) and basic
  if not use then return nil, { code = "locked", tech = basic and basic.tech } end
  if use ~= advanced and demand[HEAVY] + demand[LIGHT] > 0 then
    return nil, { code = "locked", tech = advanced and advanced.tech }
  end
  local refinery = a.machine(use)
  if not (refinery and refinery.speed > 0) then return nil, { code = "bus_no_machine" } end
  local x, heavy_in, light_in = runs(a, use, refinery, demand[HEAVY], demand[LIGHT], demand[GAS])
  local water = demand[WATER] + x * amount(use.ingredients, WATER)
  local cracking = {}
  for _, c in ipairs({ { M.HEAVY_CRACK, HEAVY, heavy_in }, { M.LIGHT_CRACK, LIGHT, light_in } }) do
    if c[3] > 1e-9 then
      local recipe = a.recipe(c[1])
      local m = a.machine(recipe)
      if not (m and m.speed > 0) then return nil, { code = "bus_no_machine" } end
      local n = c[3] / amount(recipe.ingredients, c[2])
      water = water + n * amount(recipe.ingredients, WATER)
      cracking[#cracking + 1] = {
        recipe = c[1], input = c[3], machines = up(n / runs_per_machine(recipe, m)), machine = m.name,
      }
    end
  end
  local crude = x * amount(use.ingredients, CRUDE)
  raw[#raw + 1] = { item = CRUDE, rate = crude, kind = "fluid" }
  if water > 0 then raw[#raw + 1] = { item = WATER, rate = water, kind = "fluid" } end
  r.raw = bus.sorted(raw)
  r.oil = {
    recipe = use.name, runs = x, refineries = up(x / runs_per_machine(use, refinery)), machine = refinery.name,
    crude = crude, yield = crude / 6, cracking = cracking,
  }
  return r
end

function M.view(r)
  local v = bus.view(r)
  local parts = { { "afl-oil.machine-item", "[recipe=" .. r.oil.recipe .. "]", "[item=" .. r.oil.machine .. "]",
    r.oil.refineries } }
  for _, c in ipairs(r.oil.cracking) do
    parts[#parts + 1] = {
      "afl-oil.machine-item", "[recipe=" .. c.recipe .. "]", "[item=" .. c.machine .. "]", c.machines,
    }
  end
  v[#v + 1] = "\n"
  v[#v + 1] = { "afl-oil.oil", bus.join(parts, 3), bus.round(r.oil.crude), bus.round(r.oil.yield) }
  return v
end

return M
