local lu = require("luaunit")
local bp = require("adapter.bp")

TestAdapterBp = {}

local function fake(result)
  local st = { calls = {} }
  function st.import_stack(s)
    st.calls[#st.calls + 1] = s
    return result
  end
  return st
end

TestAdapterBp["test TC#640 키의 청사진 문자열을 스택에 불러오고 결과 0 만 성공으로 본다"] = function()
  local ok = fake(0)
  lu.assertTrue(bp.import(ok, "mixed_straight"))
  lu.assertEquals(ok.calls, { require("core.bp_catalog").get("mixed_straight").string })
  lu.assertFalse(bp.import(fake(1), "mixed_straight"))
  lu.assertFalse(bp.import(fake(-1), "mixed_straight"))
  local none = fake(0)
  lu.assertFalse(bp.import(none, "no_such_blueprint"))
  lu.assertEquals(#none.calls, 0)
end
