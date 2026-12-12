-- Data stage: only a hotkey and a shortcut-bar button. No game content is changed.

data:extend({
  {
    type = "custom-input",
    name = "fac-tracker-toggle",
    key_sequence = "CONTROL + SHIFT + P",
    consuming = "none",
    order = "a",
  },
  {
    type = "shortcut",
    name = "fac-tracker-toggle",
    order = "a[fac-tracker]",
    action = "lua",
    toggleable = true,
    associated_control_input = "fac-tracker-toggle",
    icon = "__base__/graphics/icons/lab.png",
    icon_size = 64,
    small_icon = "__base__/graphics/icons/lab.png",
    small_icon_size = 64,
  },
})
