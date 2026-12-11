local lu = require("luaunit")
local science = require("core.science")
local catalog = require("core.bp_catalog")

TestScience = {}

TestScience["test TC#687 SPM 에서 팩별 모듈 수와 연구소 수를 낸다"] = function()
  lu.assertEquals(science.modules(60, 1.5), 1)
  lu.assertEquals(science.modules(60, 0.75), 2)
  lu.assertEquals(science.modules(1000, 1.5), 12)
  lu.assertEquals(science.modules(1000, 0.75), 23)
  lu.assertEquals(science.modules(0, 1.5), 0)
  lu.assertEquals(science.modules(-5, 1.5), 0)
  lu.assertEquals(science.labs(60, 60, 1), 60)
  lu.assertEquals(science.labs(60, 60, 2.5), 24)
  lu.assertEquals(science.labs(60, 30, 1), 30)
  lu.assertEquals(science.labs(0, 60, 1), 0)
end

TestScience["test TC#688 모듈을 왼쪽 줄부터 세로로 쌓고 수용량을 낸다"] = function()
  local sq = { x = 17, y = 10, size = 150 }
  local got, cap = science.stack(sq, 20, 13, 5)
  lu.assertEquals(cap, 77)
  lu.assertEquals(#got, 5)
  lu.assertEquals(got[1], { x = 17, y = 10 })
  lu.assertEquals(got[2], { x = 17, y = 23 })
  lu.assertEquals(got[5], { x = 17, y = 62 })
  got = science.stack(sq, 20, 13, 12)
  lu.assertEquals(got[11], { x = 17, y = 140 })
  lu.assertEquals(got[12], { x = 37, y = 10 })
  got, cap = science.stack(sq, 151, 13, 3)
  lu.assertEquals(got, {})
  lu.assertEquals(cap, 0)
end

TestScience["test TC#689 연구소 조각을 위 줄부터 가로로 잇고 줄 끝을 표시한다"] = function()
  local got = science.rows({ x = 0, y = 0, size = 150 }, 24, 34, 8)
  lu.assertEquals(#got, 8)
  lu.assertEquals(got[1], { x = 0, y = 0 })
  lu.assertEquals(got[6], { x = 120, y = 0, last = true })
  lu.assertEquals(got[7], { x = 0, y = 34 })
  lu.assertEquals(got[8], { x = 24, y = 34, last = true })
  for i = 1, 5 do lu.assertNil(got[i].last) end
  lu.assertEquals(#science.rows({ x = 0, y = 0, size = 150 }, 24, 34, 100), 24)
end

TestScience["test TC#690 칸마다 한 키씩 차례로 나누고 못 놓은 수를 센다"] = function()
  local cells = { { x = 0, y = 0 }, { x = 182, y = 0 }, { x = 364, y = 0 } }
  local jobs, short = science.assign(cells, {
    { key = "red", n = 1, cap = 77 }, { key = "yellow", n = 23, cap = 12 }, { key = "labs", n = 2, cap = 24 },
  })
  lu.assertEquals(#jobs, 3)
  lu.assertEquals({ jobs[1].key, jobs[1].n, jobs[1].cell.x }, { "red", 1, 0 })
  lu.assertEquals({ jobs[2].key, jobs[2].n, jobs[2].cell.x }, { "yellow", 12, 182 })
  lu.assertEquals({ jobs[3].key, jobs[3].n, jobs[3].cell.x }, { "yellow", 11, 364 })
  lu.assertEquals(short, 2)
  jobs, short = science.assign(cells, { { key = "red", n = 0, cap = 77 }, { key = "labs", n = 3, cap = 0 } })
  lu.assertEquals(jobs, {})
  lu.assertEquals(short, 3)
end

TestScience["test TC#691 빈 칸만 과학 칸으로 쓴다"] = function()
  lu.assertTrue(science.usable({}, "mixed_empty"))
  lu.assertTrue(science.usable({ key = "mixed_empty" }, "mixed_empty"))
  lu.assertFalse(science.usable({ key = "mixed_st6" }, "mixed_empty"))
  lu.assertFalse(science.usable({ solar = true }, "mixed_empty"))
  lu.assertFalse(science.usable({ science = "sci_red_tile" }, "mixed_empty"))
end

TestScience["test TC#692 과학 모듈 5종과 연구소 조각 2종"] = function()
  local want = {
    ["automation-science-pack"] = 1.5, ["logistic-science-pack"] = 1.5, ["chemical-science-pack"] = 0.75,
    ["production-science-pack"] = 0.75, ["utility-science-pack"] = 0.75,
  }
  local list = catalog.list("science")
  lu.assertEquals(#list, 5)
  for _, e in ipairs(list) do
    lu.assertEquals(e.rate, want[e.variant], e.key)
    lu.assertStrContains(e.label, tostring(e.rate) .. "/s")
    lu.assertTrue((e.info.counts["assembling-machine-2"] or 0) > 0, e.key)
    want[e.variant] = nil
  end
  lu.assertEquals(want, {})
  local labs = catalog.list("labs")
  lu.assertEquals(#labs, 2)
  for _, e in ipairs(labs) do lu.assertEquals(e.info.counts.lab, 35, e.key) end
  lu.assertEquals(catalog.get("labs_tile_end").variant, "end")
end

TestScience["test TC#694 전선이 닿는 전신주끼리 한 묶음이다"] = function()
  local pts = {
    { x = 0, y = 0, reach = 9 }, { x = 8, y = 0, reach = 9 }, { x = 15, y = 0, reach = 7.5 },
    { x = 40, y = 0, reach = 30 }, { x = 60, y = 0, reach = 30 },
  }
  local groups = science.components(pts)
  lu.assertEquals(#groups, 2)
  lu.assertEquals(#groups[1], 3)
  lu.assertEquals(#groups[2], 2)
  pts[3].reach = 6.5
  lu.assertEquals(#science.components(pts), 3)
  lu.assertEquals(science.components({}), {})
end

local function close(a, b, r) return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 <= r * r end

local function free(p, boxes)
  for _, b in ipairs(boxes) do
    if p.x - 0.5 < b[3] and p.x + 0.5 > b[1] and p.y - 0.5 < b[4] and p.y + 0.5 > b[2] then return false end
  end
  return true
end

TestScience["test TC#695 칸 전신주에서 묶음까지 막힌 자리를 피해 전신주를 잇는다"] = function()
  local start, target = { x = 0.5, y = 0.5, reach = 30 }, { x = 40.5, y = 0.5, reach = 7.5 }
  local wall = { { 10, -3, 12, 4 } }
  local path = science.feed({ start }, { target }, 9, wall)
  lu.assertTrue(#path >= 4)
  lu.assertTrue(close(start, path[1], 9))
  for i = 2, #path do lu.assertTrue(close(path[i - 1], path[i], 9), "step " .. i) end
  lu.assertTrue(close(path[#path], target, 7.5))
  for _, p in ipairs(path) do
    lu.assertTrue(free(p, wall), "blocked " .. p.x .. "," .. p.y)
    lu.assertEquals(p.x % 1, 0.5)
  end
  lu.assertEquals(science.feed({ start }, { { x = 5.5, y = 0.5, reach = 7.5 } }, 9, {}), {})
  lu.assertNil(science.feed({ start }, { target }, 9, { { -100, -100, 100, 100 } }))
end
