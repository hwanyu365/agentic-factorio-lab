local lu = require("luaunit")

TestGui = {}

local element

local function child(parent, spec)
  local e = element(spec)
  e.parent = parent
  local kids = rawget(parent, "children")
  kids[#kids + 1] = e
  return e
end

function element(spec)
  local e = { children = {}, valid = true, tabs = {} }
  for k, v in pairs(spec) do e[k] = v end
  e.style = {}
  e.add = function(s) return child(e, s) end
  e.add_tab = function(tab, content) e.tabs[#e.tabs + 1] = { tab = tab, content = content } end
  e.clear = function() e.children = {} end
  e.destroy = function() e.valid = false end
  return setmetatable(e, {
    __index = function(self, name)
      for _, c in ipairs(rawget(self, "children")) do
        if c.name == name and c.valid then return c end
      end
    end,
  })
end

local function open_window()
  local env = setmetatable({
    storage = { players = {}, grids = {} },
    prototypes = { item = {}, recipe = {}, entity = {}, fluid = {}, recipe_category = {} },
  }, { __index = _G })
  local gui = assert(loadfile("mod/adapter/gui.lua", "t", env))()
  local player = {
    index = 1,
    gui = { screen = element({}), top = element({}), left = element({}) },
    display_resolution = { width = 1920, height = 1009 },
    display_scale = 1,
    surface = { name = "nauvis", index = 1 },
  }
  gui.toggle(player)
  return player.gui.screen[gui.WINDOW], env.storage.players[1].refs
end

local function scroll_ancestor(e)
  local p = e.parent
  while p do
    if p.type == "scroll-pane" then return p end
    p = p.parent
  end
end

local function each(e, fn)
  fn(e)
  for _, c in ipairs(rawget(e, "children")) do each(c, fn) end
end

TestGui["test TC#470 창 안에는 스크롤 창 안의 스크롤 창이 없고, 메가시티 결과 표는 진행 탭 내용 스크롤 안에 있다"] = function()
  local frame, r = open_window()
  local scrolls = 0
  each(frame, function(e)
    if e.type == "scroll-pane" then
      scrolls = scrolls + 1
      lu.assertTrue(scroll_ancestor(e) == nil, "scroll-pane inside scroll-pane")
    end
  end)
  lu.assertEquals(scrolls, #r.pane.tabs)
  lu.assertTrue(scroll_ancestor(r.city_table) == r.pane.tabs[1].content, "city table outside progress tab scroll")
end
