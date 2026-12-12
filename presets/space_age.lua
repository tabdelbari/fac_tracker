-- Space Age preset: vanilla milestones 1 to 6, a space platform milestone,
-- then one milestone per planet. Planet order follows the player's own
-- research: finished planets first, then discovered ones, then the ones with
-- the fewest technologies left to discover.

local graph = require("scripts.graph")
local vanilla = require("presets.vanilla")

local space_age = {}

local PLANETS = {
  { name = "vulcanus", pack = "metallurgic-science-pack" },
  { name = "fulgora", pack = "electromagnetic-science-pack" },
  { name = "gleba", pack = "agricultural-science-pack" },
  { name = "aquilo", pack = "cryogenic-science-pack" },
}

local base = {}
for i = 1, 6 do base[i] = vanilla[i] end
base[7] = {
  id = "space-platform",
  name = { "fac-tracker-milestone.space-platform" },
  conditions = {
    { type = "tech", name = "space-platform" },
    { type = "platforms", count = 1, requires = "space-platform" },
  },
}

local planet_milestones = {}
for _, p in ipairs(PLANETS) do
  local discovery = "planet-discovery-" .. p.name
  planet_milestones[#planet_milestones + 1] = {
    id = "planet-" .. p.name,
    name = { "fac-tracker-milestone.planet", { "space-location-name." .. p.name } },
    discovery = discovery,
    conditions = {
      { type = "tech", name = discovery },
      { type = "planet", name = p.name, requires = discovery },
      { type = "rate", item = p.pack, rate = 30 },
    },
  }
end

function space_age.build(force, fdata)
  local list = {}
  for i, m in ipairs(base) do list[i] = m end

  local entries = {}
  for i, m in ipairs(planet_milestones) do
    local done = fdata.completed[m.id]
    if not done and fdata.manual[m.id] then done = 0 end
    local tech = force.technologies[m.discovery]
    local researched = (tech and tech.researched) or false
    local remaining = 0
    if tech and not researched then remaining = graph.tech_closure(force, m.discovery).remaining end
    entries[#entries + 1] = { m = m, done = done, researched = researched, remaining = remaining, i = i }
  end

  table.sort(entries, function(a, b)
    local ad, bd = a.done ~= nil, b.done ~= nil
    if ad ~= bd then return ad end
    if ad and bd and a.done ~= b.done then return a.done < b.done end
    if a.researched ~= b.researched then return a.researched end
    if a.remaining ~= b.remaining then return a.remaining < b.remaining end
    return a.i < b.i
  end)

  for _, e in ipairs(entries) do list[#list + 1] = e.m end
  return list
end

return space_age
