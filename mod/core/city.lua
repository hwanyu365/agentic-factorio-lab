local bus = require("core.bus")
local block = require("core.block")
local cursor = require("core.cursor")
local blocks = require("core.blocks")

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

function M.placed(map, force)
  local out = {}
  for _, column in pairs(map or {}) do
    for _, e in pairs(column) do
      local recipe = e.kind == "production" and e.force == force and e.request and e.request.recipe
      if recipe then
        local counts = e.recipe_machines
          or blocks.recipe_machines(e.entities or {}, e.level and e.level.machine, recipe)
        for r, n in pairs(counts) do out[r] = (out[r] or 0) + n end
      end
    end
  end
  return out
end

function M.view(r, resource, trains, refinery, placed)
  local rows, raw = {}, {}
  for _, e in ipairs(r.rows) do
    rows[#rows + 1] = {
      kind = e.kind, item = e.item, rate = bus.round(e.rate), machine = e.machine, machines = e.machines,
      action = { kind = "production", name = e.item, target = up(e.rate) },
      trains = trains and trains(e.item, e.kind, e.rate),
      placed = placed and (placed[e.item] or 0),
    }
  end
  local entries, index = {}, {}
  local function entry(item, kind, rate)
    local x = { item = item, kind = kind, rate = rate, mine = resource(item) }
    if not x.mine and kind == "fluid" and refinery then x.refinery = refinery(item) end
    entries[#entries + 1] = x
    index[item] = x
    return x
  end
  for _, e in ipairs(r.raw) do entry(e.item, e.kind, e.rate) end
  for i = 1, #entries do
    local feed = entries[i].refinery and entries[i].refinery.feed or {}
    local names = {}
    for name in pairs(feed) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
      local x = index[name] or entry(name, "fluid", 0)
      x.rate = x.rate + entries[i].rate * feed[name]
    end
  end
  for _, x in ipairs(entries) do
    local line = {
      kind = x.kind, item = x.item, rate = bus.round(x.rate), trains = trains and trains(x.item, x.kind, x.rate),
    }
    if x.mine then
      line.action = { kind = "mining", name = x.mine, target = up(x.rate) }
    elseif x.refinery then
      line.action = { kind = "production", name = x.refinery.recipe, target = up(x.rate), product = x.refinery.product }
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
    if chain and (chain.z == fluid or chain.x == fluid)
      and chain.x_crack.enabled ~= false and chain.y_crack.enabled ~= false then
      return t.name, chain, chain.x == fluid and fluid or nil
    end
  end
  return nil
end

M.HEAD = { "city-head-item", "city-head-rate", "city-head-machine", "city-head-trains" }

-- 보기는 다음 틱 대기에 그대로 저장된다 (D#171) → 머리·구분 줄은 보기에 넣지 않고 그릴 때 붙인다.
function M.lines(view)
  if not view then return {} end
  local out = { { head = true } }
  for _, line in ipairs(view.rows) do out[#out + 1] = { line = line } end
  if #view.raw > 0 then out[#out + 1] = { section = "raw" } end
  for _, line in ipairs(view.raw) do out[#out + 1] = { line = line } end
  return out
end

-- 표 그리기는 계획·보기와 같은 틱에 두면 NFR#17 을 넘는다 → 다음 틱으로 넘기고, 실패한 [계산] 은 앞 대기를 지운다 (D#171).
function M.defer_show(pending, index, tick, view)
  if view then
    cursor.defer(pending, index, tick, view)
  else
    pending[index] = nil
  end
end

return M
