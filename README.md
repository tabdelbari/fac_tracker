# Fac Tracker (`fac_tracker`)

Factorio mod (Space Age optional) that answers two questions at any moment:
**what should I do next**, and **what is holding me back**.

## What is implemented

| Spec area | Status |
| --- | --- |
| Shortcut button + `Ctrl+Shift+P` hotkey, movable panel, compact HUD | Done |
| Next tab: stage, progress bar, ranked actions (Research / Craft / Build), reasons, pins, click actions | Done |
| Missing tab: locked technologies, items never produced, rates below target | Done |
| Goals tab: preset switch, milestone list, mark done, rate targets (add / remove) | Done |
| Vanilla preset, Space Age preset (planet order follows your research) | Done |
| Conditions: `tech`, `item_produced`, `rate`, `entity`, `rockets`, `platforms`, `planet` | Done |
| 2.0 trigger technologies (craft / build / mine to unlock) | Done |
| Recipe-tree demand propagation and bottleneck search | Done |
| Remote interface `fac_tracker`: `add_milestone`, `get_stage`, `get_actions` | Done |
| English and French locales | Done |
| Settings (preset, refresh interval, rate window, rate scope, HUD, max actions) | Done |

### Choices made where the spec was open

- **Factorio 2.1:** the spec says 2.0, but the installed game is 2.1.25 and 2.1 will not
  load a mod marked 2.0. `info.json` targets 2.1. The code also handles 2.1 API changes
  (recipe `categories` array, `mine-entity` trigger `entities` list).
- **Rate units (open question 1):** settled by the 2.1 API docs. `get_flow_count` without
  `count` returns the window average in items (or fluid units) per minute. Early in a save
  the 10-minute window is not full yet, so rates read low for the first 10 minutes.
- **Raw resources:** anything mined from ore patches, trees, plants or fish counts as raw,
  even when a locked recipe can also make it (Space Age asteroid crushing makes iron ore).
  Pumped fluids are raw when no recipe makes them or their tiles exist on Nauvis (water).
- **Rate goals** replace the spec's "2 minutes of statistics" rule with four statuses:
  *Waiting* (production started less than 1 minute ago), *Settling* (below target but a
  machine for the item was placed or set up within the rate window, or the last minute
  already meets the target), *Not satisfied* (below target, nothing added recently, or
  never produced) and *Met*. Only *Not satisfied* goals feed the Missing and Next tabs.
- **Power on (open question 2):** one steam engine and one electric mining drill placed.
- **Ranking:** actions are sorted by weight tier first (current milestone, then goals,
  then next milestone), then by `weight / cost`, then by how many conditions they
  unblock. Research costs and build shortfalls are not on the same scale, so a pure
  `weight / cost` let next-milestone builds outrank current research.
- **Latching:** once a milestone is met it stays done, so a temporary rate dip does
  not send you back a stage. `/fac-tracker-reset` clears it.
- **Recipe choice:** unlocked recipes first, then the recipe named like the item, then
  the one where it is the main product. Production statistics are per item, not per
  recipe, so "the one the player uses most" is not available from the API.
- Next-milestone rate conditions only flag items never produced; they do not add to
  the needed rates of the current milestone.
- Remote interface name is `fac_tracker` (the mod name), not `progress-tracker`.

## Console commands

| Command | Use |
| --- | --- |
| `/fac-tracker-refresh` | Run a refresh now |
| `/fac-tracker-profile` | Time one analysis pass (performance budget check) |
| `/fac-tracker-rate iron-plate` | Print total, produced/min and consumed/min for an item or fluid |
| `/fac-tracker-reset` | Clear completed milestones for your force |

## Remote interface

`add_milestone(preset, milestone)`, `get_stage(force)`, `get_actions(player or force)`,
`refresh(force)`. Example from a companion mod that depends on `fac_tracker`:

```lua
local function register()
  if remote.interfaces["fac_tracker"] then
    remote.call("fac_tracker", "add_milestone", "vanilla", {
      id = "my-mod-nuclear",
      name = "Nuclear power",
      conditions = {
        { type = "tech", name = "nuclear-power" },
        { type = "entity", name = "nuclear-reactor", count = 1 },
        { type = "rate", item = "uranium-fuel-cell", rate = 2 },
      },
    })
  end
end
script.on_init(register)
script.on_configuration_changed(register)
```
