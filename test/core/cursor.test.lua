local lu = require("luaunit")
local cursor = require("core.cursor")

TestCursor = {}

TestCursor["test TC#67 커서를 비우지 못하면 쥐여 주지 않고 안내한다"] = function()
  local given = 0
  local ok, err = cursor.give(function() return true end, function() return false end, function() given = given + 1 end)
  lu.assertNil(ok)
  lu.assertEquals(err, "cursor-not-empty")
  lu.assertEquals(given, 0)
end

TestCursor["test TC#67 커서를 비우면 쥐여 준다"] = function()
  local given = 0
  lu.assertTrue(cursor.give(function() return true end, function() return true end, function() given = given + 1 end))
  lu.assertEquals(given, 1)
end

TestCursor["test TC#303 커서 스택이 없으면 비우거나 쥐여 주지 않고 no-cursor 를 돌려준다"] = function()
  local cleared, given = 0, 0
  local ok, err = cursor.give(function() return false end,
    function() cleared = cleared + 1; return true end,
    function() given = given + 1 end)
  lu.assertNil(ok)
  lu.assertEquals(err, "no-cursor")
  lu.assertEquals(cleared, 0)
  lu.assertEquals(given, 0)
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

TestCursor["test TC#135 6쪽을 넘는 책은 틱마다 6쪽씩 쪽 순서대로 채우고 서로 다른 쪽만 변환 목록에서 만든다"] = function()
  lu.assertEquals(cursor.PAGES_PER_TICK, 6)
  local pages = { 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2 }
  local rest = cursor.book_start(77)
  lu.assertEquals(cursor.fill(pages, rest), {
    { index = 1, list = 1 }, { index = 2, copy = 1 }, { index = 3, copy = 1 },
    { index = 4, copy = 1 }, { index = 5, copy = 1 }, { index = 6, copy = 1 },
  })
  lu.assertFalse(cursor.book_done(pages, rest))
  lu.assertEquals(cursor.fill(pages, rest), {
    { index = 7, copy = 1 }, { index = 8, copy = 1 }, { index = 9, copy = 1 },
    { index = 10, copy = 1 }, { index = 11, copy = 1 }, { index = 12, list = 2 },
  })
  lu.assertTrue(cursor.book_done(pages, rest))
  lu.assertEquals(rest.item, 77)

  local small = { 1, 2, 1, 1, 1, 1 }
  local r2 = cursor.book_start(5)
  lu.assertEquals(#cursor.fill(small, r2), 6)
  lu.assertTrue(cursor.book_done(small, r2))
end

TestCursor["test TC#135 쥐여 준 책에 채울 쪽이 남으면 다시 넣고, 커서에 그 책이 있으면 다음 처리 때 이어 채운다"] = function()
  local payload = { lists = { "a", "b" }, pages = { 1, 1, 1, 1, 1, 1, 1, 2 } }
  local calls, requeued, reported = {}, {}, {}
  local function give(_, rest)
    calls[#calls + 1] = rest and rest.next or "first"
    if not rest then return { next = 7, filled = { 1 }, item = 9 } end
  end
  local function report(e) reported[#reported + 1] = e end
  local function requeue(r) requeued[#requeued + 1] = r end
  local held = {}
  local function holding(item) held[#held + 1] = item return true end
  cursor.deliver({ payload = payload }, nil, give, report, requeue, holding)
  lu.assertEquals(requeued, { { payload = payload, rest = { next = 7, filled = { 1 }, item = 9 } } })
  cursor.deliver(requeued[1], nil, give, report, requeue, holding)
  lu.assertEquals(calls, { "first", 7 })
  lu.assertEquals(held, { 9 })
  lu.assertEquals(#requeued, 1)
  lu.assertEquals(reported, {})
end

TestCursor["test TC#136 채우는 틱에 커서가 그 책이 아니면 채우지 않고 담긴 쪽 수를 안내하며 다시 넣지 않는다"] = function()
  local payload = { lists = { "a" }, pages = { 1, 1, 1, 1, 1, 1, 1, 1, 1 } }
  local given, requeued, reported = 0, {}, {}
  local result = { payload = payload, rest = { next = 7, filled = { 1 }, item = 9 } }
  cursor.deliver(result, nil, function() given = given + 1 end, function(e) reported[#reported + 1] = e end,
    function(r) requeued[#requeued + 1] = r end, function(item) return item ~= 9 end)
  lu.assertEquals(given, 0)
  lu.assertEquals(requeued, {})
  lu.assertEquals(reported, { { code = "book_incomplete", filled = 6, pages = 9 } })
end

TestCursor["test TC#136 채우는 중인 결과를 지우면 담긴 쪽 수 안내를 돌려주고, 그 밖의 결과는 안내가 없다"] = function()
  local pending = {}
  cursor.defer(pending, 1, 10, { payload = { lists = { "a" }, pages = { 1, 1, 1, 1, 1, 1, 1 } },
    rest = { next = 7, filled = { 1 }, item = 9 } })
  cursor.defer(pending, 2, 10, { payload = { lists = { "a" } } })
  lu.assertEquals(cursor.cancel(pending, 1), { code = "book_incomplete", filled = 6, pages = 7 })
  lu.assertNil(cursor.cancel(pending, 2))
  lu.assertNil(cursor.cancel(pending, 3))
  lu.assertEquals(pending, {})
end

TestCursor["test TC#137 채우는 중 플레이어가 접속 중이 아니면 결과를 남겨 두고, 다시 처리할 수 있을 때 이어 채우며, 플레이어가 없어지면 버린다"] = function()
  local payload = { lists = { "a" }, pages = { 1, 1, 1, 1, 1, 1, 1 } }
  local pending, state, given = {}, false, {}
  local function on()
    if state == "gone" then return nil end
    if not state then return false end
    return function(_, rest) given[#given + 1] = rest.next end, function() end, function() return true end
  end
  cursor.defer(pending, 1, 10, { payload = payload, rest = { next = 7, filled = { 1 }, item = 9 } })
  cursor.defer(pending, 2, 10, { plan = { id = 2 }, kind = "production" })
  cursor.step(pending, 11, function() error("no convert") end, on)
  lu.assertEquals(given, {})
  lu.assertEquals(pending[1].tick, 11)
  lu.assertNil(pending[2])
  state = true
  cursor.step(pending, 12, nil, on)
  lu.assertEquals(given, { 7 })
  lu.assertEquals(pending, {})

  state = "gone"
  cursor.defer(pending, 1, 20, { payload = payload, rest = { next = 7, filled = { 1 }, item = 9 } })
  cursor.step(pending, 21, nil, on)
  lu.assertEquals(pending, {})
end

TestCursor["test TC#333 변환 틱은 결과에 실린 격자를 변환에 넘기고, 격자 없는 결과는 nil 을 넘긴다"] = function()
  local seen = {}
  local function convert(plan, kind, cfg)
    seen[#seen + 1] = { plan = plan, kind = kind, cfg = cfg }
    return { lists = {} }
  end
  local cfg = { origin = { x = -150, y = 40 }, pitch = 100 }
  local function noop() end
  cursor.deliver({ plan = "p", kind = "production", grid = cfg }, convert, noop, noop, noop)
  cursor.deliver({ plan = "q", kind = "production" }, convert, noop, noop, noop)
  lu.assertEquals(seen, {
    { plan = "p", kind = "production", cfg = cfg },
    { plan = "q", kind = "production", cfg = nil },
  })
end

TestCursor["test TC#334 변환 틱은 결과에 실린 계획 번호를 변환에 넘긴다"] = function()
  local seen
  local function convert(_, _, _, id)
    seen = id
    return { lists = {} }
  end
  local function noop() end
  cursor.deliver({ plan = "p", kind = "production", grid = {}, id = 5 }, convert, noop, noop, noop)
  lu.assertEquals(seen, 5)
end

TestCursor["test TC#497 offer 는 결과를 대기열에 넣고 계산 결과 아래에 강제 놓기 안내를 붙인 결과 줄을 돌려준다"] = function()
  local pending = {}
  local view = { "afl-steam.result", 1, 2, 3, 4, 5, 6, 7 }
  lu.assertEquals(cursor.offer(pending, 1, 10, "r1", view),
    { "", view, "\n", { "afl-notice.cursor_force_place" } })
  lu.assertEquals(cursor.due(pending, 10), {})
  lu.assertEquals(cursor.due(pending, 11), { { player_index = 1, result = "r1" } })
end

TestCursor["test TC#497 offer 는 계산 결과가 없으면 강제 놓기 안내만 돌려준다"] = function()
  local pending = {}
  lu.assertEquals(cursor.offer(pending, 2, 10, "r2"), { "afl-notice.cursor_force_place" })
  lu.assertEquals(cursor.due(pending, 11), { { player_index = 2, result = "r2" } })
end
