local M = {}

local ROLE = { load = "적재", unload = "하역" }

M.WAIT = "대기"
M.FUEL = "연료"
M.LIMIT = 1

function M.name(role, item)
  return ROLE[role] .. " [item=" .. item .. "]"
end

function M.universal_schedule()
  return {
    records = { { station = M.WAIT } },
    interrupts = {
      { name = "empty_to_load", condition = "empty", target = ROLE.load },
      { name = "cargo_to_unload", condition = "has_cargo", target = ROLE.unload },
      { name = "fuel", condition = "low_fuel", target = M.FUEL },
    },
  }
end

function M.should_apply(enabled, current)
  return enabled and current.records == 0 and current.interrupts == 0
end

return M
