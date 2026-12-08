local bus = require("core.bus")
local block = require("core.block")

local M = {}

M.TARGETS = {
  "automation-science-pack", "logistic-science-pack", "chemical-science-pack", "production-science-pack",
  "utility-science-pack",
}

function M.inputs(target, protos)
  return { target = target, recipe = protos.recipe, machine = protos.machine }
end

local function positive(v)
  return type(v) == "number" and v > 0 and v < math.huge
end

local function up(v)
  return math.ceil(v - 1e-9)
end

function M.plan(a)
  if not positive(a.target) then return nil, { code = "bad_target" } end
  local made, raw = bus.tree({
    target = a.target, targets = M.TARGETS, recipe = a.recipe, machine = a.machine, fluids = true,
  })
  if not made then return nil, raw end
  local rows = {}
  for item, e in pairs(made) do
    rows[#rows + 1] = {
      item = item, kind = e.kind, rate = e.rate, machines = bus.machines(e), machine = e.machine.name,
    }
  end
  return { rows = bus.sorted(rows), raw = raw }
end

function M.view(r, resource, trains, refinery)
  local rows, raw = {}, {}
  for _, e in ipairs(r.rows) do
    rows[#rows + 1] = {
      kind = e.kind, item = e.item, rate = bus.round(e.rate), machine = e.machine, machines = e.machines,
      action = { kind = "production", name = e.item, target = up(e.rate) },
      trains = trains and trains(e.item, e.kind, e.rate),
    }
  end
  for _, e in ipairs(r.raw) do
    local line = {
      kind = e.kind, item = e.item, rate = bus.round(e.rate), trains = trains and trains(e.item, e.kind, e.rate),
    }
    if e.kind == "item" and resource(e.item) then
      line.action = { kind = "mining", name = e.item, target = up(e.rate) }
    elseif e.kind == "fluid" and refinery then
      local recipe = refinery(e.item)
      if recipe then line.action = { kind = "production", name = recipe, target = up(e.rate) } end
    end
    raw[#raw + 1] = line
  end
  return { rows = rows, raw = raw }
end

local function fluids_only(list, n)
  if #list ~= n then return false end
  for _, e in ipairs(list) do
    if e.type ~= "fluid" then return false end
  end
  return true
end

function M.refinery(fluid, candidates, cracking)
  local shaped = {}
  for _, t in ipairs(candidates) do
    if fluids_only(t.ingredients, 2) and fluids_only(t.results, 3) then shaped[#shaped + 1] = t end
  end
  table.sort(shaped, function(a, b) return a.name < b.name end)
  for _, t in ipairs(shaped) do
    local chain = block.refinery_chain(t, cracking(t))
    if chain and chain.z == fluid and chain.x_crack.enabled ~= false and chain.y_crack.enabled ~= false then
      return t.name
    end
  end
  return nil
end

return M
