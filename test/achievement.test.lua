local lu = require("luaunit")

TestAchievement = {}

local GLOBALS = {
  "assert", "error", "getmetatable", "ipairs", "math", "next", "pairs", "pcall", "require", "select",
  "setmetatable", "string", "table", "tonumber", "tostring", "type", "xpcall",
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

TestAchievement["test TC#25 .luacheckrc 의 mod/ 전역 목록이 표준·게임 허용 목록과 같고 표준 전역 묶음을 쓰지 않는다"] = function()
  local env = { files = {} }
  assert(loadfile(".luacheckrc", "t", env))()
  local mod = env.files["mod/"]
  local listed = {}
  for _, g in ipairs(mod.read_globals or {}) do listed[#listed + 1] = g end
  for _, g in ipairs(mod.globals or {}) do listed[#listed + 1] = g end
  lu.assertEquals(sorted(listed), sorted(GLOBALS))
  lu.assertEquals(mod.std, "none")
end

local PROBE = ".luacheck-probe.lua"

local function luacheck_as_mod(code)
  local f = assert(io.open(PROBE, "w"))
  f:write(code, "\n")
  f:close()
  local p = io.popen("luacheck --codes --no-color --filename mod/probe.lua - < " .. PROBE .. " 2>&1")
  local out = p:read("*a")
  p:close()
  os.remove(PROBE)
  return out
end

TestAchievement["test TC#25 목록 밖 전역을 쓴 모드 코드는 luacheck 가 거부한다"] = function()
  local denied = {
    "_ENV", "_G", "package", "debug", "load", "loadstring", "dofile", "loadfile", "rawget", "rawset",
    "commands", "rcon", "remote", "os", "io", "coroutine", "print",
  }
  for _, name in ipairs(denied) do
    local out = luacheck_as_mod("return " .. name)
    lu.assertStrContains(out, "W113", false)
    lu.assertStrContains(out, "'" .. name .. "'", false)
  end
  local out = luacheck_as_mod("local g = _ENV\nreturn g.commands")
  lu.assertStrContains(out, "W113")
  out = luacheck_as_mod("return game.players, math.floor(1), table.sort, string.rep('a', 2)")
  lu.assertStrContains(out, "0 warnings / 0 errors")
end

local function check_source(path, text)
  local function strip(src)
    return (src:gsub("%-%-%[(=*)%[.-%]%1%]", ""):gsub("%-%-[^\n]*", ""))
  end
  local code = strip(text)
  for at in code:gmatch("()%f[%w_]require%f[^%w_]") do
    local name = code:match('^require%s*%(%s*"([%w_%.]+)"%s*%)', at)
      or code:match("^require%s*%(%s*'([%w_%.]+)'%s*%)", at)
    lu.assertNotNil(name, path .. ": require must take a string literal")
    local file = "mod/" .. name:gsub("%.", "/") .. ".lua"
    local f = io.open(file, "r")
    lu.assertNotNil(f, path .. ": require of a module outside mod/: " .. name)
    f:close()
  end
  for owner, allowed in pairs(MEMBERS) do
    for at in code:gmatch("()%f[%w_]" .. owner .. "%f[^%w_]") do
      local before = at > 1 and code:sub(at - 1, at - 1) or ""
      if before ~= "." and before ~= ":" then
        local member = code:match("^" .. owner .. "%s*[%.:]%s*([%w_]+)", at)
        lu.assertNotNil(member, path .. ": " .. owner .. " used without a member access")
        lu.assertTrue(allowed[member], path .. ": " .. owner .. "." .. tostring(member))
      end
    end
  end
end

TestAchievement["test TC#25 require 는 mod/ 모듈 문자열로만, game·helpers 는 허용 멤버 접근으로만 쓴다"] = function()
  local bad = {
    { 'return require("_G")', "outside mod/" },
    { "return pcall(require, 'x')", "string literal" },
    { "local r = require\nreturn r", "string literal" },
    { "return require(name)", "string literal" },
    { 'return require("core.nope")', "outside mod/" },
    { "local g = game\nreturn g", "without a member access" },
    { "return f(helpers)", "without a member access" },
    { 'return game["print"]', "without a member access" },
    { "return game.print", "game.print" },
  }
  for _, c in ipairs(bad) do
    lu.assertErrorMsgContains(c[2], check_source, "probe", c[1])
  end
  check_source("probe", 'local b = require("core.block")\n-- require("_G") game helpers\n'
    .. "return game.tick, helpers.write_file, b, t.game, t:helpers()")
end

TestAchievement["test TC#25 모드 코드의 game·helpers 멤버가 모두 허용 목록 안에 있다"] = function()
  local list = io.popen('git ls-files --cached --others --exclude-standard -- "mod/*.lua"')
  local files = 0
  for path in list:lines() do
    files = files + 1
    local f = assert(io.open(path, "r"))
    local text = f:read("*a")
    f:close()
    check_source(path, text)
  end
  list:close()
  lu.assertTrue(files > 0)
end
