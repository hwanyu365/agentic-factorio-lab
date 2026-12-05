local lu = require("luaunit")
local rails = require("core.rails")

TestRails = {}

local function input(extra)
  local i = {
    pitch = 100,
    origin = { x = 0, y = 0 },
    blocks = { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } },
    existing = {},
    blocked = {},
    planet = "nauvis",
    elevated_unlocked = false,
    foundations_unlocked = false,
    support_range = 11,
    ramp_range = 9,
  }
  for k, v in pairs(extra or {}) do i[k] = v end
  return i
end

local function edges_of(plan)
  local set = {}
  for _, s in ipairs(plan.segments) do set[s.edge] = true end
  return set
end

TestRails["test TC#4 블록 4개 테두리 철도가 끊김 없이 이어지고 이미 있는 구간은 다시 놓지 않는다"] = function()
  local plan = rails.generate(input({ existing = { ["h:0,0"] = true } }))
  local edges = edges_of(plan)
  lu.assertNil(edges["h:0,0"])
  local n = 0
  for _ in pairs(edges) do n = n + 1 end
  lu.assertEquals(n, 11)
  for _, s in ipairs(plan.segments) do
    if s.edge == "h:1,0" then
      local a = rails.node_position(input(), 1, 0)
      lu.assertEquals(s.a.x, a.x)
    end
  end
  local degree = {}
  local all = { ["h:0,0"] = true }
  for e in pairs(edges) do all[e] = true end
  for e in pairs(all) do
    for _, node in ipairs(rails.edge_nodes(e)) do degree[node] = (degree[node] or 0) + 1 end
  end
  for node, d in pairs(degree) do lu.assertTrue(d >= 2, "node " .. node .. " is a dead end") end
  for _, s in ipairs(plan.segments) do
    lu.assertTrue(s.track == 1 or s.track == 2)
  end
end

TestRails["test TC#4 교차로마다 들어오는 선로에 연쇄 신호, 나가는 선로에 일반 신호가 놓인다"] = function()
  local plan = rails.generate(input())
  local by_key = {}
  for _, sg in ipairs(plan.signals) do
    by_key[sg.node .. "|" .. sg.edge .. "|" .. sg.track] = sg.type
  end
  for _, s in ipairs(plan.segments) do
    for _, node in ipairs(rails.edge_nodes(s.edge)) do
      local kind = by_key[node .. "|" .. s.edge .. "|" .. s.track]
      lu.assertNotNil(kind, "no signal at " .. node .. " for " .. s.edge .. "/" .. s.track)
      lu.assertEquals(kind, rails.enters(s.edge, s.track, node) and "chain" or "rail")
    end
  end
  local chain, rail = 0, 0
  for _, sg in ipairs(plan.signals) do
    if sg.type == "chain" then chain = chain + 1 else rail = rail + 1 end
  end
  lu.assertEquals(chain, rail)
  local expected = {
    ["1,0|h:0,0|2"] = "chain", ["0,0|h:0,0|2"] = "rail",
    ["0,0|h:0,0|1"] = "chain", ["1,0|h:0,0|1"] = "rail",
    ["0,1|v:0,0|1"] = "chain", ["0,0|v:0,0|1"] = "rail",
    ["0,0|v:0,0|2"] = "chain", ["0,1|v:0,0|2"] = "rail",
  }
  for k, v in pairs(expected) do lu.assertEquals(by_key[k], v, k) end
end

TestRails["test TC#5 배치 불가 칸이 있는 구간은 건너뛰고 사유를 낸다"] = function()
  local plan = rails.generate(input({ blocked = { ["150,5"] = "water" } }))
  lu.assertNil(edges_of(plan)["h:1,0"])
  lu.assertEquals(plan.skipped, { { edge = "h:1,0", reason = "blocked", tiles = { "150,5" } } })
end

local function sea(kind)
  local b = {}
  for x = 130, 170 do
    for y = 0, 9 do b[x .. "," .. y] = kind end
  end
  return b
end

TestRails["test TC#21 풀고라 바다 구간은 조건이 맞으면 고가 철도·경사로·지지대로 놓인다"] = function()
  local plan = rails.generate(input({
    planet = "fulgora", elevated_unlocked = true,
    blocked = { ["140,5"] = "water", ["141,5"] = "water", ["150,2"] = "water" },
  }))
  local found = false
  for _, s in ipairs(plan.segments) do
    if s.edge == "h:1,0" then
      lu.assertTrue(s.elevated)
      found = true
    elseif s.edge == "h:0,0" then
      lu.assertFalse(s.elevated)
    end
  end
  lu.assertTrue(found)
  lu.assertEquals(#plan.ramps, 2)
  lu.assertTrue(#plan.supports > 0)
  local xs = { 100 }
  for _, sp in ipairs(plan.supports) do
    if sp.edge == "h:1,0" then
      lu.assertNil(({ ["140,5"] = 1, ["141,5"] = 1 })[sp.x .. "," .. sp.y])
      xs[#xs + 1] = sp.x
    end
  end
  xs[#xs + 1] = 199
  table.sort(xs)
  for i = 2, #xs do lu.assertTrue(xs[i] - xs[i - 1] <= 11) end
  lu.assertTrue(xs[2] - xs[1] <= 9, "first support is beyond the ramp range")
  lu.assertTrue(xs[#xs] - xs[#xs - 1] <= 9, "last support is beyond the ramp range")
  lu.assertEquals(plan.skipped, {})
end

TestRails["test TC#21 바다를 건널 수 없으면 사유와 함께 건너뛴다"] = function()
  local cases = {
    {
      extra = { planet = "fulgora", elevated_unlocked = false, blocked = { ["150,2"] = "water" } },
      reason = "elevated_locked",
    },
    { extra = { planet = "fulgora", elevated_unlocked = true, blocked = sea("deep") }, reason = "foundations_locked" },
    { extra = { planet = "fulgora", elevated_unlocked = true, blocked = sea("water") }, reason = "support_gap" },
    { extra = { planet = "nauvis", elevated_unlocked = true, blocked = { ["150,2"] = "water" } }, reason = "blocked" },
  }
  for _, c in ipairs(cases) do
    local plan = rails.generate(input(c.extra))
    lu.assertNil(edges_of(plan)["h:1,0"], c.reason)
    local reason
    for _, s in ipairs(plan.skipped) do if s.edge == "h:1,0" then reason = s.reason end end
    lu.assertEquals(reason, c.reason)
  end
  local plan = rails.generate(input({
    planet = "fulgora", elevated_unlocked = true, foundations_unlocked = true, blocked = sea("deep"),
  }))
  lu.assertTrue(edges_of(plan)["h:1,0"])
end
