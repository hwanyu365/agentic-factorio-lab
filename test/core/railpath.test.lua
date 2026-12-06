local lu = require("luaunit")
local railpath = require("core.railpath")

TestRailpath = {}

local function strip(pieces)
  local out = {}
  for i, p in ipairs(pieces) do out[i] = { p.kind, p.x, p.y, p.direction } end
  return out
end

TestRailpath["test TC#110 동행에서 남행으로 꺾는 우회전은 a·b·b·a 조각이고 두 축으로 13칸 움직인다"] = function()
  local pieces, last = railpath.path({ x = 20, y = 7, heading = 4 }, { 5, 6, 7, 8 })
  lu.assertEquals(strip(pieces), {
    { "curved_a", 22, 7, 6 },
    { "curved_b", 27, 9, 6 },
    { "curved_b", 31, 13, 0 },
    { "curved_a", 33, 18, 0 },
  })
  lu.assertEquals(last, { x = 33, y = 20, heading = 8 })
end

TestRailpath["test TC#110 네 방향 우회전은 모두 진행 방향으로 13칸, 오른쪽으로 13칸 움직인다"] = function()
  local forward = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }
  for h = 0, 12, 4 do
    local headings = {}
    for k = 1, 4 do headings[k] = (h + k) % 16 end
    local pieces, last = railpath.path({ x = 0, y = 0, heading = h }, headings)
    local f, r = forward[h], forward[(h + 4) % 16]
    lu.assertEquals(#pieces, 4)
    lu.assertEquals({ last.x, last.y }, { 13 * (f[1] + r[1]), 13 * (f[2] + r[2]) }, "heading " .. h)
    lu.assertEquals(last.heading, (h + 4) % 16)
  end
end

TestRailpath["test TC#110 이웃한 조각은 앞 조각의 끝점과 뒤 조각의 시작 끝점이 같고 바깥 방향이 반대다"] = function()
  local pieces = railpath.path({ x = 0, y = 7, heading = 4 }, { 4, 5, 6, 7, 8, 8 })
  lu.assertEquals(#pieces, 6)
  for i = 1, #pieces - 1 do
    local joined = 0
    for _, a in ipairs(railpath.ends(pieces[i])) do
      for _, b in ipairs(railpath.ends(pieces[i + 1])) do
        if a.x == b.x and a.y == b.y and (a.outward + 8) % 16 == b.outward then joined = joined + 1 end
      end
    end
    lu.assertEquals(joined, 1, "piece " .. i)
  end
end

TestRailpath["test TC#111 분기 S자는 갈라질 때 a·반대각선·a 로 진행 14칸, 오른쪽 4칸 비킨다"] = function()
  local pieces, last = railpath.path({ x = 12, y = 7, heading = 4 }, { 5, 5, 4 })
  lu.assertEquals(strip(pieces), {
    { "curved_a", 14, 7, 6 },
    { "half_diagonal", 19, 9, 6 },
    { "curved_a", 24, 11, 14 },
  })
  lu.assertEquals(last, { x = 26, y = 11, heading = 4 })
end

TestRailpath["test TC#111 합쳐지는 S자는 동행·서행 모두 진행 방향 왼쪽으로 4칸 비킨다"] = function()
  local _, last = railpath.path({ x = 12, y = 7, heading = 4 }, { 3, 3, 4 })
  lu.assertEquals(last, { x = 26, y = 3, heading = 4 })
  _, last = railpath.path({ x = 78, y = 89, heading = 12 }, { 11, 11, 12 })
  lu.assertEquals(last, { x = 64, y = 93, heading = 12 })
end
