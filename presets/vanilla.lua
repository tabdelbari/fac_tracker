-- Default vanilla preset. Rate values are starting defaults for playtesting.
--
-- Condition types:
--   { type = "tech", name = <technology> }
--   { type = "item_produced", item = <item> | fluid = <fluid>, count = N }
--   { type = "rate", item = <item> | fluid = <fluid>, rate = N }   -- per minute
--   { type = "entity", name = <entity>, count = N }                -- placed by the force
--   { type = "rockets", count = N }
--   { type = "platforms", count = N, requires = <technology> }
--   { type = "planet", name = <planet>, requires = <technology> }  -- landed and built something

return {
  {
    id = "power-on",
    name = { "fac-tracker-milestone.power-on" },
    conditions = {
      { type = "entity", name = "steam-engine", count = 1 },
      { type = "entity", name = "electric-mining-drill", count = 1 },
    },
  },
  {
    id = "automation-science",
    name = { "fac-tracker-milestone.automation-science" },
    conditions = {
      { type = "rate", item = "automation-science-pack", rate = 30 },
    },
  },
  {
    id = "logistic-science",
    name = { "fac-tracker-milestone.logistic-science" },
    conditions = {
      { type = "tech", name = "logistic-science-pack" },
      { type = "rate", item = "logistic-science-pack", rate = 30 },
    },
  },
  {
    id = "oil-processing",
    name = { "fac-tracker-milestone.oil-processing" },
    conditions = {
      { type = "tech", name = "oil-processing" },
      { type = "item_produced", item = "plastic-bar", count = 1 },
      { type = "item_produced", item = "sulfur", count = 1 },
    },
  },
  {
    id = "chemical-military-science",
    name = { "fac-tracker-milestone.chemical-military-science" },
    conditions = {
      { type = "rate", item = "chemical-science-pack", rate = 30 },
      { type = "rate", item = "military-science-pack", rate = 30 },
    },
  },
  {
    id = "production-utility-science",
    name = { "fac-tracker-milestone.production-utility-science" },
    conditions = {
      { type = "rate", item = "production-science-pack", rate = 30 },
      { type = "rate", item = "utility-science-pack", rate = 30 },
    },
  },
  {
    id = "rocket-launch",
    name = { "fac-tracker-milestone.rocket-launch" },
    conditions = {
      { type = "tech", name = "rocket-silo" },
      { type = "rockets", count = 1 },
    },
  },
}
