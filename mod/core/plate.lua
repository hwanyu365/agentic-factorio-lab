local M = {}

M.ORDER = {
  "iron-plate", "copper-plate", "steel-plate", "stone-brick", "plastic-bar", "sulfur", "sulfuric-acid", "lubricant",
}
local FLUIDS = { ["sulfuric-acid"] = true, lubricant = true }

function M.missing(absent, poles)
  local n = 0
  for _, a in ipairs(absent) do
    local kept = false
    for _, p in ipairs(poles) do
      if math.abs(p.x - a.x) < a.h + p.h and math.abs(p.y - a.y) < a.h + p.h then kept = true break end
    end
    if not kept then n = n + 1 end
  end
  return n
end

function M.icon(name)
  return (FLUIDS[name] and "[fluid=" or "[item=") .. name .. "]"
end

M.SMELTED = {
  smelt_iron_cbb = "iron-plate", smelt_copper_cbb = "copper-plate",
  smelt_steel_cbb = "steel-plate", smelt_stone_cbb = "stone-brick",
}

function M.product(smelt_key)
  return M.SMELTED[smelt_key]
end

function M.placed(items, failed, length)
  if items[1] == items[2] then
    return { code = "plate_load_placed", item = items[1], failed = failed, length = length }
  end
  return { code = "plate_load_placed2", item = items[1], item2 = items[2], failed = failed, length = length }
end

local REFINED = { refine_oil_cbb = { "plastic-bar", "sulfur" } }

function M.products(key)
  local p = M.SMELTED[key]
  if p then return { p, p } end
  local r = REFINED[key]
  return r and { r[1], r[2] }
end

function M.taken(cells, key)
  local out = {}
  for _, c in ipairs(cells) do
    if c.key == key and c.plate then out[c.plate] = true end
  end
  return out
end

function M.next(taken)
  for _, p in ipairs(M.ORDER) do
    if not taken[p] then return p end
  end
  return M.ORDER[1]
end

local function rotate(x, y, dir)
  if dir == 4 then return -y, x end
  if dir == 8 then return -x, -y end
  if dir == 12 then return y, -x end
  return x, y
end

function M.align(piece_stop, stop)
  local dir = (stop.dir - piece_stop.dir) % 16
  local x, y = rotate(piece_stop.x, piece_stop.y, dir)
  return { x = stop.x - x, y = stop.y - y, dir = dir }
end

return M
