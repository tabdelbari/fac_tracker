-- Storage layout and refresh orchestration.
--
-- storage.graph              recipe/technology graphs (scripts/graph.lua)
-- storage.custom_milestones  [preset] = { milestone, ... } registered by other mods
-- storage.forces[index]      { preset, completed = {[id]=tick}, manual = {[id]=true},
--                              goals = { {key, rate, created} }, analysis = {[scope]=result} }
-- storage.players[index]     { pins = {[key]=true}, sig = {}, hud_sig, tab, location }

local analyzer = require("scripts.analyzer")
local gui = require("scripts.gui")

local core = {}

function core.init_storage()
  storage.forces = storage.forces or {}
  storage.players = storage.players or {}
  storage.custom_milestones = storage.custom_milestones or {}
end

function core.default_preset()
  local s = settings.startup["fac-tracker-preset"].value
  if s == "auto" then
    return script.active_mods["space-age"] and "space-age" or "vanilla"
  end
  return s
end

function core.force_data(force)
  local f = storage.forces[force.index]
  if not f then
    f = {}
    storage.forces[force.index] = f
  end
  f.preset = f.preset or core.default_preset()
  f.completed = f.completed or {}
  f.manual = f.manual or {}
  f.goals = f.goals or {}
  f.analysis = f.analysis or {}
  return f
end

function core.all_surfaces()
  local list = {}
  for _, s in pairs(game.surfaces) do list[#list + 1] = s end
  return list
end

--- One analysis pass for a force (plus one per surface for players using the
-- "current surface" rate scope), then GUI updates for its connected players.
function core.refresh_force(force)
  if not (force and force.valid) then return end
  local fdata = core.force_data(force)
  local results = { all = analyzer.run(force, fdata, core.all_surfaces()) }
  for _, player in pairs(force.connected_players) do
    if player.mod_settings["fac-tracker-rate-scope"].value == "current" then
      local k = "s" .. player.surface.index
      if not results[k] then results[k] = analyzer.run(force, fdata, { player.surface }) end
    end
  end
  fdata.analysis = results
  for _, player in pairs(force.connected_players) do gui.render(player) end
end

function core.refresh_all()
  for _, force in pairs(game.forces) do
    if #force.connected_players > 0 then core.refresh_force(force) end
  end
end

return core
