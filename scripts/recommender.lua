-- Scoring, deduplication and ranking of actions.
--
-- Score = blocker weight x (1 / estimated cost), as in the spec. Actions are
-- sorted by weight tier first (current milestone 3, player goals 2, next
-- milestone 1) and then by score, because research costs (units x seconds)
-- and build costs (items/min shortfall) are not on the same scale and the raw
-- product would otherwise let next-milestone builds outrank current research.
-- Ties go to the action that unblocks more conditions.

local recommender = {}

function recommender.new()
  return { by_key = {}, order = {} }
end

--- Adds an action, merging with an existing one for the same item or technology.
function recommender.add(set, action)
  action.unblocks = 1
  action.cost = math.max(action.cost or 1, 0.001)
  local existing = set.by_key[action.key]
  if not existing then
    set.by_key[action.key] = action
    set.order[#set.order + 1] = action.key
    return
  end
  local better = action.weight > existing.weight
    or (action.weight == existing.weight and action.cost < existing.cost)
  if better then
    action.unblocks = existing.unblocks + 1
    set.by_key[action.key] = action
  else
    existing.unblocks = existing.unblocks + 1
  end
end

function recommender.rank(set, limit)
  local list = {}
  for _, key in ipairs(set.order) do
    local a = set.by_key[key]
    a.score = a.weight / a.cost
    list[#list + 1] = a
  end
  table.sort(list, function(x, y)
    if x.weight ~= y.weight then return x.weight > y.weight end
    if x.score ~= y.score then return x.score > y.score end
    if x.unblocks ~= y.unblocks then return x.unblocks > y.unblocks end
    return x.key < y.key
  end)
  local out = {}
  for i = 1, math.min(limit, #list) do out[i] = list[i] end
  return out
end

return recommender
