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
