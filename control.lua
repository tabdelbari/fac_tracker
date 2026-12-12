-- Event wiring only. Logic lives in scripts/.

local common = require("scripts.common")
local graph = require("scripts.graph")
local stats = require("scripts.stats")
local analyzer = require("scripts.analyzer")
local core = require("scripts.core")
local gui = require("scripts.gui")
local remote_api = require("scripts.remote")
local goals = require("scripts.goals")

local TOGGLE = "fac-tracker-toggle"

gui.on_change = function(force) core.refresh_force(force) end
remote_api.register()

local function register_timer()
  script.on_nth_tick(nil)
  local interval = settings.global["fac-tracker-refresh-interval"].value
  script.on_nth_tick(interval, function() core.refresh_all() end)
end

local function toggle(player)
  if not player then return end
  if gui.is_open(player) then
    gui.close(player)
  else
    if not gui.get_analysis(player) then core.refresh_force(player.force) end
    gui.open(player)
  end
end

------------------------------------------------------------------------------
-- Lifecycle
------------------------------------------------------------------------------

script.on_init(function()
  core.init_storage()
  graph.build()
  for _, force in pairs(game.forces) do core.force_data(force) end
  for _, player in pairs(game.players) do gui.pdata(player.index) end
  register_timer()
end)

script.on_load(function()
  register_timer()
end)

script.on_configuration_changed(function()
  core.init_storage()
  graph.build()
  for _, fdata in pairs(storage.forces) do fdata.analysis = {} end
  for _, force in pairs(game.forces) do core.force_data(force) end
  for _, player in pairs(game.players) do gui.rebuild(player) end
  core.refresh_all()
end)

------------------------------------------------------------------------------
-- Game events
------------------------------------------------------------------------------

script.on_event(defines.events.on_player_created, function(e)
  local player = game.get_player(e.player_index)
  gui.pdata(e.player_index)
  if player then core.force_data(player.force) end
end)

script.on_event(defines.events.on_player_joined_game, function(e)
  local player = game.get_player(e.player_index)
  if player then core.refresh_force(player.force) end
end)

script.on_event(defines.events.on_player_removed, function(e)
  storage.players[e.player_index] = nil
end)

script.on_event(defines.events.on_player_changed_force, function(e)
  local player = game.get_player(e.player_index)
  if player then core.refresh_force(player.force) end
end)

script.on_event(defines.events.on_player_changed_surface, function(e)
  local player = game.get_player(e.player_index)
  if player and player.mod_settings["fac-tracker-rate-scope"].value == "current" then
    core.refresh_force(player.force)
  end
end)

script.on_event(defines.events.on_forces_merged, function(e)
  storage.forces[e.source_index] = nil
end)

-- Producers of goal items being placed or set up: lets goals show "settling".
local function on_producer_built(e) goals.note_producer(e.entity) end
for _, id in ipairs({
  defines.events.on_built_entity,
  defines.events.on_robot_built_entity,
  defines.events.on_space_platform_built_entity,
  defines.events.script_raised_built,
  defines.events.script_raised_revive,
}) do
  script.on_event(id, on_producer_built, goals.BUILD_FILTER)
end

script.on_event(defines.events.on_gui_closed, function(e)
  -- Closing a machine's GUI is when a hand-picked recipe has been chosen.
  if e.entity then goals.note_producer(e.entity) end
end)

script.on_event(defines.events.on_entity_settings_pasted, function(e)
  goals.note_producer(e.destination)
end)

script.on_event(defines.events.on_research_finished, function(e)
  core.refresh_force(e.research.force)
end)

script.on_event(defines.events.on_rocket_launched, function(e)
  local silo = e.rocket_silo
  if silo and silo.valid then core.refresh_force(silo.force) end
end)

script.on_event(defines.events.on_runtime_mod_setting_changed, function(e)
  if e.setting == "fac-tracker-refresh-interval" then
    register_timer()
  elseif e.setting == "fac-tracker-show-hud" then
    -- Toggled from the panel, the HUD's close button or the settings menu.
    local player = e.player_index and game.get_player(e.player_index)
    if player then gui.render(player) end
  elseif string.find(e.setting, "^fac%-tracker%-") then
    if e.player_index then
      local player = game.get_player(e.player_index)
      if player then
        gui.rebuild(player)
        core.refresh_force(player.force)
      end
    else
      core.refresh_all()
    end
  end
end)

------------------------------------------------------------------------------
-- Toggle and GUI
------------------------------------------------------------------------------

script.on_event(TOGGLE, function(e)
  toggle(game.get_player(e.player_index))
end)

script.on_event(defines.events.on_lua_shortcut, function(e)
  if e.prototype_name == TOGGLE then toggle(game.get_player(e.player_index)) end
end)

script.on_event(defines.events.on_gui_click, gui.on_click)
script.on_event(defines.events.on_gui_confirmed, gui.on_confirmed)
script.on_event(defines.events.on_gui_checked_state_changed, gui.on_checked)
script.on_event(defines.events.on_gui_selection_state_changed, gui.on_selection)
script.on_event(defines.events.on_gui_selected_tab_changed, gui.on_tab_changed)

------------------------------------------------------------------------------
-- Console commands (testing and tuning)
------------------------------------------------------------------------------

local function command_player(cmd)
  return cmd.player_index and game.get_player(cmd.player_index)
end

commands.add_command("fac-tracker-refresh", { "fac-tracker.cmd-refresh" }, function(cmd)
  core.refresh_all()
  local player = command_player(cmd)
  if player then player.print({ "fac-tracker.refreshed" }) end
end)

commands.add_command("fac-tracker-profile", { "fac-tracker.cmd-profile" }, function(cmd)
  local player = command_player(cmd)
  if not player then return end
  local force = player.force
  local fdata = core.force_data(force)
  local surfaces = core.all_surfaces()
  local profiler = helpers.create_profiler()
  analyzer.run(force, fdata, surfaces)
  profiler.stop()
  player.print({ "", "[Fac Tracker] ", { "fac-tracker.profile-result" }, " ", profiler })
end)

commands.add_command("fac-tracker-rate", { "fac-tracker.cmd-rate" }, function(cmd)
  local player = command_player(cmd)
  if not player then return end
  local name = cmd.parameter and string.match(cmd.parameter, "^%s*(.-)%s*$") or ""
  local key
  if prototypes.item[name] then key = "item/" .. name
  elseif prototypes.fluid[name] then key = "fluid/" .. name end
  if not key then
    player.print({ "fac-tracker.unknown-item", name })
    return
  end
  local sctx = stats.new(player.force, core.all_surfaces())
  local s = stats.get(sctx, key)
  player.print({ "fac-tracker.rate-report", name, common.fmt(s.total), common.fmt(s.rate),
    common.fmt(s.consumed), tostring(sctx.window) })
end)

commands.add_command("fac-tracker-reset", { "fac-tracker.cmd-reset" }, function(cmd)
  local player = command_player(cmd)
  if not player then return end
  local fdata = core.force_data(player.force)
  fdata.completed = {}
  fdata.manual = {}
  core.refresh_force(player.force)
  player.print({ "fac-tracker.reset-done" })
end)
