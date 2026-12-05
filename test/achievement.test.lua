local lu = require("luaunit")

TestAchievement = {}

local GLOBALS = {
  "data", "defines", "game", "helpers", "localised_print", "log", "mods", "prototypes",
  "rendering", "script", "serpent", "settings", "storage", "table_size",
}
local MEMBERS = {
  game = { get_player = true, get_surface = true, players = true, surfaces = true, forces = true, tick = true },
  helpers = { write_file = true, recv_udp = true, json_to_table = true, table_to_json = true, create_profiler = true },
}

local function sorted(list)
  local out = {}
  for _, v in ipairs(list) do out[#out + 1] = v end
  table.sort(out)
  return out
end

TestAchievement["test TC#25 .luacheckrc 의 mod/ 전역 목록이 허용 목록과 같고 _G 가 막혀 있다"] = function()
  local env = { files = {} }
  assert(loadfile(".luacheckrc", "t", env))()
  local mod = env.files["mod/"]
  local listed = {}
  for _, g in ipairs(mod.read_globals or {}) do listed[#listed + 1] = g end
  for _, g in ipairs(mod.globals or {}) do listed[#listed + 1] = g end
  lu.assertEquals(sorted(listed), sorted(GLOBALS))
  local blocked = {}
  for _, g in ipairs(mod.not_globals or {}) do blocked[g] = true end
  lu.assertTrue(blocked._G)
end

TestAchievement["test TC#25 모드 코드의 game·helpers 멤버가 모두 허용 목록 안에 있다"] = function()
  local list = io.popen('git ls-files --cached --others --exclude-standard -- "mod/*.lua"')
  local files = 0
  for path in list:lines() do
    files = files + 1
    local f = assert(io.open(path, "r"))
    local text = f:read("*a")
    f:close()
    for owner, allowed in pairs(MEMBERS) do
      for member in text:gmatch("%f[%w_]" .. owner .. "%s*[%.:]%s*([%w_]+)") do
        lu.assertTrue(allowed[member], path .. ": " .. owner .. "." .. member)
      end
      lu.assertNil(text:match("%f[%w_]" .. owner .. "%s*%["), path .. ": dynamic " .. owner .. "[...]")
    end
  end
  list:close()
  lu.assertTrue(files > 0)
end
