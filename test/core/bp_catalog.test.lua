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
  end
  lu.assertNil(catalog.get("no_such_blueprint"))
end

TestBpCatalog["test TC#638 채굴 기지 4종은 채굴기 200대·정거장을 갖고 빈 블록은 182 절대 맞춤이다"] = function()
  local mines = catalog.list("mining")
  local ores = {}
  for _, e in ipairs(mines) do
    ores[#ores + 1] = e.variant
    lu.assertEquals(#e.info.drills, 200, e.key)
    lu.assertTrue(#e.info.stops >= 1, e.key)
  end
  table.sort(ores)
  lu.assertEquals(ores, { "coal", "copper-ore", "iron-ore", "stone" })
  local cell = catalog.get("mixed_empty")
  lu.assertEquals({ cell.info.snap.w, cell.info.snap.h, cell.info.snap.absolute }, { 182, 182, true })
end
