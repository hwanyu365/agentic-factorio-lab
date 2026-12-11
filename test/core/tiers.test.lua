local lu = require("luaunit")
local tiers = require("core.tiers")

TestTiers = {}

local function set(list)
  local t = {}
  for _, n in ipairs(list) do t[n] = true end
  return t
end

TestTiers["test TC#644 연구된 가장 높은 같은 계열로 바꾸고 아니면 그대로 둔다"] = function()
  local mid = set({ "transport-belt", "fast-transport-belt", "underground-belt", "fast-underground-belt", "splitter",
    "inserter", "fast-inserter", "gun-turret" })
  lu.assertEquals(tiers.pick("express-transport-belt", mid), "fast-transport-belt")
  lu.assertEquals(tiers.pick("express-underground-belt", mid), "fast-underground-belt")
  lu.assertEquals(tiers.pick("express-splitter", mid), "splitter")
  lu.assertEquals(tiers.pick("bulk-inserter", mid), "fast-inserter")
  lu.assertEquals(tiers.pick("laser-turret", mid), "gun-turret")
  lu.assertEquals(tiers.pick("roboport", mid), "roboport")
  lu.assertEquals(tiers.pick("long-handed-inserter", mid), "long-handed-inserter")
  lu.assertEquals(tiers.pick("flamethrower-turret", mid), "flamethrower-turret")
  lu.assertEquals(tiers.pick("express-transport-belt", set({ "express-transport-belt" })), "express-transport-belt")
  lu.assertEquals(tiers.pick("express-transport-belt", {}), "express-transport-belt")
  lu.assertEquals(tiers.pick("fast-inserter", set({ "inserter" })), "inserter")
end

TestTiers["test TC#644 맞지 않는 등급은 건너뛰고 맞는 등급이 없으면 그대로 둔다"] = function()
  local all = set({ "underground-belt", "fast-underground-belt" })
  local reach = { ["underground-belt"] = 5, ["fast-underground-belt"] = 7 }
  local function within(gap) return function(c) return reach[c] >= gap end end
  lu.assertEquals(tiers.pick("express-underground-belt", all, within(3)), "fast-underground-belt")
  lu.assertEquals(tiers.pick("express-underground-belt", set({ "underground-belt" }), within(5)), "underground-belt")
  local only = set({ "underground-belt" })
  lu.assertEquals(tiers.pick("express-underground-belt", only, within(6)), "express-underground-belt")
  lu.assertEquals(tiers.pick("express-underground-belt", all, within(9)), "express-underground-belt")
end

TestTiers["test TC#647 지하 벨트 입구마다 같은 방향 같은 줄의 가장 가까운 출구와 짝짓고 간격을 잰다"] = function()
  local ents = {
    { name = "express-underground-belt", type = "input", direction = 4, position = { x = 0.5, y = 0.5 } },
    { name = "express-underground-belt", type = "output", direction = 4, position = { x = 9.5, y = 0.5 } },
    { name = "express-underground-belt", type = "output", direction = 4, position = { x = 3.5, y = 0.5 } },
    { name = "express-underground-belt", type = "output", direction = 4, position = { x = 2.5, y = 1.5 } },
    { name = "express-underground-belt", type = "input", direction = 8, position = { x = 5.5, y = 5.5 } },
    { name = "express-underground-belt", type = "output", direction = 8, position = { x = 5.5, y = 12.5 } },
    { name = "express-underground-belt", type = "output", direction = 0, position = { x = 5.5, y = 7.5 } },
    { name = "express-underground-belt", type = "input", direction = 12, position = { x = 20.5, y = 0.5 } },
  }
  lu.assertEquals(tiers.underground_pairs(ents), {
    { input = 1, output = 3, gap = 3 },
    { input = 5, output = 6, gap = 7 },
  })
end
