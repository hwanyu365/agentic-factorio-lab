local lu = require("luaunit")
local plate = require("core.plate")
local outpost = require("core.outpost")

TestPlate = {}

TestPlate["test TC#705 판 차례는 철판 구리판 강철판 돌 벽돌 플라스틱 황 황산 윤활유이고 하역이 있는 판을 건너뛰며 모두 있으면 철판이다"] = function()
  lu.assertEquals(plate.ORDER, {
    "iron-plate", "copper-plate", "steel-plate", "stone-brick", "plastic-bar", "sulfur", "sulfuric-acid", "lubricant",
  })
  lu.assertEquals(plate.next({}), "iron-plate")
  lu.assertEquals(plate.next({ ["iron-plate"] = true }), "copper-plate")
  lu.assertEquals(plate.next({ ["iron-plate"] = true, ["copper-plate"] = true }), "steel-plate")
  lu.assertEquals(plate.next({ ["iron-plate"] = true, ["steel-plate"] = true }), "copper-plate")
  local all = {}
  for _, p in ipairs(plate.ORDER) do all[p] = true end
  lu.assertEquals(plate.next(all), "iron-plate")
end


TestPlate["test TC#706 조각 정거장을 칸 정거장에 맞추면 돌린 조각 정거장이 칸 정거장 자리에 온다"] = function()
  local piece = { x = -759, y = 3, dir = 12 }
  for _, case in ipairs({
    { stop = { x = 89, y = 171, dir = 4 }, dir = 8 },
    { stop = { x = 10, y = -20, dir = 12 }, dir = 0 },
    { stop = { x = 5, y = 7, dir = 0 }, dir = 4 },
    { stop = { x = -3, y = 40, dir = 8 }, dir = 12 },
  }) do
    local at = plate.align(piece, case.stop)
    lu.assertEquals(at.dir, case.dir)
    local x, y = outpost.rotate(piece.x, piece.y, at.dir)
    lu.assertEquals({ at.x + x, at.y + y }, { case.stop.x, case.stop.y })
  end
end

TestPlate["test TC#708 판 하역 기록은 6량 정거장 칸의 것만 센다"] = function()
  local cells = {
    { key = "st6", plate = "iron-plate" },
    { key = "st3", plate = "copper-plate" },
    { key = "empty", plate = "steel-plate" },
    { key = "st6" },
    { key = "st6", plate = "stone-brick" },
  }
  lu.assertEquals(plate.taken(cells, "st6"), { ["iron-plate"] = true, ["stone-brick"] = true })
  lu.assertEquals(plate.taken({}, "st6"), {})
end

TestPlate["test TC#715 제련 칸 키마다 판이 하나이고 제련 칸 목록의 키를 모두 덮는다"] = function()
  local catalog = require("core.bp_catalog")
  local seen = {}
  for _, e in ipairs(catalog.list("smelt")) do
    local p = plate.product(e.key)
    lu.assertNotNil(p, e.key)
    seen[p] = true
  end
  local want = { ["iron-plate"] = true, ["copper-plate"] = true, ["steel-plate"] = true, ["stone-brick"] = true }
  lu.assertEquals(seen, want)
  lu.assertNil(plate.product("unload_iron_cbb"))
end

TestPlate["test TC#747 적재 칸 품목은 제련 칸이 판 둘이고 정유 칸이 플라스틱과 황이다"] = function()
  local catalog = require("core.bp_catalog")
  for _, e in ipairs(catalog.list("smelt")) do
    local p = plate.product(e.key)
    lu.assertEquals(plate.products(e.key), { p, p }, e.key)
  end
  lu.assertEquals(plate.products("refine_oil_cbb"), { "plastic-bar", "sulfur" })
  lu.assertNil(plate.products("unload_oil_cbb"))
end

TestPlate["test TC#750 적재 칸 알림은 품목이 다르면 두 품목을 함께 말한다"] = function()
  lu.assertEquals(plate.placed({ "iron-plate", "iron-plate" }, 2, 300),
    { code = "plate_load_placed", item = "iron-plate", failed = 2, length = 300 })
  lu.assertEquals(plate.placed({ "plastic-bar", "sulfur" }, 0, 120),
    { code = "plate_load_placed2", item = "plastic-bar", item2 = "sulfur", failed = 0, length = 120 })
  local notice = require("core.notice")
  lu.assertEquals(notice.localise(plate.placed({ "plastic-bar", "sulfur" }, 1, 2)),
    { "afl-notice.plate_load_placed2", "plastic-bar", "sulfur", 1, 2 })
end

TestPlate["test TC#755 하역 알림 아이콘은 판이면 품목, 황산·윤활유면 유체다"] = function()
  lu.assertEquals(plate.icon("iron-plate"), "[item=iron-plate]")
  lu.assertEquals(plate.icon("sulfur"), "[item=sulfur]")
  lu.assertEquals(plate.icon("sulfuric-acid"), "[fluid=sulfuric-acid]")
  lu.assertEquals(plate.icon("lubricant"), "[fluid=lubricant]")
end

TestPlate["test TC#757 못 놓은 하역 건물 가운데 칸 전신주와 겹친 자리는 세지 않는다"] = function()
  local absent = { { x = 10.5, y = 5.5, h = 1.5 }, { x = 20.5, y = 5.5, h = 1.5 }, { x = 30.5, y = 5.5, h = 0.5 } }
  local pole = function(x, y) return { x = x, y = y, h = 0.25 } end
  lu.assertEquals(plate.missing(absent, {}), 3)
  lu.assertEquals(plate.missing(absent, { pole(11.5, 4.5) }), 2)
  lu.assertEquals(plate.missing(absent, { pole(12.25, 5.5) }), 3)
  lu.assertEquals(plate.missing(absent, { pole(12.5, 5.5) }), 3)
  lu.assertEquals(plate.missing(absent, { pole(10.5, 7.2) }), 2)
  lu.assertEquals(plate.missing(absent, { pole(11.5, 4.5), pole(20.5, 6.5), pole(30.5, 5.5) }), 0)
  lu.assertEquals(plate.missing({}, { pole(0, 0) }), 0)
end
