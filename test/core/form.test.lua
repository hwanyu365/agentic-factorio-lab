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
