local M = {}

M.CONST = { B = 10, C = 14, D = 6, S = 14, J = 12 }

-- 블록 목록은 필요한 블록 수만큼 항목을 만든다 → 상한이 없으면 큰 목표에서 생성이 끝나지 않는다 (D#111).
M.MAX_BLOCKS = 1000

function M.too_many_blocks(count)
  if count > M.MAX_BLOCKS then return { code = "too_many_blocks", needed = count, max = M.MAX_BLOCKS } end
  return nil
end

local function ceil2(n) return math.ceil(n / 2) * 2 end

function M.min_pitch(cars, car_gap)
  local c = M.CONST
  return ceil2(cars * car_gap + c.B + c.C + c.J + 2 * c.S)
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

function M.set(store, surface_index, cfg, blocks, busy)
  local ok, err = M.validate(cfg)
  if not ok then return nil, err end
  if busy then return nil, { code = "job_running" } end
  if store[surface_index] and blocks then
    for _, column in pairs(blocks) do
      if next(column) then return nil, { code = "blocks_exist" } end
    end
  end
  store[surface_index] = {
    origin = { x = cfg.origin.x, y = cfg.origin.y },
    pitch = cfg.pitch,
    cars = cfg.cars,
    car_gap = cfg.car_gap,
  }
  return true
end

function M.changed(old, new)
  return not old or old.origin.x ~= new.origin.x or old.origin.y ~= new.origin.y or old.pitch ~= new.pitch
end

function M.block_of(cfg, x, y)
  return math.floor((x - cfg.origin.x) / cfg.pitch), math.floor((y - cfg.origin.y) / cfg.pitch)
end

M.SHOWN = 16

local EPSILON = 1 / 256

function M.origin_from_area(area)
  return { x = math.floor(area.left_top.x / 2) * 2, y = math.floor(area.left_top.y / 2) * 2 }
end

function M.interior_origin(cfg, bx, by)
  local B = M.CONST.B
  return { x = cfg.origin.x + bx * cfg.pitch + B, y = cfg.origin.y + by * cfg.pitch + B }
end

-- 정거장 분기 선로·신호는 블록 위·아래·서쪽·동쪽 철도 띠에도 놓인다.
function M.block_area(cfg, bx, by)
  local o = M.interior_origin(cfg, bx, by)
  local B, L = M.CONST.B, cfg.pitch - M.CONST.B
  return { left_top = { x = o.x - B, y = o.y - B }, right_bottom = { x = o.x + L + B, y = o.y + L + B } }, o
end

function M.cover(boxes)
  local out
  for _, b in ipairs(boxes) do
    if not out then
      out = {
        left_top = { x = b.left_top.x, y = b.left_top.y },
        right_bottom = { x = b.right_bottom.x, y = b.right_bottom.y },
      }
    else
      out.left_top.x, out.left_top.y = math.min(out.left_top.x, b.left_top.x), math.min(out.left_top.y, b.left_top.y)
      out.right_bottom.x = math.max(out.right_bottom.x, b.right_bottom.x)
      out.right_bottom.y = math.max(out.right_bottom.y, b.right_bottom.y)
    end
  end
  return out
end

function M.chunks(area)
  local out = {}
  local x1, y1 = math.floor(area.left_top.x / 32), math.floor(area.left_top.y / 32)
  local x2, y2 = math.floor((area.right_bottom.x - EPSILON) / 32), math.floor((area.right_bottom.y - EPSILON) / 32)
  for y = y1, y2 do
    for x = x1, x2 do out[#out + 1] = { x = x, y = y } end
  end
  return out
end

function M.block_range(cfg, area)
  local x1, y1 = M.block_of(cfg, area.left_top.x, area.left_top.y)
  local x2, y2 = M.block_of(cfg, area.right_bottom.x - EPSILON, area.right_bottom.y - EPSILON)
  return x1, y1, x2, y2
end

function M.blocks_in_area(cfg, area)
  local x1, y1, x2, y2 = M.block_range(cfg, area)
  local out = {}
  for by = y1, y2 do
    for bx = x1, x2 do out[#out + 1] = { bx = bx, by = by } end
  end
  return out
end

function M.lines(cfg)
  local o, p, n = cfg.origin, cfg.pitch, M.SHOWN
  local lo, hi = -n * p, (n + 1) * p
  local out = {}
  for k = -n, n + 1 do
    out[#out + 1] = { from = { x = o.x + k * p, y = o.y + lo }, to = { x = o.x + k * p, y = o.y + hi } }
  end
  for k = -n, n + 1 do
    out[#out + 1] = { from = { x = o.x + lo, y = o.y + k * p }, to = { x = o.x + hi, y = o.y + k * p } }
  end
  return out
end

function M.state_of(total, built)
  if total == 0 then return "empty" end
  if built == 0 then return "planned" end
  if built < total then return "building" end
  return "done"
end

function M.block_state(entities, origin, is_built)
  local built = 0
  for _, e in ipairs(entities) do
    if is_built(e.name, { x = origin.x + e.x + e.w / 2, y = origin.y + e.y + e.h / 2 }) then built = built + 1 end
  end
  return M.state_of(#entities, built), built
end

return M
