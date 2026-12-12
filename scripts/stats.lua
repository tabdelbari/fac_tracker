-- Production statistics reader.
--
-- Rates come from get_flow_count without sample_index or count: per the 2.1
-- API docs this is the average over the whole precision window, normalised to
-- items (or fluid units) per minute. This settles spec open question 1.

local common = require("scripts.common")

local stats = {}

local PRECISIONS = {
  ["1"] = { "one_minute", 1 },
  ["10"] = { "ten_minutes", 10 },
  ["60"] = { "one_hour", 60 },
}

-- nil = unknown yet, true = 2.0 "category" argument works, false = use "input" boolean
local category_api = nil

local function window_count(st, name, category, precision)
  if category_api ~= false then
    local ok, v = pcall(st.get_flow_count, {
      name = name, category = category, precision_index = precision,
    })
    if ok then
      category_api = true
      return v or 0
    end
    if category_api == true then return 0 end
  end
  local ok, v = pcall(st.get_flow_count, {
    name = name, input = (category == "input"), precision_index = precision,
  })
  if ok then
    category_api = false
    return v or 0
  end
  return 0
end

--- A statistics context for one analysis pass (not stored; values are cached per pass).
function stats.new(force, surfaces)
  local setting = settings.global["fac-tracker-rate-window"].value
  local p = PRECISIONS[setting] or PRECISIONS["10"]
  return {
    force = force,
    surfaces = surfaces,
    precision = defines.flow_precision_index[p[1]],
    window = p[2],
    objects = {},
    cache = {},
  }
end

local function flow_objects(sctx, kind)
  local list = sctx.objects[kind]
  if list then return list end
  list = {}
  for _, surface in ipairs(sctx.surfaces) do
    if surface.valid then
      if kind == "fluid" then
        list[#list + 1] = sctx.force.get_fluid_production_statistics(surface)
      else
        list[#list + 1] = sctx.force.get_item_production_statistics(surface)
      end
    end
  end
  sctx.objects[kind] = list
  return list
end

--- Returns { total = produced ever, rate = produced per minute, consumed = consumed per minute }.
-- Early in a save the window is not full yet, so rates read low until it is.
function stats.get(sctx, key)
  local cached = sctx.cache[key]
  if cached then return cached end
  local kind, name = common.split(key)
  local total, made, used = 0, 0, 0
  if kind == "item" or kind == "fluid" then
    for _, st in ipairs(flow_objects(sctx, kind)) do
      local ok, v = pcall(st.get_input_count, name)
      if ok and v then total = total + v end
      made = made + window_count(st, name, "input", sctx.precision)
      used = used + window_count(st, name, "output", sctx.precision)
    end
  end
  cached = { total = total, rate = made, consumed = used }
  sctx.cache[key] = cached
  return cached
end

--- Items (or fluid units) produced in the last minute, summed over the context's surfaces.
function stats.last_minute(sctx, key)
  local ckey = "1m:" .. key
  local cached = sctx.cache[ckey]
  if cached then return cached end
  local kind, name = common.split(key)
  local made = 0
  if kind == "item" or kind == "fluid" then
    local precision = defines.flow_precision_index.one_minute
    for _, st in ipairs(flow_objects(sctx, kind)) do
      made = made + window_count(st, name, "input", precision)
    end
  end
  sctx.cache[ckey] = made
  return made
end

return stats
