local lu = require("luaunit")
local bind = require("directive.bind")

local function entry(force, kind, request, state)
  return { force = force, kind = kind, request = request, state = state, entities = { 1, 2 } }
end

local function surfaces()
  return {
    {
      index = 1, name = "nauvis", planet = "nauvis",
      grid = { origin = { x = 0, y = 0 }, pitch = 100, cars = 4, car_gap = 6 },
      blocks = {
        [1] = {
          [2] = entry("player", "production", { kind = "production", recipe = "gear", target = 60 }, "done"),
        },
        [3] = { [4] = entry("enemy", "production", { kind = "production", recipe = "x", target = 1 }, "planned") },
        [5] = { [6] = entry("player", "mining", { kind = "mining", resource = "iron-ore", target = 120 }, "building") },
        [7] = {
          [8] = entry("player", "production", {
            kind = "production", recipe = "advanced-oil-processing", target = 300, product = "heavy-oil",
          }, "planned"),
        },
      },
      production = { a = { produced = 1 } },
    },
    { index = 2, name = "vulcanus", planet = "vulcanus" },
  }
end

TestDirectiveBind = {}

TestDirectiveBind["test TC#100 검사 입력은 표면마다 행성·격자 유무와 그 세력의 블록 항목만 담는다"] = function()
  local c = bind.context(surfaces(), "player")
  lu.assertEquals(c.surfaces.nauvis.planet, "nauvis")
  lu.assertTrue(c.surfaces.nauvis.has_grid)
  lu.assertFalse(c.surfaces.vulcanus.has_grid)
  lu.assertNotNil(c.surfaces.nauvis.blocks[1][2])
  lu.assertNotNil(c.surfaces.nauvis.blocks[5][6])
  lu.assertNil(c.surfaces.nauvis.blocks[3])
end

TestDirectiveBind["test TC#106 내보내기 입력은 그 세력 블록을 종류·종류별 입력(싣는 유체 포함)·상태로 옮긴다"] = function()
  local s = bind.export_surfaces(surfaces(), "player")[1]
  lu.assertEquals({ s.index, s.name, s.planet }, { 1, "nauvis", "nauvis" })
  lu.assertEquals(s.grid.pitch, 100)
  lu.assertEquals(s.production, { a = { produced = 1 } })
  lu.assertEquals(s.blocks, {
    [1] = { [2] = { kind = "production", inputs = { recipe = "gear", per_minute = 60 }, status = "done" } },
    [5] = { [6] = { kind = "mining", inputs = { resource = "iron-ore", per_minute = 120 }, status = "building" } },
    [7] = { [8] = {
      kind = "production", inputs = { recipe = "advanced-oil-processing", product = "heavy-oil", per_minute = 300 },
      status = "planned",
    } },
  })
end

TestDirectiveBind["test TC#268 격자 없는 행성 표면은 grid 없이 빈 블록과 생산량으로 싣고 행성 아닌 표면은 뺀다"] = function()
  local list = surfaces()
  list[2].production = { coal = { produced = 30 } }
  list[3] = { index = 3, name = "platform-1", production = { b = { produced = 1 } } }
  local out = bind.export_surfaces(list, "player")
  lu.assertEquals(#out, 2)
  lu.assertEquals({ out[1].name, out[2].name }, { "nauvis", "vulcanus" })
  local v = out[2]
  lu.assertEquals({ v.index, v.planet }, { 2, "vulcanus" })
  lu.assertNil(v.grid)
  lu.assertEquals(v.blocks, {})
  lu.assertEquals(v.production, { coal = { produced = 30 } })
end

TestDirectiveBind["test TC#267 전력 블록은 종류 power 와 목표 MW 로 내보낸다"] = function()
  local s = surfaces()[1]
  s.blocks = { [0] = { [0] = { kind = "power", force = "player", state = "planned",
    request = { kind = "power", target = 30 } } } }
  local list = bind.export_surfaces({ s }, "player")
  lu.assertEquals(list[1].blocks, { [0] = { [0] = { kind = "power", inputs = { mw = 30 }, status = "planned" } } })
end

TestDirectiveBind["test TC#364 원자력 블록은 종류 nuclear 와 목표 MW 로 내보낸다"] = function()
  local s = surfaces()[1]
  s.blocks = { [0] = { [0] = { kind = "nuclear", force = "player", state = "planned",
    request = { kind = "nuclear", target = 320 } } } }
  local list = bind.export_surfaces({ s }, "player")
  lu.assertEquals(list[1].blocks, { [0] = { [0] = { kind = "nuclear", inputs = { mw = 320 }, status = "planned" } } })
end

TestDirectiveBind["test TC#101 결과 줄 문구는 사유 키·안내·문자열을 구분해 고른다"] = function()
  lu.assertEquals(bind.reason_text({ status = "skipped", reason = "not-approved" }), { "afl-reason.not-approved" })
  local t = bind.reason_text({ status = "failed", reason = "overlap", notice = { code = "overlap", count = 3 } })
  lu.assertEquals(t[1], "afl-notice.overlap")
  lu.assertEquals(t[2], 3)
  lu.assertEquals(bind.reason_text({ status = "failed", reason = "boom at line 3" }), "boom at line 3")
  lu.assertEquals(bind.reason_text({ status = "ok" }), "")
end

TestDirectiveBind["test TC#102 할 일은 최근 50개만 남고 비우기로 모두 지워진다"] = function()
  local list = {}
  for i = 1, 53 do bind.add_todo(list, "t" .. i, i) end
  lu.assertEquals(#list, 50)
  lu.assertEquals(list[1], { text = "t4", tick = 4 })
  lu.assertEquals(list[50], { text = "t53", tick = 53 })
  lu.assertEquals(bind.clear_todos(list), {})
end

TestDirectiveBind["test TC#103 생산량은 품목마다 10분 분당 값이고 0 은 빠진다"] = function()
  local flow = {
    ["iron-plate"] = { input = 900, output = 0 }, coal = { input = 0, output = 30 }, stone = { input = 0, output = 0 },
  }
  local out = bind.production({ ["iron-plate"] = 5, stone = 1 }, { coal = 2, stone = 1 }, function(name, category)
    return flow[name][category]
  end)
  lu.assertEquals(out, { ["iron-plate"] = { produced = 900 }, coal = { consumed = 30 } })
end

TestDirectiveBind["test TC#103 해금 목록은 켜진 레시피·연구된 기술 이름순이다"] = function()
  local out = bind.unlocked(
    { b = { enabled = true }, a = { enabled = true }, c = { enabled = false } },
    { z = { researched = true }, y = { researched = false }, x = { researched = true } }
  )
  lu.assertEquals(out, { recipes = { "a", "b" }, technologies = { "x", "z" } })
end

TestDirectiveBind["test TC#443 해금 목록은 숨김·매개변수·재활용 레시피를 뺀다"] = function()
  local out = bind.unlocked({
    gear = { enabled = true, categories = { "crafting" } },
    ["parameter-0"] = { enabled = true, parameter = true },
    ["recipe-unknown"] = { enabled = true, hidden = true },
    ["gear-recycling"] = { enabled = true, categories = { "recycling" } },
  }, {})
  lu.assertEquals(out.recipes, { "gear" })
end

TestDirectiveBind["test TC#105 실행은 화면에 그려진 미리보기 번호가 기다리는 지시서와 같을 때만 그 지시서를 꺼낸다"] = function()
  local p = {}
  local first = bind.pend(p, { id = "a" }, { { index = 1 } }, "paste")
  local second = bind.pend(p, { id = "b" }, { { index = 1 } }, "udp")
  lu.assertNotEquals(first, second)
  lu.assertNil(bind.take(p, first))
  lu.assertEquals(p.directive.directive.id, "b")
  lu.assertEquals(bind.take(p, second).directive.id, "b")
  lu.assertNil(p.directive)
  lu.assertNil(bind.take(p, second))
  lu.assertNil(bind.take(p, nil))
end

TestDirectiveBind["test TC#532 대기 지시서를 버리면 그 전 미리보기 번호로 꺼낼 수 없다"] = function()
  local p = {}
  local seq = bind.pend(p, { id = "a" }, { { index = 1 } }, "paste")
  bind.drop(p)
  lu.assertNil(p.directive)
  lu.assertNil(bind.take(p, seq))
  bind.drop(p)
  lu.assertNil(p.directive)
end

TestDirectiveBind["test TC#107 UDP 패킷은 받은 플레이어가 있고 수신을 켰을 때만 그 플레이어에게 간다"] = function()
  local players = {
    [0] = { valid = true, on = true },
    [1] = { valid = true, on = true }, [2] = { valid = true, on = false }, [3] = { valid = false, on = true },
  }
  local function lookup(i) return players[i] end
  local function enabled(pl) return pl.on end
  lu.assertIs(bind.udp_receiver(1, lookup, enabled), players[1])
  lu.assertNil(bind.udp_receiver(0, lookup, enabled))
  lu.assertNil(bind.udp_receiver(2, lookup, enabled))
  lu.assertNil(bind.udp_receiver(3, lookup, enabled))
  lu.assertNil(bind.udp_receiver(9, lookup, enabled))
end

TestDirectiveBind["test TC#109 철거 대상은 그 세력의 안쪽 중심 건물이고 유령은 지울 대상이다"] = function()
  local mine, other = { name = "player" }, { name = "enemy" }
  local area = { left_top = { x = 0, y = 0 }, right_bottom = { x = 10, y = 10 } }
  local function e(name, force, x, y, type_, building)
    return { name = name, force = force, position = { x = x, y = y }, type = type_ or "container",
      prototype = { is_building = building ~= false } }
  end
  local list = {
    e("in", mine, 5, 5),
    e("ghost", mine, 2, 2, "entity-ghost", false),
    e("tile", mine, 3, 3, "tile-ghost", false),
    e("enemy", other, 5, 5),
    e("enemy-ghost", other, 5, 5, "entity-ghost", false),
    e("car", mine, 5, 5, "car", false),
    e("edge-left", mine, -0.5, 5),
    e("edge-top", mine, 5, -0.5),
    e("edge-right", mine, 10, 5),
    e("edge-bottom", mine, 5, 10),
    e("corner", mine, 0, 0),
  }
  local destroy, order = bind.deconstruct_targets(list, area, mine)
  local function names(t)
    local r = {}
    for i, x in ipairs(t) do r[i] = x.name end
    return r
  end
  lu.assertEquals(names(destroy), { "ghost", "tile" })
  lu.assertEquals(names(order), { "in", "corner" })
end

TestDirectiveBind["test TC#404 대기·연료 블록은 종류 depot 와 목표 열차 수로 내보낸다"] = function()
  local s = surfaces()[1]
  s.blocks = { [0] = { [0] = { kind = "depot", force = "player", state = "planned",
    request = { kind = "depot", target = 6 } } } }
  local list = bind.export_surfaces({ s }, "player")
  lu.assertEquals(list[1].blocks, { [0] = { [0] = { kind = "depot", inputs = { trains = 6 }, status = "planned" } } })
end
