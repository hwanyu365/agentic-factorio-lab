local lu = require("luaunit")
local preview = require("core.preview")
local grid = require("core.grid")

TestPreview = {}

local CFG = { origin = { x = 0, y = 0 }, pitch = 100 }

local function area(x1, y1, x2, y2)
  return { left_top = { x = x1, y = y1 }, right_bottom = { x = x2, y = y2 } }
end

local function ctx(over)
  local c = {
    surface = 1, grid = CFG, area = area(10, 10, 190, 190), epoch = 5,
    entry = function() return nil end, busy = function() return false end,
  }
  for k, v in pairs(over or {}) do c[k] = v end
  return c
end

local function needed(count, over)
  local n = { count = count, epoch = 5, surface = 1, origin = { x = 0, y = 0 }, pitch = 100 }
  for k, v in pairs(over or {}) do n[k] = v end
  return n
end

local function block_box(bx, by)
  return { left_top = { x = bx * 100, y = by * 100 }, right_bottom = { x = bx * 100 + 100, y = by * 100 + 100 } }
end

TestPreview["test TC#466 원점 찍기는 원점 함수와 같은 원점의 2×2 칸과 좌표를 경고 없이 낸다"] = function()
  local a = area(31, 47, 250, 260)
  local m = preview.model("origin", ctx({ area = a }))
  local o = grid.origin_from_area(a)
  lu.assertEquals(m.boxes, { { left_top = { x = o.x, y = o.y }, right_bottom = { x = o.x + 2, y = o.y + 2 } } })
  lu.assertEquals(m.label, { code = "preview_origin", x = 30, y = 46 })
  lu.assertFalse(m.warn)
end

TestPreview["test TC#466 원점 찍기는 격자가 없어도 낸다"] = function()
  local m = preview.model("origin", ctx({ grid = false }))
  lu.assertEquals(m.label, { code = "preview_origin", x = 10, y = 10 })
end

TestPreview["test TC#466 철도는 범위의 모든 블록을 내고 16 블록까지 경고하지 않는다"] = function()
  local m = preview.model("rails", ctx({ area = area(10, 10, 390, 390) }))
  lu.assertEquals(#m.boxes, 16)
  lu.assertEquals(m.boxes[1], block_box(0, 0))
  lu.assertEquals(m.boxes[2], block_box(1, 0))
  lu.assertEquals(m.label, { code = "preview_rails", count = 16 })
  lu.assertFalse(m.warn)
end

TestPreview["test TC#466 철도는 17 블록부터 경고한다"] = function()
  local m = preview.model("rails", ctx({ area = area(10, 10, 1690, 90) }))
  lu.assertEquals(m.label, { code = "preview_rails", count = 17 })
  lu.assertTrue(m.warn)
end

local function occupied(set)
  return function(bx, by) return set[bx .. "," .. by] and {} or nil end
end

TestPreview["test TC#466 배치는 블록 항목이 없는 블록만 내고 후보 수가 필요 수보다 적으면 경고한다"] = function()
  local m = preview.model("place", ctx({ entry = occupied({ ["0,0"] = true, ["1,1"] = true }), needed = needed(3) }))
  lu.assertEquals(m.boxes, { block_box(1, 0), block_box(0, 1) })
  lu.assertEquals(m.label, { code = "preview_place_needed", candidates = 2, needed = 3 })
  lu.assertTrue(m.warn)
  local enough = preview.model("place", ctx({ needed = needed(4) }))
  lu.assertEquals(enough.label, { code = "preview_place_needed", candidates = 4, needed = 4 })
  lu.assertFalse(enough.warn)
end

TestPreview["test TC#466 배치는 필요 수 기록이 없거나 해금 번호·표면·격자가 다르면 필요 수 없이 경고하지 않는다"] = function()
  local stale = {
    false,
    needed(9, { epoch = 4 }),
    needed(9, { surface = 2 }),
    needed(9, { origin = { x = 2, y = 0 } }),
    needed(9, { origin = { x = 0, y = 2 } }),
    needed(9, { pitch = 120 }),
  }
  for i, n in ipairs(stale) do
    local m = preview.model("place", ctx({ needed = n or nil }))
    lu.assertEquals(m.label, { code = "preview_place", candidates = 4 }, "case " .. i)
    lu.assertFalse(m.warn, "case " .. i)
  end
end

TestPreview["test TC#466 비우기는 블록 항목이 있는 블록만 내고 진행 중 작업 블록이 있으면 경고한다"] = function()
  local entry = occupied({ ["1,0"] = true, ["0,1"] = true })
  local m = preview.model("clear", ctx({ entry = entry }))
  lu.assertEquals(m.boxes, { block_box(1, 0), block_box(0, 1) })
  lu.assertEquals(m.label, { code = "preview_clear", count = 2 })
  lu.assertFalse(m.warn)
  local busy = preview.model("clear", ctx({ entry = entry, busy = function(b) return b.bx == 0 and b.by == 1 end }))
  lu.assertTrue(busy.warn)
  local idle = preview.model("clear", ctx({ entry = entry, busy = function(b) return b.bx == 0 and b.by == 0 end }))
  lu.assertFalse(idle.warn)
end

TestPreview["test TC#466 격자가 없으면 테두리 없이 격자 없음을 경고한다"] = function()
  for _, name in ipairs({ "rails", "place", "clear" }) do
    local m = preview.model(name, ctx({ grid = false }))
    lu.assertEquals(m.boxes, {}, name)
    lu.assertEquals(m.label, { code = "preview_no_grid" }, name)
    lu.assertTrue(m.warn, name)
  end
end

TestPreview["test TC#466 용도가 없거나 범위에 블록이 없으면 그리지 않는다"] = function()
  lu.assertNil(preview.model(nil, ctx()))
  lu.assertNil(preview.model("rails", ctx({ area = area(100, 10, 100, 90) })))
end

TestPreview["test TC#467 256 블록을 넘으면 조회 함수를 부르지 않고 범위 상자와 블록 수만 내며 경고한다"] = function()
  local called = false
  local function spy() called = true end
  for _, name in ipairs({ "rails", "place", "clear" }) do
    local m = preview.model(name, ctx({ area = area(10, 10, 1690, 1590), entry = spy, busy = spy, needed = needed(1) }))
    lu.assertEquals(m.boxes, {}, name)
    lu.assertEquals(m.outer, { left_top = { x = 0, y = 0 }, right_bottom = { x = 1700, y = 1600 } }, name)
    lu.assertEquals(m.label, { code = "preview_too_many", count = 272 }, name)
    lu.assertTrue(m.warn, name)
  end
  lu.assertFalse(called)
  local at_cap = preview.model("clear", ctx({ area = area(10, 10, 1590, 1590), entry = spy }))
  lu.assertEquals(at_cap.label, { code = "preview_clear", count = 0 })
  lu.assertTrue(called)
end

TestPreview["test TC#467 열쇠는 용도·표면·격자·블록 범위가 같으면 같고 하나라도 다르면 다르다"] = function()
  local base = preview.model("rails", ctx()).key
  local gx = { origin = { x = 2, y = 0 }, pitch = 100 }
  local gy = { origin = { x = 0, y = 2 }, pitch = 100 }
  lu.assertEquals(preview.model("rails", ctx({ area = area(50, 20, 120, 101) })).key, base)
  local differ = {
    preview.model("clear", ctx({ entry = occupied({ ["0,0"] = true }) })).key,
    preview.model("rails", ctx({ surface = 2 })).key,
    preview.model("rails", ctx({ grid = gx, area = area(12, 10, 192, 190) })).key,
    preview.model("rails", ctx({ grid = gy, area = area(10, 12, 190, 192) })).key,
    preview.model("rails", ctx({ grid = { origin = { x = 0, y = 0 }, pitch = 120 } })).key,
    preview.model("rails", ctx({ area = area(10, 10, 290, 190) })).key,
    preview.model("rails", ctx({ area = area(-10, 10, 190, 190) })).key,
  }
  for i, k in ipairs(differ) do lu.assertNotEquals(k, base, "case " .. i) end
  lu.assertEquals(preview.model("origin", ctx({ area = area(30, 46, 40, 50) })).key,
    preview.model("origin", ctx({ area = area(31, 47, 90, 90) })).key)
  lu.assertNotEquals(preview.model("origin", ctx({ area = area(32, 46, 40, 50) })).key,
    preview.model("origin", ctx({ area = area(31, 47, 90, 90) })).key)
end

TestPreview["test TC#467 놓을 때의 블록 목록은 블록 범위 함수의 범위를 (by, bx) 순으로 편 것이다"] = function()
  local cases = { area(10, 10, 390, 290), area(-150, -50, 100, 200), area(100, 0, 200, 100), area(100, 10, 100, 90) }
  for _, a in ipairs(cases) do
    local x1, y1, x2, y2 = grid.block_range(CFG, a)
    local expect = {}
    for by = y1, y2 do
      for bx = x1, x2 do expect[#expect + 1] = { bx = bx, by = by } end
    end
    lu.assertEquals(grid.blocks_in_area(CFG, a), expect)
  end
end

local function ev(kind, over)
  local e = { kind = kind, tool = true, select = true, key = "k1" }
  for k, v in pairs(over or {}) do e[k] = v end
  return e
end

TestPreview["test TC#468 시작·영역 바뀜은 열쇠가 바뀔 때만 그리고 같으면 그대로 둔다"] = function()
  for _, kind in ipairs({ "start", "change" }) do
    lu.assertEquals(preview.step(nil, ev(kind)), "draw", kind)
    lu.assertEquals(preview.step("k0", ev(kind)), "draw", kind)
    lu.assertEquals(preview.step("k1", ev(kind)), "keep", kind)
  end
end

TestPreview["test TC#468 Shift 선택 모드·nil 모델의 시작·영역 바뀜은 지운다"] = function()
  for _, kind in ipairs({ "start", "change" }) do
    lu.assertEquals(preview.step("k1", ev(kind, { select = false })), "clear", kind)
    lu.assertEquals(preview.step("k1", ev(kind, { key = false })), "clear", kind)
  end
end

TestPreview["test TC#468 놓음·Shift 놓음·취소·표면 옮김·떠남은 지운다"] = function()
  for _, kind in ipairs({ "selected", "alt_selected", "cancel", "surface", "left" }) do
    lu.assertEquals(preview.step("k1", ev(kind)), "clear", kind)
  end
end

TestPreview["test TC#468 커서 바뀜은 선택 도구를 들고 있으면 두고 아니면 지운다"] = function()
  lu.assertEquals(preview.step("k1", { kind = "cursor", holding = true }), "keep")
  lu.assertEquals(preview.step("k1", { kind = "cursor", holding = false }), "clear")
end

TestPreview["test TC#468 아이템이 선택 도구가 아닌 영역 이벤트는 그대로 둔다"] = function()
  for _, kind in ipairs({ "start", "change", "cancel", "selected", "alt_selected" }) do
    lu.assertEquals(preview.step("k1", ev(kind, { tool = false, key = "k2" })), "keep", kind)
  end
end
