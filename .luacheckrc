std = "lua52"
-- CI 의 luarocks 설치 step 이 작업 공간 안에 .luarocks/ 를 둔다.
exclude_files = { "test/vendor/", ".luarocks/" }

-- 업적을 막는 전역(commands·rcon·remote)이 없는 허용 목록이다 → docs/specification.md NFR#2 와 같게 둔다.
files["mod/"] = {
  read_globals = {
    "data", "defines", "game", "helpers", "localised_print", "log", "mods",
    "prototypes", "rendering", "script", "serpent", "settings", "table_size",
  },
  globals = { "storage" },
  not_globals = { "_G" },
}

-- luaunit 은 전역 테이블 Test* 를 찾아 실행한다.
files["test/"] = {
  allow_defined_top = true,
}
