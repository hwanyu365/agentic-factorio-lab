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
