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

TestNotice["test TC#502 재료 줄은 재료 2개마다 줄을 바꾸고 같은 줄의 재료 사이는 두 칸이다"] = function()
  local function rate(i) return { "afl-notice.ingredient_rate", "[item=i" .. i .. "]", "1.0" } end
  local list = {}
  for i = 1, 4 do list[i] = { icon = "[item=i" .. i .. "]", rate = 1 } end
  lu.assertEquals(notice.ingredients(list),
    { "afl-notice.ingredients", { "", rate(1), "  ", rate(2), "\n", rate(3), "  ", rate(4) } })
  list[4] = nil
  lu.assertEquals(notice.ingredients(list),
    { "afl-notice.ingredients", { "", rate(1), "  ", rate(2), "\n", rate(3) } })
end

TestNotice["test TC#631 분당 양은 소수 한 자리이고 0 보다 크고 0.05 미만이면 유효 숫자 두 자리다"] = function()
  for _, c in ipairs({
    { 0, "0.0" }, { 0.05, "0.1" }, { 1200.26, "1200.3" }, { 60, "60.0" },
    { 0.035, "0.035" }, { 0.00123, "0.0012" }, { 0.049, "0.049" },
  }) do
    lu.assertEquals(notice.fmt(c[1]), c[2], tostring(c[1]))
  end
end

TestNotice["test TC#632 재료 4종 최소 피치 저장 안내는 최소 피치를 첫 매개변수로 넣는다"] = function()
  lu.assertEquals(notice.localise({ code = "grid_saved_four", min = 166 }), { "afl-notice.grid_saved_four", 166 })
  lu.assertEquals(notice.localise({ code = "grid_saved" }), { "afl-notice.grid_saved" })
end

local function notice_text(lang, key)
  for line in io.lines("mod/locale/" .. lang .. "/locale.cfg") do
    local k, v = line:match("^([%w_%-]+)=(.*)$")
    if k == key then return v end
  end
end

TestNotice["test TC#696 과학 구역 알림은 놓은 건물 수와 못 놓은 건물 수를 넘기고 문구가 둘 다 쓴다"] = function()
  local n = { cells = 2, modules = 3, labs = 35, short = 1, placed = 900, failed = 7, unpowered = 2 }
  n.code = "science_placed"
  lu.assertEquals(notice.localise(n), { "afl-notice.science_placed", 2, 3, 35, 1, 900, 7 })
  n.code = "science_unpowered"
  lu.assertEquals(notice.localise(n), { "afl-notice.science_unpowered", 2, 3, 35, 1, 900, 7, 2 })
  for _, lang in ipairs({ "ko", "en" }) do
    for key, top in pairs({ science_placed = 6, science_unpowered = 7 }) do
      local text = notice_text(lang, key)
      for i = 1, top do lu.assertStrContains(text, "__" .. i .. "__", lang .. " " .. key .. " " .. i) end
    end
  end
end

TestNotice["test TC#723 중간재 부족 알림은 품목 아이콘 문자열 하나를 넘기고 문구가 그 자리를 쓴다"] = function()
  local n = { code = "science_lacking", items = "[item=sulfur]" }
  lu.assertEquals(notice.localise(n), { "afl-notice.science_lacking", "[item=sulfur]" })
  for _, lang in ipairs({ "ko", "en" }) do lu.assertStrContains(notice_text(lang, "science_lacking"), "__1__", lang) end
end
