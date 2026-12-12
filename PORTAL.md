# Mod Portal page text

Copy these into the fields on mods.factorio.com. Not shipped in the mod zip.

## Summary

Tells you what to do next and what is holding you back: your progression stage, ranked next steps (research, craft, build), locked technologies, items never produced and production rates below target.

## Category and tags

- Category: Utilities
- Tags: pick the closest from the portal's fixed list (for example Manufacturing).

## License

MIT

## Source URL

https://github.com/tabdelbari/fac_tracker

## Description

Lost in the tech tree, or stalled and not sure why? **Fac Tracker** adds one small panel that answers two questions at any moment: *what should I do next*, and *what is holding me back*.

### Next tab
- Your current progression stage and a progress bar.
- Up to 5 ranked actions, each tagged **Research**, **Craft** or **Build**, with a one-line reason, for example *"Plastic bar: 12/min of 90/min needed for Chemical and military science"*.
- Click a research action to open it in the tech tree, a craft action to hand-craft it, anything else to open the Factoriopedia.
- Pin an action to keep it on top and show it in a small on-screen panel. Nothing pinned, nothing on screen.

### Missing tab
- **Locked technologies** the stage needs, with prerequisites left and science packs you have never made.
- **Items never produced** anywhere in the recipe tree.
- **Rates below target**, with produced, needed and consumed per minute. The mod walks the recipe tree and finds the real bottleneck, not just the item at the top.

### Goals tab
- See every milestone, mark one done by hand, or switch preset.
- Add your own rate targets (item + per minute). Each shows **Met**, **Waiting** (production just started), **Settling** (you just added production, the average is catching up) or **Not satisfied**.

### Milestones
- **Vanilla:** Power on, Automation science, Logistic science, Oil processing, Chemical and military science, Production and utility science, Rocket launch.
- **Space Age:** the same first six, Space platform, then one milestone per planet, ordered by your own research.
- 2.x trigger technologies (craft, build or mine something to unlock) are understood.

### Details
- Shortcut-bar button and `Ctrl+Shift+P`.
- Runs every 5 seconds (configurable), never every tick. One analysis pass takes about a millisecond.
- Multiplayer safe: progress and goals are shared by the force, pins and HUD are per player.
- Changes no game content: safe to add to or remove from an existing save.
- English and French.

### For mod authors
Register your own milestones through the remote interface `fac_tracker`:
`add_milestone(preset, milestone)`, `get_stage(force)`, `get_actions(player or force)`, `add_goal(force, item, rate)`, `refresh(force)`. Condition types: `tech`, `item_produced`, `rate`, `entity`, `rockets`, `platforms`, `planet`.

### Source
Source code, issues and suggestions: https://github.com/tabdelbari/fac_tracker

### Console commands
`/fac-tracker-rate <item>`, `/fac-tracker-profile`, `/fac-tracker-refresh`, `/fac-tracker-reset`.
