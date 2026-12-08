local lu = require("luaunit")
local notice = require("core.notice")

TestNotice = {}

TestNotice["test TC#490 재료 줄은 재료 라벨 뒤에 재료마다 아이콘과 소수 한 자리 분당 양을 두 칸 띄워 잇는다"] = function()
  lu.assertEquals(notice.ingredients({
    { icon = "[item=coal]", rate = 60 },
    { icon = "[fluid=petroleum-gas]", rate = 1200.26 },
  }), { "afl-notice.ingredients", { "",
    { "afl-notice.ingredient_rate", "[item=coal]", "60.0" },
    "  ",
    { "afl-notice.ingredient_rate", "[fluid=petroleum-gas]", "1200.3" },
  } })
  lu.assertEquals(notice.ingredients({ { icon = "[item=iron-ore]", rate = 105334 } }),
    { "afl-notice.ingredients", { "", { "afl-notice.ingredient_rate", "[item=iron-ore]", "105334.0" } } })
end

TestNotice["test TC#490 재료가 없으면 재료 줄이 없다"] = function()
  lu.assertNil(notice.ingredients({}))
end
