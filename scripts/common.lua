-- Small shared helpers: keys, prototype lookup, formatting, colours.
--
-- An "item key" is "<kind>/<name>", for example "item/iron-plate" or
-- "fluid/petroleum-gas". It doubles as the sprite path for that prototype.

local common = {}

common.MET = 0.95   -- within 5% of target counts as met (noise control)
common.WARN = 0.75  -- yellow at 75% of target or more, red below

common.GREEN = { 0.35, 0.9, 0.35 }
common.YELLOW = { 1, 0.82, 0.2 }
common.RED = { 1, 0.35, 0.3 }
common.GREY = { 0.7, 0.7, 0.7 }

function common.key(kind, name)
  return (kind or "item") .. "/" .. name
end

function common.split(key)
  return string.match(key, "^([^/]+)/(.+)$")
end

--- Reads obj[field] without raising when the field does not exist on a LuaObject.
function common.safe(obj, field)
  if obj == nil then return nil end
  local ok, value = pcall(function() return obj[field] end)
  if ok then return value end
  return nil
end

--- Turns a string, an {name=...} table, or a prototype object into a plain name.
function common.id_name(v)
  if v == nil then return nil end
  if type(v) == "string" then return v end
  local n = common.safe(v, "name")
  if type(n) == "string" then return n end
  if n ~= nil then
    local n2 = common.safe(n, "name")
    if type(n2) == "string" then return n2 end
  end
  return nil
end

function common.proto(key)
  local kind, name = common.split(key)
  if not kind then return nil end
  if kind == "item" then return prototypes.item[name] end
  if kind == "fluid" then return prototypes.fluid[name] end
  if kind == "technology" then return prototypes.technology[name] end
  if kind == "entity" then return prototypes.entity[name] end
  if kind == "recipe" then return prototypes.recipe[name] end
  if kind == "space-location" then
    local locations = common.safe(prototypes, "space_location")
    return locations and locations[name] or nil
  end
  return nil
end

function common.lname(key)
  local p = common.proto(key)
  if p then return p.localised_name end
  local _, name = common.split(key)
  return name or key
end

function common.sprite(path)
  if path and helpers.is_valid_sprite_path(path) then return path end
  return nil
end

function common.fmt(n)
  n = n or 0
  if n >= 100 then return string.format("%d", math.floor(n + 0.5)) end
  if n >= 10 then return string.format("%.1f", n) end
  return string.format("%.2f", n)
end

function common.status_color(ratio)
  if ratio >= common.MET then return common.GREEN end
  if ratio >= common.WARN then return common.YELLOW end
  return common.RED
end

function common.cond_key(cond)
  if cond.key then return cond.key end
  if cond.fluid then return common.key("fluid", cond.fluid) end
  return common.key("item", cond.item)
end

function common.deepcopy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = common.deepcopy(v) end
  return out
end

return common
