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

TestCursor["test TC#130 변환 틱에는 변환 결과를 다시 넣고 다음 처리 때 쥐여 주며, 변환이 실패하면 쥐여 주지 않고 사유를 알린다"] = function()
  local result = { plan = { id = 1 }, kind = "production" }
  local got, given, reported, requeued = {}, {}, {}, {}
  local function convert(plan, kind)
    got[#got + 1] = { plan = plan, kind = kind }
    return { pages = 1 }
  end
  local function give(p) given[#given + 1] = p end
  local function report(e) reported[#reported + 1] = e end
  local function requeue(r) requeued[#requeued + 1] = r end
  cursor.deliver(result, convert, give, report, requeue)
  lu.assertEquals(got, { { plan = { id = 1 }, kind = "production" } })
  lu.assertEquals(given, {})
  lu.assertEquals(reported, {})
  lu.assertEquals(requeued, { { payload = { pages = 1 } } })

  cursor.deliver(requeued[1], convert, give, report, requeue)
  lu.assertEquals(#got, 1)
  lu.assertEquals(given, { { pages = 1 } })
  lu.assertEquals(#requeued, 1)

  cursor.deliver(result, function() return nil, { code = "too_many_pages" } end, give, report, requeue)
  lu.assertEquals(#given, 1)
  lu.assertEquals(#requeued, 1)
  lu.assertEquals(reported, { { code = "too_many_pages" } })
end

TestCursor["test TC#130 처리 주기에 맞춰 변환 결과를 다시 넣고 다음 틱에 쥐여 주며, 받을 플레이어가 없으면 버린다"] = function()
  local pending, given, reported = {}, {}, {}
  local function convert(plan) return { from = plan.id } end
  local function on(index)
    if index == 3 then return nil end
    return function(p) given[#given + 1] = { index, p } end, function(e) reported[#reported + 1] = { index, e } end
  end
  cursor.defer(pending, 1, 10, { plan = { id = 1 }, kind = "production" })
  cursor.defer(pending, 3, 10, { plan = { id = 3 }, kind = "production" })
  cursor.step(pending, 10, convert, on)
  lu.assertEquals(given, {})
  cursor.step(pending, 11, convert, on)
  lu.assertEquals(given, {})
  lu.assertEquals(pending[3], nil)
  lu.assertEquals(pending[1].tick, 11)
  cursor.step(pending, 11, convert, on)
  lu.assertEquals(given, {})
  cursor.step(pending, 12, convert, on)
  lu.assertEquals(given, { { 1, { from = 1 } } })
  lu.assertEquals(pending, {})
  lu.assertEquals(reported, {})
end
