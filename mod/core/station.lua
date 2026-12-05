local M = {}

local ROLE = { load = "적재", unload = "하역" }

M.WAIT = "대기"
M.FUEL = "연료"
M.LIMIT = 1

function M.name(role, item)
  if role == "load" then return ROLE.load end
  return ROLE[role] .. " [item=" .. item .. "]"
end

local ITEM_PARAMETER = { type = "virtual", name = "signal-item-parameter" }
local FUEL_PARAMETER = { type = "virtual", name = "signal-fuel-parameter" }
local UNLOAD_TARGET = ROLE.unload .. " [virtual-signal=signal-item-parameter]"
local WAIT_TICKS = 300
local LOW_FUEL = 5

local function not_full(station)
  return { type = "specific_destination_not_full", station = station, compare_type = "and" }
end

function M.schedule_data()
  return {
    records = { { station = M.WAIT, wait_conditions = { { type = "time", ticks = WAIT_TICKS } } } },
    interrupts = {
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
        name = "fuel",
        inside_interrupt = true,
        conditions = {
          {
            type = "fuel_item_count_any",
            condition = { first_signal = FUEL_PARAMETER, comparator = "<", constant = LOW_FUEL },
          },
        },
        targets = { { station = M.FUEL, wait_conditions = { { type = "fuel_full" } } } },
      },
    },
  }
end

function M.should_apply(enabled, current)
  return enabled and current.records == 0 and current.interrupts == 0
end

return M
