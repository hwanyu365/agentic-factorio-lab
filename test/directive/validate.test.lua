local lu = require("luaunit")
local validate = require("directive.validate")

local function ctx()
  return {
    surfaces = {
      nauvis = { planet = "nauvis", has_grid = true, blocks = { [1] = { [2] = { kind = "production" } } } },
      vulcanus = { planet = "vulcanus", has_grid = true, blocks = {} },
      fulgora = { planet = "fulgora", has_grid = true, blocks = {} },
      gleba = { planet = "gleba", has_grid = true, blocks = {} },
      frozen = { planet = "aquilo", has_grid = true, blocks = {} },
      platform = { has_grid = true, blocks = {} },
      bare = { planet = "nauvis", has_grid = false, blocks = {} },
    },
  }
end

local function directive()
  return {
    schema = "afl.directive/1",
    id = "2026-12-05-01",
    actions = {
      {
        type = "place_block", surface = "nauvis", bx = 3, by = -1,
        kind = "production", recipe = "iron-plate", per_minute = 900,
      },
      {
        type = "place_block", surface = "vulcanus", bx = 0, by = 0,
        kind = "mining", resource = "tungsten-ore", per_minute = 60,
      },
      { type = "place_rails", surface = "nauvis", blocks = { { bx = 3, by = -1 }, { bx = 4, by = -1 } } },
      { type = "mark_upgrade", surface = "nauvis", bx = 1, by = 2 },
      { type = "map_pin", surface = "nauvis", position = { x = 10.5, y = -3 }, text = "여기" },
      { type = "todo", text = "철판 증설" },
      { type = "alert", text = "구리 부족" },
      { type = "mark_deconstruct", surface = "nauvis", bx = 1, by = 2 },
    },
  }
end

local function assert_rejected(d, path, reason)
  local ok, err = validate.check(d, ctx())
  lu.assertNil(ok)
  lu.assertNotNil(err)
  lu.assertEquals(err.path, path)
  lu.assertEquals(err.reason, reason)
end

local function bytes(n, ch)
  return string.rep(ch or "a", n)
end

TestDirectiveValidate = {}

TestDirectiveValidate["test TC#34 올바른 지시서는 검사를 통과하고 동작마다 미리보기 항목이 생긴다"] = function()
  local d = directive()
  local ok, err = validate.check(d, ctx())
  lu.assertTrue(ok)
  lu.assertNil(err)

  local result = validate.inspect("{}", function() return directive() end, ctx())
  lu.assertTrue(result.ok)
  lu.assertEquals(#result.preview, #d.actions)
  lu.assertEquals(result.preview[1], {
    index = 1, type = "place_block", surface = "nauvis", bx = 3, by = -1, approval = "button",
    kind = "production", recipe = "iron-plate", per_minute = 900,
  })
  lu.assertEquals(result.preview[6], { index = 6, type = "todo", approval = "button", text = "철판 증설" })
  lu.assertEquals(result.preview[8].approval, "item")
end

TestDirectiveValidate["test TC#512 미리보기 항목은 동작마다 승인 판단에 쓸 대상 값을 싣는다"] = function()
  local d = directive()
  d.actions[1].product = "steam"
  local result = validate.inspect("{}", function() return d end, ctx())
  lu.assertTrue(result.ok)
  local p = result.preview
  lu.assertEquals(p[1], {
    index = 1, type = "place_block", surface = "nauvis", bx = 3, by = -1, approval = "button",
    kind = "production", recipe = "iron-plate", product = "steam", per_minute = 900,
  })
  lu.assertEquals(p[2], {
    index = 2, type = "place_block", surface = "vulcanus", bx = 0, by = 0, approval = "button",
    kind = "mining", resource = "tungsten-ore", per_minute = 60,
  })
  lu.assertEquals(p[3], { index = 3, type = "place_rails", surface = "nauvis", approval = "button", count = 2 })
  lu.assertEquals(p[4], { index = 4, type = "mark_upgrade", surface = "nauvis", bx = 1, by = 2, approval = "button" })
  lu.assertEquals(p[5], {
    index = 5, type = "map_pin", surface = "nauvis", approval = "button", position = { x = 10.5, y = -3 }, text = "여기",
  })
  lu.assertEquals(p[6], { index = 6, type = "todo", approval = "button", text = "철판 증설" })
  lu.assertEquals(p[7], { index = 7, type = "alert", approval = "button", text = "구리 부족" })
  lu.assertEquals(p[8], { index = 8, type = "mark_deconstruct", surface = "nauvis", bx = 1, by = 2, approval = "item" })
  lu.assertFalse(p[5].position == d.actions[5].position)
end

TestDirectiveValidate["test TC#35 파서가 nil 을 돌려주면 JSON 깨짐으로 전체 거부"] = function()
  local d, err = validate.check_raw("{broken", function() return nil end)
  lu.assertNil(d)
  lu.assertEquals(err, { path = "", reason = "bad-json" })

  local result = validate.inspect("{broken", function() return nil end, ctx())
  lu.assertFalse(result.ok)
  lu.assertEquals(result.error.reason, "bad-json")
end

TestDirectiveValidate["test TC#35 파싱 결과가 객체가 아니면 전체 거부"] = function()
  local _, err = validate.check(5, ctx())
  lu.assertEquals(err, { path = "", reason = "wrong-type" })
end

TestDirectiveValidate["test TC#35 스키마 불일치는 첫 오류의 경로와 이유로 전체 거부"] = function()
  local d = directive()
  d.actions[3].surface = 7
  d.actions[5].text = ""
  assert_rejected(d, "actions[3].surface", "wrong-type")

  local result = validate.inspect("{}", function() return d end, ctx())
  lu.assertFalse(result.ok)
  lu.assertNil(result.preview)
  lu.assertEquals(result.error.path, "actions[3].surface")
end

TestDirectiveValidate["test TC#38 허용 목록 밖 동작 종류가 하나라도 있으면 전체 거부"] = function()
  local d = directive()
  d.actions[4].type = "teleport"
  local ok, err = validate.check(d, ctx())
  lu.assertNil(ok)
  lu.assertEquals(err, { path = "actions[4].type", reason = "unknown-action", value = "teleport" })
end

TestDirectiveValidate["test TC#38 동작 종류가 문자열이 아니면 거부"] = function()
  local d = directive()
  d.actions[2].type = 3
  assert_rejected(d, "actions[2].type", "wrong-type")
end

TestDirectiveValidate["test TC#38 동작이 객체가 아니면 거부"] = function()
  local d = directive()
  d.actions[2] = "place_block"
  assert_rejected(d, "actions[2]", "wrong-type")
end

TestDirectiveValidate["test TC#38 종류 검사는 앞 동작의 매개변수 오류보다 먼저 판정된다"] = function()
  local d = directive()
  d.actions[1].bx = 0.5
  d.actions[7].type = "eval"
  local _, err = validate.check(d, ctx())
  lu.assertEquals(err.path, "actions[7].type")
end

TestDirectiveValidate["test TC#39 없는 표면은 전체 거부"] = function()
  local d = directive()
  d.actions[6] = { type = "map_pin", surface = "aquilo", position = { x = 0, y = 0 }, text = "x" }
  assert_rejected(d, "actions[6]", "no-surface")
end

TestDirectiveValidate["test TC#39 격자가 없는 표면은 전체 거부"] = function()
  local d = directive()
  d.actions[3].surface = "bare"
  assert_rejected(d, "actions[3]", "no-grid")
end

TestDirectiveValidate["test TC#39 블록 항목이 없는 mark_upgrade 대상은 전체 거부"] = function()
  local d = directive()
  d.actions[4].bx = 9
  assert_rejected(d, "actions[4]", "no-block")
end

TestDirectiveValidate["test TC#39 블록 항목이 없는 mark_deconstruct 대상은 전체 거부"] = function()
  local d = directive()
  d.actions[8].by = 9
  assert_rejected(d, "actions[8]", "no-block")
end

TestDirectiveValidate["test TC#39 블록 항목이 이미 있는 place_block 대상은 전체 거부"] = function()
  local d = directive()
  d.actions[1].bx, d.actions[1].by = 1, 2
  assert_rejected(d, "actions[1]", "block-exists")
end

TestDirectiveValidate["test TC#39 지원 행성이 아닌 표면의 place_block 은 전체 거부"] = function()
  local d = directive()
  d.actions[2].surface = "frozen"
  assert_rejected(d, "actions[2]", "unsupported-planet")
  d.actions[2].surface = "platform"
  assert_rejected(d, "actions[2]", "unsupported-planet")
  d.actions[2].surface = "gleba"
  lu.assertNotNil(validate.check(d, ctx()))
end

TestDirectiveValidate["test TC#39 지원 행성 세 곳의 place_block 은 통과"] = function()
  for _, name in ipairs({ "nauvis", "vulcanus", "fulgora" }) do
    local d = directive()
    d.actions[2].surface = name
    lu.assertTrue(validate.check(d, ctx()), name)
  end
end

TestDirectiveValidate["test TC#39 place_rails 는 블록 항목 없이 격자만 있으면 통과"] = function()
  local d = directive()
  d.actions = { { type = "place_rails", surface = "fulgora", blocks = { { bx = 50, by = 50 } } } }
  lu.assertTrue(validate.check(d, ctx()))
end

TestDirectiveValidate["test TC#42 64KiB 를 넘으면 파서를 부르지 않고 크기 초과로 거부"] = function()
  local called = false
  local parse = function() called = true return directive() end
  local d, err = validate.check_raw(bytes(65537), parse)
  lu.assertNil(d)
  lu.assertEquals(err, { path = "", reason = "too-large" })
  lu.assertFalse(called)
end

TestDirectiveValidate["test TC#42 정확히 64KiB 는 파서에 넘긴다"] = function()
  local got
  local d = validate.check_raw(bytes(65536), function(raw) got = raw return { schema = "x" } end)
  lu.assertEquals(#got, 65536)
  lu.assertEquals(d, { schema = "x" })
end

TestDirectiveValidate["test TC#42 원문이 문자열이 아니면 파서를 부르지 않고 거부"] = function()
  local called = false
  local d, err = validate.check_raw(nil, function() called = true return {} end)
  lu.assertNil(d)
  lu.assertEquals(err.reason, "wrong-type")
  lu.assertFalse(called)
end

TestDirectiveValidate["test TC#42 동작 500개 초과는 스키마 검사 전에 동작 수 초과로 거부"] = function()
  local d = directive()
  d.schema = "wrong"
  d.extra = true
  local actions = {}
  for i = 1, 501 do actions[i] = { type = "todo", text = "t" } end
  d.actions = actions
  assert_rejected(d, "actions", "too-many-actions")
end

TestDirectiveValidate["test TC#42 동작 500개는 통과"] = function()
  local d = directive()
  local actions = {}
  for i = 1, 500 do actions[i] = { type = "todo", text = "t" } end
  d.actions = actions
  lu.assertTrue(validate.check(d, ctx()))
end

TestDirectiveValidate["test TC#42 배열이 아닌 actions 는 동작 수가 아니라 타입 오류로 거부"] = function()
  local d = directive()
  local actions = {}
  for i = 1, 501 do actions["k" .. i] = { type = "todo", text = "t" } end
  d.actions = actions
  assert_rejected(d, "actions", "wrong-type")
  d.actions = "todo"
  assert_rejected(d, "actions", "wrong-type")
end

TestDirectiveValidate["test TC#42 빈 actions 는 범위 밖으로 거부"] = function()
  local d = directive()
  d.actions = {}
  assert_rejected(d, "actions", "out-of-range")
end

TestDirectiveValidate["test TC#43 코드 모양 text 는 실행되지 않고 그대로 남는다"] = function()
  local code = "AFL_INJECTED = true; os.exit(1)"
  local d = directive()
  d.actions[7].text = code
  local result = validate.inspect(code, function() return d end, ctx())
  lu.assertTrue(result.ok)
  lu.assertEquals(result.directive.actions[7].text, code)
  lu.assertNil(rawget(_G, "AFL_INJECTED"))
end

TestDirectiveValidate["test TC#46 최상위의 표에 없는 키는 그 경로로 거부"] = function()
  local d = directive()
  d.run = "x"
  assert_rejected(d, "run", "unknown-key")
end

TestDirectiveValidate["test TC#46 최상위 필수 키가 빠지면 그 경로로 거부"] = function()
  local d = directive()
  d.actions = nil
  assert_rejected(d, "actions", "missing-key")
  d = directive()
  d.schema = nil
  assert_rejected(d, "schema", "missing-key")
end

TestDirectiveValidate["test TC#46 동작의 표에 없는 키는 그 경로로 거부"] = function()
  local d = directive()
  d.actions[6].priority = 1
  assert_rejected(d, "actions[6].priority", "unknown-key")
  d = directive()
  d.actions[4].kind = "production"
  assert_rejected(d, "actions[4].kind", "unknown-key")
end

TestDirectiveValidate["test TC#46 동작의 필수 키가 빠지면 그 경로로 거부"] = function()
  local cases = {
    { 1, "per_minute" }, { 1, "surface" }, { 1, "kind" }, { 3, "blocks" }, { 4, "bx" },
    { 5, "position" }, { 5, "text" }, { 7, "text" }, { 8, "by" },
  }
  for _, c in ipairs(cases) do
    local d = directive()
    d.actions[c[1]][c[2]] = nil
    assert_rejected(d, "actions[" .. c[1] .. "]." .. c[2], "missing-key")
  end
end

TestDirectiveValidate["test TC#46 동작 종류 키가 빠지면 그 경로로 거부"] = function()
  local d = directive()
  d.actions[2].type = nil
  assert_rejected(d, "actions[2].type", "missing-key")
end

TestDirectiveValidate["test TC#46 kind 에 맞는 recipe·resource 가 빠지면 그 경로로 거부"] = function()
  local d = directive()
  d.actions[1].recipe = nil
  assert_rejected(d, "actions[1].recipe", "missing-key")
  d = directive()
  d.actions[2].resource = nil
  assert_rejected(d, "actions[2].resource", "missing-key")
end

TestDirectiveValidate["test TC#46 blocks 원소와 position 의 표에 없는 키·빠진 키는 그 경로로 거부"] = function()
  local d = directive()
  d.actions[3].blocks[2].bz = 1
  assert_rejected(d, "actions[3].blocks[2].bz", "unknown-key")
  d = directive()
  d.actions[3].blocks[1].by = nil
  assert_rejected(d, "actions[3].blocks[1].by", "missing-key")
  d = directive()
  d.actions[5].position.z = 0
  assert_rejected(d, "actions[5].position.z", "unknown-key")
  d = directive()
  d.actions[5].position.y = nil
  assert_rejected(d, "actions[5].position.y", "missing-key")
end

TestDirectiveValidate["test TC#47 bx·by 가 소수이거나 범위 밖이면 거부"] = function()
  local d = directive()
  d.actions[1].bx = 1.5
  assert_rejected(d, "actions[1].bx", "not-integer")
  d = directive()
  d.actions[4].by = 10001
  assert_rejected(d, "actions[4].by", "out-of-range")
  d = directive()
  d.actions[4].bx = -10001
  assert_rejected(d, "actions[4].bx", "out-of-range")
  d = directive()
  d.actions[4].bx = "1"
  assert_rejected(d, "actions[4].bx", "wrong-type")
end

TestDirectiveValidate["test TC#47 bx·by 의 경계값 ±10000 은 통과"] = function()
  local d = directive()
  d.actions = { { type = "place_rails", surface = "nauvis", blocks = { { bx = 10000, by = -10000 } } } }
  lu.assertTrue(validate.check(d, ctx()))
end

TestDirectiveValidate["test TC#47 per_minute 가 0 이하이거나 상한을 넘거나 숫자가 아니면 거부"] = function()
  local d = directive()
  d.actions[1].per_minute = 0
  assert_rejected(d, "actions[1].per_minute", "out-of-range")
  d.actions[1].per_minute = 1000000.5
  assert_rejected(d, "actions[1].per_minute", "out-of-range")
  d.actions[1].per_minute = 0 / 0
  assert_rejected(d, "actions[1].per_minute", "out-of-range")
  d.actions[1].per_minute = "900"
  assert_rejected(d, "actions[1].per_minute", "wrong-type")
  d.actions[1].per_minute = 1000000
  lu.assertTrue(validate.check(d, ctx()))
end

TestDirectiveValidate["test TC#47 text 201바이트(한글 67자)는 거부하고 200바이트는 통과"] = function()
  local d = directive()
  d.actions[6].text = string.rep("가", 67)
  lu.assertEquals(#d.actions[6].text, 201)
  assert_rejected(d, "actions[6].text", "out-of-range")
  d.actions[6].text = string.rep("가", 66) .. "ab"
  lu.assertTrue(validate.check(d, ctx()))
  d.actions[6].text = ""
  assert_rejected(d, "actions[6].text", "out-of-range")
end

TestDirectiveValidate["test TC#47 surface·recipe·resource 는 1~64바이트"] = function()
  local d = directive()
  d.actions[4].surface = bytes(65)
  assert_rejected(d, "actions[4].surface", "out-of-range")
  d = directive()
  d.actions[1].recipe = ""
  assert_rejected(d, "actions[1].recipe", "out-of-range")
  d = directive()
  d.actions[2].resource = bytes(65)
  assert_rejected(d, "actions[2].resource", "out-of-range")
end

TestDirectiveValidate["test TC#47 kind 가 허용 값이 아니면 거부"] = function()
  local d = directive()
  d.actions[1].kind = "smelting"
  assert_rejected(d, "actions[1].kind", "out-of-range")
  d.actions[1].kind = 1
  assert_rejected(d, "actions[1].kind", "wrong-type")
end

TestDirectiveValidate["test TC#47 kind 와 맞지 않는 recipe·resource 는 거부"] = function()
  local d = directive()
  d.actions[1].resource = "iron-ore"
  assert_rejected(d, "actions[1].resource", "kind-mismatch")
  d = directive()
  d.actions[2].recipe = "iron-plate"
  assert_rejected(d, "actions[2].recipe", "kind-mismatch")
end

TestDirectiveValidate["test TC#47 blocks 는 1~100개 배열이고 원소는 정수 bx·by 객체"] = function()
  local d = directive()
  d.actions[3].blocks = {}
  assert_rejected(d, "actions[3].blocks", "out-of-range")
  local many = {}
  for i = 1, 101 do many[i] = { bx = i, by = 0 } end
  d.actions[3].blocks = many
  assert_rejected(d, "actions[3].blocks", "out-of-range")
  many[101] = nil
  lu.assertTrue(validate.check(d, ctx()))
  d.actions[3].blocks = { bx = 1, by = 2 }
  assert_rejected(d, "actions[3].blocks", "wrong-type")
  d.actions[3].blocks = { { bx = 1, by = 2 }, 3 }
  assert_rejected(d, "actions[3].blocks[2]", "wrong-type")
  d.actions[3].blocks = { { bx = 1, by = 0.5 } }
  assert_rejected(d, "actions[3].blocks[1].by", "not-integer")
end

TestDirectiveValidate["test TC#47 position 은 숫자 x·y 객체"] = function()
  local d = directive()
  d.actions[5].position = { 1, 2 }
  assert_rejected(d, "actions[5].position", "wrong-type")
  d.actions[5].position = { x = "1", y = 2 }
  assert_rejected(d, "actions[5].position.x", "wrong-type")
end

TestDirectiveValidate["test TC#48 id 가 없으면 거부"] = function()
  local d = directive()
  d.id = nil
  assert_rejected(d, "id", "missing-key")
end

TestDirectiveValidate["test TC#48 id 가 문자열이 아니거나 1~64바이트가 아니면 거부"] = function()
  local d = directive()
  d.id = 20261205
  assert_rejected(d, "id", "wrong-type")
  d.id = ""
  assert_rejected(d, "id", "out-of-range")
  d.id = bytes(65)
  assert_rejected(d, "id", "out-of-range")
  d.id = bytes(64)
  lu.assertTrue(validate.check(d, ctx()))
end

TestDirectiveValidate["test TC#48 schema 가 다르면 거부"] = function()
  local d = directive()
  d.schema = "afl.directive/2"
  assert_rejected(d, "schema", "wrong-value")
  d.schema = 1
  assert_rejected(d, "schema", "wrong-value")
end

TestDirectiveValidate["test TC#39 한 지시서 안에서 같은 표면·블록의 place_block 이 둘이면 두 번째에서 전체 거부"] = function()
  local d = directive()
  d.actions[2] = {
    type = "place_block", surface = "nauvis", bx = 3, by = -1,
    kind = "mining", resource = "iron-ore", per_minute = 60,
  }
  assert_rejected(d, "actions[2]", "block-exists")
  d.actions[2].by = -0.0
  d.actions[1].by = 0
  assert_rejected(d, "actions[2]", "block-exists")
  d.actions[2].surface = "vulcanus"
  lu.assertTrue(validate.check(d, ctx()))
end

TestDirectiveValidate["test TC#47 position 의 x·y 가 유한하지 않거나 지도 한계 ±1000000 밖이면 거부"] = function()
  for _, k in ipairs({ "x", "y" }) do
    for _, v in ipairs({ 1 / 0, -1 / 0, 0 / 0, 1000000.5, -1000001 }) do
      local d = directive()
      d.actions[5].position[k] = v
      assert_rejected(d, "actions[5].position." .. k, "out-of-range")
    end
    local d = directive()
    d.actions[5].position[k] = -1000000
    lu.assertTrue(validate.check(d, ctx()))
    d.actions[5].position[k] = 1000000
    lu.assertTrue(validate.check(d, ctx()))
  end
end

TestDirectiveValidate["test TC#387 생산 place_block 은 선택 키 product 를 1~64바이트 문자열로 받고 채굴은 kind-mismatch 다"] = function()
  local d = directive()
  d.actions[1].product = "heavy-oil"
  lu.assertTrue(validate.check(d, ctx()))
  d.actions[1].product = 7
  assert_rejected(d, "actions[1].product", "wrong-type")
  d.actions[1].product = ""
  assert_rejected(d, "actions[1].product", "out-of-range")
  d.actions[1].product = string.rep("a", 65)
  assert_rejected(d, "actions[1].product", "out-of-range")
  d = directive()
  d.actions[2].product = "heavy-oil"
  assert_rejected(d, "actions[2].product", "kind-mismatch")
  d = directive()
  d.actions[3].product = "heavy-oil"
  assert_rejected(d, "actions[3].product", "unknown-key")
end
