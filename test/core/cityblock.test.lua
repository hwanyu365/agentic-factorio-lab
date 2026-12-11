local lu = require("luaunit")
local cityblock = require("core.cityblock")
local catalog = require("core.bp_catalog")

TestCityblock = {}

local function shape()
  local i = catalog.get("mixed_empty").info
  return { size = i.snap.w, min = i.min, max = i.max }
end

local function set(points)
  local s = {}
  for _, p in ipairs(points) do s[p[1] .. "," .. p[2]] = true end
  return s
end

TestCityblock["test TC#653 영역을 182 칸으로 나누고 칸 자리는 짝수만큼 옮긴 자리다"] = function()
  local sh = shape()
  local q = cityblock.square(sh)
  local g = cityblock.layout({ x1 = 0, y1 = 0, x2 = 400, y2 = 400 }, sh, {})
  lu.assertEquals({ g.nx, g.ny, #g.cells }, { 2, 2, 4 })
  for _, c in ipairs(g.cells) do
    lu.assertEquals({ c.x % 2, c.y % 2 }, { 0, 0 })
    lu.assertEquals({ c.x, c.y }, { g.origin.x + c.i * 182, g.origin.y + c.j * 182 })
    lu.assertTrue(c.x + q.x >= 0 and c.x + q.x + 182 <= 400)
    lu.assertTrue(c.y + q.y >= 0 and c.y + q.y + 182 <= 400)
    lu.assertFalse(c.skip)
  end
  lu.assertNil(cityblock.layout({ x1 = 0, y1 = 0, x2 = 181, y2 = 400 }, sh, {}))
end

TestCityblock["test TC#654 물은 피해 옮기고, 못 피하면 그 칸만 비운다. 광맥은 덜 덮는 자리를 고른다"] = function()
  local sh = shape()
  local area = { x1 = 0, y1 = 0, x2 = 420, y2 = 182 + 40 }
  local g = cityblock.layout(area, sh, { water = set({ { 440, 100 } }) })
  lu.assertTrue(g.origin.x < 25)
  for _, c in ipairs(g.cells) do lu.assertFalse(c.skip) end
  g = cityblock.layout(area, sh, { ore = set({ { 440, 100 }, { 441, 100 } }) })
  lu.assertTrue(g.origin.x < 25)
  g = cityblock.layout(area, sh, { water = set({ { 100, 100 } }) })
  local skipped = {}
  for _, c in ipairs(g.cells) do if c.skip then skipped[#skipped + 1] = c.i .. "," .. c.j end end
  lu.assertEquals(skipped, { "0,0" })
  local wet = {}
  for x = -100, 600, 7 do wet[#wet + 1] = { x, 100 } end
  local g2, err = cityblock.layout(area, sh, { water = set(wet) })
  lu.assertNil(g2)
  lu.assertEquals(err.code, "city_all_water")
end

TestCityblock["test TC#655 바깥 칸 끝과 빈 칸에 닿는 끝만 잇는 자리로 낸다"] = function()
  local sh = shape()
  local ends = catalog.get("mixed_empty").info.ends
  local g = cityblock.layout({ x1 = 0, y1 = 0, x2 = 400, y2 = 400 }, sh, {})
  local per = { [0] = 0, [4] = 0, [8] = 0, [12] = 0 }
  for _, e in ipairs(ends) do per[e.dir] = per[e.dir] + 1 end
  local ports = cityblock.edge_ports(g, ends)
  lu.assertEquals(#ports, 2 * (per[0] + per[4] + per[8] + per[12]))
  g.cells[4].skip = true
  local inner = cityblock.edge_ports(g, ends)
  lu.assertEquals(#inner, #ports - per[4] - per[8] + per[4] + per[8])
  local q = cityblock.square(sh)
  lu.assertEquals(cityblock.cell_at(g, 182, q, { x = g.cells[1].x + q.x + 5, y = g.cells[1].y + q.y + 5 }), g.cells[1])
  lu.assertNil(cityblock.cell_at(g, 182, q, { x = g.cells[4].x + q.x + 5, y = g.cells[4].y + q.y + 5 }))
end

TestCityblock["test TC#657 짝수 자리가 영역 안에 없으면 한 칸 넘겨 짝을 맞춘다"] = function()
  local sh = shape()
  local q = cityblock.square(sh)
  for _, a in ipairs({ { x1 = 1, y1 = 0 }, { x1 = 0, y1 = 1 }, { x1 = 1, y1 = 1 }, { x1 = -7, y1 = 3 } }) do
    local g = cityblock.layout({ x1 = a.x1, y1 = a.y1, x2 = a.x1 + 182, y2 = a.y1 + 182 }, sh, {})
    lu.assertNotNil(g, a.x1 .. "," .. a.y1)
    local c = g.cells[1]
    lu.assertEquals({ c.x % 2, c.y % 2 }, { 0, 0 })
    lu.assertTrue(math.abs(c.x + q.x - a.x1) <= 1 and math.abs(c.y + q.y - a.y1) <= 1)
  end
end
