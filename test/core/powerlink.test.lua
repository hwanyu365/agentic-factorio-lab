local lu = require("luaunit")
local powerlink = require("core.powerlink")

local SMALL = { name = "medium-electric-pole", reach = 9 }
local BIG = { name = "big-electric-pole", reach = 30 }

local function side(x0, y0, poles, used)
  return { poles = poles, used = used or {}, rect = { x0 = x0, y0 = y0, x1 = x0 + 90, y1 = y0 + 90 } }
end

local function pole(x, y) return { x = x, y = y, reach = 9 } end

local function check_chain(a, b, chain)
  local seq = { a.poles }
  for _, p in ipairs(chain) do seq[#seq + 1] = { p } end
  seq[#seq + 1] = b.poles
  local function reach_of(p) return p.reach or (p.big and BIG.reach or SMALL.reach) end
  for i = 1, #seq - 1 do
    local ok = false
    for _, u in ipairs(seq[i]) do
      for _, v in ipairs(seq[i + 1]) do
        local r = math.min(reach_of(u), reach_of(v))
        if (u.x - v.x) ^ 2 + (u.y - v.y) ^ 2 <= r * r then ok = true end
      end
    end
    lu.assertTrue(ok, "link " .. i)
  end
end

local function tiles_of(p)
  local size = p.big and 2 or 1
  local x0, y0 = p.x - size / 2, p.y - size / 2
  local out = {}
  for x = x0, x0 + size - 1 do for y = y0, y0 + size - 1 do out[#out + 1] = x .. "," .. y end end
  return out
end

TestPowerlink = {}

TestPowerlink["test TC#599 가장자리 전주끼리는 대형 전주 쌍 둘로 잇는다"] = function()
  local a = side(10, 10, { pole(97.5, 40.5) })
  local b = side(110, 10, { pole(112.5, 40.5) })
  local chain = assert(powerlink.plan(a, b, "east", SMALL, BIG))
  lu.assertEquals(#chain, 2)
  lu.assertTrue(chain[1].big and chain[2].big)
  lu.assertTrue(chain[1].x < 100 and chain[2].x > 110)
  check_chain(a, b, chain)
end

TestPowerlink["test TC#599 블록 안쪽 전주까지 건물 자리를 피한 중형 사슬로 잇는다"] = function()
  local used = {}
  for y = 10, 99 do used["80," .. y] = y ~= 70 end
  local a = side(10, 10, { pole(60.5, 40.5) }, used)
  local b = side(10, 110, { pole(40.5, 150.5) })
  local chain = assert(powerlink.plan(a, b, "south", SMALL, BIG))
  local bigs = 0
  for _, p in ipairs(chain) do
    if p.big then bigs = bigs + 1 end
    lu.assertEquals(p.name, p.big and BIG.name or SMALL.name)
    for _, t in ipairs(tiles_of(p)) do lu.assertNil(a.used[t] and t or nil) end
  end
  lu.assertEquals(bigs, 2)
  check_chain(a, b, chain)
end

TestPowerlink["test TC#599 새 전주 수가 가장 적은 사슬이다"] = function()
  local a = side(10, 10, { pole(88.5, 40.5) })
  local b = side(110, 10, { pole(112.5, 40.5) })
  local chain = assert(powerlink.plan(a, b, "east", SMALL, BIG))
  lu.assertEquals(#chain, 2)
end

TestPowerlink["test TC#600 한쪽에 전주가 없거나 가장자리 대형 자리가 막히면 nil 이다"] = function()
  local a = side(10, 10, { pole(97.5, 40.5) })
  lu.assertNil(powerlink.plan(a, side(110, 10, {}), "east", SMALL, BIG))
  local used = {}
  for x = 110, 113 do for y = 10, 99 do used[x .. "," .. y] = true end end
  lu.assertNil(powerlink.plan(a, side(110, 10, { pole(130.5, 40.5) }, used), "east", SMALL, BIG))
end

TestPowerlink["test TC#600 같은 입력에 같은 결과다"] = function()
  local function run()
    return powerlink.plan(side(10, 10, { pole(60.5, 40.5) }), side(110, 10, { pole(150.5, 70.5) }), "east", SMALL, BIG)
  end
  lu.assertEquals(run(), run())
end

TestPowerlink["test TC#601 새 블록마다 이웃 블록 항목과의 쌍을 한 번씩 낸다"] = function()
  local existing = { ["0,0"] = true, ["5,5"] = true }
  local function has(bx, by) return existing[bx .. "," .. by] == true end
  local pairs_ = powerlink.pairs({ { bx = 1, by = 0 }, { bx = 1, by = 1 } }, has)
  lu.assertEquals(pairs_, {
    { a = { bx = 1, by = 0 }, b = { bx = 1, by = 1 }, side = "south" },
    { a = { bx = 1, by = 0 }, b = { bx = 0, by = 0 }, side = "west" },
  })
  lu.assertEquals(powerlink.pairs({ { bx = 3, by = 3 } }, has), {})
end

TestPowerlink["test TC#601 블록 항목 전주와 건물 자리는 절대 좌표다"] = function()
  local entry = {
    origin = { x = 110, y = 10 },
    entities = {
      { name = "assembling-machine-2", x = 5, y = 5, w = 3, h = 3 },
      { name = "medium-electric-pole", x = 9, y = 5, w = 1, h = 1 },
    },
  }
  local s = powerlink.side_of(entry, 90, function(name) return name == "medium-electric-pole" and 9 or nil end)
  lu.assertEquals(s.poles, { { x = 119.5, y = 15.5, reach = 9 } })
  lu.assertTrue(s.used["117,17"])
  lu.assertTrue(s.used["119,15"])
  lu.assertNil(s.used["118,15"])
  lu.assertEquals(s.rect, { x0 = 110, y0 = 10, x1 = 200, y1 = 100 })
end
