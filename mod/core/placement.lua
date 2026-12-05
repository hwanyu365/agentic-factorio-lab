local M = {}

local CHUNK = 32

function M.chunks_of(origin, pitch, bx, by)
  local x0, y0 = origin.x + bx * pitch, origin.y + by * pitch
  local out = {}
  for cy = math.floor(y0 / CHUNK), math.floor((y0 + pitch - 1) / CHUNK) do
    for cx = math.floor(x0 / CHUNK), math.floor((x0 + pitch - 1) / CHUNK) do
      out[#out + 1] = { x = cx, y = cy }
    end
  end
  return out
end

function M.targets(blocks, in_territory, confirmed)
  local targets, warnings = {}, {}
  for _, b in ipairs(blocks) do
    if in_territory(b) and not confirmed[b.bx .. "," .. b.by] then
      warnings[#warnings + 1] = b
    else
      targets[#targets + 1] = b
    end
  end
  return targets, warnings
end

return M
