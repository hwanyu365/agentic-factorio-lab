local TOOL = "afl-block-selector"
local WINDOW = "afl-toggle-window"

data:extend({
  {
    type = "selection-tool",
    name = TOOL,
    icon = "__base__/graphics/icons/blueprint.png",
    icon_size = 64,
    flags = { "only-in-cursor", "spawnable", "not-stackable" },
    stack_size = 1,
    select = { border_color = { 0, 1, 0 }, cursor_box_type = "copy", mode = { "nothing" } },
    alt_select = { border_color = { 1, 0.5, 0 }, cursor_box_type = "copy", mode = { "nothing" } },
    send_pre_selection_events = true,
  },
  {
    type = "shortcut",
    name = TOOL,
    action = "spawn-item",
    item_to_spawn = TOOL,
    icon = "__base__/graphics/icons/blueprint.png",
    icon_size = 64,
    small_icon = "__base__/graphics/icons/blueprint.png",
    small_icon_size = 64,
  },
  {
    type = "shortcut",
    name = WINDOW,
    action = "lua",
    toggleable = true,
    associated_control_input = WINDOW,
    icon = "__base__/graphics/icons/train-stop.png",
    icon_size = 64,
    small_icon = "__base__/graphics/icons/train-stop.png",
    small_icon_size = 64,
  },
  {
    type = "custom-input",
    name = WINDOW,
    key_sequence = "ALT + M",
    action = "lua",
  },
})
