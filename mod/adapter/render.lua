local grid = require("core.grid")
local blocks = require("core.blocks")

local M = {}

local LINE = { r = 0.35, g = 0.35, b = 0.35, a = 0.5 }
local MODES = { "game", "chart" }

local function slot(surface_index)
  storage.renders[surface_index] = storage.renders[surface_index] or { lines = {}, cells = {} }
  return storage.renders[surface_index]
end

local function destroy(list)
  for _, obj in pairs(list or {}) do
    if obj.valid then obj.destroy() end
  end
end

function M.grid(surface_index, cfg)
  local r = slot(surface_index)
  destroy(r.lines)
  r.lines = {}
  for _, line in ipairs(grid.lines(cfg)) do
    for _, mode in ipairs(MODES) do
      r.lines[#r.lines + 1] = rendering.draw_line({
        surface = surface_index, from = line.from, to = line.to, color = LINE, width = 2, render_mode = mode,
        draw_on_ground = true,
      })
    end
  end
end

local function key(bx, by) return bx .. "," .. by end

function M.cell(surface_index, cfg, bx, by)
  local r = slot(surface_index)
  destroy(r.cells[key(bx, by)])
  r.cells[key(bx, by)] = nil
  local entry = blocks.get(storage.blocks[surface_index] or {}, bx, by)
  if not entry then return end
  local objs = {}
  for _, m in ipairs(blocks.marks({ [bx] = { [by] = entry } }, cfg)) do
    objs[#objs + 1] = rendering.draw_rectangle({
      surface = surface_index, left_top = m.left_top, right_bottom = m.right_bottom, color = m.color,
      filled = m.filled, width = 4, render_mode = m.mode, draw_on_ground = true,
    })
  end
  r.cells[key(bx, by)] = objs
end

function M.marker(surface_index, box)
  rendering.draw_rectangle({
    surface = surface_index,
    left_top = { x = box.x, y = box.y },
    right_bottom = { x = box.x + box.w, y = box.y + box.h },
    color = { r = 1, g = 0, b = 0, a = 1 },
    width = 3,
    time_to_live = 60 * 30,
  })
  rendering.draw_rectangle({
    surface = surface_index,
    left_top = { x = box.x, y = box.y },
    right_bottom = { x = box.x + box.w, y = box.y + box.h },
    color = { r = 0.6, g = 0, b = 0, a = 0.6 },
    filled = true,
    render_mode = "chart",
    time_to_live = 60 * 30,
  })
end

return M
