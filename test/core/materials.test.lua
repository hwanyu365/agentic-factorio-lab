local lu = require("luaunit")
local materials = require("core.materials")

TestMaterials = {}

TestMaterials["test TC#15 재료 목록의 부족량은 max(필요량 − 보유량, 0) 이다"] = function()
  local rows = materials.shortage(
    { inserter = 10, ["assembling-machine-2"] = 3, ["transport-belt"] = 50 },
    { inserter = 4, ["transport-belt"] = 80 })
  lu.assertEquals(rows, {
    { name = "assembling-machine-2", required = 3, have = 0, short = 3 },
    { name = "inserter", required = 10, have = 4, short = 6 },
    { name = "transport-belt", required = 50, have = 80, short = 0 },
  })
end

TestMaterials["test TC#15 유령 목록에서 품목별 필요량을 센다"] = function()
  lu.assertEquals(materials.required({ { name = "inserter" }, { name = "inserter" }, { name = "pipe" } }),
    { inserter = 2, pipe = 1 })
end
