std = "lua52"
exclude_files = { "test/vendor/" }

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
