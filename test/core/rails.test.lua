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
    rail = "straight-rail",
    chain_signal = "rail-chain-signal",
    signal = "rail-signal",
    enabled = setmetatable({}, { __index = function() return true end }),
    unlocked_by = {},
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

local function sea_with(kind, from, to, rows)
  local b = {}
  for x = from, to do
    for y = 0, rows or 9 do b[x .. "," .. y] = kind end
  end
  return b
end

local function fulgora(extra)
  local e = { planet = "fulgora", elevated_unlocked = true }
  for k, v in pairs(extra) do e[k] = v end
  return input(e)
end

local function of_edge(list, edge)
  local out = {}
  for _, x in ipairs(list) do if x.edge == edge then out[#out + 1] = x end end
  return out
end

local function assert_supported(plan, edge, from, to)
  for _, track_y in ipairs({ 3, 7 }) do
    local spans = { { from, from + 8 }, { to - 8, to } }
    for _, sp in ipairs(of_edge(plan.supports, edge)) do
      if sp.y == track_y then spans[#spans + 1] = { sp.x - 10, sp.x + 10 } end
    end
    table.sort(spans, function(a, b) return a[1] < b[1] end)
    local reach = from
    for _, sp in ipairs(spans) do
      lu.assertTrue(sp[1] <= reach, edge .. " track " .. track_y .. " unsupported from " .. reach)
      reach = math.max(reach, sp[2])
    end
    lu.assertTrue(reach >= to)
  end
end

TestRails["test TC#21 풀고라 바다 구간은 두 선로 모두 경사로·지지대로 받친 고가 철도로 놓인다"] = function()
  local plan = rails.generate(fulgora({ blocked = sea_with("water", 130, 170) }))
  lu.assertEquals(plan.skipped, {})
  local seg = of_edge(plan.segments, "h:1,0")
  lu.assertEquals(#seg, 2)
  for _, s in ipairs(seg) do lu.assertEquals(s.elevated, { from = 130, to = 172 }) end
  for _, s in ipairs(of_edge(plan.segments, "h:0,0")) do lu.assertNil(s.elevated) end
  local ramps = of_edge(plan.ramps, "h:1,0")
  table.sort(ramps, function(a, b) return a.y * 1000 + a.x < b.y * 1000 + b.x end)
  lu.assertEquals(ramps, {
    { edge = "h:1,0", track = 1, x = 122, y = 3, dir = "east" },
    { edge = "h:1,0", track = 1, x = 180, y = 3, dir = "west" },
    { edge = "h:1,0", track = 2, x = 122, y = 7, dir = "east" },
    { edge = "h:1,0", track = 2, x = 180, y = 7, dir = "west" },
  })
  for _, sp in ipairs(of_edge(plan.supports, "h:1,0")) do
    lu.assertEquals(sp.x % 2, 0)
    lu.assertTrue(sp.y == 3 or sp.y == 7)
    lu.assertTrue(sp.x >= 132 and sp.x <= 170)
  end
  assert_supported(plan, "h:1,0", 130, 172)
end

TestRails["test TC#21 세로 변은 경사로가 남북 방향이고 같은 규칙으로 받친다"] = function()
  local blocked = {}
  for y = 130, 170 do for x = 100, 109 do blocked[x .. "," .. y] = "water" end end
  local plan = rails.generate(fulgora({ blocked = blocked }))
  lu.assertEquals(plan.skipped, {})
  local ramps = of_edge(plan.ramps, "v:1,1")
  table.sort(ramps, function(a, b) return a.x * 1000 + a.y < b.x * 1000 + b.y end)
  lu.assertEquals(ramps, {
    { edge = "v:1,1", track = 1, x = 103, y = 122, dir = "south" },
    { edge = "v:1,1", track = 1, x = 103, y = 180, dir = "north" },
    { edge = "v:1,1", track = 2, x = 107, y = 122, dir = "south" },
    { edge = "v:1,1", track = 2, x = 107, y = 180, dir = "north" },
  })
  for _, sp in ipairs(of_edge(plan.supports, "v:1,1")) do
    lu.assertTrue(sp.x == 103 or sp.x == 107)
    lu.assertEquals(sp.y % 2, 0)
  end
end

TestRails["test TC#21 바다를 건널 수 없으면 사유와 함께 건너뛴다"] = function()
  local mixed = sea_with("deep", 130, 170, 4)
  for x = 130, 170 do for y = 5, 9 do mixed[x .. "," .. y] = "cliff" end end
  local cases = {
    { extra = { elevated_unlocked = false, blocked = sea_with("water", 130, 170) }, reason = "elevated_locked" },
    { extra = { blocked = sea_with("water", 115, 120) }, reason = "ramp_room" },
    { extra = { blocked = sea_with("water", 170, 185) }, reason = "ramp_room" },
    { extra = { blocked = sea_with("cliff", 130, 170) }, reason = "support_gap" },
    { extra = { blocked = sea_with("deep", 130, 170) }, reason = "foundations_locked" },
    { extra = { planet = "nauvis", blocked = { ["150,2"] = "water" } }, reason = "blocked" },
    { extra = { blocked = sea_with("water", 126, 140) }, reason = "ramp_room" },
    { extra = { blocked = sea_with("water", 160, 183) }, reason = "ramp_room" },
    { extra = { blocked = mixed }, reason = "support_gap" },
  }
  for _, c in ipairs(cases) do
    local plan = rails.generate(fulgora(c.extra))
    lu.assertNil(edges_of(plan)["h:1,0"], c.reason)
    local reason
    for _, s in ipairs(plan.skipped) do if s.edge == "h:1,0" then reason = s.reason end end
    lu.assertEquals(reason, c.reason)
    lu.assertEquals(#of_edge(plan.ramps, "h:1,0"), 0)
    lu.assertEquals(#of_edge(plan.supports, "h:1,0"), 0)
  end
  local plan = rails.generate(fulgora({ foundations_unlocked = true, blocked = sea_with("deep", 130, 170) }))
  lu.assertTrue(edges_of(plan)["h:1,0"])
  assert_supported(plan, "h:1,0", 130, 172)
end

TestRails["test TC#21 경사로 자리는 교차 구간·신호 칸 바로 바깥까지 쓰고, 짧은 바다는 지지대 없이 경사로로 받친다"] = function()
  local plan = rails.generate(fulgora({ blocked = sea_with("water", 128, 140) }))
  lu.assertEquals(plan.skipped, {})
  lu.assertEquals(of_edge(plan.segments, "h:1,0")[1].elevated, { from = 128, to = 142 })
  plan = rails.generate(fulgora({ blocked = sea_with("water", 160, 181) }))
  lu.assertEquals(plan.skipped, {})
  lu.assertEquals(of_edge(plan.segments, "h:1,0")[1].elevated, { from = 160, to = 182 })
  plan = rails.generate(fulgora({ blocked = sea_with("water", 131, 145) }))
  lu.assertEquals(of_edge(plan.segments, "h:1,0")[1].elevated, { from = 130, to = 146 })
  lu.assertEquals(#of_edge(plan.supports, "h:1,0"), 0)
  assert_supported(plan, "h:1,0", 130, 146)
end

TestRails["test TC#93 지지대는 물 칸에 놓이고 깊은 원유 바다는 해금 뒤에만, 용암·절벽은 쓰지 않는다"] = function()
  local blocked = sea_with("deep", 130, 170)
  for k, v in pairs(sea_with("water", 146, 161)) do blocked[k] = v end
  local plan = rails.generate(fulgora({ blocked = blocked }))
  lu.assertEquals(plan.skipped, {})
  assert_supported(plan, "h:1,0", 130, 172)
  for _, sp in ipairs(of_edge(plan.supports, "h:1,0")) do
    for x = sp.x - 2, sp.x + 1 do
      for y = sp.y - 2, sp.y + 1 do lu.assertNotEquals(blocked[x .. "," .. y], "deep") end
    end
  end
  lu.assertEquals(rails.generate(fulgora({ blocked = sea_with("lava", 130, 170) })).skipped[1].reason, "support_gap")
end

TestRails["test TC#94 고가 변의 건물 목록은 지상 선로를 경사로 바깥에만, 고가 선로를 고가 구간에 놓는다"] = function()
  local plan = rails.generate(fulgora({ blocks = { { 1, 0 } }, blocked = sea_with("water", 130, 170) }))
  local names = {
    rail = "straight-rail", elevated = "elevated-straight-rail", ramp = "rail-ramp", support = "rail-support",
  }
  local ground, high, ramps, supports = {}, {}, {}, {}
  for _, it in ipairs(rails.items(plan, names)) do
    if it.direction == "east" and it.position.y == 3 and it.position.x >= 100 and it.position.x < 200 then
      if it.name == "straight-rail" then ground[#ground + 1] = it.position.x end
      if it.name == "elevated-straight-rail" then high[#high + 1] = it.position.x end
    end
    if it.name == "rail-ramp" then ramps[#ramps + 1] = it end
    if it.name == "rail-support" then supports[#supports + 1] = it end
  end
  for _, x in ipairs(ground) do
    lu.assertEquals(x % 2, 1)
    lu.assertTrue(x < 114 or x > 188, "ground rail " .. x .. " under a ramp or the sea")
  end
  lu.assertEquals(#ground, 7 + 6)
  table.sort(high)
  lu.assertEquals(#high, 21)
  lu.assertEquals(high[1], 131)
  lu.assertEquals(high[#high], 171)
  lu.assertEquals(#ramps, 4)
  for _, r in ipairs(ramps) do
    lu.assertEquals(r.direction, r.position.x == 122 and "east" or "west")
  end
  lu.assertEquals(#supports, #plan.supports)
  for _, sp in ipairs(supports) do lu.assertEquals(sp.direction, "east") end
  local blocked = {}
  for y = 130, 170 do for x = 100, 109 do blocked[x .. "," .. y] = "water" end end
  for _, it in ipairs(rails.items(rails.generate(fulgora({ blocks = { { 1, 1 } }, blocked = blocked })), names)) do
    if it.name == "rail-ramp" then
      lu.assertEquals({ it.w, it.h }, { 2, 16 })
      lu.assertEquals(it.direction, it.position.y == 122 and "south" or "north")
    elseif it.name == "rail-support" then
      lu.assertEquals(it.direction, "north")
    end
  end
  for _, it in ipairs(rails.items(rails.generate(input({ blocks = { { 1, 0 } } })), names)) do
    lu.assertEquals(it.name, "straight-rail")
  end
end

TestRails["test TC#4 교차로 신호는 교차 구간 밖 테두리 철도 띠 위에 놓인다"] = function()
  local i = input()
  local plan = rails.generate(i)
  local B = 10
  lu.assertTrue(#plan.signals > 0)
  for _, sg in ipairs(plan.signals) do
    local p = sg.position
    for x = -1, 3 do
      for y = -1, 3 do
        local n = rails.node_position(i, x, y)
        local inside = p.x >= n.x and p.x < n.x + B and p.y >= n.y and p.y < n.y + B
        lu.assertFalse(inside, sg.edge .. "/" .. sg.track .. " signal inside crossing " .. x .. "," .. y)
      end
    end
  end
end

TestRails["test TC#71 띠 영역 목록은 새로 놓을 변마다 하나이고 이미 있는 변은 빠진다"] = function()
  local bands = rails.bands(input())
  lu.assertEquals(#bands, 12)
  lu.assertEquals(bands[1], { edge = "h:0,0", x = 0, y = 0, w = 100, h = 10 })
  local by = {}
  for _, b in ipairs(bands) do by[b.edge] = b end
  lu.assertEquals(by["v:2,1"], { edge = "v:2,1", x = 200, y = 100, w = 10, h = 100 })
  lu.assertEquals(#rails.bands(input({ existing = { ["h:0,0"] = true } })), 11)
end

TestRails["test TC#71 철도 계획은 배치 불가 칸을 한 번만 순회하고 막힌 칸이 있는 변만 건너뛴다"] = function()
  local walks = 0
  local blocked = setmetatable({ ["150,5"] = "water" }, {
    __pairs = function(t)
      walks = walks + 1
      return next, t, nil
    end,
  })
  local plan = rails.generate(input({ blocked = blocked }))
  lu.assertEquals(walks, 1)
  lu.assertEquals(plan.skipped, { { edge = "h:1,0", reason = "blocked", tiles = { "150,5" } } })
end

TestRails["test TC#73 선로·연쇄 신호·신호가 해금되지 않았으면 철도 생성이 처음 걸린 해금 기술과 함께 거부된다"] = function()
  local cases = {
    { { "straight-rail", "rail-signal" }, "tech-straight-rail" },
    { { "rail-chain-signal", "rail-signal" }, "tech-rail-chain-signal" },
    { { "rail-signal" }, "tech-rail-signal" },
  }
  for i, c in ipairs(cases) do
    local enabled, by = {}, {}
    for _, n in ipairs(c[1]) do
      enabled[n] = false
      by[n] = "tech-" .. n
    end
    local plan, err = rails.generate(input({
      enabled = setmetatable(enabled, { __index = function() return true end }), unlocked_by = by,
    }))
    lu.assertNil(plan, "case " .. i)
    lu.assertEquals(err, { code = "locked", tech = c[2] }, "case " .. i)
  end
end
