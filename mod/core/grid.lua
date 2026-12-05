local M = {}

M.CONST = { B = 10, C = 14, D = 6, S = 8 }

local function ceil2(n) return math.ceil(n / 2) * 2 end

function M.min_pitch(cars, car_gap)
  local c = M.CONST
  return ceil2(cars * car_gap + 2 * c.S + 2 * c.C + c.B)
end

function M.validate(cfg)
  if cfg.origin.x % 2 ~= 0 or cfg.origin.y % 2 ~= 0 then
    return nil, { code = "invalid_origin", step = 2 }
  end
  local min = M.min_pitch(cfg.cars, cfg.car_gap)
  if cfg.pitch % 2 ~= 0 or cfg.pitch < min then
    return nil, { code = "invalid_pitch", min = min, step = 2 }
  end
  return true
end

function M.set(store, surface_index, cfg)
  local ok, err = M.validate(cfg)
  if not ok then return nil, err end
  store[surface_index] = {
    origin = { x = cfg.origin.x, y = cfg.origin.y },
    pitch = cfg.pitch,
    cars = cfg.cars,
    car_gap = cfg.car_gap,
  }
  return true
end

function M.block_of(cfg, x, y)
  return math.floor((x - cfg.origin.x) / cfg.pitch), math.floor((y - cfg.origin.y) / cfg.pitch)
end

function M.block_state(planned, is_built)
  if #planned == 0 then return "empty" end
  local built = 0
  for _, p in ipairs(planned) do
    if is_built(p.name, p.position) then built = built + 1 end
  end
  if built == 0 then return "planned" end
  if built < #planned then return "building" end
  return "done"
end

return M
