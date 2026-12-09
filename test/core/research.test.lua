local lu = require("luaunit")
local research = require("core.research")

local TREE = {
  a = { prerequisites = {} },
  trig = { trigger = true, prerequisites = { "a" } },
  b = { prerequisites = { "a" } },
  c = { prerequisites = { "b", "trig" } },
  d = { prerequisites = { "b" } },
  goal = { prerequisites = { "d", "c" } },
}

local function lookup(done)
  return function(name)
    local t = TREE[name]
    return { researched = done[name] == true, trigger = t.trigger == true, prerequisites = t.prerequisites }
  end
end

TestResearch = {}

TestResearch["test TC#595 선행을 이름순 깊이 우선으로 앞에 두고 연구한·대기열 기술은 뺀다"] = function()
  local plan = research.plan("d", lookup({}), {})
  lu.assertEquals(plan.order, { "a", "b", "d" })
  lu.assertNil(plan.trigger)
  plan = research.plan("d", lookup({ a = true }), { b = true })
  lu.assertEquals(plan.order, { "d" })
  plan = research.plan("d", lookup({ a = true, b = true }), { d = true })
  lu.assertEquals(plan.order, {})
end

TestResearch["test TC#595 트리거 연구와 그것에 기대는 기술은 빼고 처음 만난 트리거 이름을 낸다"] = function()
  local plan = research.plan("goal", lookup({}), {})
  lu.assertEquals(plan.order, { "a", "b", "d" })
  lu.assertEquals(plan.trigger, "trig")
  plan = research.plan("goal", lookup({ a = true, trig = true }), {})
  lu.assertEquals(plan.order, { "b", "c", "d", "goal" })
  lu.assertNil(plan.trigger)
  plan = research.plan("trig", lookup({ a = true }), {})
  lu.assertEquals(plan.order, {})
  lu.assertEquals(plan.trigger, "trig")
end

TestResearch["test TC#596 버튼 대상은 트리거가 아닌 미연구 기술 목표뿐이다"] = function()
  local look = lookup({ a = true })
  lu.assertEquals(research.button({ kind = "tech", name = "b", done = false }, look), "b")
  lu.assertNil(research.button({ kind = "tech", name = "trig", done = false }, look))
  lu.assertNil(research.button({ kind = "tech", name = "a", done = true }, look))
  lu.assertNil(research.button({ kind = "item", name = "b", done = false }, look))
  lu.assertNil(research.button(nil, look))
  lu.assertNil(research.button({ kind = "tech", name = "gone", done = false }, function() return nil end))
end

TestResearch["test TC#596 알림은 넣은 수·남은 수·트리거·모두 이미 있음을 낸다"] = function()
  lu.assertEquals(research.notices({ order = { "a", "b", "d" } }, 3), { { code = "research_queued", count = 3 } })
  lu.assertEquals(research.notices({ order = { "a", "b", "d" }, trigger = "trig" }, 1), {
    { code = "research_queued", count = 1 },
    { code = "research_queue_full", count = 2 },
    { code = "research_trigger", tech = "trig" },
  })
  lu.assertEquals(research.notices({ order = { "a" } }, 0), { { code = "research_queue_full", count = 1 } })
  lu.assertEquals(research.notices({ order = {}, trigger = "trig" }, 0),
    { { code = "research_trigger", tech = "trig" } })
  lu.assertEquals(research.notices({ order = {} }, 0), { { code = "research_already" } })
end
