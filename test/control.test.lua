local lu = require("luaunit")

TestControl = {}

TestControl["test TC#499 커서 대기열에는 offer 로만 넣고 그 자리는 블록 계획·초반 배치·증기 전력 셋이다"] = function()
  local defers, offers = 0, {}
  for line in io.lines("mod/control.lua") do
    if line:find("cursor.defer(", 1, true) then defers = defers + 1 end
    local where = line:match('gui%.message%(player, "([%w_]+)", cursor%.offer%(storage%.cursor_pending')
    if where then offers[#offers + 1] = where end
  end
  lu.assertEquals(defers, 0)
  table.sort(offers)
  lu.assertEquals(offers, { "early_msg", "plan_msg", "steam_msg" })
end
