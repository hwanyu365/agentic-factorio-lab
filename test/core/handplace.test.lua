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

TestHandplace["test TC#88 플레이어 세력 블록 항목이 있는 블록 내부의 유령만 남긴다"] = function()
  local cfg = { origin = { x = 0, y = 0 }, pitch = 100 }
  local map = { [0] = { [0] = { force = "player" } }, [1] = { [0] = { force = "enemy" } } }
  local ghosts = {
    { id = "inside", position = { x = 50.5, y = 50.5 } },
    { id = "band", position = { x = 2.5, y = 50.5 } },
    { id = "band-y", position = { x = 50.5, y = 2.5 } },
    { id = "edge", position = { x = 98.5, y = 50.5 } },
    { id = "enemy-block", position = { x = 150.5, y = 50.5 } },
    { id = "no-entry", position = { x = 50.5, y = 150.5 } },
  }
  local kept = {}
  for i, g in ipairs(handplace.in_blocks(ghosts, cfg, map, "player")) do kept[i] = g.id end
  lu.assertEquals(kept, { "inside", "edge" })
end

TestHandplace["test TC#92 강조 중인 유령은 유효하고 같은 표면 반경 안이며 대상 판정을 통과할 때만 유지한다"] = function()
  local t = { valid = true, surface_index = 1, position = { x = 10, y = 0 } }
  local here = { surface_index = 1, position = { x = 0, y = 0 } }
  local function in_block() return true end
  lu.assertTrue(handplace.keep(t, here, 32, in_block))
  lu.assertFalse(handplace.keep(nil, here, 32, in_block))
  lu.assertFalse(handplace.keep({ valid = false, surface_index = 1, position = t.position }, here, 32, in_block))
  lu.assertFalse(handplace.keep(t, { surface_index = 2, position = here.position }, 32, in_block))
  lu.assertFalse(handplace.keep(t, { surface_index = 1, position = { x = 50, y = 0 } }, 32, in_block))
  lu.assertFalse(handplace.keep(t, here, 32, function() return false end))
end

TestHandplace["test TC#471 대상 판정은 블록과 무관하게 플레이어 세력 유령이면 참이고 강조 유지에 쓰인다"] = function()
  local own = handplace.own_force("player")
  local outside = { valid = true, surface_index = 1, position = { x = 4, y = 0 }, force = { name = "player" } }
  local enemy = { valid = true, surface_index = 1, position = { x = 4, y = 0 }, force = { name = "enemy" } }
  local here = { surface_index = 1, position = { x = 0, y = 0 } }
  lu.assertTrue(own(outside))
  lu.assertFalse(own(enemy))
  lu.assertTrue(handplace.keep(outside, here, 32, own))
  lu.assertFalse(handplace.keep(enemy, here, 32, own))
end
