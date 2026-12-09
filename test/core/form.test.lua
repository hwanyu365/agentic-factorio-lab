local lu = require("luaunit")
local form = require("core.form")

TestForm = {}

TestForm["test TC#481 블록 계획 탭 보일 입력은 종류 값 하나로 정한다"] = function()
  lu.assertEquals(form.inputs("production"), { recipe = true, product = true })
  lu.assertEquals(form.inputs("mining"), { resource = true })
  lu.assertEquals(form.inputs("power"), {})
  lu.assertEquals(form.inputs("nuclear"), {})
  lu.assertEquals(form.inputs("depot"), {})
end

TestForm["test TC#484 붙여넣기 안내는 글상자가 비었거나 공백뿐이고 결과가 보이지 않을 때만 보인다"] = function()
  lu.assertTrue(form.directive_hint("", false))
  lu.assertTrue(form.directive_hint(nil, false))
  lu.assertTrue(form.directive_hint(" \n\t", false))
  lu.assertFalse(form.directive_hint("{", false))
  lu.assertFalse(form.directive_hint("", true))
  lu.assertFalse(form.directive_hint(" x ", true))
end

TestForm["test TC#504 표 아이콘 칸 툴팁은 그 종류에 원형이 있을 때만 ElemID 다"] = function()
  local protos = {
    item = { ["transport-belt"] = {} }, fluid = { water = {} }, entity = { ["assembling-machine-2"] = {} },
  }
  lu.assertEquals(form.elem_tip("item", "transport-belt", protos), { type = "item", name = "transport-belt" })
  lu.assertEquals(form.elem_tip("fluid", "water", protos), { type = "fluid", name = "water" })
  lu.assertEquals(form.elem_tip("entity", "assembling-machine-2", protos),
    { type = "entity", name = "assembling-machine-2" })
  lu.assertNil(form.elem_tip("item", "water", protos))
  lu.assertNil(form.elem_tip("fluid", "transport-belt", protos))
  lu.assertNil(form.elem_tip("tile", "water", protos))
  lu.assertNil(form.elem_tip("item", nil, protos))
end

TestForm["test TC#513 미리보기 줄은 동작 종류마다 번호·종류·대상을 담는다"] = function()
  lu.assertEquals(form.directive_item({
    index = 1, type = "place_block", surface = "nauvis", bx = 3, by = -1,
    kind = "production", recipe = "iron-plate", per_minute = 900,
  }), { "", "1. place_block nauvis (3, -1) [recipe=iron-plate] ", { "afl-gui.directive-rate", "900" } })
  lu.assertEquals(form.directive_item({
    index = 2, type = "place_block", surface = "nauvis", bx = 0, by = 0,
    kind = "production", recipe = "oil-processing", product = "petroleum-gas", per_minute = 12.5,
  }), {
    "", "2. place_block nauvis (0, 0) [recipe=oil-processing] [fluid=petroleum-gas] ",
    { "afl-gui.directive-rate", "12.5" },
  })
  lu.assertEquals(form.directive_item({
    index = 3, type = "place_block", surface = "vulcanus", bx = 0, by = 0,
    kind = "mining", resource = "tungsten-ore", per_minute = 60,
  }), { "", "3. place_block vulcanus (0, 0) [entity=tungsten-ore] ", { "afl-gui.directive-rate", "60" } })
  lu.assertEquals(form.directive_item({ index = 4, type = "place_rails", surface = "nauvis", count = 2 }),
    { "", "4. place_rails nauvis ", { "afl-gui.directive-blocks", 2 } })
  lu.assertEquals(form.directive_item({ index = 5, type = "mark_upgrade", surface = "nauvis", bx = 1, by = 2 }),
    { "", "5. mark_upgrade nauvis (1, 2)" })
  lu.assertEquals(form.directive_item({ index = 6, type = "mark_deconstruct", surface = "nauvis", bx = 1, by = 2 }),
    { "", "6. mark_deconstruct nauvis (1, 2)" })
  lu.assertEquals(form.directive_item({
    index = 7, type = "map_pin", surface = "nauvis", position = { x = 10.5, y = -3 }, text = "여기",
  }), { "", "7. map_pin nauvis (10.5, -3): 여기" })
  lu.assertEquals(form.directive_item({ index = 8, type = "todo", text = "철판 증설" }), { "", "8. todo: 철판 증설" })
  lu.assertEquals(form.directive_item({ index = 9, type = "alert", text = "구리 부족" }), { "", "9. alert: 구리 부족" })
end

TestForm["test TC#513 숫자는 정수 또는 소수 둘째 자리까지이고 끝의 0 은 지운다"] = function()
  local function pin(x, y)
    local item = { index = 1, type = "map_pin", surface = "s", position = { x = x, y = y }, text = "t" }
    return form.directive_item(item)[2]
  end
  lu.assertEquals(pin(1000000, -1000000), "1. map_pin s (1000000, -1000000): t")
  lu.assertEquals(pin(0.125, 2.10), "1. map_pin s (0.13, 2.1): t")
  lu.assertEquals(pin(-0.001, 3.999), "1. map_pin s (0, 4): t")
  lu.assertEquals(form.directive_item({
    index = 1, type = "place_block", surface = "s", bx = 0, by = 0, kind = "production", recipe = "r", per_minute = 0.5,
  })[3], { "afl-gui.directive-rate", "0.5" })
end

TestForm["test TC#513 식별자 글자가 아닌 이름은 아이콘 태그 없이 글자 그대로 보인다"] = function()
  lu.assertEquals(form.directive_item({
    index = 1, type = "place_block", surface = "s", bx = 0, by = 0,
    kind = "production", recipe = "x][img=utility/warning_icon", product = "a b", per_minute = 1,
  }), { "", "1. place_block s (0, 0) x]［img=utility/warning_icon a b ", { "afl-gui.directive-rate", "1" } })
end

TestForm["test TC#513 대상 값이 없는 항목은 번호·종류만 담는다"] = function()
  lu.assertEquals(form.directive_item({ index = 1, type = "todo" }), { "", "1. todo" })
  lu.assertEquals(form.directive_item({ index = 2, type = "place_rails", surface = "nauvis" }),
    { "", "2. place_rails nauvis" })
  lu.assertEquals(form.directive_item({ index = 3, type = "place_block", surface = "nauvis", bx = 1, by = 2 }),
    { "", "3. place_block nauvis (1, 2)" })
  lu.assertEquals(form.directive_item({ index = 4, type = "map_pin", surface = "nauvis" }), { "", "4. map_pin nauvis" })
end

TestForm["test TC#517 지시서 문자열의 대괄호는 전각으로 바뀌어 완전한 태그도 열리지 않는다"] = function()
  lu.assertEquals(form.directive_item({
    index = 1, type = "place_block", surface = "[virtual-signal=signal-A]", bx = 0, by = 0,
    kind = "production", recipe = "[img=utility/warning_icon]", product = "[fluid=water]", per_minute = 1,
  }), {
    "", "1. place_block ［virtual-signal=signal-A] (0, 0) ［img=utility/warning_icon] ［fluid=water] ",
    { "afl-gui.directive-rate", "1" },
  })
  lu.assertEquals(form.directive_item({ index = 2, type = "todo", text = "[color=0,0,0,0]x[/color] [[img=a]" }),
    { "", "2. todo: ［color=0,0,0,0]x［/color] ［［img=a]" })
  lu.assertEquals(form.directive_item({
    index = 3, type = "map_pin", surface = "nauvis", position = { x = 1, y = 2 }, text = "[item=iron-plate]",
  }), { "", "3. map_pin nauvis (1, 2): ［item=iron-plate]" })
end

TestForm["test TC#517 아이콘 종류는 kind 와 무관하게 실린 필드로 정한다"] = function()
  lu.assertEquals(form.directive_item({
    index = 1, type = "place_block", surface = "s", bx = 0, by = 0,
    kind = "smelting", recipe = "iron-plate", per_minute = 1,
  })[2], "1. place_block s (0, 0) [recipe=iron-plate] ")
  lu.assertEquals(form.directive_item({
    index = 2, type = "place_block", surface = "s", bx = 0, by = 0, resource = "iron-ore", per_minute = 1,
  })[2], "2. place_block s (0, 0) [entity=iron-ore] ")
end

TestForm["test TC#547 주 버튼은 커서이고 채굴이 아닐 때만 커서 버튼이다"] = function()
  lu.assertTrue(form.place_cursor("production", true))
  lu.assertTrue(form.place_cursor("power", true))
  lu.assertFalse(form.place_cursor("mining", true))
  lu.assertFalse(form.place_cursor("production", false))
  lu.assertFalse(form.place_cursor("mining", false))
end

TestForm["test TC#548 결과 제공 드롭다운은 채굴에서만 꺼진다"] = function()
  lu.assertFalse(form.delivery_enabled("mining"))
  for _, kind in ipairs({ "production", "power", "nuclear", "depot" }) do
    lu.assertTrue(form.delivery_enabled(kind))
  end
end

TestForm["test TC#561 결과 제공 툴팁은 채굴이면 이유, 그 밖이면 두 값의 차이다"] = function()
  lu.assertEquals(form.delivery_tip("mining"), "afl-gui.delivery-mining")
  for _, kind in ipairs({ "production", "power", "nuclear", "depot" }) do
    lu.assertEquals(form.delivery_tip(kind), "afl-gui.delivery-tip")
  end
end

TestForm["test TC#549 목표 칸 단위는 종류마다 하나다"] = function()
  lu.assertEquals(form.target_unit("production"), "rate")
  lu.assertEquals(form.target_unit("mining"), "mining-rate")
  lu.assertEquals(form.target_unit("power"), "mw")
  lu.assertEquals(form.target_unit("nuclear"), "mw")
  lu.assertEquals(form.target_unit("depot"), "trains")
end

TestForm["test TC#554 주 버튼 툴팁 키는 이름 키와 같은 분기를 따른다"] = function()
  lu.assertEquals({ form.place_keys("production", true) }, { "afl-gui.place-cursor", "afl-gui.place-cursor-tip" })
  lu.assertEquals({ form.place_keys("production", false) }, { "afl-gui.place-ghost", "afl-gui.place-ghost-tip" })
  lu.assertEquals({ form.place_keys("mining", true) }, { "afl-gui.place-ghost", "afl-gui.place-ghost-tip" })
end

TestForm["test TC#607 빈 목표는 채굴만 받고 0 이하 목표는 모든 종류에서 거부된다"] = function()
  lu.assertNil(form.target_error("mining", nil))
  for _, kind in ipairs({ "production", "power", "nuclear", "depot" }) do
    lu.assertEquals(form.target_error(kind, nil), { code = "bad_target" })
  end
  for _, kind in ipairs({ "production", "mining", "power", "nuclear", "depot" }) do
    lu.assertEquals(form.target_error(kind, 0), { code = "bad_target" })
    lu.assertEquals(form.target_error(kind, -5), { code = "bad_target" })
    lu.assertNil(form.target_error(kind, 60))
  end
end
