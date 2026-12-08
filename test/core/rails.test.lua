local lu = require("luaunit")
local rails = require("core.rails")
local railpath = require("core.railpath")

TestRails = {}

local function input(extra)
  local i = {
    pitch = 100,
    origin = { x = 0, y = 0 },
    blocks = { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } },
    blocked = {},
    planet = "nauvis",
    elevated_unlocked = false,
    foundations_unlocked = false,
    support_range = 11,
    ramp_range = 9,
    station_length = 35,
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

TestRails["test TC#4 블록 4개 테두리 철도가 끊김 없이 이어지고 변마다 두 선로가 놓인다"] = function()
  local plan = rails.generate(input())
  local edges = edges_of(plan)
  local n = 0
  for _ in pairs(edges) do n = n + 1 end
  lu.assertEquals(n, 12)
  for _, s in ipairs(plan.segments) do
    if s.edge == "h:1,0" then
      local a = rails.node_position(input(), 1, 0)
      lu.assertEquals(s.a.x, a.x)
    end
  end
  local degree = {}
  for e in pairs(edges) do
    for _, node in ipairs(rails.edge_nodes(e)) do degree[node] = (degree[node] or 0) + 1 end
  end
  for node, d in pairs(degree) do lu.assertTrue(d >= 2, "node " .. node .. " is a dead end") end
  for _, s in ipairs(plan.segments) do
    lu.assertTrue(s.track == 1 or s.track == 2)
  end
end

TestRails["test TC#113 교차로 진입 신호와 진출 신호는 모두 연쇄 신호다"] = function()
  local plan = rails.generate(input())
  local by_key = {}
  for _, sg in ipairs(plan.signals) do
    if not sg.main then by_key[sg.node .. "|" .. sg.edge .. "|" .. sg.track] = sg.type end
  end
  for _, s in ipairs(plan.segments) do
    for _, node in ipairs(rails.edge_nodes(s.edge)) do
      local kind = by_key[node .. "|" .. s.edge .. "|" .. s.track]
      lu.assertNotNil(kind, "no signal at " .. node .. " for " .. s.edge .. "/" .. s.track)
      lu.assertEquals(kind, "chain", node .. " " .. s.edge .. "/" .. s.track)
    end
  end
  local expected = {
    ["1,0|h:0,0|2"] = "chain", ["0,0|h:0,0|2"] = "chain",
    ["0,0|h:0,0|1"] = "chain", ["1,0|h:0,0|1"] = "chain",
    ["0,1|v:0,0|1"] = "chain", ["0,0|v:0,0|1"] = "chain",
    ["0,0|v:0,0|2"] = "chain", ["0,1|v:0,0|2"] = "chain",
  }
  for k, v in pairs(expected) do lu.assertEquals(by_key[k], v, k) end
end

TestRails["test TC#113 교차로 신호는 교차 구간 12칸 앞·뒤 선로 끝점에서 진행 방향 오른쪽 1.5칸 옆에 진행 방향 반대 방향 값으로 선다"] = function()
  local plan = rails.generate(input())
  local got = {}
  for _, sg in ipairs(plan.signals) do
    if not sg.main and (sg.edge == "h:0,0" or sg.edge == "v:0,0") then
      got[sg.node .. "|" .. sg.edge .. "|" .. sg.track] = { sg.position.x, sg.position.y, sg.direction }
    end
  end
  lu.assertEquals(got, {
    ["1,0|h:0,0|2"] = { 87.5, 8.5, 12 }, ["0,0|h:0,0|2"] = { 21.5, 8.5, 12 },
    ["0,0|h:0,0|1"] = { 22.5, 1.5, 4 }, ["1,0|h:0,0|1"] = { 88.5, 1.5, 4 },
    ["0,1|v:0,0|1"] = { 1.5, 87.5, 0 }, ["0,0|v:0,0|1"] = { 1.5, 21.5, 0 },
    ["0,0|v:0,0|2"] = { 8.5, 22.5, 8 }, ["0,1|v:0,0|2"] = { 8.5, 88.5, 8 },
  })
end

TestRails["test TC#164 세로 변 북행 선로는 t = p − C − 10, 남행 선로는 t = p − C − 2S − T↑2 + 10 끝점에 일반 신호 하나가 선다"] = function()
  local plan = rails.generate(input())
  local got = {}
  for _, sg in ipairs(plan.signals) do
    if sg.main and sg.edge:sub(1, 1) == "v" then
      local k = sg.edge .. "|" .. sg.track
      lu.assertNil(got[k], "two main signals on " .. k)
      got[k] = { sg.type, sg.position.x, sg.position.y, sg.direction }
    end
  end
  local want = {}
  for _, bx in ipairs({ 0, 1, 2 }) do
    for _, by in ipairs({ 0, 1 }) do
      local e = "v:" .. bx .. "," .. by
      want[e .. "|2"] = { "rail", bx * 100 + 8.5, by * 100 + 76.5, 8 }
      want[e .. "|1"] = { "rail", bx * 100 + 1.5, by * 100 + 31.5, 0 }
    end
  end
  lu.assertEquals(got, want)
end

TestRails["test TC#311 가로 변 동행 선로는 t = B + C + 10, 서행 선로는 t = B + C + 2S + T↑2 − 10 끝점에 일반 신호 하나가 선다"] = function()
  local plan = rails.generate(input())
  local got = {}
  for _, sg in ipairs(plan.signals) do
    if sg.main and sg.edge:sub(1, 1) == "h" then
      local k = sg.edge .. "|" .. sg.track
      lu.assertNil(got[k], "two main signals on " .. k)
      got[k] = { sg.type, sg.position.x, sg.position.y, sg.direction }
    end
  end
  local want = {}
  for _, bx in ipairs({ 0, 1 }) do
    for _, by in ipairs({ 0, 1, 2 }) do
      local e = "h:" .. bx .. "," .. by
      want[e .. "|2"] = { "rail", bx * 100 + 33.5, by * 100 + 8.5, 12 }
      want[e .. "|1"] = { "rail", bx * 100 + 78.5, by * 100 + 1.5, 4 }
    end
  end
  lu.assertEquals(got, want)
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

local function vsea(kind, from, to, x1, x2)
  local b = {}
  for y = from, to do
    for x = x1 or 100, x2 or 109 do b[x .. "," .. y] = kind end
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
  local vertical = edge:sub(1, 1) == "v"
  local tracks = vertical and { 103, 107 } or { 3, 7 }
  for _, track in ipairs(tracks) do
    local spans = { { from, from + 8 }, { to - 8, to } }
    for _, sp in ipairs(of_edge(plan.supports, edge)) do
      local across, along = sp.y, sp.x
      if vertical then across, along = sp.x, sp.y end
      if across == track then spans[#spans + 1] = { along - 10, along + 10 } end
    end
    table.sort(spans, function(a, b) return a[1] < b[1] end)
    local reach = from
    for _, sp in ipairs(spans) do
      lu.assertTrue(sp[1] <= reach, edge .. " track " .. track .. " unsupported from " .. reach)
      reach = math.max(reach, sp[2])
    end
    lu.assertTrue(reach >= to)
  end
end

local function skip_reason(plan, edge)
  for _, s in ipairs(plan.skipped) do if s.edge == edge then return s.reason end end
end

TestRails["test TC#21 풀고라 바다 구간은 두 선로 모두 경사로·지지대로 받친 고가 철도로 놓인다"] = function()
  local plan = rails.generate(fulgora({ blocked = vsea("water", 140, 169) }))
  lu.assertEquals(plan.skipped, {})
  local seg = of_edge(plan.segments, "v:1,1")
  lu.assertEquals(#seg, 2)
  for _, s in ipairs(seg) do lu.assertEquals(s.elevated, { from = 140, to = 170 }) end
  for _, s in ipairs(of_edge(plan.segments, "v:1,0")) do lu.assertNil(s.elevated) end
  local ramps = of_edge(plan.ramps, "v:1,1")
  table.sort(ramps, function(a, b) return a.x * 1000 + a.y < b.x * 1000 + b.y end)
  lu.assertEquals(ramps, {
    { edge = "v:1,1", track = 1, x = 103, y = 132, dir = "south" },
    { edge = "v:1,1", track = 1, x = 103, y = 178, dir = "north" },
    { edge = "v:1,1", track = 2, x = 107, y = 132, dir = "south" },
    { edge = "v:1,1", track = 2, x = 107, y = 178, dir = "north" },
  })
  lu.assertTrue(#of_edge(plan.supports, "v:1,1") > 0)
  for _, sp in ipairs(of_edge(plan.supports, "v:1,1")) do
    lu.assertEquals(sp.y % 2, 0)
    lu.assertTrue(sp.x == 103 or sp.x == 107)
    lu.assertTrue(sp.y >= 142 and sp.y <= 168)
  end
  assert_supported(plan, "v:1,1", 140, 170)
end

TestRails["test TC#21 가로 변은 경사로가 동서 방향이고, 짧은 바다는 지지대 없이 경사로로 받친다"] = function()
  local plan = rails.generate(fulgora({ blocked = sea_with("water", 152, 159) }))
  lu.assertEquals(plan.skipped, {})
  local ramps = of_edge(plan.ramps, "h:1,0")
  table.sort(ramps, function(a, b) return a.y * 1000 + a.x < b.y * 1000 + b.x end)
  lu.assertEquals(ramps, {
    { edge = "h:1,0", track = 1, x = 144, y = 3, dir = "east" },
    { edge = "h:1,0", track = 1, x = 168, y = 3, dir = "west" },
    { edge = "h:1,0", track = 2, x = 144, y = 7, dir = "east" },
    { edge = "h:1,0", track = 2, x = 168, y = 7, dir = "west" },
  })
  lu.assertEquals(#of_edge(plan.supports, "h:1,0"), 0)
  plan = rails.generate(fulgora({ blocked = vsea("water", 141, 155) }))
  lu.assertEquals(of_edge(plan.segments, "v:1,1")[1].elevated, { from = 140, to = 156 })
  lu.assertEquals(#of_edge(plan.supports, "v:1,1"), 0)
  assert_supported(plan, "v:1,1", 140, 156)
end

TestRails["test TC#164 경사로·고가 구간에 걸리는 세로 변 본선 신호는 두지 않고, 걸리지 않으면 둔다"] = function()
  local function mains(plan)
    local out = {}
    for _, sg in ipairs(plan.signals) do if sg.main then out[sg.edge .. "|" .. sg.track] = sg.position.y end end
    return out
  end
  local plan = rails.generate(fulgora({ blocked = vsea("water", 140, 169) }))
  lu.assertNil(mains(plan)["v:1,1|2"])
  lu.assertNil(mains(plan)["v:1,1|1"])
  lu.assertEquals(mains(plan)["v:1,0|2"], 76.5)
  lu.assertEquals(mains(plan)["v:1,0|1"], 31.5)
  plan = rails.generate(fulgora({ blocked = vsea("water", 141, 155) }))
  lu.assertNotNil(of_edge(plan.segments, "v:1,1")[1].elevated)
  lu.assertEquals(mains(plan)["v:1,1|2"], 176.5)
  lu.assertNil(mains(plan)["v:1,1|1"])
  plan = rails.generate(fulgora({ blocked = vsea("water", 150, 165) }))
  lu.assertNotNil(of_edge(plan.segments, "v:1,1")[1].elevated)
  lu.assertEquals(mains(plan)["v:1,1|1"], 131.5)
  lu.assertNil(mains(plan)["v:1,1|2"])
end

TestRails["test TC#311 가로 변이 고가로 건너도 본선 신호는 경사로 밖이라 선다"] = function()
  local plan = rails.generate(fulgora({ blocked = sea_with("water", 152, 159) }))
  lu.assertNotNil(of_edge(plan.segments, "h:1,0")[1].elevated)
  local got = {}
  for _, sg in ipairs(of_edge(plan.signals, "h:1,0")) do
    if sg.main then got[sg.track] = sg.position.x end
  end
  lu.assertEquals(got, { 178.5, 133.5 })
end

TestRails["test TC#21 바다를 건널 수 없으면 사유와 함께 건너뛴다"] = function()
  local mixed = vsea("deep", 140, 169, 100, 104)
  for k, v in pairs(vsea("cliff", 140, 169, 105, 109)) do mixed[k] = v end
  local cases = {
    { "v:1,1", { elevated_unlocked = false, blocked = vsea("water", 140, 169) }, "elevated_locked" },
    { "v:1,1", { blocked = vsea("water", 115, 120) }, "ramp_room" },
    { "v:1,1", { blocked = vsea("cliff", 140, 169) }, "support_gap" },
    { "v:1,1", { blocked = vsea("deep", 140, 169) }, "foundations_locked" },
    { "h:1,0", { planet = "nauvis", blocked = { ["150,2"] = "water" } }, "blocked" },
    { "v:1,1", { blocked = mixed }, "support_gap" },
  }
  for _, c in ipairs(cases) do
    local edge, reason = c[1], c[3]
    local plan = rails.generate(fulgora(c[2]))
    lu.assertNil(edges_of(plan)[edge], reason)
    lu.assertEquals(skip_reason(plan, edge), reason)
    lu.assertEquals(#of_edge(plan.ramps, edge), 0)
    lu.assertEquals(#of_edge(plan.supports, edge), 0)
  end
  local plan = rails.generate(fulgora({ foundations_unlocked = true, blocked = vsea("deep", 140, 169) }))
  lu.assertTrue(edges_of(plan)["v:1,1"])
  assert_supported(plan, "v:1,1", 140, 170)
end

TestRails["test TC#114 경사로·고가 구간은 세로 변 24~86, 가로 변 36~(40 + 정거장 선로 길이) 안에서만 놓이고 벗어나면 ramp_room 이다"] = function()
  local fits = {
    { "v:1,1", vsea("water", 140, 152), { from = 140, to = 154 } },
    { "v:1,1", vsea("water", 160, 169), { from = 160, to = 170 } },
    { "h:1,0", sea_with("water", 152, 159), { from = 152, to = 160 } },
  }
  for _, c in ipairs(fits) do
    local plan = rails.generate(fulgora({ blocked = c[2] }))
    lu.assertEquals(plan.skipped, {}, c[1])
    lu.assertEquals(of_edge(plan.segments, c[1])[1].elevated, c[3])
  end
  local misses = {
    { "v:1,1", { blocked = vsea("water", 138, 150) } },
    { "v:1,1", { blocked = vsea("water", 160, 171) } },
    { "h:1,0", { blocked = sea_with("water", 150, 159) } },
    { "h:1,0", { blocked = sea_with("water", 152, 161) } },
    { "h:1,0", { blocked = sea_with("water", 152, 159), station_length = 21 } },
  }
  for i, c in ipairs(misses) do
    local plan = rails.generate(fulgora(c[2]))
    lu.assertEquals(skip_reason(plan, c[1]), "ramp_room", "case " .. i)
  end
end

TestRails["test TC#93 지지대는 물 칸에 놓이고 깊은 원유 바다는 해금 뒤에만, 용암·절벽은 쓰지 않는다"] = function()
  local blocked = vsea("deep", 140, 169)
  for k, v in pairs(vsea("water", 150, 161)) do blocked[k] = v end
  local plan = rails.generate(fulgora({ blocked = blocked }))
  lu.assertEquals(plan.skipped, {})
  lu.assertTrue(#of_edge(plan.supports, "v:1,1") > 0)
  assert_supported(plan, "v:1,1", 140, 170)
  for _, sp in ipairs(of_edge(plan.supports, "v:1,1")) do
    for x = sp.x - 2, sp.x + 1 do
      for y = sp.y - 2, sp.y + 1 do lu.assertNotEquals(blocked[x .. "," .. y], "deep") end
    end
  end
  lu.assertEquals(skip_reason(rails.generate(fulgora({ blocked = vsea("lava", 140, 169) })), "v:1,1"), "support_gap")
end

local NAMES = {
  rail = "straight-rail", elevated = "elevated-straight-rail", ramp = "rail-ramp", support = "rail-support",
  curved_a = "curved-rail-a", curved_b = "curved-rail-b", half_diagonal = "half-diagonal-rail",
}

TestRails["test TC#94 고가 변의 건물 목록은 지상 선로를 경사로 바깥에만, 고가 선로를 고가 구간에 놓는다"] = function()
  local plan = rails.generate(fulgora({ blocks = { { 1, 1 } }, blocked = vsea("water", 140, 169) }))
  local ground, high, ramps, supports = {}, {}, {}, {}
  for _, it in ipairs(rails.items(plan, NAMES)) do
    if it.direction == "north" and it.position.x == 103 and it.position.y >= 100 and it.position.y < 200 then
      if it.name == "straight-rail" then ground[#ground + 1] = it.position.y end
      if it.name == "elevated-straight-rail" then high[#high + 1] = it.position.y end
    end
    if it.name == "rail-ramp" then ramps[#ramps + 1] = it end
    if it.name == "rail-support" then supports[#supports + 1] = it end
  end
  for _, y in ipairs(ground) do
    lu.assertEquals(y % 2, 1)
    lu.assertTrue(y < 124 or y > 186, "ground rail " .. y .. " under a ramp or the sea")
  end
  lu.assertEquals(#ground, 12 + 7)
  table.sort(high)
  lu.assertEquals(#high, 15)
  lu.assertEquals(high[1], 141)
  lu.assertEquals(high[#high], 169)
  lu.assertEquals(#ramps, 4)
  for _, r in ipairs(ramps) do
    lu.assertEquals({ r.w, r.h }, { 2, 16 })
    lu.assertEquals(r.direction, r.position.y == 132 and "south" or "north")
  end
  lu.assertEquals(#supports, #plan.supports)
  for _, sp in ipairs(supports) do lu.assertEquals(sp.direction, "north") end
  plan = rails.generate(fulgora({ blocks = { { 1, 0 } }, blocked = sea_with("water", 152, 159) }))
  for _, it in ipairs(rails.items(plan, NAMES)) do
    if it.name == "rail-ramp" then
      lu.assertEquals({ it.w, it.h }, { 16, 2 })
      lu.assertEquals(it.direction, it.position.x == 144 and "east" or "west")
    end
  end
  local ground_only = { ["straight-rail"] = true, ["curved-rail-a"] = true, ["curved-rail-b"] = true }
  for _, it in ipairs(rails.items(rails.generate(input({ blocks = { { 1, 0 } } })), NAMES)) do
    lu.assertTrue(ground_only[it.name], it.name)
  end
end

TestRails["test TC#112 회전 조각은 건물 목록에 곡선 이름·2×2·조각 중심·16방위 숫자 방향으로 들어간다"] = function()
  local plan = rails.generate(input())
  local want, n = {}, 0
  for _, t in ipairs(plan.turns) do
    for _, p in ipairs(t.pieces) do
      local k = NAMES[p.kind] .. "@" .. p.x .. "," .. p.y .. ":" .. p.direction
      want[k] = (want[k] or 0) + 1
      n = n + 1
    end
  end
  lu.assertEquals(n, 64)
  local got, m = {}, 0
  for _, it in ipairs(rails.items(plan, NAMES)) do
    if it.name == "curved-rail-a" or it.name == "curved-rail-b" then
      lu.assertEquals({ it.w, it.h }, { 2, 2 })
      lu.assertEquals(type(it.direction), "number")
      local k = it.name .. "@" .. it.position.x .. "," .. it.position.y .. ":" .. it.direction
      got[k] = (got[k] or 0) + 1
      m = m + 1
    end
  end
  lu.assertEquals(m, n)
  lu.assertEquals(got, want)
end

local function turn_set(plan)
  local set, n = {}, 0
  for _, t in ipairs(plan.turns) do
    set[t.node .. "|" .. t.from .. ">" .. t.to] = t
    n = n + 1
  end
  return set, n
end

TestRails["test TC#112 선택한 블록마다 네 꼭짓점에 시계 방향 고리를 이루는 우회전이 놓인다"] = function()
  local set, n = turn_set(rails.generate(input()))
  lu.assertEquals(n, 16)
  local block00 = {
    { "1,0|h:0,0>v:1,0", { x = 90, y = 7, heading = 4 }, { x = 103, y = 20 } },
    { "1,1|v:1,0>h:0,1", { x = 103, y = 90, heading = 8 }, { x = 90, y = 103 } },
    { "0,1|h:0,1>v:0,0", { x = 20, y = 103, heading = 12 }, { x = 7, y = 90 } },
    { "0,0|v:0,0>h:0,0", { x = 7, y = 20, heading = 0 }, { x = 20, y = 7 } },
  }
  for _, c in ipairs(block00) do
    local t = set[c[1]]
    lu.assertNotNil(t, c[1])
    lu.assertEquals(t.start, c[2], c[1])
    local h = c[2].heading
    local pieces, last = railpath.path(c[2], { (h + 1) % 16, (h + 2) % 16, (h + 3) % 16, (h + 4) % 16 })
    lu.assertEquals(t.pieces, pieces, c[1])
    lu.assertEquals({ x = last.x, y = last.y }, c[3], c[1])
  end
end

TestRails["test TC#112 회전은 교차로마다 놓이고, 이번에 건너뛴 변에 닿는 회전만 빠진다"] = function()
  local plan = rails.generate(input())
  local _, n = turn_set(plan)
  lu.assertEquals(n, 16)
  plan = rails.generate(input({ blocked = { ["150,5"] = "water" } }))
  local set
  set, n = turn_set(plan)
  lu.assertEquals(n, 14)
  for _, t in pairs(set) do
    lu.assertNotEquals(t.from, "h:1,0")
    lu.assertNotEquals(t.to, "h:1,0")
  end
end

TestRails["test TC#115 회전 선로가 걸치는 칸이 막히면 그 회전만 빠지고 turn_blocked 가 남는다"] = function()
  local plan = rails.generate(input({ blocked = { ["96,10"] = "water" } }))
  lu.assertEquals(plan.skipped, { { node = "1,0", reason = "turn_blocked" } })
  local set, n = turn_set(plan)
  lu.assertEquals(n, 15)
  lu.assertNil(set["1,0|h:0,0>v:1,0"])
  lu.assertEquals(#plan.segments, 24)
end

TestRails["test TC#115 회전마다 조각 중심 ±3칸을 덮는 조회 영역이 나온다"] = function()
  local areas = rails.turn_areas(input())
  lu.assertEquals(#areas, 16)
  local found = false
  for _, a in ipairs(areas) do
    if a.x == 89 and a.y == 4 then
      lu.assertEquals(a, { node = "1,0", x = 89, y = 4, w = 17, h = 17 })
      found = true
    end
  end
  lu.assertTrue(found)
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

TestRails["test TC#71 띠 영역 목록은 선택한 블록의 변마다 하나다"] = function()
  local bands = rails.bands(input())
  lu.assertEquals(#bands, 12)
  lu.assertEquals(bands[1], { edge = "h:0,0", x = 0, y = 0, w = 100, h = 10 })
  local by = {}
  for _, b in ipairs(bands) do by[b.edge] = b end
  lu.assertEquals(by["v:2,1"], { edge = "v:2,1", x = 200, y = 100, w = 10, h = 100 })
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

local function landfill_set(plan)
  local set, n = {}, 0
  for _, t in ipairs(plan.landfill) do
    set[t.x .. "," .. t.y] = true
    n = n + 1
  end
  return set, n
end

TestRails["test TC#345 풀고라가 아닌 표면에서 띠의 막힌 칸이 모두 매립 가능 칸이면 매립지 해금 시 매립 칸이 되어 변이 이어진다"] = function()
  local lake = vsea("fill", 140, 149, 100, 104)
  local plan = rails.generate(input({ landfill_unlocked = true, blocked = lake }))
  lu.assertEquals(plan.skipped, {})
  lu.assertTrue(edges_of(plan)["v:1,1"])
  for _, s in ipairs(of_edge(plan.segments, "v:1,1")) do lu.assertNil(s.elevated) end
  local set, n = landfill_set(plan)
  lu.assertEquals(n, 50)
  for k in pairs(lake) do lu.assertTrue(set[k], k) end
  lu.assertEquals(#plan.ramps, 0)
  lu.assertEquals(#plan.supports, 0)
end

TestRails["test TC#345 매립지 미해금이면 landfill_locked, 매립 불가 칸이 섞이면 blocked 로 건너뛴다"] = function()
  local plan = rails.generate(input({ landfill_unlocked = false, blocked = vsea("fill", 140, 149) }))
  lu.assertNil(edges_of(plan)["v:1,1"])
  lu.assertEquals(skip_reason(plan, "v:1,1"), "landfill_locked")
  lu.assertEquals(plan.landfill, {})
  local mixed = vsea("fill", 140, 149, 100, 104)
  mixed["106,145"] = "cliff"
  plan = rails.generate(input({ landfill_unlocked = true, blocked = mixed }))
  lu.assertEquals(skip_reason(plan, "v:1,1"), "blocked")
  lu.assertEquals(plan.landfill, {})
  local sea = vsea("fill", 140, 169)
  plan = rails.generate(fulgora({ landfill_unlocked = true, elevated_unlocked = false, blocked = sea }))
  lu.assertEquals(skip_reason(plan, "v:1,1"), "elevated_locked")
end

TestRails["test TC#346 회전 선로 칸의 막힌 칸이 모두 매립 가능 칸이고 매립지 해금이면 회전이 놓이고 그 칸이 매립 칸에 더해진다"] = function()
  local plan = rails.generate(input({ landfill_unlocked = true, blocked = { ["96,10"] = "fill" } }))
  lu.assertEquals(plan.skipped, {})
  local set, n = turn_set(plan)
  lu.assertEquals(n, 16)
  lu.assertNotNil(set["1,0|h:0,0>v:1,0"])
  local fill = landfill_set(plan)
  lu.assertTrue(fill["96,10"])
  plan = rails.generate(input({ landfill_unlocked = false, blocked = { ["96,10"] = "fill" } }))
  lu.assertEquals(plan.skipped, { { node = "1,0", reason = "turn_blocked" } })
  plan = rails.generate(input({ landfill_unlocked = true, blocked = { ["96,10"] = "fill", ["97,10"] = "cliff" } }))
  lu.assertEquals(plan.skipped, { { node = "1,0", reason = "turn_blocked" } })
end

TestRails["test TC#462 매립 칸은 변 순서대로, 변 안에서는 칸 키 문자열 순으로, 회전 칸은 그 뒤에 한 번씩 나온다"] = function()
  local blocked = {
    ["9,105"] = "fill", ["10,105"] = "fill", ["150,-1"] = "fill", ["150,9"] = "fill",
    ["96,10"] = "fill", ["104,150"] = "fill", ["104,99"] = "fill",
  }
  local plan = rails.generate(input({ landfill_unlocked = true, blocked = blocked }))
  lu.assertEquals(plan.skipped, {})
  lu.assertEquals(plan.landfill, {
    { x = 10, y = 105 }, { x = 9, y = 105 }, { x = 150, y = 9 }, { x = 104, y = 99 }, { x = 104, y = 150 },
    { x = 96, y = 10 },
  })
  blocked["104,151"] = "cliff"
  plan = rails.generate(input({ landfill_unlocked = false, blocked = blocked }))
  lu.assertEquals(plan.skipped, {
    { edge = "h:0,1", reason = "landfill_locked" },
    { edge = "h:1,0", reason = "landfill_locked" },
    { edge = "v:0,1", reason = "landfill_locked" },
    { edge = "v:1,0", reason = "landfill_locked" },
    { edge = "v:1,1", reason = "blocked", tiles = { "104,150", "104,151" } },
  })
end

TestRails["test TC#461 칸 종류는 물 층 타일마다 용암 층이면 lava, 깊은 원유 바다면 deep, 매립 조건 타일이면 fill, 아니면 water 다"] = function()
  local tiles = {
    water = { water_tile = true },
    ["deepwater"] = { water_tile = true, resource = true },
    lava = { water_tile = true, lava_tile = true },
    ["lava-fill"] = { water_tile = true, lava_tile = true },
    ["oil-ocean-deep"] = { water_tile = true, rail_support = true },
    ["oil-deep-lava"] = { lava_tile = true },
    ["oil-ocean-shallow"] = { water_tile = true },
    grass = { ground_tile = true },
  }
  local kinds = rails.tile_kinds(tiles, { "water", "deepwater", "lava-fill", "oil-ocean-deep", "grass" })
  lu.assertEquals(kinds, {
    water = "fill", deepwater = "fill", lava = "lava", ["lava-fill"] = "lava", ["oil-ocean-deep"] = "deep",
    ["oil-deep-lava"] = "lava", ["oil-ocean-shallow"] = "water",
  })
end

TestRails["test TC#463 칸 키 함수는 좌표를 x .. \",\" .. y 와 같은 문자열로 만든다"] = function()
  local key = rails.key_maker()
  for _, p in ipairs({ { 0, 0 }, { -1, 5 }, { 123456, -7 }, { 5, -1 }, { -1, 5 }, { 7, 7 } }) do
    lu.assertEquals(key(p[1], p[2]), p[1] .. "," .. p[2])
  end
end
