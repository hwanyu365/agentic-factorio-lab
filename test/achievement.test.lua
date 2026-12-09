local lu = require("luaunit")

TestAchievement = {}

local GLOBALS = {
  "assert", "collectgarbage", "error", "getmetatable", "ipairs", "math", "next", "pairs", "pcall", "require", "select",
  "setmetatable", "string", "table", "tonumber", "tostring", "type", "xpcall",
  "data", "defines", "game", "helpers", "localised_print", "log", "mods", "prototypes",
  "rendering", "script", "serpent", "settings", "storage", "table_size",
}
local MEMBERS = {
  game = {
    get_player = true, get_surface = true, players = true, surfaces = true, forces = true, tick = true,
    create_inventory = true, train_manager = true,
  },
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

-- 작업 트리 밖에 둔다 → 테스트가 중간에 끊겨 남아도 luacheck . 와 검증 기록 비교에 끼지 않는다.
-- Windows 의 os.tmpname() 은 드라이브 루트 경로를 주므로 임시 디렉터리 환경변수를 쓴다.
local PROBE = (os.getenv("TMPDIR") or os.getenv("TEMP") or "/tmp")
  .. "/luacheck-probe-" .. tostring({}):gsub("%W", "") .. ".lua"

local function luacheck_as_mod(code)
  local f = assert(io.open(PROBE, "w"))
  f:write(code, "\n")
  f:close()
  local p = io.popen('luacheck --codes --no-color --filename mod/probe.lua - < "' .. PROBE .. '" 2>&1')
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

-- 주석을 지우고 문자열 리터럴을 "S<n>" 자리표시자로 바꾼다 → 문자열 안의 -- 나 낱말이 검사를 가리지 못한다.
local function tokenize(src)
  local out, strings, i = {}, {}, 1
  local function long_bracket(at)
    local eq = src:match("^%[(=*)%[", at)
    if not eq then return nil end
    local close = "]" .. eq .. "]"
    local s, e = src:find(close, at + #eq + 2, true)
    lu.assertNotNil(s, "unfinished long bracket")
    return src:sub(at + #eq + 2, s - 1), e + 1
  end
  local function add_string(value)
    strings[#strings + 1] = value
    out[#out + 1] = '"S' .. #strings .. '"'
  end
  while i <= #src do
    local c = src:sub(i, i)
    if src:sub(i, i + 1) == "--" then
      local _, after = long_bracket(i + 2)
      i = after or (src:find("\n", i, true) or #src + 1)
    elseif c == '"' or c == "'" then
      local j, buf = i + 1, {}
      while true do
        local d = src:sub(j, j)
        lu.assertTrue(d ~= "" and d ~= "\n", "unfinished string")
        if d == "\\" then
          buf[#buf + 1] = src:sub(j, j + 1)
          j = j + 2
        elseif d == c then
          break
        else
          buf[#buf + 1] = d
          j = j + 1
        end
      end
      add_string(table.concat(buf))
      i = j + 1
    elseif c == "[" and long_bracket(i) then
      local value, after = long_bracket(i)
      add_string(value)
      i = after
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  return table.concat(out), strings
end

local function check_source(path, text)
  local code, strings = tokenize(text)
  for at in code:gmatch("()%f[%w_]require%f[^%w_]") do
    local n = code:match('^require%s*%(%s*"S(%d+)"%s*%)', at)
    local name = n and strings[tonumber(n)]
    lu.assertTrue(name ~= nil and name:match("^[%w_%.]+$") ~= nil, path .. ": require must take a string literal")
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
    { "return xpcall(require, f)", "string literal" },
    { "return select(1, require)", "string literal" },
    { 'local s = "--"; local g = game; return g', "without a member access" },
    { "local s = '--[['; return require(name) --]]", "string literal" },
    { "local s = [[--]] local g = helpers return g", "without a member access" },
    { 'local s = "\\"--"; return require(name)', "string literal" },
    { "--[[ x ]] local g = game return g", "without a member access" },
    { 'return require("core/block")', "string literal" },
  }
  for _, c in ipairs(bad) do
    lu.assertErrorMsgContains(c[2], check_source, "probe", c[1])
  end
  check_source("probe", 'local b = require("core.block")\n-- require("_G") game helpers\n'
    .. "--[==[\nlocal g = game\n]==]\n"
    .. 'local s = "require game helpers" .. [[ local g = game ]]\n'
    .. "return game.tick, helpers.write_file, b, t.game, t:helpers(), s")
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
