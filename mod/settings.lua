data:extend({
  {
    type = "bool-setting",
    name = "afl-universal-schedule",
    setting_type = "runtime-global",
    default_value = true,
  },
  {
    type = "string-setting",
    name = "afl-train-fuel",
    setting_type = "runtime-global",
    default_value = "coal",
    allowed_values = { "coal", "wood", "carbon", "solid-fuel", "rocket-fuel", "nuclear-fuel" },
  },
  {
    type = "bool-setting",
    name = "afl-hud",
    setting_type = "runtime-per-user",
    default_value = true,
  },
  {
    type = "bool-setting",
    name = "afl-udp-receive",
    setting_type = "runtime-per-user",
    default_value = false,
  },
})
