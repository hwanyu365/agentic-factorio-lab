local lu = require("luaunit")
local validate = require("directive.validate")
local udp = require("directive.udp")

local function ctx()
  return { surfaces = { nauvis = { planet = "nauvis", has_grid = true, blocks = {} } } }
end

local GOOD = { schema = "afl.directive/1", id = "u-1", actions = { { type = "alert", text = "hi" } } }

local function parse(raw)
  if raw == "good" then return GOOD end
  return nil
end

TestDirectiveUdp = {}

TestDirectiveUdp["test TC#36 패킷 하나가 붙여넣기와 같은 검사 함수로 지시서 하나가 된다"] = function()
  local original = validate.inspect
  local seen = {}
  validate.inspect = function(raw, p, c)
    seen[#seen + 1] = raw
    return original(raw, p, c)
  end
  local ok, err = pcall(function()
    local state = udp.new()
    local first = udp.receive(state, "good", parse, ctx())
    local second = udp.receive(state, "{broken", parse, ctx())
    lu.assertEquals(seen, { "good", "{broken" })
    lu.assertEquals(first, original("good", parse, ctx()))
    lu.assertTrue(first.ok)
    lu.assertFalse(second.ok)
    lu.assertEquals(second.error.reason, "bad-json")
  end)
  validate.inspect = original
  if not ok then error(err, 0) end
end

TestDirectiveUdp["test TC#36 수신 상태는 켜짐에서 시작하고 정상 수신 호출 뒤에도 켜짐이다"] = function()
  local state = udp.new()
  lu.assertEquals(state.status, "on")
  local n = 0
  udp.poll(state, function() n = n + 1 end)
  udp.poll(state, function() n = n + 1 end)
  lu.assertEquals(n, 2)
  lu.assertEquals(state.status, "on")
end

TestDirectiveUdp["test TC#37 수신 호출이 오류를 내면 수신 오류 상태가 되고 이후 주기에 부르지 않는다"] = function()
  local state = udp.new()
  local n = 0
  local recv = function()
    n = n + 1
    error("udp disabled")
  end
  udp.poll(state, recv)
  lu.assertEquals(state.status, "error")
  lu.assertEquals(n, 1)
  udp.poll(state, recv)
  udp.poll(state, recv)
  lu.assertEquals(n, 1)
  lu.assertEquals(state.status, "error")
end

TestDirectiveUdp["test TC#37 수신 오류 뒤에도 붙여넣기 검사는 그대로 동작한다"] = function()
  local state = udp.new()
  udp.poll(state, function() error("x") end)
  lu.assertTrue(validate.inspect("good", parse, ctx()).ok)
end
