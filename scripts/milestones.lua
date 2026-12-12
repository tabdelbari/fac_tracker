-- Presets, milestone lists and condition checks.

local common = require("scripts.common")
local stats = require("scripts.stats")
local vanilla = require("presets.vanilla")
local space_age = require("presets.space_age")

local milestones = {}

milestones.PRESETS = { "vanilla", "space-age", "custom" }
milestones.CONDITION_TYPES = {
  tech = true, item_produced = true, rate = true, entity = true,
  rockets = true, platforms = true, planet = true,
}

-- Returned for a condition that points at a prototype that does not exist
-- (for example a mod removed it). It is skipped instead of blocking forever.
local INVALID = { met = true, progress = 1, invalid = true }

--- The ordered milestone list for a force: its preset, then milestones other mods registered.
function milestones.get_list(force, fdata)
  local preset = fdata.preset
  local list = {}
  if preset == "vanilla" then
    for i, m in ipairs(vanilla) do list[i] = m end
  elseif preset == "space-age" then
    list = space_age.build(force, fdata)
  end
  local custom = storage.custom_milestones and storage.custom_milestones[preset]
  if custom then
    for _, m in ipairs(custom) do list[#list + 1] = m end
  end
  return list
end

local function ratio_result(current, target)
  local ratio = target > 0 and current / target or 1
  return { met = ratio >= 1, progress = math.min(1, ratio), current = current }
end

function milestones.evaluate(cond, force, sctx)
  local t = cond.type
  if t == "tech" then
    local tech = force.technologies[cond.name]
    if not tech then return INVALID end
    return { met = tech.researched, progress = tech.researched and 1 or 0 }

  elseif t == "item_produced" then
    local key = common.cond_key(cond)
    if not common.proto(key) then return INVALID end
    return ratio_result(stats.get(sctx, key).total, cond.count or 1)

  elseif t == "rate" then
    local key = common.cond_key(cond)
    if not common.proto(key) or not cond.rate then return INVALID end
    local rate = stats.get(sctx, key).rate
    local ratio = cond.rate > 0 and rate / cond.rate or 1
    return { met = ratio >= common.MET, progress = math.min(1, ratio), current = rate }

  elseif t == "entity" then
    if not prototypes.entity[cond.name] then return INVALID end
    return ratio_result(force.get_entity_count(cond.name), cond.count or 1)

  elseif t == "rockets" then
    return ratio_result(force.rockets_launched, cond.count or 1)

  elseif t == "platforms" then
    local platforms = common.safe(force, "platforms")
    if platforms == nil then return INVALID end
    local n = 0
    for _ in pairs(platforms) do n = n + 1 end
    return ratio_result(n, cond.count or 1)

  elseif t == "planet" then
    local locations = common.safe(prototypes, "space_location")
    if not (locations and locations[cond.name]) then return INVALID end
    local surface = game.get_surface(cond.name)
    local landed = surface ~= nil and surface.count_entities_filtered { force = force, limit = 1 } > 0
    return { met = landed, progress = landed and 1 or 0 }
  end
  return INVALID
end

--- Finds the stage: the first milestone whose conditions are not all met.
-- Completed milestones are latched in fdata.completed so a temporary dip in a
-- rate does not send the player back a stage.
-- Returns stage index (nil when everything is done), statuses, condition results.
function milestones.compute_stage(force, fdata, list, sctx)
  local statuses = {}
  local stage, stage_results
  for i, m in ipairs(list) do
    if fdata.completed[m.id] or fdata.manual[m.id] then
      statuses[i] = "done"
    elseif not stage then
      local all, results = true, {}
      for j, cond in ipairs(m.conditions) do
        local r = milestones.evaluate(cond, force, sctx)
        results[j] = r
        if not r.met then all = false end
      end
      if all then
        fdata.completed[m.id] = game.tick
        statuses[i] = "done"
      else
        stage, stage_results = i, results
        statuses[i] = "current"
      end
    else
      statuses[i] = "todo"
    end
  end
  return stage, statuses, stage_results
end

return milestones
