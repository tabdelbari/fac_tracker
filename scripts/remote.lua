-- Remote interface for other mods.
--
--   remote.call("fac_tracker", "add_milestone", preset, milestone) -> true
--       preset: "vanilla" | "space-age" | "custom"
--       milestone: { id = "my-mod-stage-1", name = LocalisedString?, conditions = { ... } }
--       Call it from your mod's on_init / on_configuration_changed (not on_load).
--       Re-registering the same id replaces the previous definition.
--   remote.call("fac_tracker", "get_stage", force) -> { index, count, id, name, progress, done }
--   remote.call("fac_tracker", "get_actions", player) -> { {type, key, title, reason, weight, score}, ... }
--   remote.call("fac_tracker", "refresh", force)      -- run an analysis pass now
--   remote.call("fac_tracker", "add_goal", force, item_or_fluid_name, rate_per_minute)

local common = require("scripts.common")
local core = require("scripts.core")
local gui = require("scripts.gui")
local milestones = require("scripts.milestones")

local remote_api = {}

local function resolve_force(f)
  if type(f) == "string" or type(f) == "number" then return game.forces[f] end
  local kind = common.safe(f, "object_name")
  if kind == "LuaForce" then return f end
  if kind == "LuaPlayer" then return f.force end
  return nil
end

local function resolve_player(p)
  if type(p) == "string" or type(p) == "number" then return game.get_player(p) end
  if common.safe(p, "object_name") == "LuaPlayer" then return p end
  return nil
end

local function add_milestone(preset, milestone)
  if type(preset) ~= "string" then error("fac_tracker.add_milestone: preset must be a string") end
  if type(milestone) ~= "table" or type(milestone.id) ~= "string" or type(milestone.conditions) ~= "table" then
    error("fac_tracker.add_milestone: milestone needs a string id and a conditions table")
  end
  for _, c in ipairs(milestone.conditions) do
    if type(c) ~= "table" or not milestones.CONDITION_TYPES[c.type] then
      error("fac_tracker.add_milestone: unknown condition type " .. tostring(c and c.type))
    end
  end
  storage.custom_milestones = storage.custom_milestones or {}
  local list = storage.custom_milestones[preset] or {}
  local m = {
    id = milestone.id,
    name = common.deepcopy(milestone.name) or milestone.id,
    conditions = common.deepcopy(milestone.conditions),
  }
  local replaced = false
  for i, existing in ipairs(list) do
    if existing.id == m.id then list[i] = m; replaced = true break end
  end
  if not replaced then list[#list + 1] = m end
  storage.custom_milestones[preset] = list
  return true
end

local function get_stage(f)
  local force = resolve_force(f)
  if not force then return nil end
  local fdata = core.force_data(force)
  if not fdata.analysis.all then core.refresh_force(force) end
  local a = fdata.analysis.all
  if not a then return nil end
  return { index = a.stage, count = a.stage_count, id = a.stage_id, name = a.stage_name, progress = a.progress, done = a.done }
end

local function get_actions(p)
  local a
  local player = resolve_player(p)
  if player then
    if not gui.get_analysis(player) then core.refresh_force(player.force) end
    a = gui.get_analysis(player)
  else
    -- A force (or force name) is also accepted: returns its all-surfaces ranking.
    local force = resolve_force(p)
    if not force then return nil end
    local fdata = core.force_data(force)
    if not fdata.analysis.all then core.refresh_force(force) end
    a = fdata.analysis.all
  end
  local out = {}
  for i, act in ipairs(a and a.actions or {}) do
    out[i] = { type = act.type, key = act.key, title = act.title, reason = act.reason, weight = act.weight, score = act.score }
  end
  return out
end

local function add_goal(f, item, rate)
  local force = resolve_force(f)
  if not force then error("fac_tracker.add_goal: unknown force") end
  local key
  if prototypes.item[item] then key = "item/" .. item
  elseif prototypes.fluid[item] then key = "fluid/" .. item
  else error("fac_tracker.add_goal: unknown item or fluid " .. tostring(item)) end
  if type(rate) ~= "number" or rate <= 0 then error("fac_tracker.add_goal: rate must be above 0") end
  local fdata = core.force_data(force)
  for i, g in ipairs(fdata.goals) do
    if g.key == key then table.remove(fdata.goals, i) break end
  end
  fdata.goals[#fdata.goals + 1] = { key = key, rate = rate, created = game.tick }
  core.refresh_force(force)
  return true
end

local function refresh(f)
  local force = resolve_force(f)
  if force then core.refresh_force(force) end
end

function remote_api.register()
  remote.add_interface("fac_tracker", {
    refresh = refresh,
    add_goal = add_goal,
    add_milestone = add_milestone,
    get_stage = get_stage,
    get_actions = get_actions,
  })
end

return remote_api
