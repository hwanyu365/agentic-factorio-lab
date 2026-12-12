local names = require("core.names")

local M = {}

local PARAMS = {
  ["choose-purpose"] = {},
  ["no-grid"] = {},
  ["no-blocks"] = {},
  ["cursor-not-empty"] = {},
  ["no-cursor"] = {},
  blocks_exist = {},
  invalid_origin = {},
  no_origin = {},
  invalid_pitch = { "min" },
  job_running = {},
  nothing_to_clear = {},
  not_enough_blocks = { "needed", "candidates" },
  not_enough_clear_blocks = { "needed", "candidates", "skipped" },
  blocks_skipped = { "count" },
  blocks_ungenerated = { "count" },
  rails_ungenerated = {},
  block_occupied = {},
  block_not_registered = {},
  not_enough_capacity = { "target", "total", "skipped" },
  no_mining_capacity = { "skipped" },
  too_many_blocks = { "needed", "max" },
  no_cursor_for_mining = {},
  cursor_force_place = {},
  locked = { "tech" },
  unsupported_planet = { "planet" },
  blocked_tiles = { "tiles" },
  ["does_not_fit-fluid"] = {},
  ["does_not_fit-too_many_ingredients"] = {},
  ["does_not_fit-too_many_inputs"] = {},
  ["does_not_fit-too_many_results"] = {},
  ["does_not_fit-inputs_pitch"] = { "min" },
  ["does_not_fit-spoils"] = {},
  ["does_not_fit-machine_too_big"] = {},
  ["does_not_fit-no_resource"] = {},
  ["does_not_fit-no_panel"] = {},
  ["does_not_fit-no_sun"] = {},
  ["does_not_fit-no_unit"] = {},
  origin_set = { "x", "y" },
  preview_origin = { "x", "y" },
  preview_rails = { "count" },
  preview_place = { "candidates" },
  preview_place_needed = { "candidates", "needed" },
  preview_clear = { "count" },
  preview_too_many = { "count" },
  preview_no_grid = {},
  grid_saved = {},
  grid_saved_four = { "min" },
  rails_placed = { "count" },
  rails_skipped = { "count" },
  blocked = { "edge" },
  elevated_locked = { "edge" },
  landfill_locked = { "edge" },
  rails_landfill = { "count" },
  foundations_locked = { "edge" },
  support_gap = { "edge" },
  ramp_room = { "edge" },
  turn_blocked = { "node" },
  demolisher_territory = { "count" },
  overlap = { "count" },
  blocks_queued = { "count" },
  blueprint_dropped = { "count" },
  book_incomplete = { "filled", "pages" },
  ghosts_blocked = { "count" },
  blocks_cleared = { "count" },
  outpost_placed = { "covered", "total", "lowered" },
  outpost_no_ore = {},
  oilfield_placed = { "covered", "total", "pipes", "subs", "lowered" },
  waterfield_placed = { "covered", "pipes", "lowered" },
  outpost_no_room = {},
  waterfield_no_pump = {},
  trunk_placed = { "length" },
  trunk_no_unload = {},
  trunk_no_route = {},
  trunk_no_outpost = {},
  trunk_blocked = { "parts" },
  city_placed = { "cells", "skipped", "ports", "blocked" },
  city_placed_unwalled = { "cells", "skipped", "ports", "blocked" },
  city_station = { "stops", "blocked" },
  city_too_small = {},
  city_all_water = {},
  city_needs_elevated = {},
  city_no_grid = {},
  wall_placed = { "tiles", "maint", "arty", "placed", "failed" },
  wall_placed_no_arty = { "tiles", "maint", "placed", "failed" },
  wall_lines = { "lines", "failed" },
  wall_line_side = {},
  wall_line_inner = {},
  wall_trunk = { "failed", "length" },
  trunk_line_side = {},
  trunk_unload_full = {},
  wall_no_port = {},
  smelt_placed = { "cells", "placed", "failed", "none" },
  plate_unload_placed = { "item", "missing" },
  plate_unload_short = {},
  plate_unload_no_station = {},
  plate_load_placed = { "item", "failed", "length" },
  plate_load_placed2 = { "item", "item2", "failed", "length" },
  plate_load_no_smelt = {},
  plate_load_no_route = {},
  smelt_no_unload = {},
  solar_cbb_placed = { "cells", "skipped", "placed", "failed" },
  solar_city_placed = { "tiles", "placed", "failed" },
  solar_city_unlinked = { "tiles", "placed", "failed" },
  solar_cell_busy = {},
  solar_cell_done = {},
  solar_no_space = {},
  science_placed = { "cells", "modules", "labs", "short", "placed", "failed" },
  science_unpowered = { "cells", "modules", "labs", "short", "placed", "failed", "unpowered" },
  science_lacking = { "items" },
  science_fluid = { "fed", "lost", "pumps", "unpowered" },
  science_belt = { "fed", "lost", "items" },
  science_no_cell = {},
  science_no_target = {},
  city_no_cell = {},
  no_recipe = {},
  no_resource_selected = {},
  bad_target = {},
  bad_product = { "x", "z" },
  no_machine = {},
  unsupported_resource = {},
  early_too_many = { "max" },
  early_no_prototype = {},
  steam_too_many = { "max" },
  steam_no_prototype = {},
  bad_distance = {},
  bad_train_distance = {},
  robot_no_prototype = {},
  bus_no_machine = {},
  bus_cycle = {},
  calculated = { "machines", "per_machine", "capacity", "blocks" },
  two_stage = { "item", "machines" },
  byproduct = { "item", "rate" },
  byproduct_east = { "item", "rate" },
  ingredients = { "list" },
  ingredient_rate = { "item", "rate" },
  beacons = { "beacon", "count", "module", "modules" },
  power_calculated = { "capacity", "panels", "accumulators", "blocks" },
  nuclear_calculated = { "capacity", "reactors", "exchangers", "turbines", "water", "fuel", "blocks" },
  mining_calculated = { "per_machine" },
  depot_calculated = { "waits", "fuels", "blocks" },
  upgrade_available = { "count" },
  upgrade_ordered = { "marked", "ghosts", "failed" },
  no_upgrade = {},
  directive_ready = { "count" },
  directive_replaced = {},
  directive_received = {},
  directive_received_rejected = {},
  pin_invalid = {},
  research_queued = { "count" },
  research_queue_full = { "count" },
  research_trigger = { "tech" },
  research_already = {},
  power_linked = { "count" },
  power_link_failed = { "count", "linked" },
  power_link_locked = {},
}

M.KEYS = {}
for key in pairs(PARAMS) do M.KEYS[key] = true end

local function value(v, field)
  if field == "tech" and v then return names.tech(v) end
  if type(v) == "table" then return #v end
  if v == nil then return "-" end
  return v
end

function M.localise(n)
  if type(n) == "string" then n = { code = n } end
  local key = n.code
  if key == "does_not_fit" then key = key .. "-" .. tostring(n.reason) end
  local out = { "afl-notice." .. key }
  for _, field in ipairs(PARAMS[key] or {}) do out[#out + 1] = value(n[field], field) end
  return out
end

function M.fmt(v)
  if v > 0 and v < 0.05 then
    return string.format("%." .. (1 - math.floor(math.log(v, 10))) .. "f", v)
  end
  return string.format("%.1f", v)
end

function M.ingredients(list)
  if #list == 0 then return nil end
  local parts = { "" }
  for i, l in ipairs(list) do
    if i > 1 then parts[#parts + 1] = i % 2 == 1 and "\n" or "  " end
    parts[#parts + 1] = M.localise({ code = "ingredient_rate", item = l.icon, rate = M.fmt(l.rate) })
  end
  return { "afl-notice.ingredients", parts }
end

return M
