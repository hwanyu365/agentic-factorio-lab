local lu = require("luaunit")
local memo = require("core.memo")

TestMemo = {}

local function parts(over)
  local p = {
    kind = "production", recipe = "iron-gear-wheel", target = 4000, surface = 1, force = "player", epoch = 3,
    grid = { origin = { x = 0, y = 0 }, pitch = 100, cars = 4, car_gap = 7 },
  }
  for k, v in pairs(over or {}) do p[k] = v end
  return p
end

TestMemo["test TC#128 요청·표면·세력·격자·해금 번호가 모두 같으면 직전 생성 결과를 다시 쓴다"] = function()
  local cache, calls = {}, 0
  local function make() calls = calls + 1 return { n = calls } end
  local a = memo.get(cache, memo.key(parts()), make)
  local b = memo.get(cache, memo.key(parts()), make)
  lu.assertIs(a, b)
  lu.assertEquals(calls, 1)
end

TestMemo["test TC#128 열쇠 값이 하나라도 다르면 새로 생성한다"] = function()
  local changes = {
    { kind = "mining" }, { recipe = "copper-cable" }, { target = 4001 }, { surface = 2 }, { force = "enemy" },
    { epoch = 4 }, { grid = { origin = { x = 2, y = 0 }, pitch = 100, cars = 4, car_gap = 7 } },
    { grid = { origin = { x = 0, y = 0 }, pitch = 100, cars = 2, car_gap = 7 } },
  }
  for _, over in ipairs(changes) do
    local cache, calls = {}, 0
    local function make() calls = calls + 1 return { n = calls } end
    memo.get(cache, memo.key(parts()), make)
    memo.get(cache, memo.key(parts(over)), make)
    lu.assertEquals(calls, 2)
  end
end

TestMemo["test TC#128 생성이 실패하면 저장하지 않아 다음 호출에서 다시 생성한다"] = function()
  local cache, calls = {}, 0
  local function make() calls = calls + 1 return nil, { code = "no_machine" } end
  local plan, err = memo.get(cache, memo.key(parts()), make)
  lu.assertNil(plan)
  lu.assertEquals(err, { code = "no_machine" })
  memo.get(cache, memo.key(parts()), make)
  lu.assertEquals(calls, 2)
end

TestMemo["test TC#367 생성 열쇠는 요청의 종류·레시피·자원·목표량·싣는 유체와 표면·세력·해금 번호·격자로만 정해진다"] = function()
  local grid = { origin = { x = 0, y = 0 }, pitch = 100, cars = 4, car_gap = 7 }
  local request = { kind = "production", recipe = "iron-gear-wheel", target = 4000 }
  local base = memo.plan_key(request, 1, "player", 3, grid)
  local cursor = { kind = "production", recipe = "iron-gear-wheel", target = 4000, cursor = true }
  lu.assertEquals(memo.plan_key(cursor, 1, "player", 3, grid), base)
  local changes = {
    { { kind = "mining", recipe = "iron-gear-wheel", target = 4000 }, 1, "player", 3, grid },
    { { kind = "production", recipe = "copper-cable", target = 4000 }, 1, "player", 3, grid },
    { { kind = "production", recipe = "iron-gear-wheel", resource = "iron-ore", target = 4000 }, 1, "player", 3, grid },
    { { kind = "production", recipe = "iron-gear-wheel", target = 4001 }, 1, "player", 3, grid },
    { { kind = "production", recipe = "iron-gear-wheel", target = 4000, product = "heavy-oil" }, 1, "player", 3, grid },
    { request, 2, "player", 3, grid },
    { request, 1, "enemy", 3, grid },
    { request, 1, "player", 4, grid },
    { request, 1, "player", 3, { origin = { x = 0, y = 0 }, pitch = 100, cars = 2, car_gap = 7 } },
  }
  for i, c in ipairs(changes) do
    lu.assertNotEquals(memo.plan_key(c[1], c[2], c[3], c[4], c[5]), base, i)
  end
end

TestMemo["test TC#450 인자별 기억 함수는 인자마다 원래 함수를 한 번만 부르고 nil 결과도 기억한다"] = function()
  local calls = {}
  local f = memo.each(function(arg)
    calls[arg] = (calls[arg] or 0) + 1
    if arg == "none" then return nil end
    return { arg = arg }
  end)
  local a = f("petroleum-gas")
  lu.assertIs(f("petroleum-gas"), a)
  lu.assertEquals(a, { arg = "petroleum-gas" })
  lu.assertNil(f("none"))
  lu.assertNil(f("none"))
  lu.assertEquals(f("heavy-oil"), { arg = "heavy-oil" })
  lu.assertEquals(calls, { ["petroleum-gas"] = 1, none = 1, ["heavy-oil"] = 1 })
end
