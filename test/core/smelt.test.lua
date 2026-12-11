local lu = require("luaunit")
local smelt = require("core.smelt")
local catalog = require("core.bp_catalog")
local outpost = require("core.outpost")

TestSmelt = {}

local function pairs_of(name)
  return smelt.pair(name, catalog.list("smelt"), catalog.list("unload"))
end

TestSmelt["test TC#674 책 칸 좌표로 하역 칸과 제련 칸의 짝을 찾는다"] = function()
  lu.assertEquals(smelt.cell("(x-2,y5) Steel Plate"), { x = -2, y = 5 })
  lu.assertEquals(smelt.cell("(x3,y-4) Iron Ore Unload Station"), { x = 3, y = -4 })
  lu.assertNil(smelt.cell("Iron Ore Mining Base"))
  lu.assertNil(smelt.cell("Straight (x1,y2)"))

  local want = {
    ["Main Base Iron Ore"] = { "smelt_iron_cbb", "unload_iron_east_cbb" },
    ["Main Base Copper Ore"] = { "smelt_copper_cbb", "unload_copper_cbb" },
    ["Main Base Stone"] = { "smelt_stone_cbb", "unload_stone_cbb" },
  }
  for name, keys in pairs(want) do
    local p = pairs_of(name)
    lu.assertNotNil(p, name)
    lu.assertEquals({ p.smelt.key, p.unload.key }, keys, name)
    local a, b = smelt.cell(p.smelt.label), smelt.cell(p.unload.label)
    lu.assertEquals(a.y, b.y, name)
    lu.assertEquals(math.abs(a.x - b.x), 1, name)
  end
  lu.assertNil(pairs_of("Main Base Coal"))
  lu.assertNil(pairs_of("Iron Ore"))
end

TestSmelt["test TC#674 같은 줄 바로 옆 칸이 아니면 짝이 아니다"] = function()
  local s = { key = "s", label = "(x-2,y5) S", info = { stops = {} } }
  local far = { key = "u1", label = "(x-4,y5) U", info = { stops = { { name = "N", x = 1, y = 1, dir = 0 } } } }
  local row = { key = "u2", label = "(x-1,y4) U", info = { stops = { { name = "N", x = 1, y = 1, dir = 0 } } } }
  local other = { key = "u3", label = "(x-1,y5) U", info = { stops = { { name = "M", x = 1, y = 1, dir = 0 } } } }
  lu.assertNil(smelt.pair("N", { s }, { far, row, other }))
  local ok = { key = "u4", label = "(x-3,y5) U", info = { stops = { { name = "N", x = 1, y = 1, dir = 0 } } } }
  lu.assertEquals(smelt.pair("N", { s }, { far, row, ok }).unload.key, "u4")
end

TestSmelt["test TC#675 짝 정거장을 돌린 만큼 제련 칸도 돈다"] = function()
  local center, scell = { x = 50, y = 50 }, { x = -2, y = 5 }
  local stop, ucell = { x = 19, y = 71, dir = 8 }, { x = -3, y = 5 }
  local book = { x = -300 + 19, y = 500 + 71, dir = 8 }
  lu.assertEquals(smelt.plan(center, scell, stop, ucell, book), { x = -150, y = 550, dir = 0 })
  for _, rot in ipairs({ 4, 8, 12 }) do
    local w = { x = 7, y = -3, dir = (8 + rot) % 16 }
    local got = smelt.plan(center, scell, stop, ucell, w)
    local dx, dy = outpost.rotate(-150 - book.x, 550 - book.y, rot)
    lu.assertEquals(got, { x = w.x + dx, y = w.y + dy, dir = rot }, rot)
  end
end

TestSmelt["test TC#676 서쪽형 철광석 하역 칸 옆 철판 칸은 동쪽 옆 칸에 180° 돌아 놓인다"] = function()
  local p = pairs_of("Main Base Iron Ore")
  local west = catalog.get("unload_iron_cbb").info.stops[1]
  local stop = p.unload.info.stops[1]
  local got = smelt.plan({ x = 50, y = 50 }, smelt.cell(p.smelt.label), stop, smelt.cell(p.unload.label),
    { x = west.x, y = west.y, dir = west.dir })
  lu.assertEquals(got, { x = 150, y = 50, dir = 8 })
end

TestSmelt["test TC#678 제련 칸은 100칸 절대 맞춤 전기로 칸이고 하역 칸·열차 책에 든다"] = function()
  local list = catalog.list("smelt")
  local keys = {}
  for _, e in ipairs(list) do
    keys[#keys + 1] = e.key
    lu.assertEquals({ e.info.snap.w, e.info.snap.h, e.info.snap.absolute }, { 100, 100, true }, e.key)
    lu.assertEquals(#e.info.stops, 0, e.key)
    lu.assertTrue((e.info.counts["electric-furnace"] or 0) > 0, e.key)
  end
  lu.assertEquals(keys, { "smelt_iron_cbb", "smelt_steel_cbb", "smelt_copper_cbb", "smelt_stone_cbb" })
  local book = {}
  for _, k in ipairs(smelt.BOOK) do book[k] = true end
  for _, k in ipairs(keys) do lu.assertTrue(book[k], k) end
  for _, e in ipairs(catalog.list("unload")) do lu.assertTrue(book[e.key], e.key) end
  for _, e in ipairs(catalog.list("train")) do lu.assertTrue(book[e.key], e.key) end
end

TestSmelt["test TC#679 하역 정거장마다 놓을 제련 칸과 짝 없는 수를 센다"] = function()
  local smelts, unloads = catalog.list("smelt"), catalog.list("unload")
  local function center() return { x = 50, y = 50 } end
  local west = catalog.get("unload_iron_cbb").info.stops[1]
  local stops = {
    { name = "Main Base Iron Ore", x = west.x, y = west.y, dir = west.dir },
    { name = "Main Base Coal", x = 0, y = 0, dir = 0 },
    { name = "Main Base Copper Ore", x = -281, y = -229, dir = 8 },
  }
  local jobs, none = smelt.jobs(stops, smelts, unloads, center)
  lu.assertEquals(none, 1)
  lu.assertEquals(#jobs, 2)
  lu.assertEquals(jobs[1].smelt.key, "smelt_iron_cbb")
  lu.assertEquals(jobs[1].at, { x = 150, y = 50, dir = 8 })
  lu.assertEquals(jobs[2].smelt.key, "smelt_copper_cbb")
  lu.assertEquals(jobs[2].at, { x = -150, y = -250, dir = 0 })
  local empty, zero = smelt.jobs({}, smelts, unloads, center)
  lu.assertEquals({ #empty, zero }, { 0, 0 })
end

TestSmelt["test TC#728 원유 하역 칸의 짝은 정유 칸이고 정유 칸·원유 칸·원유 열차가 책에 든다"] = function()
  local cells = smelt.cells(catalog.list)
  local keys = {}
  for _, e in ipairs(cells) do keys[e.key] = true end
  for _, e in ipairs(catalog.list("smelt")) do lu.assertTrue(keys[e.key], e.key) end
  lu.assertTrue(keys.refine_oil_cbb)
  local p = smelt.pair("Main Base Oil", cells, catalog.list("unload"))
  lu.assertEquals(p.smelt.key, "refine_oil_cbb")
  lu.assertEquals(p.unload.key, "unload_oil_cbb")
  local r = catalog.get("refine_oil_cbb")
  lu.assertEquals({ r.info.snap.w, r.info.snap.h, r.info.snap.absolute }, { 100, 100, true })
  lu.assertEquals(#r.info.stops, 0)
  lu.assertTrue((r.info.counts["oil-refinery"] or 0) > 0)
  local book = {}
  for _, k in ipairs(smelt.BOOK) do book[k] = true end
  for _, k in ipairs({ "refine_oil_cbb", "unload_oil_cbb", "train_oil_cbb", "train_water_cbb" }) do
    lu.assertTrue(book[k], k)
  end
end

TestSmelt["test TC#729 원유·물 열차와 원유·물 하역 칸 정거장"] = function()
  for key, fluid in pairs({ train_oil_cbb = "Oil", train_water_cbb = "Water" }) do
    local t = catalog.get(key)
    lu.assertEquals(t.info.counts["fluid-wagon"], 4, key)
    lu.assertEquals(t.info.counts.locomotive, 1, key)
    lu.assertEquals(t.info.schedule, { fluid, "Main Base " .. fluid }, key)
  end
  local names = {}
  for _, s in ipairs(catalog.get("unload_oil_cbb").info.stops) do names[#names + 1] = s.name end
  table.sort(names)
  lu.assertEquals(names, { "Main Base Oil", "Main Base Water" })
end

TestSmelt["test TC#731 정거장이 둘인 하역 칸 하나는 짝 칸 작업 하나다"] = function()
  local u = catalog.get("unload_oil_cbb")
  local stops = {}
  for _, st in ipairs(u.info.stops) do
    stops[#stops + 1] = { name = st.name, x = 300 + st.x, y = st.y, dir = st.dir }
  end
  lu.assertEquals(#stops, 2)
  local origin = function() return { x = 0, y = 0 } end
  local jobs, none = smelt.jobs(stops, smelt.cells(catalog.list), catalog.list("unload"), origin)
  lu.assertEquals(#jobs, 1)
  lu.assertEquals(jobs[1].smelt.key, "refine_oil_cbb")
  lu.assertEquals(none, 0)
end

TestSmelt["test TC#745 정유 칸 짝 하역 칸 바로 남쪽 책 칸의 석탄 하역 칸을 함께 놓는다"] = function()
  local u = catalog.get("unload_oil_cbb")
  local origin = function() return { x = 0, y = 0 } end
  local unloads = catalog.list("unload")
  for _, rot in ipairs({ 0, 4, 8, 12 }) do
    local stops = {}
    for _, st in ipairs(u.info.stops) do
      local x, y = outpost.rotate(300 + st.x, 200 + st.y, rot)
      stops[#stops + 1] = { name = st.name, x = x, y = y, dir = (st.dir + rot) % 16 }
    end
    local got = smelt.feeders(stops, catalog.list("refine"), unloads, origin)
    lu.assertEquals(#got, 1, rot)
    lu.assertEquals(got[1].smelt.key, "unload_coal_cbb", rot)
    local x, y = outpost.rotate(300, 300, rot)
    lu.assertEquals(got[1].at, { x = x, y = y, dir = rot }, rot)
  end
  local coal = catalog.get("unload_coal_cbb").info.stops[1]
  local iron = catalog.get("unload_iron_cbb").info.stops[1]
  lu.assertEquals(smelt.feeders({
    { name = coal.name, x = coal.x, y = coal.y, dir = coal.dir },
    { name = iron.name, x = iron.x, y = iron.y, dir = iron.dir },
  }, catalog.list("refine"), unloads, origin), {})
end
