local lu = require("luaunit")
local fluidnet = require("core.fluidnet")

TestFluidnet = {}

local function four(x, y)
  return { { x = x, y = y }, { x = x, y = y }, { x = x, y = y }, { x = x, y = y } }
end

local function c(positions, direction, kind, max)
  return { positions = positions, direction = direction, type = kind or "normal", max = max }
end

local function p4(a, b, cc, d)
  return { { x = a[1], y = a[2] }, { x = b[1], y = b[2] }, { x = cc[1], y = cc[2] }, { x = d[1], y = d[2] } }
end

local ALL = { c(four(0, 0), 0), c(four(0, 0), 4), c(four(0, 0), 8), c(four(0, 0), 12) }
local BOXES = {
  pipe = { { production = "none", connections = ALL } },
  ["pipe-to-ground"] = {
    { production = "none", connections = { c(four(0, 0), 0), c(four(0, 0), 8, "underground", 10) } },
  },
  pump = { { production = "none", connections = {
    c(p4({ 0, -0.5 }, { 0.5, 0 }, { 0, 0.5 }, { -0.5, 0 }), 0),
    c(p4({ 0, 0.5 }, { -0.5, 0 }, { 0, -0.5 }, { 0.5, 0 }), 8),
  } } },
  ["chemical-plant"] = {
    { production = "input", connections = { c(p4({ -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 }), 0) } },
    { production = "input", connections = { c(p4({ 1, -1 }, { 1, 1 }, { -1, 1 }, { -1, -1 }), 0) } },
    { production = "output", connections = { c(p4({ -1, 1 }, { -1, -1 }, { 1, -1 }, { 1, 1 }), 8) } },
    { production = "output", connections = { c(p4({ 1, 1 }, { -1, 1 }, { -1, -1 }, { 1, -1 }), 8) } },
  },
}
local PRODUCTS = { acid = { "sulfuric-acid" }, two = { "a", "b" } }

local function boxes(name) return BOXES[name] end
local function products(recipe) return PRODUCTS[recipe] or {} end
local function e(name, x, y, dir, recipe)
  return { name = name, position = { x = x, y = y }, direction = dir, recipe = recipe }
end

TestFluidnet["test TC#759 짝 없는 지하 파이프 출구의 유체는 이어진 기계 출력 유체가 하나일 때만이다"] = function()
  local ents = {
    e("chemical-plant", 0.5, 0.5, 0, "acid"),
    e("pipe", -0.5, 2.5, 0),
    e("pump", -0.5, 4, 8),
    e("pipe-to-ground", -0.5, 5.5, 0),
    e("pipe-to-ground", -0.5, -1.5, 8),
    e("pipe-to-ground", 5.5, 0.5, 12),
    e("pipe-to-ground", 8.5, 0.5, 4),
    e("chemical-plant", 40.5, 0.5, 0, "two"),
    e("pipe", 39.5, 2.5, 0), e("pipe", 40.5, 2.5, 0), e("pipe", 41.5, 2.5, 0),
    e("pipe-to-ground", 40.5, 3.5, 0),
  }
  local got = fluidnet.exits(ents, boxes, products)
  table.sort(got, function(a, b) return a.x == b.x and a.y < b.y or a.x < b.x end)
  lu.assertEquals(got, {
    { x = -0.5, y = -1.5, dir = 0 },
    { x = -0.5, y = 5.5, dir = 8, fluid = "sulfuric-acid" },
    { x = 40.5, y = 3.5, dir = 8 },
  })
  lu.assertEquals(fluidnet.exits({}, boxes, products), {})
end

local function sorted(list)
  table.sort(list, function(a, b)
    if a.x ~= b.x then return a.x < b.x end
    if a.y ~= b.y then return a.y < b.y end
    return a.dir < b.dir
  end)
  return list
end

local function net_of(nets, i)
  for _, n in ipairs(nets) do
    for _, m in ipairs(n.members) do
      if m == i and #n.sides > 0 then return n end
    end
  end
end

TestFluidnet["test TC#771 관망은 이어진 건물 무리이고 sides 는 관·지하 관의 이어지지 않은 쪽이다"] = function()
  local ents = {
    e("pipe", 0.5, 0.5, 0), e("pipe", 1.5, 0.5, 0), e("pipe", 2.5, 0.5, 0),
    e("pipe-to-ground", 10.5, 0.5, 0), e("pipe-to-ground", 10.5, 5.5, 8),
    e("chemical-plant", 20.5, 0.5, 0, "acid"), e("pipe", 19.5, -1.5, 0),
  }
  local nets = fluidnet.nets(ents, boxes)
  local a = net_of(nets, 1)
  table.sort(a.members)
  lu.assertEquals(a.members, { 1, 2, 3 })
  lu.assertEquals(sorted(a.sides), sorted({
    { x = -0.5, y = 0.5, dir = 12 }, { x = 3.5, y = 0.5, dir = 4 },
    { x = 0.5, y = -0.5, dir = 0 }, { x = 0.5, y = 1.5, dir = 8 },
    { x = 1.5, y = -0.5, dir = 0 }, { x = 1.5, y = 1.5, dir = 8 },
    { x = 2.5, y = -0.5, dir = 0 }, { x = 2.5, y = 1.5, dir = 8 },
  }))
  local b = net_of(nets, 4)
  table.sort(b.members)
  lu.assertEquals(b.members, { 4, 5 })
  lu.assertEquals(sorted(b.sides), sorted({ { x = 10.5, y = -0.5, dir = 0 }, { x = 10.5, y = 6.5, dir = 8 } }))
  local c3 = net_of(nets, 7)
  table.sort(c3.members)
  lu.assertEquals(c3.members, { 6, 7 })
  lu.assertEquals(sorted(c3.sides), sorted({
    { x = 18.5, y = -1.5, dir = 12 }, { x = 20.5, y = -1.5, dir = 4 }, { x = 19.5, y = -2.5, dir = 0 },
  }))
  lu.assertNil(net_of(nets, 6) ~= c3 and net_of(nets, 6) or nil)
  local under = fluidnet.nets({
    e("pipe-to-ground", 30.5, 0.5, 0), e("pipe-to-ground", 30.5, 2.5, 0), e("pipe-to-ground", 30.5, 8.5, 8),
  }, boxes)
  local bc = net_of(under, 2)
  table.sort(bc.members)
  lu.assertEquals(bc.members, { 2, 3 })
  lu.assertEquals(net_of(under, 1).members, { 1 })
  lu.assertEquals(fluidnet.nets({}, boxes), {})
end

TestFluidnet["test TC#772 재료로 그 유체를 받는 기계의 관망과 저장 탱크 관망의 관 칸을 고른다"] = function()
  BOXES["storage-tank"] = { { production = "none", connections = { c(four(1, 0), 4) } } }
  local ents = {
    e("chemical-plant", 0.5, 0.5, 0, "battery"), e("pipe", -0.5, -1.5, 0),
    e("chemical-plant", 30.5, 0.5, 0, "plastic"), e("pipe", 29.5, -1.5, 0),
    e("storage-tank", 50.5, 0.5, 0), e("pipe", 52.5, 0.5, 0), e("pipe-to-ground", 53.5, 0.5, 12),
    e("pipe", 70.5, 0.5, 0),
  }
  local inputs = { battery = { "sulfuric-acid" }, plastic = { "petroleum-gas" } }
  local function takes(recipe) return inputs[recipe] or {} end
  local nets = fluidnet.nets(ents, boxes)
  local got = fluidnet.takes(nets, ents, takes, "sulfuric-acid")
  lu.assertEquals(#got, 1)
  lu.assertIs(got[1], net_of(nets, 2))
  lu.assertEquals(#fluidnet.takes(nets, ents, takes, "lubricant"), 0)
  local cells = fluidnet.tank_cells(nets, ents)
  table.sort(cells, function(p, q) return p.x < q.x end)
  lu.assertEquals(cells, { { x = 52.5, y = 0.5 }, { x = 53.5, y = 0.5 } })
  BOXES["storage-tank"] = nil
end

TestFluidnet["test TC#775 이은 관망은 다시 고르지 않고, 경로 끝은 잇는 방향의 탱크 관 칸에만 닿는다"] = function()
  local ents = {
    e("pipe", 0.5, 0.5, 0), e("pipe", 1.5, 0.5, 0),
    e("pipe", 10.5, 0.5, 0),
  }
  local nets = fluidnet.nets(ents, boxes)
  local done = {}
  lu.assertEquals(#fluidnet.fresh(nets, ents, done), 2)
  fluidnet.mark(net_of(nets, 1), ents, done)
  local grown = { e("pipe", 0.5, 0.5, 0), e("pipe", 1.5, 0.5, 0), e("pipe", 2.5, 0.5, 0), e("pipe", 10.5, 0.5, 0) }
  local gnets = fluidnet.nets(grown, boxes)
  local left = fluidnet.fresh(gnets, grown, done)
  lu.assertEquals(#left, 1)
  lu.assertIs(left[1], net_of(gnets, 4))
  lu.assertEquals(#fluidnet.fresh(nets, ents, done), 2)
  local at = { ["5,3"] = "tank" }
  lu.assertEquals(fluidnet.touch({ name = "pipe", x = 5, y = 4 }, at), "tank")
  lu.assertEquals(fluidnet.touch({ name = "pipe", x = 4, y = 3 }, at), "tank")
  lu.assertEquals(fluidnet.touch({ name = "pipe-to-ground", x = 5, y = 4, dir = 0 }, at), "tank")
  lu.assertNil(fluidnet.touch({ name = "pipe-to-ground", x = 5, y = 4, dir = 8 }, at))
  lu.assertNil(fluidnet.touch({ name = "pipe", x = 6, y = 4 }, at))
end
