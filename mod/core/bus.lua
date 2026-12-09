local M = {}

M.TARGETS = { "automation-science-pack", "logistic-science-pack" }
M.MAX_DEPTH = 20

function M.inputs(target, protos)
  return {
    target = target, recipe = protos.recipe, machine = protos.machine, belt = protos.belt, miner = protos.miner,
    fuel = protos.fuel,
  }
end

local function positive(v)
  return type(v) == "number" and v > 0 and v < math.huge
end

local function up(v)
  return math.ceil(v - 1e-9)
end

local function smelting(recipe)
  for _, c in ipairs(recipe.categories or {}) do
    if c == "smelting" then return true end
  end
  return false
end

local function output(recipe, item)
  for _, r in ipairs(recipe.results) do
    if r.name == item and type(r.amount) == "number" and r.amount > 0 then return r.amount end
  end
end

local function sorted(list)
  table.sort(list, function(x, y)
    if x.rate ~= y.rate then return x.rate > y.rate end
    return x.item < y.item
  end)
  return list
end
M.sorted = sorted

-- 속도 → 기본 생산성 → 이름의 전순서다 → 범주별 최선 중 최선이 전체 최선과 같다 (D#138).
function M.better(m, chosen)
  return not chosen or m.speed > chosen.speed
    or (m.speed == chosen.speed and (m.base_productivity > chosen.base_productivity
    or (m.base_productivity == chosen.base_productivity and m.name < chosen.name)))
end

function M.tree(a)
  local made, raw, order = {}, {}, {}
  local function visit(item, kind, rate, depth)
    local recipe = (kind == "item" or a.fluids) and a.recipe(item)
    local amount = recipe and output(recipe, item)
    if not amount then
      if not raw[item] then
        raw[item] = { item = item, rate = 0, kind = kind }
        order[#order + 1] = raw[item]
      end
      raw[item].rate = raw[item].rate + rate
      return nil
    end
    if depth > M.MAX_DEPTH then return { code = "bus_cycle" } end
    if not recipe.enabled then return { code = "locked", tech = recipe.tech } end
    local machine = a.machine(recipe)
    if not (machine and positive(machine.speed)) then return { code = "bus_no_machine" } end
    local entry = made[item]
    if not entry then
      entry = { item = item, kind = kind, rate = 0, recipe = recipe, machine = machine, amount = amount }
      made[item] = entry
    end
    entry.rate = entry.rate + rate
    local crafts = rate / (amount * (1 + (machine.base_productivity or 0)))
    for _, i in ipairs(recipe.ingredients) do
      local err = visit(i.name, i.type, crafts * i.amount, depth + 1)
      if err then return err end
    end
    return nil
  end
  for _, t in ipairs(a.targets or M.TARGETS) do
    local err = visit(t, "item", a.target, 1)
    if err then return nil, err end
  end
  return made, sorted(order)
end

function M.machines(e)
  local per = 60 * e.machine.speed / e.recipe.energy * e.amount * (1 + (e.machine.base_productivity or 0))
  return math.max(1, up(e.rate / per))
end

function M.plan(a)
  if not positive(a.target) then return nil, { code = "bad_target" } end
  if not (a.belt and positive(a.belt.speed)) then return nil, { code = "bus_no_machine" } end
  local made, raw = M.tree(a)
  if not made then return nil, raw end
  local belt = a.belt.speed * 480 * 60
  local out = { bus = {}, lines = {}, raw = raw }
  local watts = 0
  for item, e in pairs(made) do
    local row = { item = item, rate = e.rate, machines = M.machines(e), machine = e.machine.name }
    watts = watts + row.machines * (e.machine.burner or 0)
    if smelting(e.recipe) then
      row.belts = up(e.rate / belt)
      out.bus[#out.bus + 1] = row
    else
      out.lines[#out.lines + 1] = row
    end
  end
  for _, e in ipairs(raw) do
    local m = e.kind == "item" and a.miner and a.miner(e.item)
    if m then
      e.drill = m.name
      e.drills = math.max(1, up(e.rate / (60 * m.speed / m.mining_time)))
      watts = watts + e.drills * (m.burner or 0)
    end
  end
  if watts > 0 and a.fuel then out.fuel_per_min = watts * 60 / a.fuel end
  sorted(out.bus)
  sorted(out.lines)
  return out
end

function M.round(v)
  return math.floor(v * 10 + 0.5) / 10
end

local function icon(kind, name)
  return "[" .. kind .. "=" .. name .. "]"
end

-- 로컬라이즈 문자열 하나는 매개변수 20개까지다 → 넘으면 앞부분을 한 겹 감싼다.
function M.join(parts, per_line)
  local out = { "" }
  for i, p in ipairs(parts) do
    if i > 1 then out[#out + 1] = per_line and (i - 1) % per_line == 0 and ",\n" or ", " end
    out[#out + 1] = p
    if #out >= 19 then out = { "", out } end
  end
  return out
end

function M.view(r)
  local bus, lines, raw = {}, {}, {}
  for _, e in ipairs(r.bus) do
    bus[#bus + 1] = {
      "afl-bus.bus-item", icon("item", e.item), M.round(e.rate), e.belts, icon("item", e.machine), e.machines,
    }
  end
  for _, e in ipairs(r.lines) do
    lines[#lines + 1] = {
      "afl-bus.line-item", icon("item", e.item), M.round(e.rate), icon("item", e.machine), e.machines,
    }
  end
  for _, e in ipairs(r.raw) do
    if e.drill then
      raw[#raw + 1] = { "afl-bus.raw-drill", icon(e.kind, e.item), M.round(e.rate), icon("item", e.drill), e.drills }
    else
      raw[#raw + 1] = { "afl-bus.raw-item", icon(e.kind, e.item), M.round(e.rate) }
    end
  end
  local v = {
    "", { "afl-bus.bus", M.join(bus, 2) }, "\n", { "afl-bus.lines", M.join(lines, 3) }, "\n",
    { "afl-bus.raw", M.join(raw, 3) },
  }
  if r.fuel_per_min then
    v[#v + 1] = "\n"
    v[#v + 1] = { "afl-bus.fuel", M.round(r.fuel_per_min) }
  end
  return v
end

return M
