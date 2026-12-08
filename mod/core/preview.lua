local grid = require("core.grid")

local M = {}

M.CAP = 256
M.RAIL_WARN = 16

local function box(x1, y1, x2, y2)
  return { left_top = { x = x1, y = y1 }, right_bottom = { x = x2, y = y2 } }
end

local function block_box(cfg, bx, by)
  local x, y = cfg.origin.x + bx * cfg.pitch, cfg.origin.y + by * cfg.pitch
  return box(x, y, x + cfg.pitch, y + cfg.pitch)
end

local function needed_count(c)
  local n, g = c.needed, c.grid
  if not n or n.epoch ~= c.epoch or n.surface ~= c.surface then return nil end
  if n.pitch ~= g.pitch or n.origin.x ~= g.origin.x or n.origin.y ~= g.origin.y then return nil end
  return n.count
end

local TARGET = {
  rails = function() return true end,
  place = function(c, bx, by) return c.entry(bx, by) == nil end,
  clear = function(c, bx, by) return c.entry(bx, by) ~= nil end,
}

local function blocks(name, c, x1, y1, x2, y2)
  local cfg = c.grid
  local boxes, busy = {}, false
  for by = y1, y2 do
    for bx = x1, x2 do
      if TARGET[name](c, bx, by) then
        boxes[#boxes + 1] = block_box(cfg, bx, by)
        if name == "clear" and c.busy({ bx = bx, by = by }) then busy = true end
      end
    end
  end
  local label, warn
  if name == "rails" then
    label, warn = { code = "preview_rails", count = #boxes }, #boxes > M.RAIL_WARN
  elseif name == "place" then
    local needed = needed_count(c)
    if needed then
      label, warn = { code = "preview_place_needed", candidates = #boxes, needed = needed }, #boxes < needed
    else
      label, warn = { code = "preview_place", candidates = #boxes }, false
    end
  else
    label, warn = { code = "preview_clear", count = #boxes }, busy
  end
  return boxes, label, warn
end

function M.model(name, c)
  if not name then return nil end
  if name == "origin" then
    local o = grid.origin_from_area(c.area)
    return {
      key = table.concat({ name, c.surface, o.x, o.y }, ","),
      boxes = { box(o.x, o.y, o.x + 2, o.y + 2) }, anchor = o,
      label = { code = "preview_origin", x = o.x, y = o.y }, warn = false,
    }
  end
  if not c.grid then
    return {
      key = table.concat({ name, c.surface, "none" }, ","), boxes = {}, anchor = c.area.left_top,
      label = { code = "preview_no_grid" }, warn = true,
    }
  end
  local cfg = c.grid
  local x1, y1, x2, y2 = grid.block_range(cfg, c.area)
  if x2 < x1 or y2 < y1 then return nil end
  local count = (x2 - x1 + 1) * (y2 - y1 + 1)
  local outer = box(cfg.origin.x + x1 * cfg.pitch, cfg.origin.y + y1 * cfg.pitch,
    cfg.origin.x + (x2 + 1) * cfg.pitch, cfg.origin.y + (y2 + 1) * cfg.pitch)
  local m = {
    key = table.concat({ name, c.surface, cfg.origin.x, cfg.origin.y, cfg.pitch, x1, y1, x2, y2 }, ","),
    outer = outer, anchor = outer.left_top,
  }
  if count > M.CAP then
    m.boxes, m.label, m.warn = {}, { code = "preview_too_many", count = count }, true
  else
    m.boxes, m.label, m.warn = blocks(name, c, x1, y1, x2, y2)
  end
  return m
end

local AREA = { start = true, change = true, cancel = true, selected = true, alt_selected = true }

function M.step(drawn, e)
  if AREA[e.kind] and not e.tool then return "keep" end
  if e.kind == "start" or e.kind == "change" then
    if not (e.select and e.key) then return "clear" end
    return e.key == drawn and "keep" or "draw"
  end
  if e.kind == "cursor" and e.holding then return "keep" end
  return "clear"
end

return M
