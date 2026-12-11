std = "lua52"
-- CI 의 luarocks 설치 step 이 작업 공간 안에 .luarocks/ 를 둔다.
exclude_files = { "test/vendor/", ".luarocks/", ".adk/" }

-- 표준 전역도 허용 목록이다 → 전역 테이블에 닿는 _ENV·package·debug·load 와 업적을 막는 commands·rcon·remote 가 빠진다.
-- docs/specification.md NFR#2 와 같게 둔다.
files["mod/"] = {
  std = "none",
  read_globals = {
    "assert", "collectgarbage", "error", "getmetatable", "ipairs", "math", "next", "pairs", "pcall", "require", "select",
    "setmetatable", "string", "table", "tonumber", "tostring", "type", "xpcall",
    "data", "defines", "game", "helpers", "localised_print", "log", "mods",
    "prototypes", "rendering", "script", "serpent", "settings", "table_size",
  },
  globals = { "storage" },
}

-- luaunit 은 전역 테이블 Test* 를 찾아 실행한다.
files["test/"] = {
  allow_defined_top = true,
}

-- tools/bp/bundle.py 가 만드는 공개 청사진 데이터다 → 청사진 문자열이 한 줄이다.
files["mod/blueprints/"] = {
  max_line_length = false,
}
