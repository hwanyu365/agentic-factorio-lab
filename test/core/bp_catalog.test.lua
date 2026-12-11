local lu = require("luaunit")
local catalog = require("core.bp_catalog")
local keys = require("blueprints.index").order

TestBpCatalog = {}

TestBpCatalog["test TC#637 목록의 모든 키가 항목을 돌려주고 없는 키는 nil 이다"] = function()
  lu.assertTrue(#keys > 0)
  for _, key in ipairs(keys) do
    local e = catalog.get(key)
    lu.assertNotNil(e, key)
    lu.assertEquals(e.key, key)
    lu.assertNotNil(e.kind, key)
    lu.assertStrContains(e.source.url, "https://factorioprints.com/view/")
    lu.assertEquals(e.string:sub(1, 1), "0", key)
    lu.assertTrue(e.info.min.x <= e.info.max.x and e.info.min.y <= e.info.max.y, key)
    local n = 0
    for _, c in pairs(e.info.counts) do n = n + c end
    lu.assertTrue(n > 0, key)
    lu.assertEquals(e.info.counts["train-stop"] or 0, #e.info.stops, key)
    for _, s in ipairs(e.info.stops) do
      lu.assertEquals(type(s.name), "string", key)
      lu.assertEquals(s.dir % 4, 0, key)
    end
  end
  lu.assertNil(catalog.get("no_such_blueprint"))
  lu.assertNil(catalog.get("order"))
  lu.assertNil(catalog.get("entries"))
end

TestBpCatalog["test TC#638 채굴 기지 4종은 채굴기 200대·정거장을 갖고 격자 조각은 절대 맞춤이다"] = function()
  local mines = catalog.list("mining")
  local ores = {}
  for _, e in ipairs(mines) do
    ores[#ores + 1] = e.variant
    lu.assertEquals(#e.info.drills, 200, e.key)
    lu.assertEquals(e.info.counts["electric-mining-drill"], 200, e.key)
    lu.assertTrue(#e.info.stops >= 1, e.key)
    lu.assertNil(e.info.snap, e.key)
  end
  table.sort(ores)
  lu.assertEquals(ores, { "coal", "copper-ore", "iron-ore", "stone" })
  local cells = catalog.list("city_cell")
  lu.assertEquals(#cells, 3)
  for _, e in ipairs(cells) do
    local s = e.info.snap
    lu.assertEquals({ s.w, s.h, s.absolute, s.rel.x, s.rel.y }, { 182, 182, true, -8, -22 }, e.key)
  end
  lu.assertEquals(#catalog.get("mixed_6car_1st").info.stops, 1)
  lu.assertEquals(#catalog.get("mixed_3car_3st").info.stops, 3)
  local uturn = catalog.get("mixed_uturn").info
  lu.assertNil(uturn.snap)
  lu.assertEquals(#uturn.stops, 0)
  local s = catalog.get("mixed_straight").info.snap
  lu.assertEquals({ s.w, s.h, s.absolute }, { 14, 14, true })
end
