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
