-- Panel (Next / Missing / Goals tabs), on-screen panel of pinned actions, GUI event handlers.
-- Vanilla styles only.

local common = require("scripts.common")
local milestones = require("scripts.milestones")

local gui = {}

local FRAME = "fac_tracker_frame"
local HUD = "fac_tracker_hud"
local TABS_NAME = "fac_tracker_tabs"
local TABS = { "next", "missing", "goals" }
local SHORTCUT = "fac-tracker-toggle"

local TYPE_COLOR = {
  research = { 0.55, 0.78, 1 },
  craft = { 1, 0.8, 0.35 },
  build = { 0.55, 1, 0.55 },
}

local GOAL_STATUS_COLOR = {
  met = common.GREEN,
  settling = common.YELLOW,
  waiting = common.GREY,
  unsatisfied = common.RED,
}

--- Set by control.lua: called after a change that needs a new analysis pass.
gui.on_change = function(force) end

local function tag(t) return { fac_tracker = t } end

local function serialize(t) return serpent.line(t, { comment = false }) end

function gui.pdata(player_index)
  local p = storage.players[player_index]
  if not p then
    p = { pins = {}, sig = {}, tab = 1 }
    storage.players[player_index] = p
  end
  return p
end

function gui.get_analysis(player)
  local fdata = storage.forces[player.force.index]
  if not fdata or not fdata.analysis then return nil end
  if player.mod_settings["fac-tracker-rate-scope"].value == "current" then
    return fdata.analysis["s" .. player.surface.index] or fdata.analysis.all
  end
  return fdata.analysis.all
end

local function find_action(a, key)
  if not a then return nil end
  for _, act in ipairs(a.actions) do
    if act.key == key then return act end
  end
  return nil
end

local function notify(player, text)
  local ok = pcall(player.create_local_flying_text, { text = text, create_at_cursor = true })
  if not ok then player.print(text) end
end

local function open_tech(player, name)
  if not pcall(player.open_technology_gui, name) then
    notify(player, { "fac-tracker.cannot-open" })
  end
end

local function open_pedia(player, key)
  local proto = key and common.proto(key)
  if not proto or not pcall(player.open_factoriopedia_gui, proto) then
    notify(player, { "fac-tracker.cannot-open" })
  end
end

------------------------------------------------------------------------------
-- Building blocks
------------------------------------------------------------------------------

local function add_label(parent, caption, style, color)
  local l = parent.add { type = "label", caption = caption, style = style }
  if color then l.style.font_color = color end
  return l
end

local function add_icon(parent, key, tooltip, t)
  local args = { type = "sprite-button", style = "slot_button", tooltip = tooltip }
  local sprite = common.sprite(key)
  if sprite then args.sprite = sprite else args.caption = "?" end
  if t then args.tags = tag(t) end
  return parent.add(args)
end

local function add_small_sprite(parent, key, tooltip)
  local sprite = common.sprite(key)
  if not sprite then return end
  local s = parent.add { type = "sprite", sprite = sprite, tooltip = tooltip }
  s.style.width = 20
  s.style.height = 20
  s.style.stretch_image_to_widget_size = true
end

local function add_row(parent)
  local r = parent.add { type = "flow", direction = "horizontal" }
  r.style.vertical_align = "center"
  r.style.horizontal_spacing = 8
  return r
end

local function add_section(parent, caption)
  local l = add_label(parent, caption, "bold_label")
  l.style.top_margin = 6
  return l
end

local function visible_actions(player, a)
  local p = gui.pdata(player.index)
  local max = player.mod_settings["fac-tracker-max-actions"].value
  local out = {}
  for _, act in ipairs(a.actions) do
    if p.pins[act.key] then out[#out + 1] = act end
  end
  for _, act in ipairs(a.actions) do
    if not p.pins[act.key] and #out < max then out[#out + 1] = act end
  end
  return out
end

------------------------------------------------------------------------------
-- Tabs: each has a signature (what it shows) and a builder.
------------------------------------------------------------------------------

local signatures, builders = {}, {}

function signatures.next(player, a)
  if not a then return "none" end
  local p = gui.pdata(player.index)
  local acts = {}
  for _, act in ipairs(visible_actions(player, a)) do
    acts[#acts + 1] = { act.key, act.type, act.title, act.reason, p.pins[act.key] or false }
  end
  return serialize({ a.stage, a.stage_count, a.stage_name, math.floor(a.progress * 100), a.done, acts,
    gui.hud_enabled(player) })
end

function builders.next(player, c, a)
  if not a then
    add_label(c, { "fac-tracker.no-data" }, nil, common.GREY)
    return
  end
  if a.done then
    add_label(c, { "fac-tracker.all-done" }, "bold_label", common.GREEN)
  else
    add_label(c, { "fac-tracker.stage", tostring(a.stage), tostring(a.stage_count), a.stage_name }, "bold_label")
    local bar = c.add { type = "progressbar", value = math.max(0, math.min(1, a.progress)) }
    bar.style.horizontally_stretchable = true
  end
  c.add { type = "line" }

  local p = gui.pdata(player.index)
  local actions = visible_actions(player, a)
  if #actions == 0 then
    add_label(c, { "fac-tracker.no-actions" }, nil, common.GREY)
  end
  for _, act in ipairs(actions) do
    local row = add_row(c)
    local tip = act.type == "research" and { "fac-tracker.click-research" }
      or act.type == "craft" and { "fac-tracker.click-craft" }
      or { "fac-tracker.click-build" }
    add_icon(row, act.sprite, tip, { kind = "action", key = act.key })
    local col = row.add { type = "flow", direction = "vertical" }
    col.style.horizontally_stretchable = true
    col.style.vertical_spacing = 0
    local top = col.add { type = "flow", direction = "horizontal" }
    add_label(top, { "fac-tracker.type-" .. act.type }, "bold_label", TYPE_COLOR[act.type])
    add_label(top, act.title, "bold_label")
    local reason = add_label(col, act.reason, nil, common.GREY)
    reason.style.single_line = false
    reason.style.maximal_width = 340
    row.add { type = "checkbox", state = p.pins[act.key] or false, caption = { "fac-tracker.pin" },
      tooltip = { "fac-tracker.pin-tooltip" }, tags = tag { kind = "pin", key = act.key } }
  end

  c.add { type = "line" }
  c.add { type = "checkbox", state = gui.hud_enabled(player), caption = { "fac-tracker.hud-toggle" },
    tooltip = { "fac-tracker.hud-toggle-tooltip" }, tags = tag { kind = "hud_toggle" } }
end

function signatures.missing(player, a)
  if not a then return "none" end
  local rates = {}
  for _, e in ipairs(a.rates) do
    rates[#rates + 1] = { e.key, common.fmt(e.current), common.fmt(e.need), common.fmt(e.consumed) }
  end
  local never = {}
  for _, e in ipairs(a.never) do never[#never + 1] = e.key end
  return serialize({ a.locked, never, rates, a.truncated })
end

function builders.missing(player, c, a)
  if not a then
    add_label(c, { "fac-tracker.no-data" }, nil, common.GREY)
    return
  end

  add_section(c, { "fac-tracker.block-locked" })
  if #a.locked == 0 then add_label(c, { "fac-tracker.none" }, nil, common.GREY) end
  for _, e in ipairs(a.locked) do
    local r = add_row(c)
    local key = "technology/" .. e.name
    add_icon(r, key, { "fac-tracker.open-tech" }, { kind = "open_tech", tech = e.name })
    add_label(r, common.lname(key))
    add_label(r, { "fac-tracker.prereqs-left", tostring(e.remaining) }, nil, common.GREY)
    for _, pack in ipairs(e.missing) do
      local pkey = "item/" .. pack
      add_small_sprite(r, pkey, { "fac-tracker.pack-not-produced", common.lname(pkey) })
    end
  end

  add_section(c, { "fac-tracker.block-never" })
  if #a.never == 0 then add_label(c, { "fac-tracker.none" }, nil, common.GREY) end
  for _, e in ipairs(a.never) do
    local r = add_row(c)
    add_icon(r, e.key, { "fac-tracker.open-pedia" }, { kind = "open_item", key = e.key })
    add_label(r, common.lname(e.key))
    add_label(r, { "fac-tracker.never-produced" }, nil, common.RED)
  end

  add_section(c, { "fac-tracker.block-rates" })
  if #a.rates == 0 then add_label(c, { "fac-tracker.none" }, nil, common.GREY) end
  for _, e in ipairs(a.rates) do
    local r = add_row(c)
    add_icon(r, e.key, { "fac-tracker.open-pedia" }, { kind = "open_item", key = e.key })
    add_label(r, common.lname(e.key))
    local l = add_label(r, { "fac-tracker.rate-line", common.fmt(e.current), common.fmt(e.need) }, nil,
      common.status_color(e.ratio))
    l.tooltip = { "fac-tracker.rate-tooltip", common.fmt(e.current), common.fmt(e.need),
      common.fmt(e.consumed), common.fmt(math.max(0, e.need - e.current)) }
  end

  if a.truncated then
    add_label(c, { "fac-tracker.truncated" }, nil, common.YELLOW)
  end
end

function signatures.goals(player, a)
  if not a then return "none" end
  local fdata = storage.forces[player.force.index]
  local goals = {}
  for _, g in ipairs(a.goals) do
    goals[#goals + 1] = { g.key, common.fmt(g.rate), common.fmt(g.current), common.fmt(g.last_minute), g.status }
  end
  return serialize({ fdata.preset, a.milestones, goals })
end

function builders.goals(player, c, a)
  if not a then
    add_label(c, { "fac-tracker.no-data" }, nil, common.GREY)
    return
  end
  local fdata = storage.forces[player.force.index]

  local r = add_row(c)
  add_label(r, { "fac-tracker.preset" })
  local items, selected = {}, 1
  for i, id in ipairs(milestones.PRESETS) do
    items[i] = { "fac-tracker.preset-" .. id }
    if id == fdata.preset then selected = i end
  end
  r.add { type = "drop-down", items = items, selected_index = selected, tags = tag { kind = "preset" } }

  add_section(c, { "fac-tracker.milestones" })
  if #a.milestones == 0 then add_label(c, { "fac-tracker.none" }, nil, common.GREY) end
  for i, m in ipairs(a.milestones) do
    local row = add_row(c)
    local color = (m.status == "done" and common.GREEN) or (m.status == "current" and common.YELLOW) or common.GREY
    add_label(row, { "fac-tracker.status-" .. m.status }, "bold_label", color).style.minimal_width = 70
    add_label(row, { "", tostring(i), ". ", m.name }).style.horizontally_stretchable = true
    if m.manual then
      row.add { type = "button", caption = { "fac-tracker.unmark" }, tags = tag { kind = "mark", id = m.id, value = false } }
    elseif m.status ~= "done" then
      row.add { type = "button", caption = { "fac-tracker.mark-done" }, tags = tag { kind = "mark", id = m.id, value = true } }
    end
  end

  add_section(c, { "fac-tracker.goals" })
  if #a.goals == 0 then add_label(c, { "fac-tracker.no-goals" }, nil, common.GREY) end
  for _, g in ipairs(a.goals) do
    local row = add_row(c)
    add_icon(row, g.key, { "fac-tracker.open-pedia" }, { kind = "open_item", key = g.key })
    add_label(row, common.lname(g.key)).style.horizontally_stretchable = true
    local color = GOAL_STATUS_COLOR[g.status] or common.GREY
    local l = add_label(row, { "fac-tracker.rate-line", common.fmt(g.current), common.fmt(g.rate) }, nil, color)
    l.tooltip = { "fac-tracker.goal-tooltip", common.fmt(g.current), common.fmt(g.last_minute),
      common.fmt(g.rate), common.fmt(g.consumed), common.fmt(math.max(0, g.rate - g.current)) }
    local s = add_label(row, { "fac-tracker.goal-" .. g.status }, "bold_label", color)
    s.tooltip = { "fac-tracker.goal-" .. g.status .. "-tooltip" }
    s.style.minimal_width = 90
    row.add { type = "sprite-button", style = "tool_button_red", sprite = "utility/trash",
      tooltip = { "fac-tracker.remove-goal" }, tags = tag { kind = "remove_goal", key = g.key } }
  end
end

-- The "add a target" row is built once, so a refresh never wipes what the player is typing.
local function build_goal_adder(c)
  local f = c.add { type = "flow", name = "fac_tracker_goal_add", direction = "horizontal" }
  f.style.vertical_align = "center"
  f.style.top_margin = 8
  f.style.horizontal_spacing = 8
  add_label(f, { "fac-tracker.add-goal" })
  f.add { type = "choose-elem-button", name = "fac_tracker_goal_item", elem_type = "item" }
  local tf = f.add { type = "textfield", name = "fac_tracker_goal_rate", text = "30", numeric = true,
    allow_decimal = true, allow_negative = false, tags = tag { kind = "goal_rate" } }
  tf.style.width = 70
  add_label(f, { "fac-tracker.per-minute" })
  f.add { type = "button", caption = { "fac-tracker.add" }, tags = tag { kind = "add_goal" } }
end

------------------------------------------------------------------------------
-- Panel lifecycle
------------------------------------------------------------------------------

function gui.is_open(player)
  return player.gui.screen[FRAME] ~= nil
end

function gui.open(player)
  local screen = player.gui.screen
  if screen[FRAME] then return end
  local p = gui.pdata(player.index)

  local frame = screen.add { type = "frame", name = FRAME, direction = "vertical" }
  if p.location then frame.location = p.location else frame.auto_center = true end

  local bar = frame.add { type = "flow", direction = "horizontal" }
  bar.drag_target = frame
  bar.add { type = "label", caption = { "fac-tracker.title" }, style = "frame_title", ignored_by_interaction = true }
  local drag = bar.add { type = "empty-widget", style = "draggable_space_header", ignored_by_interaction = true }
  drag.style.height = 24
  drag.style.horizontally_stretchable = true
  drag.style.right_margin = 4
  bar.add { type = "sprite-button", style = "frame_action_button", sprite = "utility/close",
    tooltip = { "fac-tracker.close" }, tags = tag { kind = "close" } }

  local tabs = frame.add { type = "tabbed-pane", name = TABS_NAME }
  for _, name in ipairs(TABS) do
    local tab = tabs.add { type = "tab", caption = { "fac-tracker.tab-" .. name } }
    local content = tabs.add { type = "scroll-pane", name = "fac_tracker_tab_" .. name, direction = "vertical" }
    content.style.minimal_width = 480
    content.style.maximal_height = 560
    content.style.padding = 8
    tabs.add_tab(tab, content)
    if name == "goals" then
      content.add { type = "flow", name = "fac_tracker_goals_dyn", direction = "vertical" }
      build_goal_adder(content)
    end
  end
  tabs.selected_tab_index = p.tab or 1

  p.sig = {}
  gui.render(player)
  player.set_shortcut_toggled(SHORTCUT, true)
end

function gui.close(player)
  local frame = player.gui.screen[FRAME]
  local p = gui.pdata(player.index)
  if frame then
    p.location = frame.location
    frame.destroy()
  end
  p.sig = {}
  player.set_shortcut_toggled(SHORTCUT, false)
end

--- Destroys and recreates the GUI (after a mod update or setting change).
function gui.rebuild(player)
  local was_open = gui.is_open(player)
  if was_open then gui.close(player) end
  local hud = player.gui.left[HUD]
  if hud then hud.destroy() end
  local p = gui.pdata(player.index)
  p.hud_sig = nil
  if was_open then gui.open(player) else gui.update_hud(player, gui.get_analysis(player)) end
end

--- Actions the player pinned that are still recommended, in ranking order.
local function pinned_actions(player, a)
  local p = gui.pdata(player.index)
  local out = {}
  for _, act in ipairs(a.actions) do
    if p.pins[act.key] then out[#out + 1] = act end
  end
  return out
end

function gui.hud_enabled(player)
  return player.mod_settings["fac-tracker-show-hud"].value
end

function gui.set_hud_enabled(player, enabled)
  player.mod_settings["fac-tracker-show-hud"] = { value = enabled }
end

--- The on-screen HUD shows only what the player pinned. Nothing pinned, no HUD.
function gui.update_hud(player, a)
  local p = gui.pdata(player.index)
  local hud = player.gui.left[HUD]
  local pinned = (a and gui.hud_enabled(player)) and pinned_actions(player, a) or {}
  if #pinned == 0 then
    if hud then hud.destroy() end
    p.hud_sig = nil
    return
  end
  local rows = {}
  for _, act in ipairs(pinned) do rows[#rows + 1] = { act.key, act.type, act.title, act.reason } end
  local sig = serialize(rows)
  if hud and p.hud_sig == sig then return end
  p.hud_sig = sig

  if hud then hud.clear() else hud = player.gui.left.add { type = "frame", name = HUD, direction = "vertical" } end
  local head = add_row(hud)
  add_label(head, { "fac-tracker.hud-title" }, "bold_label").style.horizontally_stretchable = true
  head.add { type = "sprite-button", style = "frame_action_button", sprite = "utility/close",
    tooltip = { "fac-tracker.hud-hide" }, tags = tag { kind = "hud_off" } }
  for _, act in ipairs(pinned) do
    local row = add_row(hud)
    local icon = add_icon(row, act.sprite, act.reason, { kind = "action", key = act.key })
    icon.style.size = 28
    local l = add_label(row, { "", { "fac-tracker.type-" .. act.type }, " ", act.title })
    l.tooltip = act.reason
  end
end

--- Redraws the open panel's tabs whose content changed, and the HUD.
function gui.render(player)
  if not (player and player.valid and player.connected) then return end
  local a = gui.get_analysis(player)
  local frame = player.gui.screen[FRAME]
  if frame then
    local p = gui.pdata(player.index)
    local tabs = frame[TABS_NAME]
    for _, name in ipairs(TABS) do
      local content = tabs and tabs["fac_tracker_tab_" .. name]
      if content then
        local sig = signatures[name](player, a)
        if p.sig[name] ~= sig then
          p.sig[name] = sig
          local target = content
          if name == "goals" then target = content["fac_tracker_goals_dyn"] end
          target.clear()
          builders[name](player, target, a)
        end
      end
    end
  end
  gui.update_hud(player, a)
end

------------------------------------------------------------------------------
-- Actions
------------------------------------------------------------------------------

function gui.run_action(player, key)
  local act = find_action(gui.get_analysis(player), key)
  if not act then return end
  if act.type == "research" then
    open_tech(player, act.tech)
  elseif act.type == "craft" and act.recipe then
    if player.character and player.get_craftable_count(act.recipe) > 0 then
      player.begin_crafting { count = 1, recipe = act.recipe }
    else
      notify(player, { "fac-tracker.cannot-craft" })
    end
  else
    open_pedia(player, act.item or act.key)
  end
end

function gui.add_goal(player, flow)
  local chooser = flow["fac_tracker_goal_item"]
  local field = flow["fac_tracker_goal_rate"]
  local item = chooser and chooser.elem_value
  if type(item) == "table" then item = item.name end
  local rate = field and tonumber(field.text)
  if type(item) ~= "string" or not rate or rate <= 0 then
    notify(player, { "fac-tracker.goal-invalid" })
    return
  end
  local key = common.key("item", item)
  local fdata = storage.forces[player.force.index]
  for i, g in ipairs(fdata.goals) do
    if g.key == key then table.remove(fdata.goals, i) break end
  end
  fdata.goals[#fdata.goals + 1] = { key = key, rate = rate, created = game.tick }
  chooser.elem_value = nil
  gui.on_change(player.force)
end

------------------------------------------------------------------------------
-- Event handlers
------------------------------------------------------------------------------

local function event_context(event)
  local el = event.element
  if not (el and el.valid) then return nil end
  local tags = el.tags
  local t = tags and tags.fac_tracker
  if not t then return nil end
  local player = game.get_player(event.player_index)
  if not player then return nil end
  return el, t, player
end

function gui.on_click(event)
  local el, t, player = event_context(event)
  if not el then return end
  local kind = t.kind
  if kind == "close" then
    gui.close(player)
  elseif kind == "hud_off" then
    gui.set_hud_enabled(player, false)
    gui.render(player)
  elseif kind == "action" then
    gui.run_action(player, t.key)
  elseif kind == "open_tech" then
    open_tech(player, t.tech)
  elseif kind == "open_item" then
    open_pedia(player, t.key)
  elseif kind == "mark" then
    local fdata = storage.forces[player.force.index]
    if t.value then
      fdata.manual[t.id] = true
    else
      fdata.manual[t.id] = nil
      fdata.completed[t.id] = nil
    end
    gui.on_change(player.force)
  elseif kind == "remove_goal" then
    local fdata = storage.forces[player.force.index]
    for i, g in ipairs(fdata.goals) do
      if g.key == t.key then table.remove(fdata.goals, i) break end
    end
    gui.on_change(player.force)
  elseif kind == "add_goal" then
    gui.add_goal(player, el.parent)
  end
end

function gui.on_confirmed(event)
  local el, t, player = event_context(event)
  if el and t.kind == "goal_rate" then gui.add_goal(player, el.parent) end
end

function gui.on_checked(event)
  local el, t, player = event_context(event)
  if not el then return end
  if t.kind == "pin" then
    local p = gui.pdata(player.index)
    p.pins[t.key] = el.state or nil
    gui.render(player)
  elseif t.kind == "hud_toggle" then
    gui.set_hud_enabled(player, el.state)
    gui.render(player)
  end
end

function gui.on_selection(event)
  local el, t, player = event_context(event)
  if not el or t.kind ~= "preset" then return end
  local preset = milestones.PRESETS[el.selected_index]
  if preset then
    storage.forces[player.force.index].preset = preset
    gui.on_change(player.force)
  end
end

function gui.on_tab_changed(event)
  local el = event.element
  if el and el.valid and el.name == TABS_NAME then
    gui.pdata(event.player_index).tab = el.selected_tab_index
  end
end

return gui
