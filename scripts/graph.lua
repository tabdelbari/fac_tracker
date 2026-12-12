-- Recipe and technology graphs, built once (on_init / on_configuration_changed)
-- and cached in storage.graph.

local common = require("scripts.common")

local graph = {}

local function product_amount(p)
  local a = p.amount
  if not a then a = ((p.amount_min or 0) + (p.amount_max or 0)) / 2 end
  a = a * (p.probability or 1)
  a = a + (p.extra_count_fraction or 0)
  return a
end

local function is_barrel_recipe(recipe)
  local subgroup = recipe.subgroup and recipe.subgroup.name
  if subgroup == "fill-barrel" or subgroup == "empty-barrel" then return true end
  local fluid_in, barrel_in, fluid_out, barrel_out = false, false, false, false
  for _, i in pairs(recipe.ingredients) do
    if i.type == "fluid" then fluid_in = true
    elseif string.find(i.name, "barrel", 1, true) then barrel_in = true end
  end
  for _, p in pairs(recipe.products) do
    if p.type == "fluid" then fluid_out = true
    elseif p.type == "item" and string.find(p.name, "barrel", 1, true) then barrel_out = true end
  end
  return (fluid_in and barrel_out) or (barrel_in and fluid_out)
end

-- 2.1 gives recipes a "categories" array; 2.0 had a single "category".
local function recipe_categories(recipe)
  local list = common.safe(recipe, "categories")
  if type(list) == "table" then return list end
  local single = common.safe(recipe, "category")
  return single and { single } or {}
end

-- Recycling, barrel filling and barrel emptying are always ignored.
local function is_excluded(recipe, categories)
  if common.safe(recipe, "parameter") then return true end
  for _, category in pairs(categories) do
    if string.find(category, "recycling", 1, true) then return true end
  end
  if string.find(recipe.name, "%-recycling$") then return true end
  return is_barrel_recipe(recipe)
end

-- Entity types whose mining products count as raw resources.
local RAW_ENTITY_TYPES = { resource = true, tree = true, plant = true, fish = true }

function graph.build()
  local g = { recipes = {}, producers = {}, unlocks = {}, hand = {}, raw = {} }

  -- Raw resources: mined from ore patches, trees, plants and fish, or pumped
  -- from tiles. They stay raw even when some locked recipe can also make them
  -- (Space Age asteroid crushing makes iron ore, coal synthesis makes coal).
  for _, e in pairs(prototypes.entity) do
    if RAW_ENTITY_TYPES[e.type] then
      local mp = e.mineable_properties
      if mp and mp.minable and mp.products then
        for _, p in pairs(mp.products) do
          if p.type == "item" or p.type == "fluid" then g.raw[common.key(p.type, p.name)] = true end
        end
      end
    end
  end
  local pump_tiles = {}
  for name, tile in pairs(prototypes.tile) do
    local fluid = common.id_name(common.safe(tile, "fluid"))
    if fluid then
      local key = common.key("fluid", fluid)
      pump_tiles[key] = pump_tiles[key] or {}
      table.insert(pump_tiles[key], name)
    end
  end

  local character = prototypes.entity["character"]
  local categories = character and common.safe(character, "crafting_categories")
  if categories then
    for cat in pairs(categories) do g.hand[cat] = true end
  end

  for name, recipe in pairs(prototypes.recipe) do
    local categories = recipe_categories(recipe)
    if not is_excluded(recipe, categories) then
      local ingredients, in_amount, has_fluid = {}, {}, false
      for _, i in pairs(recipe.ingredients) do
        local k = common.key(i.type, i.name)
        ingredients[#ingredients + 1] = { key = k, amount = i.amount }
        in_amount[k] = (in_amount[k] or 0) + i.amount
        if i.type == "fluid" then has_fluid = true end
      end
      local products = {}
      for _, p in pairs(recipe.products) do
        if p.type == "item" or p.type == "fluid" then
          local k = common.key(p.type, p.name)
          local net = product_amount(p) - (in_amount[k] or 0)
          if net > 0 then products[k] = (products[k] or 0) + net end
        end
      end
      local main = recipe.main_product
      local hand = false
      for _, category in pairs(categories) do
        if g.hand[category] then hand = true end
      end
      g.recipes[name] = {
        ingredients = ingredients,
        products = products,
        energy = recipe.energy,
        categories = categories,
        main = main and common.key(main.type, main.name) or nil,
        hand = hand and not has_fluid,
      }
      for k in pairs(products) do
        local list = g.producers[k]
        if not list then list = {}; g.producers[k] = list end
        list[#list + 1] = name
      end
    end
  end

  -- A pumped fluid is raw when no recipe makes it, or when its tiles exist on
  -- the starting surface (water). Fulgora's heavy oil seas do not make heavy
  -- oil raw on Nauvis, where it comes from advanced oil processing.
  local home = game.surfaces["nauvis"] or game.surfaces[1]
  for key, tiles in pairs(pump_tiles) do
    if not g.producers[key] then
      g.raw[key] = true
    elseif home and home.count_tiles_filtered { name = tiles, limit = 1 } > 0 then
      g.raw[key] = true
    end
  end

  for name, tech in pairs(prototypes.technology) do
    for _, effect in pairs(tech.effects or {}) do
      if effect.type == "unlock-recipe" and effect.recipe then
        local list = g.unlocks[effect.recipe]
        if not list then list = {}; g.unlocks[effect.recipe] = list end
        list[#list + 1] = name
      end
    end
  end

  storage.graph = g
end

--- Picks the recipe used to make an item for this force.
-- Preference: unlocked > recipe named like the item > item is the main product
-- > fewer by-products and ingredients. Unreachable recipes (disabled and not
-- unlocked by any technology) are ignored. Returns nil for raw resources
-- (mined or pumped), even when some recipe can also make them.
function graph.choose_recipe(force, key)
  local g = storage.graph
  if g.raw[key] then return nil end
  local list = g.producers[key]
  if not list then return nil end
  local _, item_name = common.split(key)
  local best, best_score
  for _, rname in ipairs(list) do
    local fr = force.recipes[rname]
    if fr and (fr.enabled or g.unlocks[rname]) then
      local r = g.recipes[rname]
      local score = 0
      if fr.enabled then score = score + 1000 end
      if rname == item_name then score = score + 100 end
      if r.main == key then score = score + 50 end
      local n = 0
      for _ in pairs(r.products) do n = n + 1 end
      score = score - n * 5 - #r.ingredients
      if not best or score > best_score then best, best_score = rname, score end
    end
  end
  return best
end

--- Walks the unresearched prerequisite tree of a technology.
-- Returns { remaining = unresearched prerequisites (excluding the tech itself),
--           frontier = techs researchable right now, packs = set of science packs }.
function graph.tech_closure(force, name, cache)
  if cache and cache[name] then return cache[name] end
  local techs = force.technologies
  local seen, frontier, packs, remaining = {}, {}, {}, 0
  local stack = { name }
  while #stack > 0 do
    local n = table.remove(stack)
    if not seen[n] then
      seen[n] = true
      local t = techs[n]
      if t and not t.researched then
        if n ~= name then remaining = remaining + 1 end
        local all_done = true
        for pname, p in pairs(t.prerequisites) do
          if not p.researched then
            all_done = false
            stack[#stack + 1] = pname
          end
        end
        if all_done then frontier[#frontier + 1] = n end
        if not common.safe(t.prototype, "research_trigger") then
          for _, ing in pairs(common.safe(t, "research_unit_ingredients") or {}) do
            packs[ing.name] = true
          end
        end
      end
    end
  end
  local result = { remaining = remaining, frontier = frontier, packs = packs }
  if cache then cache[name] = result end
  return result
end

--- The cheapest unresearched technology that unlocks a recipe.
function graph.unlock_tech(force, rname, cache)
  local list = storage.graph.unlocks[rname]
  if not list then return nil end
  local best, best_n
  for _, tname in ipairs(list) do
    local t = force.technologies[tname]
    if t and t.enabled and not t.researched then
      local n = graph.tech_closure(force, tname, cache).remaining
      if not best or n < best_n then best, best_n = tname, n end
    end
  end
  return best
end

return graph
