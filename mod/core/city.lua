local bus = require("core.bus")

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

return M
