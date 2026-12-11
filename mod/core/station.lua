local M = {}

local ROLE = { load = "적재", unload = "하역", fluid_load = "유체 적재" }

M.WAIT = "대기"
M.FUEL = "연료"
M.LIMIT = 1

function M.name(role, item, kind)
  if role == "load" then return kind == "fluid" and ROLE.fluid_load or ROLE.load end
  return ROLE[role] .. " [" .. (kind or "item") .. "=" .. item .. "]"
end

local ITEM_PARAMETER = { type = "virtual", name = "signal-item-parameter" }
local FLUID_PARAMETER = { type = "virtual", name = "signal-fluid-parameter" }
local UNLOAD_TARGET = ROLE.unload .. " [virtual-signal=signal-item-parameter]"
local FLUID_TARGET = ROLE.unload .. " [virtual-signal=signal-fluid-parameter]"
local WAIT_TICKS = 300
local LOW_FUEL = 5
M.DEFAULT_FUEL = "coal"

local function not_full(station)
  return { type = "specific_destination_not_full", station = station, compare_type = "and" }
end

local function full_schedule(fuel)
  return {
    records = { { station = M.WAIT, wait_conditions = { { type = "time", ticks = WAIT_TICKS } } } },
    interrupts = {
      {
        name = "empty_fluid_to_load",
        conditions = { { type = "empty" }, not_full(ROLE.fluid_load) },
        targets = { { station = ROLE.fluid_load, wait_conditions = { { type = "full" } } } },
      },
      {
        name = "empty_to_load",
        conditions = { { type = "empty" }, not_full(ROLE.load) },
        targets = { { station = ROLE.load, wait_conditions = { { type = "full" } } } },
      },
      {
        name = "cargo_to_unload",
        conditions = {
          { type = "item_count", condition = { first_signal = ITEM_PARAMETER, comparator = ">", constant = 0 } },
          not_full(UNLOAD_TARGET),
        },
        targets = { { station = UNLOAD_TARGET, wait_conditions = { { type = "empty" } } } },
      },
      {
        name = "fluid_to_unload",
        conditions = {
          { type = "fluid_count", condition = { first_signal = FLUID_PARAMETER, comparator = ">", constant = 0 } },
          not_full(FLUID_TARGET),
        },
        targets = { { station = FLUID_TARGET, wait_conditions = { { type = "empty" } } } },
      },
      {
        name = "fuel",
        inside_interrupt = true,
        conditions = {
          {
            type = "fuel_item_count_any",
            condition = { first_signal = { type = "item", name = fuel }, comparator = "<", constant = LOW_FUEL },
          },
        },
        targets = {
          {
            station = M.FUEL,
            wait_conditions = {
              { type = "fuel_full" },
              { type = "inactivity", ticks = WAIT_TICKS, compare_type = "or" },
            },
          },
        },
      },
    },
  }
end

-- 품목 적재 정거장은 인서터로 채운다 → 유체 열차가 가면 가득 차지 않아 그 정거장을 막는다.
function M.schedule_kind(cargo_wagons, fluid_wagons)
  if cargo_wagons == 0 and fluid_wagons > 0 then return "fluid" end
  return nil
end

local KEEP = {
  fluid = { empty_fluid_to_load = true, fluid_to_unload = true, fuel = true },
  item = { empty_to_load = true, cargo_to_unload = true, fluid_to_unload = true, fuel = true },
}

function M.schedule_data(kind, fuel)
  local data = full_schedule(fuel or M.DEFAULT_FUEL)
  local keep = KEEP[kind or "item"]
  local kept = {}
  for _, i in ipairs(data.interrupts) do
    if keep[i.name] then kept[#kept + 1] = i end
  end
  data.interrupts = kept
  return data
end

local function names_of(kind)
  local out = {}
  for _, i in ipairs(M.schedule_data(kind).interrupts) do out[#out + 1] = i.name end
  return out
end

local function same(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do
    if a[i] ~= b[i] then return false end
  end
  return true
end

-- 화차를 하나씩 붙이면 붙일 때마다 새 열차가 되고 앞 일정이 남는다 → 범용 일정 그대로인 열차만 새 구성에 맞게 바꾼다.
function M.schedule_action(enabled, current, kind)
  if not enabled then return nil end
  if M.should_apply(enabled, current) then return "apply" end
  if same(current.names, names_of(kind)) then return nil end
  if M.universal(current) then return "replace" end
  return nil
end

function M.universal(current)
  if current.records ~= 1 then return false end
  return same(current.names, names_of(nil)) or same(current.names, names_of("fluid"))
end

function M.has_unload(enabled, names, unload)
  if not enabled then return true end
  return names[unload] == true
end

-- 닫은 뒤 플레이어가 바꾼 열차 제한은 플레이어 값이다 → 하역 정거장이 생겨도 닫음 표시만 지운다.
function M.load_limit(has_unload, closed, limit, circuit)
  if circuit then return nil, closed end
  if not has_unload then
    if not closed and limit > 0 then return 0, true end
    return nil, closed
  end
  if closed and limit == 0 then return M.LIMIT, false end
  return nil, false
end

function M.refuel(ents, fuel, count)
  local n = 0
  for _, e in ipairs(ents) do
    if e.name == "locomotive" then
      local hit = false
      for _, req in ipairs(e.items or {}) do
        local slots = req.items and req.items.in_inventory or {}
        if slots[1] and slots[1].inventory == 1 then
          req.id.name = fuel
          for _, s in ipairs(slots) do s.count = count end
          hit = true
        end
      end
      if hit then n = n + 1 end
    end
  end
  return n
end

function M.take_new_trains(queue)
  local out, seen = {}, {}
  for i, id in ipairs(queue or {}) do
    if not seen[id] then
      seen[id] = true
      out[#out + 1] = id
    end
    queue[i] = nil
  end
  return out
end

function M.should_apply(enabled, current)
  return enabled and current.records == 0 and current.interrupts == 0
end

return M
