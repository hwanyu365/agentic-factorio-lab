local outpost = require("core.outpost")

local M = {}

local floor = math.floor
local NEXT = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }

function M.square(shape)
  local half = floor(shape.size / 2)
  return { x = floor((shape.min.x + shape.max.x) / 2) - half, y = floor((shape.min.y + shape.max.y) / 2) - half }
end

local function counter(set)
  local list = outpost.parse(set or {})
  if #list == 0 then return function() return 0 end end
  local _, count = outpost.prefix(list)
  return count
end

local function even(v) return v % 2 == 0 end

function M.layout(area, shape, field)
  local size = shape.size
  local q = M.square(shape)
  local w, h = area.x2 - area.x1, area.y2 - area.y1
  local nx, ny = floor(w / size), floor(h / size)
  if nx < 1 or ny < 1 then return nil, { code = "city_too_small" } end
  local water, ore = counter(field.water), counter(field.ore)
  local best
  local slack_x, slack_y = w - nx * size, h - ny * size
  -- 선로 짝을 지키려면 칸 자리가 짝수여야 하므로, 남는 폭이 없으면 영역 밖으로 한 칸 넘긴 자리도 본다.
  for sy = 0, slack_y + 1 do
    local ty = area.y1 + sy - q.y
    if even(ty) then
      for sx = 0, slack_x + 1 do
        local tx = area.x1 + sx - q.x
        if even(tx) then
          local inside = (sx <= slack_x and sy <= slack_y) and 1 or 0
          local ok, under, cells = 0, 0, {}
          for j = 0, ny - 1 do
            for i = 0, nx - 1 do
              local x, y = tx + i * size, ty + j * size
              local ax, ay, bx, by = shape.min.x + x, shape.min.y + y, shape.max.x + x, shape.max.y + y
              local wet = water(floor(ax), floor(ay), floor(bx), floor(by)) > 0
              local n = ore(floor(ax), floor(ay), floor(bx), floor(by))
              if not wet then ok, under = ok + 1, under + n end
              cells[#cells + 1] = { i = i, j = j, x = x, y = y, skip = wet }
            end
          end
          if not best or inside > best.inside or (inside == best.inside and (ok > best.ok
            or (ok == best.ok and under < best.under))) then
            best = {
              inside = inside, ok = ok, under = under, cells = cells, nx = nx, ny = ny, origin = { x = tx, y = ty },
            }
          end
        end
      end
    end
  end
  if best.ok == 0 then return nil, { code = "city_all_water" } end
  return best
end

function M.cell_at(grid, size, q, pos)
  for _, c in ipairs(grid.cells) do
    local x, y = c.x + q.x, c.y + q.y
    if not c.skip and pos.x >= x and pos.x < x + size and pos.y >= y and pos.y < y + size then return c end
  end
end

function M.edge_ports(grid, ends)
  local live = {}
  for _, c in ipairs(grid.cells) do
    if not c.skip then live[c.i .. "," .. c.j] = true end
  end
  local out = {}
  for _, c in ipairs(grid.cells) do
    if not c.skip then
      for _, e in ipairs(ends) do
        local d = NEXT[e.dir]
        if d and not live[(c.i + d[1]) .. "," .. (c.j + d[2])] then
          out[#out + 1] = { x = e.x + c.x, y = e.y + c.y, dir = e.dir }
        end
      end
    end
  end
  return out
end

return M
