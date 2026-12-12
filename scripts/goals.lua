-- Player rate goals: status rules and detection of newly set-up producers.
--
-- Status of a goal (judged on every analysis pass):
--   met          average rate over the rate window is within 5% of the target
--   waiting      the item started being produced less than 1 minute ago: not judged yet
--   settling     below target, but production was just added: a producer for the item
--                was placed or set up within the rate window, or the last minute's rate
--                already meets the target (the window average is still catching up)
--   unsatisfied  below target with nothing recently added, or never produced at all
-- Only "unsatisfied" goals become blockers (Missing tab and Next tab actions).

local common = require("scripts.common")
local stats = require("scripts.stats")

local goals = {}

local MET = common.MET

local PRODUCER_TYPES = {
  ["assembling-machine"] = true,
  ["furnace"] = true,
  ["mining-drill"] = true,
}

--- Event filter for the build events, so other entities never reach Lua.
goals.BUILD_FILTER = {
  { filter = "type", type = "assembling-machine" },
  { filter = "type", type = "furnace" },
  { filter = "type", type = "mining-drill" },
}

local function add_recipe_products(keys, rname)
  local r = rname and storage.graph and storage.graph.recipes[rname]
  if not r then return end
  for k in pairs(r.products) do keys[#keys + 1] = k end
end

local function add_mined_products(keys, resource)
  local mp = resource and resource.valid and resource.prototype.mineable_properties
  if not (mp and mp.products) then return end
  for _, p in pairs(mp.products) do keys[#keys + 1] = common.key(p.type, p.name) end
end

--- Item keys this machine makes right now (or is about to make).
local function produced_keys(entity)
  local keys = {}
  if entity.type == "mining-drill" then
    local target = entity.mining_target
    if not target then
      target = entity.surface.find_entities_filtered {
        type = "resource", position = entity.position, radius = 1.5, limit = 1,
      }[1]
    end
    add_mined_products(keys, target)
    return keys
  end
  local ok, recipe = pcall(entity.get_recipe)
  if ok and recipe then
    add_recipe_products(keys, recipe.name)
  elseif entity.type == "furnace" then
    add_recipe_products(keys, common.id_name(common.safe(entity, "previous_recipe")))
  end
  return keys
end

--- Call when a machine is built, has its recipe set, or gets settings pasted.
function goals.note_producer(entity)
  if not (entity and entity.valid and PRODUCER_TYPES[entity.type]) then return end
  local fdata = storage.forces and storage.forces[entity.force.index]
  if not (fdata and fdata.goals and #fdata.goals > 0) then return end
  local keys = produced_keys(entity)
  for _, g in ipairs(fdata.goals) do
    for _, k in ipairs(keys) do
      if g.key == k then g.setup_tick = game.tick end
    end
  end
end

--- Evaluates one goal. Returns the row shown in the Goals tab.
function goals.evaluate(g, sctx)
  local st = stats.get(sctx, g.key)
  local last_minute = stats.last_minute(sctx, g.key)
  local ratio = g.rate > 0 and st.rate / g.rate or 1
  local status
  if ratio >= MET then
    status = "met"
  elseif st.total <= 0 then
    status = "unsatisfied"
  elseif st.total - last_minute <= 0.5 then
    -- Everything ever made was made in the last minute: production just started.
    status = "waiting"
  else
    local window_ticks = sctx.window * 3600
    local recently_set_up = g.setup_tick ~= nil and (game.tick - g.setup_tick) < window_ticks
    local catching_up = g.rate > 0 and last_minute / g.rate >= MET
    status = (recently_set_up or catching_up) and "settling" or "unsatisfied"
  end
  return {
    key = g.key, rate = g.rate, current = st.rate, last_minute = last_minute,
    consumed = st.consumed, ratio = ratio, status = status,
  }
end

return goals
