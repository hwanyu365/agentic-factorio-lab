local lu = require("luaunit")
local handplace = require("core.handplace")

TestHandplace = {}

TestHandplace["test TC#16 가까운 유령부터 강조하고 거리가 같으면 y·x 순이다"] = function()
  local ghosts = {
    { id = "far", position = { x = 10, y = 0 } },
    { id = "east", position = { x = 2, y = 0 } },
    { id = "south", position = { x = 0, y = 2 } },
    { id = "west", position = { x = -2, y = 0 } },
  }
  local pos = { x = 0, y = 0 }
  local order = {}
  local left = ghosts
  while #left > 0 do
    local g = handplace.next_ghost(left, pos)
    order[#order + 1] = g.id
    local rest = {}
    for _, x in ipairs(left) do if x ~= g then rest[#rest + 1] = x end end
    left = rest
  end
  lu.assertEquals(order, { "west", "east", "south", "far" })
  lu.assertNil(handplace.next_ghost({}, pos))
end
