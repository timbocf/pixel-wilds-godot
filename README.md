# Pixel Wilds (Godot)

A Godot 4 port of the Pixel Wilds Android game: a side-view, procedurally
generated pixel-art sandbox. Mine blocks, gather wood/stone/coal/iron, craft
pickaxes, torches, ladders, campfires and iron blocks, and build whatever you
like. Same world size (220x64), tiles, recipes, physics and save behaviour as
the Android version.

## Run it

Open the folder in Godot 4.2+ and press Play (F6/F5), or from the command line:

```
godot --path . 
```

## Controls

- **A / D or Left / Right** - walk (walk into a 1-block step to climb it)
- **W / S or Up / Down** - climb when against a wall, tree or ladder (no jumping!)
- **Mouse hold** - mine the block under the cursor; click empty space in reach
  to place the selected hotbar block
- **1-8** - choose hotbar slot
- **C or Tab** - crafting menu (all 8 recipes, scrollable)
- On-screen buttons work too: **< > DOWN UP**, hotbar, **CRAFT**, **NEW**

## Saving

The game auto-saves every 5 seconds and when you close it, to Godot's
`user://` folder (`pixelwilds_save.json`). **NEW** (press twice) erases the
save and generates a fresh world.

## Layout

- `project.godot` - project settings
- `main.tscn` - one scene; everything hangs off the root Node2D
- `main.gd` - the whole game: world generation, physics (climbing, auto-step),
  mining/placing, crafting, day/night, HUD and save/load. UI is built in code
  so the scene file stays tiny.
