local grid = require("core.grid")
local blocks = require("core.blocks")
local notice = require("core.notice")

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

local PREVIEW = { r = 0.3, g = 0.8, b = 1, a = 1 }
local PREVIEW_WARN = { r = 1, g = 0.2, b = 0.2, a = 1 }

function M.clear_preview(player_index)
  local p = storage.players[player_index]
  if not (p and p.preview) then return end
  destroy(p.preview.objs)
  p.preview = nil
end

function M.preview(player_index, surface_index, model)
  M.clear_preview(player_index)
  storage.players[player_index] = storage.players[player_index] or {}
  local color = model.warn and PREVIEW_WARN or PREVIEW
  local seen = { player_index }
  local objs = {}
  local function rect(b, width)
    objs[#objs + 1] = rendering.draw_rectangle({
      surface = surface_index, left_top = b.left_top, right_bottom = b.right_bottom, color = color,
      width = width, players = seen, draw_on_ground = true,
    })
  end
  for _, b in ipairs(model.boxes) do rect(b, 3) end
  if model.outer then rect(model.outer, 6) end
  objs[#objs + 1] = rendering.draw_text({
    surface = surface_index, target = model.anchor, text = notice.localise(model.label), color = color,
    scale = 3, players = seen,
  })
  storage.players[player_index].preview = { key = model.key, objs = objs }
end

return M
