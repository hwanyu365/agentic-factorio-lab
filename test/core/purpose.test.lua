local lu = require("luaunit")
local purpose = require("core.purpose")

TestPurpose = {}

local ONE = { { bx = 0, by = 0 } }

TestPurpose["test TC#59 끌기는 저장된 용도의 처리를 한 번 부르고 처리가 이루어지면 용도를 지운다"] = function()
  local players = {}
  for _, name in ipairs({ "rails", "place", "clear" }) do
    purpose.set(players, 1, name)
    lu.assertEquals(purpose.selected(players, 1, { has_grid = true, blocks = ONE }), { run = name })
    purpose.finish(players, 1, true)
    lu.assertEquals(purpose.selected(players, 1, { has_grid = true, blocks = ONE }), { notice = "choose-purpose" })
  end
  purpose.set(players, 1, "origin")
  lu.assertEquals(purpose.selected(players, 1, { has_grid = false, blocks = {} }), { run = "origin" })
end

TestPurpose["test TC#59 용도가 없으면 처리 없이 안내만 낸다"] = function()
  lu.assertEquals(purpose.selected({}, 1, { has_grid = true, blocks = ONE }), { notice = "choose-purpose" })
end

TestPurpose["test TC#59 Shift 끌기는 처리 없이 용도를 지운다"] = function()
  local players = {}
  purpose.set(players, 1, "place")
  purpose.alt_selected(players, 1)
  lu.assertEquals(purpose.selected(players, 1, { has_grid = true, blocks = ONE }), { notice = "choose-purpose" })
end

TestPurpose["test TC#59 커서가 선택 도구가 아니게 되면 용도를 지우고 도구를 들고 있으면 남긴다"] = function()
  local players = {}
  purpose.set(players, 1, "rails")
  purpose.cursor_changed(players, 1, true)
  purpose.set(players, 2, "rails")
  purpose.cursor_changed(players, 2, false)
  lu.assertEquals(purpose.selected(players, 1, { has_grid = true, blocks = ONE }), { run = "rails" })
  lu.assertEquals(purpose.selected(players, 2, { has_grid = true, blocks = ONE }), { notice = "choose-purpose" })
end

TestPurpose["test TC#59 격자가 없거나 블록 목록이 빈 철도·배치·비우기 용도는 처리 없이 안내한다"] = function()
  local players = {}
  for _, name in ipairs({ "rails", "place", "clear" }) do
    purpose.set(players, 1, name)
    lu.assertEquals(purpose.selected(players, 1, { has_grid = false, blocks = ONE }), { notice = "no-grid" })
    lu.assertEquals(purpose.selected(players, 1, { has_grid = true, blocks = {} }), { notice = "no-blocks" })
  end
end

TestPurpose["test TC#544 거부된 끌기는 용도를 남겨 다음 끌기가 그 용도로 처리된다"] = function()
  local players = {}
  for _, name in ipairs({ "rails", "place", "clear" }) do
    purpose.set(players, 1, name)
    lu.assertEquals(purpose.selected(players, 1, { has_grid = false, blocks = ONE }), { notice = "no-grid" })
    lu.assertEquals(purpose.selected(players, 1, { has_grid = true, blocks = {} }), { notice = "no-blocks" })
    lu.assertEquals(purpose.selected(players, 1, { has_grid = true, blocks = ONE }), { run = name })
    purpose.finish(players, 1, false)
    lu.assertEquals(purpose.selected(players, 1, { has_grid = true, blocks = ONE }), { run = name })
    purpose.finish(players, 1, true)
    lu.assertEquals(purpose.selected(players, 1, { has_grid = true, blocks = ONE }), { notice = "choose-purpose" })
  end
end

TestPurpose["test TC#544 원점 찍기는 끌면 용도를 지운다"] = function()
  local players = {}
  purpose.set(players, 1, "origin")
  lu.assertEquals(purpose.selected(players, 1, { has_grid = false, blocks = {} }), { run = "origin" })
  purpose.finish(players, 1, true)
  lu.assertEquals(purpose.selected(players, 1, { has_grid = true, blocks = ONE }), { notice = "choose-purpose" })
end

TestPurpose["test TC#59 정해진 용도 밖의 이름은 저장하지 않는다"] = function()
  local players = {}
  lu.assertFalse(purpose.set(players, 1, "deconstruct"))
  lu.assertEquals(purpose.selected(players, 1, { has_grid = true, blocks = ONE }), { notice = "choose-purpose" })
end

TestPurpose["test TC#645 용도 outpost 는 격자 설정 없이도 끈 범위로 실행된다"] = function()
  local players = {}
  lu.assertTrue(purpose.set(players, 1, "outpost"))
  lu.assertEquals(purpose.selected(players, 1, { has_grid = false, blocks = {} }), { run = "outpost" })
  lu.assertTrue(purpose.set(players, 1, "place"))
  lu.assertEquals(purpose.selected(players, 1, { has_grid = false, blocks = {} }), { notice = "no-grid" })
end
