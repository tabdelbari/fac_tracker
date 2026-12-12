-- Blocker collection and bottleneck search.
--
-- One analysis pass turns the unmet conditions of the current milestone
-- (weight 3), the player's rate goals (weight 2) and the next milestone
-- (weight 1) into:
--   * ranked actions for the Next tab, and
--   * locked technologies, items never produced and rates below target for the
--     Missing tab.
-- Both tabs come from the same blocker expansion, so they never disagree.

local common = require("scripts.common")
local graph = require("scripts.graph")
local stats = require("scripts.stats")
local milestones = require("scripts.milestones")
local recommender = require("scripts.recommender")

local analyzer = {}

local MET = common.MET
local MAX_DEPTH = 12
local MAX_NODES = 4000          -- cap on recipe-tree nodes visited per pass
local GOAL_GRACE_TICKS = 2 * 60 * 60
local MAX_STORED_ACTIONS = 20

local lname = common.lname
local expand_presence, expand_tech, expand_entity

local function add_action(ctx, action)
  action.sprite = action.sprite or action.key
  recommender.add(ctx.actions, action)
end

--- Craft action when the recipe can be hand-crafted, Build action otherwise.
local function produce_action(ctx, key, rname, weight, cost, reason)
  local r = rname and storage.graph.recipes[rname]
  local hand = r and r.hand and ctx.force.recipes[rname].enabled
  add_action(ctx, {
    key = key,
    type = hand and "craft" or "build",
    recipe = hand and rname or nil,
    item = key,
    title = hand and { "fac-tracker.title-craft", lname(key) } or { "fac-tracker.title-produce", lname(key) },
    reason = reason,
    weight = weight,
    cost = cost,
  })
end

------------------------------------------------------------------------------
-- Technology blockers
------------------------------------------------------------------------------

local function research_action(ctx, tech, weight, root, target, remaining, direct_reason)
  if not tech.enabled then return end
  local force = ctx.force
  local tname = tech.name
  local tkey = "technology/" .. tname

  -- 2.0 trigger technologies are unlocked by doing something, not by labs.
  local trigger = common.safe(tech.prototype, "research_trigger")
  if trigger then
    local ttype = trigger.type
    if ttype == "craft-item" or ttype == "craft-fluid" then
      local name = common.id_name(ttype == "craft-item" and trigger.item or trigger.fluid)
      if name then
        local key = common.key(ttype == "craft-item" and "item" or "fluid", name)
        local reason = { "fac-tracker-reason.trigger-craft", lname(key), tech.localised_name }
        if stats.get(ctx.sctx, key).total > 0 then
          produce_action(ctx, key, graph.choose_recipe(force, key), weight, 5, reason)
        else
          expand_presence(ctx, key, weight, 0, root, reason, 1)
        end
        return
      end
    elseif ttype == "build-entity" or ttype == "mine-entity" then
      -- 2.1: mine-entity lists "entities"; build-entity has a single "entity".
      local ename = common.id_name(trigger.entity)
      if not ename and type(trigger.entities) == "table" then ename = common.id_name(trigger.entities[1]) end
      if ename and prototypes.entity[ename] then
        local ekey = "entity/" .. ename
        if ttype == "mine-entity" then
          add_action(ctx, {
            key = ekey, type = "build",
            title = { "fac-tracker.title-mine", lname(ekey) },
            reason = { "fac-tracker-reason.trigger-mine", lname(ekey), tech.localised_name },
            weight = weight, cost = 5,
          })
        else
          local reason = { "fac-tracker-reason.trigger-build", lname(ekey), tech.localised_name }
          if force.get_entity_count(ename) > 0 then
            add_action(ctx, {
              key = ekey, type = "build",
              title = { "fac-tracker.title-build-trigger", lname(ekey) },
              reason = reason, weight = weight, cost = 5,
            })
          else
            expand_entity(ctx, ename, 1, weight, root, reason)
          end
        end
        return
      end
    end
    add_action(ctx, {
      key = tkey, type = "research", tech = tname,
      title = tech.localised_name,
      reason = { "fac-tracker-reason.trigger-other", tech.localised_name },
      weight = weight, cost = 10,
    })
    return
  end

  -- Lab research: every science pack it needs must be produced first.
  local ready = true
  for _, ing in pairs(common.safe(tech, "research_unit_ingredients") or {}) do
    local key = common.key("item", ing.name)
    if stats.get(ctx.sctx, key).total <= 0 then
      ready = false
      expand_presence(ctx, key, weight, 0, root,
        { "fac-tracker-reason.pack-missing", lname(key), tech.localised_name }, 1)
    end
  end
  if not ready then return end

  local units = common.safe(tech, "research_unit_count") or 1
  local energy = common.safe(tech, "research_unit_energy") or 60
  local reason
  if tname == target then
    reason = direct_reason or { "fac-tracker-reason.research-direct", root.label }
  else
    reason = { "fac-tracker-reason.research-prereq", lname("technology/" .. target), tostring(remaining) }
  end
  local current = force.current_research
  if current and current.name == tname then
    reason = { "", reason, " ", { "fac-tracker.researching" } }
  end
  add_action(ctx, {
    key = tkey, type = "research", tech = tname,
    title = tech.localised_name, reason = reason,
    weight = weight, cost = units * energy / 60,
  })
end

expand_tech = function(ctx, tname, weight, root, direct_reason)
  if ctx.tech_done[tname] then return end
  ctx.tech_done[tname] = true
  local force = ctx.force
  local tech = force.technologies[tname]
  if not tech or tech.researched then return end

  local closure = graph.tech_closure(force, tname, ctx.closures)
  local missing = {}
  for pack in pairs(closure.packs) do
    if stats.get(ctx.sctx, common.key("item", pack)).total <= 0 then missing[#missing + 1] = pack end
  end
  table.sort(missing)
  ctx.locked[#ctx.locked + 1] = { name = tname, remaining = closure.remaining, missing = missing, weight = weight }

  for _, fname in ipairs(closure.frontier) do
    research_action(ctx, force.technologies[fname], weight, root, tname, closure.remaining, direct_reason)
  end
end

------------------------------------------------------------------------------
-- Item presence blockers (item never produced, or produced fewer than N times)
------------------------------------------------------------------------------

expand_presence = function(ctx, key, weight, depth, root, reason, count)
  count = count or 1
  if depth > MAX_DEPTH or ctx.presence_done[key] then return end
  ctx.presence_done[key] = true

  local st = stats.get(ctx.sctx, key)
  if st.total >= count then return end
  if st.total <= 0 then
    ctx.never[#ctx.never + 1] = { key = key, depth = depth, weight = weight }
  end

  local force = ctx.force
  local rname = graph.choose_recipe(force, key)
  if not rname then
    -- Raw resource: mined, pumped or otherwise extracted.
    add_action(ctx, {
      key = key, type = "build", item = key,
      title = { "fac-tracker.title-extract", lname(key) },
      reason = reason or { "fac-tracker-reason.extract", lname(key), root.label },
      weight = weight, cost = 10 * (depth + 1),
    })
    return
  end

  if not force.recipes[rname].enabled then
    local tname = graph.unlock_tech(force, rname, ctx.closures)
    if tname then
      expand_tech(ctx, tname, weight, root, { "fac-tracker-reason.research-unlocks", lname(key) })
    end
    return
  end

  -- Only recommend making it once every ingredient exists; otherwise go deeper.
  local recipe = storage.graph.recipes[rname]
  local ready = true
  for _, ing in ipairs(recipe.ingredients) do
    if stats.get(ctx.sctx, ing.key).total <= 0 then
      ready = false
      expand_presence(ctx, ing.key, weight, depth + 1, root,
        { "fac-tracker-reason.never-produced", lname(ing.key), lname(key) }, 1)
    end
  end
  if ready then
    produce_action(ctx, key, rname, weight, 5 * (depth + 1) * math.max(1, count - st.total),
      reason or { "fac-tracker-reason.never-produced", lname(key), root.label })
  end
end

------------------------------------------------------------------------------
-- Entity blockers
------------------------------------------------------------------------------

expand_entity = function(ctx, ename, count, weight, root, reason)
  local proto = prototypes.entity[ename]
  if not proto then return end
  local current = ctx.force.get_entity_count(ename)
  if current >= count then return end

  local item_key
  local items = proto.items_to_place_this
  if items and items[1] then
    local iname = common.id_name(items[1])
    if iname then item_key = common.key("item", iname) end
  end
  if item_key and stats.get(ctx.sctx, item_key).total <= 0 then
    expand_presence(ctx, item_key, weight, 0, root,
      { "fac-tracker-reason.need-to-place", lname(item_key), proto.localised_name }, 1)
    return
  end

  add_action(ctx, {
    key = "entity/" .. ename, type = "build", item = item_key,
    sprite = item_key or ("entity/" .. ename),
    title = { "fac-tracker.title-place", proto.localised_name },
    reason = reason or { "fac-tracker-reason.entity", proto.localised_name, tostring(current), tostring(count), root.label },
    weight = weight, cost = count - current,
  })
end

------------------------------------------------------------------------------
-- Rate blockers: demand propagation, then bottleneck search
------------------------------------------------------------------------------

--- Pass 1: push the needed rate down the recipe tree. Needs add up when one
-- item feeds several targets.
local function propagate(ctx, key, rate, depth, path, weight, root)
  ctx.nodes = ctx.nodes + 1
  if ctx.nodes > MAX_NODES or depth > MAX_DEPTH or path[key] then return end

  ctx.needs[key] = (ctx.needs[key] or 0) + rate
  if (ctx.need_weight[key] or 0) < weight then ctx.need_weight[key] = weight end

  if stats.get(ctx.sctx, key).total <= 0 then
    ctx.blocked[key] = true
    expand_presence(ctx, key, weight, depth, root, nil, 1)
    return
  end

  local rname = ctx.recipe_for[key]
  if rname == nil then
    rname = graph.choose_recipe(ctx.force, key) or false
    ctx.recipe_for[key] = rname
  end
  if not rname then return end -- raw resource

  if not ctx.force.recipes[rname].enabled then
    -- Already produced although its only recipe is locked: it comes from
    -- somewhere else (coal is mined even though coal synthesis is locked).
    -- Treat it as a raw resource instead of asking for research.
    ctx.recipe_for[key] = false
    return
  end

  local recipe = storage.graph.recipes[rname]
  local out = recipe.products[key]
  if not out or out <= 0 then return end
  path[key] = true
  for _, ing in ipairs(recipe.ingredients) do
    propagate(ctx, ing.key, rate * ing.amount / out, depth + 1, path, weight, root)
  end
  path[key] = nil
end

local function ratio_of(ctx, key)
  local need = ctx.needs[key]
  if not need or need <= 0 then return math.huge end
  return stats.get(ctx.sctx, key).rate / need
end

--- Pass 2: from a target, follow the ingredient with the lowest
-- current/needed ratio while it is worse than its parent.
local function find_bottleneck(ctx, key, seen)
  seen[key] = true
  local r_node = ratio_of(ctx, key)
  local rname = ctx.recipe_for[key]
  if rname then
    local recipe = storage.graph.recipes[rname]
    local worst, worst_r
    for _, ing in ipairs(recipe.ingredients) do
      local k = ing.key
      if not seen[k] and not ctx.blocked[k] and ctx.needs[k] then
        local r = ratio_of(ctx, k)
        if not worst or r < worst_r then worst, worst_r = k, r end
      end
    end
    if worst and worst_r < MET and worst_r < r_node then
      return find_bottleneck(ctx, worst, seen)
    end
  end
  if r_node < MET then return key end
  return nil
end

------------------------------------------------------------------------------
-- Condition dispatch
------------------------------------------------------------------------------

local function expand_condition(ctx, cond, weight, root)
  local t = cond.type
  if t == "tech" then
    expand_tech(ctx, cond.name, weight, root)

  elseif t == "item_produced" then
    local key = common.cond_key(cond)
    local count = cond.count or 1
    local total = stats.get(ctx.sctx, key).total
    expand_presence(ctx, key, weight, 0, root,
      { "fac-tracker-reason.produce-count", lname(key), common.fmt(total), tostring(count), root.label }, count)

  elseif t == "rate" then
    local key = common.cond_key(cond)
    if weight >= 2 then
      ctx.rate_roots[#ctx.rate_roots + 1] = { key = key, weight = weight, root = root }
      propagate(ctx, key, cond.rate, 0, {}, weight, root)
    else
      -- Next milestone: only flag things that were never made, so its rates
      -- do not inflate the needs of the current milestone.
      expand_presence(ctx, key, weight, 0, root, nil, 1)
    end

  elseif t == "entity" then
    expand_entity(ctx, cond.name, cond.count or 1, weight, root)

  elseif t == "rockets" then
    if ctx.force.get_entity_count("rocket-silo") == 0 then
      expand_entity(ctx, "rocket-silo", 1, weight, root)
    else
      add_action(ctx, {
        key = "special/rocket", type = "build", sprite = "entity/rocket-silo",
        title = { "fac-tracker.title-launch" }, reason = { "fac-tracker-reason.rocket" },
        weight = weight, cost = 1,
      })
    end

  elseif t == "platforms" or t == "planet" then
    if cond.requires then
      local tech = ctx.force.technologies[cond.requires]
      if tech and not tech.researched then return end -- the tech condition covers it
    end
    if t == "platforms" then
      add_action(ctx, {
        key = "special/platform", type = "build", sprite = "item/space-platform-starter-pack",
        title = { "fac-tracker.title-platform" }, reason = { "fac-tracker-reason.platform" },
        weight = weight, cost = 1,
      })
    else
      local skey = "space-location/" .. cond.name
      add_action(ctx, {
        key = skey, type = "build",
        title = { "fac-tracker.title-travel", lname(skey) },
        reason = { "fac-tracker-reason.planet", lname(skey) },
        weight = weight, cost = 1,
      })
    end
  end
end

------------------------------------------------------------------------------
-- Entry point
------------------------------------------------------------------------------

function analyzer.run(force, fdata, surfaces)
  local sctx = stats.new(force, surfaces)
  local ctx = {
    force = force, sctx = sctx, actions = recommender.new(),
    locked = {}, never = {}, needs = {}, need_weight = {}, recipe_for = {},
    blocked = {}, rate_roots = {}, closures = {}, tech_done = {}, presence_done = {},
    nodes = 0,
  }

  local list = milestones.get_list(force, fdata)
  local stage, statuses, results = milestones.compute_stage(force, fdata, list, sctx)

  local out = {
    stage = stage, stage_count = #list, done = (stage == nil), progress = 1,
    milestones = {}, goals = {},
  }
  for i, m in ipairs(list) do
    out.milestones[i] = { id = m.id, name = m.name, status = statuses[i], manual = fdata.manual[m.id] or false }
  end

  local blockers = {}

  -- Current milestone (weight 3)
  if stage then
    local m = list[stage]
    out.stage_id, out.stage_name = m.id, m.name
    local sum, n = 0, 0
    for j, cond in ipairs(m.conditions) do
      local r = results[j]
      if not r.invalid then
        sum, n = sum + r.progress, n + 1
        if not r.met then blockers[#blockers + 1] = { cond = cond, weight = 3, root = { label = m.name } } end
      end
    end
    out.progress = n > 0 and sum / n or 1
  end

  -- Player rate goals (weight 2). They show in Missing but never change the stage.
  for _, g in ipairs(fdata.goals) do
    local st = stats.get(sctx, g.key)
    local pending = game.tick - g.created < GOAL_GRACE_TICKS
    local ratio = g.rate > 0 and st.rate / g.rate or 1
    out.goals[#out.goals + 1] = {
      key = g.key, rate = g.rate, current = st.rate, consumed = st.consumed, ratio = ratio, pending = pending,
    }
    if not pending and ratio < MET then
      blockers[#blockers + 1] = {
        cond = { type = "rate", key = g.key, rate = g.rate }, weight = 2,
        root = { label = { "fac-tracker.goal-label", lname(g.key) } },
      }
    end
  end

  -- Next milestone (weight 1)
  if stage and list[stage + 1] and statuses[stage + 1] ~= "done" then
    local m2 = list[stage + 1]
    for _, cond in ipairs(m2.conditions) do
      local r = milestones.evaluate(cond, force, sctx)
      if not r.met and not r.invalid then
        blockers[#blockers + 1] = { cond = cond, weight = 1, root = { label = m2.name } }
      end
    end
  end

  -- Blockers are already ordered by weight, so memoised expansions keep the highest one.
  for _, b in ipairs(blockers) do expand_condition(ctx, b.cond, b.weight, b.root) end

  -- Bottleneck per rate target
  for _, rr in ipairs(ctx.rate_roots) do
    if not ctx.blocked[rr.key] then
      local b = find_bottleneck(ctx, rr.key, {})
      if b then
        local st = stats.get(sctx, b)
        local need = ctx.needs[b]
        local raw = not ctx.recipe_for[b]
        add_action(ctx, {
          key = b, type = "build", item = b,
          title = raw and { "fac-tracker.title-extract-more", lname(b) } or { "fac-tracker.title-more", lname(b) },
          reason = { "fac-tracker-reason.rate", lname(b), common.fmt(st.rate), common.fmt(need), rr.root.label },
          weight = rr.weight, cost = math.max(need - st.rate, 0.1),
        })
      end
    end
  end

  -- Missing tab blocks (current milestone and goals only)
  local locked = {}
  for _, e in ipairs(ctx.locked) do
    if e.weight >= 2 then locked[#locked + 1] = e end
  end
  table.sort(locked, function(a, b)
    if a.remaining ~= b.remaining then return a.remaining < b.remaining end
    return a.name < b.name
  end)

  local never = {}
  for _, e in ipairs(ctx.never) do
    if e.weight >= 2 then never[#never + 1] = e end
  end
  table.sort(never, function(a, b)
    if a.depth ~= b.depth then return a.depth < b.depth end
    return a.key < b.key
  end)

  local rates = {}
  for key, need in pairs(ctx.needs) do
    if not ctx.blocked[key] and (ctx.need_weight[key] or 0) >= 2 then
      local st = stats.get(sctx, key)
      if st.rate < need * MET then
        rates[#rates + 1] = { key = key, current = st.rate, need = need, consumed = st.consumed, ratio = st.rate / need }
      end
    end
  end
  table.sort(rates, function(a, b)
    if a.ratio ~= b.ratio then return a.ratio < b.ratio end
    return a.key < b.key
  end)

  out.locked, out.never, out.rates = locked, never, rates
  out.actions = recommender.rank(ctx.actions, MAX_STORED_ACTIONS)
  out.truncated = ctx.nodes > MAX_NODES
  return out
end

return analyzer
