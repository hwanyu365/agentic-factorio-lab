std = "lua52"
-- CI 의 luarocks 설치 step 이 작업 공간 안에 .luarocks/ 를 둔다.
exclude_files = { "test/vendor/", ".luarocks/" }

files["mod/"] = {
  read_globals = {
    "commands", "data", "defines", "game", "helpers", "localised_print", "log", "mods",
    "prototypes", "rcon", "remote", "rendering", "script", "serpent", "settings", "table_size",
  },
  globals = { "storage" },
}

-- luaunit 은 전역 테이블 Test* 를 찾아 실행한다.
files["test/"] = {
  allow_defined_top = true,
}
