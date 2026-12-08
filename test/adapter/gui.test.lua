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

local function open_window(setup)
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
  if setup then setup(env) end
  gui.toggle(player)
  return player.gui.screen[gui.WINDOW], env.storage.players[1].refs, gui, player, env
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

local function shown(e)
  while e do
    if e.visible == false then return false end
    e = e.parent
  end
  return true
end

local function find(root, pred)
  local found
  each(root, function(e) if not found and pred(e) then found = e end end)
  return found
end

local PICKS = { recipe = "afl-recipe", resource = "afl-resource", product = "afl-product" }
local LABELS = { recipe = "afl-gui.recipe", resource = "afl-gui.resource", product = "afl-gui.product" }

local function visible_picks(frame)
  local out = {}
  for key, name in pairs(PICKS) do
    local input = find(frame, function(e) return e.name == name end)
    local label = find(frame, function(e)
      return e.type == "label" and type(e.caption) == "table" and e.caption[1] == LABELS[key]
    end)
    lu.assertNotNil(input, name)
    lu.assertNotNil(label, LABELS[key])
    lu.assertEquals(shown(label), shown(input), key .. " label and input differ")
    if shown(input) then out[key] = true end
  end
  return out
end

TestGui["test TC#482 블록 계획 탭 고르기와 라벨은 종류에 맞게 보이고 숨긴 값은 그대로다"] = function()
  local frame, r, gui, player = open_window()
  lu.assertEquals(visible_picks(frame), { recipe = true, product = true })
  r.recipe.elem_value = "iron-gear-wheel"
  r.product.elem_value = "heavy-oil"
  r.kind.selected_index = 2
  gui.kind_changed(player)
  lu.assertEquals(visible_picks(frame), { resource = true })
  r.kind.selected_index = 5
  gui.kind_changed(player)
  lu.assertEquals(visible_picks(frame), {})
  r.kind.selected_index = 1
  gui.kind_changed(player)
  lu.assertEquals(visible_picks(frame), { recipe = true, product = true })
  lu.assertEquals(r.recipe.elem_value, "iron-gear-wheel")
  lu.assertEquals(r.product.elem_value, "heavy-oil")
end

TestGui["test TC#482 마지막 입력 채굴로 열거나 진행 탭 채굴 버튼으로 채우면 자원만 보인다"] = function()
  local frame = open_window(function(env)
    env.storage.players[1] = { last_input = { kind = "mining", target = 30 } }
  end)
  lu.assertEquals(visible_picks(frame), { resource = true })
  local frame2, _, gui, player = open_window(function(env)
    env.prototypes.entity["iron-ore"] = { type = "resource" }
  end)
  lu.assertTrue(gui.city_fill(player, { afl_city = "mining", name = "iron-ore", target = 60 }))
  lu.assertEquals(visible_picks(frame2), { resource = true })
end

TestGui["test TC#482 레시피·자원 라벨 키는 en·ko 로캘에 있다"] = function()
  for _, lang in ipairs({ "en", "ko" }) do
    local keys, current = {}, nil
    for line in io.lines("mod/locale/" .. lang .. "/locale.cfg") do
      local section = line:match("^%[(.+)%]$")
      if section then current = section elseif current == "afl-gui" then
        local k = line:match("^([^=]+)=.+$")
        if k then keys[k] = true end
      end
    end
    lu.assertTrue(keys.recipe, lang .. " recipe")
    lu.assertTrue(keys.resource, lang .. " resource")
  end
end
