local lu = require("luaunit")
local cursor = require("core.cursor")

TestCursor = {}

TestCursor["test TC#67 커서를 비우지 못하면 쥐여 주지 않고 안내한다"] = function()
  local given = 0
  local ok, err = cursor.give(function() return false end, function() given = given + 1 end)
  lu.assertNil(ok)
  lu.assertEquals(err, "cursor-not-empty")
  lu.assertEquals(given, 0)
end

TestCursor["test TC#67 커서를 비우면 쥐여 준다"] = function()
  local given = 0
  lu.assertTrue(cursor.give(function() return true end, function() given = given + 1 end))
  lu.assertEquals(given, 1)
end

TestCursor["test TC#76 커서 결과는 만든 틱에는 대상이 아니고 뒤 틱에 한 번만 대상이 되며 그때 지워진다"] = function()
  local pending = {}
  cursor.defer(pending, 1, 10, "r1")
  lu.assertEquals(cursor.due(pending, 10), {})
  lu.assertEquals(cursor.due(pending, 11), { { player_index = 1, result = "r1" } })
  lu.assertEquals(cursor.due(pending, 12), {})
  lu.assertNil(pending[1])
end

TestCursor["test TC#76 같은 플레이어는 마지막 결과만, 다른 플레이어는 각각 남는다"] = function()
  local pending = {}
  cursor.defer(pending, 2, 10, "a")
  cursor.defer(pending, 1, 10, "b")
  cursor.defer(pending, 2, 10, "c")
  lu.assertEquals(cursor.due(pending, 11), {
    { player_index = 1, result = "b" },
    { player_index = 2, result = "c" },
  })
end

TestCursor["test TC#76 지우기를 부르면 그 플레이어의 결과만 사라진다"] = function()
  local pending = {}
  cursor.defer(pending, 1, 10, "a")
  cursor.defer(pending, 2, 10, "b")
  cursor.cancel(pending, 1)
  lu.assertEquals(cursor.due(pending, 11), { { player_index = 2, result = "b" } })
end
