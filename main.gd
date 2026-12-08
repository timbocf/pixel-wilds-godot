extends Node2D
## Pixel Wilds - Godot 4 port of the Android game (same world size, tiles,
## recipes, physics numbers and save behaviour as the Java version).
##
## Tiles: 0 air, 1 grass, 2 dirt, 3 stone, 4 trunk, 5 leaves, 6 sand,
## 7 coal ore, 8 iron ore, 9 plank, 10 torch, 11 ladder, 12 campfire, 13 iron block.
## There is no jumping: walk into 1-block steps to climb them, and hold
## Up / W against a wall, tree or ladder to climb it.

const W := 220
const H := 64
const T := 46
const SAVE_PATH := "user://pixelwilds_save.json"

var world := PackedByteArray()
var rng := RandomNumberGenerator.new()

var pos := Vector2(110 * T, 0) # player top-left, pixels
var vx := 0.0
var vy := 0.0
var on_ground := false
var cam := Vector2.ZERO

var inv: Array[int] = []
var coal := 0
var iron := 0
var pick_lvl := 0
var hotbar: Array[int] = [2, 3, 4, 9, 10, 11, 12, 13]
var sel := 0

var day_t := 0.3
var msg := "Walk into 1-block steps to climb them. Hold UP by a wall to climb it."
var msg_t := 6.0
var save_timer := 0.0

var mine_x := -1
var mine_y := -1
var mine_hits := 0

var left_held := false
var right_held := false
var up_held := false
var down_held := false

var mouse_held := false
var mouse_cell := Vector2i(-1, -1)
var mine_timer := 0.0
var suppress_cell := Vector2i(-999, -999) # cell just mined/placed: don't re-tap while held

var craft_open := false
var confirm_reset := false
var confirm_t := 0.0

# UI nodes (built in code)
var ui_layer: CanvasLayer
var top_label: Label
var msg_label: Label
var craft_button: Button
var new_button: Button
var hotbar_buttons: Array[Button] = []
var craft_panel: CenterContainer
var touch_buttons := {}

const RECIPES := [
	["planks", "Planks x4", "1 Wood"],
	["woodpick", "Wood Pickaxe (mine x2)", "3 Wood"],
	["stonepick", "Stone Pickaxe (mine x3)", "3 Wood + 3 Stone"],
	["ironpick", "Iron Pickaxe (mine x4)", "3 Wood + 3 Iron"],
	["torch", "Torches x2", "1 Wood + 1 Coal"],
	["ladder", "Ladders x3 (climb anywhere)", "3 Wood"],
	["campfire", "Campfire (placeable light)", "3 Wood + 2 Stone"],
	["ironblock", "Iron Block (super hard)", "2 Iron"],
]

func _ready() -> void:
	inv.resize(16)
	world.resize(W * H)
	gen_world(12345)
	pos.y = (surface_at(110) - 3) * T
	build_ui()
	if not load_game():
		save_game()
	get_viewport().size_changed.connect(layout_ui)
	layout_ui()

# ---------------------------------------------------------------- save / load

func save_game() -> void:
	var data := {
		"world": Marshalls.raw_to_base64(world),
		"px": pos.x, "py": pos.y, "day_t": day_t,
		"inv": inv, "coal": coal, "iron": iron,
		"pick": pick_lvl, "sel": sel,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))

func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not f:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var raw := Marshalls.base64_to_raw(str(parsed.get("world", "")))
	if raw.size() != W * H:
		return false
	world = raw
	pos.x = float(parsed.get("px", 110 * T))
	pos.y = float(parsed.get("py", (surface_at(110) - 3) * T))
	day_t = float(parsed.get("day_t", 0.3))
	var saved_inv: Array = parsed.get("inv", [])
	for i in mini(inv.size(), saved_inv.size()):
		inv[i] = int(saved_inv[i])
	coal = int(parsed.get("coal", 0))
	iron = int(parsed.get("iron", 0))
	pick_lvl = int(parsed.get("pick", 0))
	sel = int(parsed.get("sel", 0))
	msg = "Save loaded - welcome back!"
	msg_t = 3.0
	return true

func reset_world() -> void:
	gen_world(int(Time.get_ticks_msec()))
	for i in inv.size():
		inv[i] = 0
	coal = 0
	iron = 0
	pick_lvl = 0
	sel = 0
	day_t = 0.3
	pos = Vector2(110 * T, (surface_at(110) - 3) * T)
	save_game()
	msg = "Fresh world generated!"
	msg_t = 3.0

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()
		get_tree().quit()

# ---------------------------------------------------------------- world gen

func surface_at(x: int) -> int:
	for y in H:
		if world[x * H + y] != 0:
			return y
	return 20

func gen_world(seed_value: int) -> void:
	rng.seed = seed_value
	for i in W * H:
		world[i] = 0
	var surf: Array[int] = []
	surf.resize(W)
	var h := 24
	for x in W:
		h += rng.randi_range(-1, 1)
		h = clampi(h, 19, 30)
		surf[x] = h
	for x in W:
		for y in range(surf[x], H):
			var depth := y - surf[x]
			if depth == 0:
				world[x * H + y] = 6 if surf[x] > 27 else 1
			elif depth < 4:
				world[x * H + y] = 6 if surf[x] > 27 else 2
			else:
				world[x * H + y] = 3
				var r := rng.randf()
				if r < 0.02:
					world[x * H + y] = 7
				elif r < 0.028 and depth > 10:
					world[x * H + y] = 8
	# caves: blobby pockets underground
	for i in 90:
		var cx := rng.randi_range(0, W - 1)
		var cy := surf[cx] + 6 + rng.randi_range(0, maxi(0, H - surf[cx] - 9))
		var r := 1 + rng.randi_range(0, 2)
		for x in range(maxi(0, cx - r), mini(W, cx + r)):
			for y in range(maxi(0, cy - r), mini(H, cy + r)):
				if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r:
					world[x * H + y] = 0
	# trees
	var x := 3
	while x < W - 3:
		if world[x * H + surf[x]] == 1 and rng.randf() < 0.16:
			var th := 3 + rng.randi_range(0, 1)
			for i in range(1, th + 1):
				world[x * H + surf[x] - i] = 4
			for dx in range(-2, 3):
				for dy in range(-2, 2):
					if abs(dx) == 2 and dy == -2:
						continue
					var lx := x + dx
					var ly := surf[x] - th + dy
					if lx >= 0 and lx < W and ly >= 0 and world[lx * H + ly] == 0:
						world[lx * H + ly] = 5
			x += 2
		x += 1

func solid(tx: int, ty: int) -> bool:
	if tx < 0 or tx >= W:
		return true
	if ty < 0:
		return false
	if ty >= H:
		return true
	var t := world[tx * H + ty]
	return t != 0 and t != 10 and t != 11 and t != 12

func block_hp(t: int) -> int:
	match t:
		5, 10, 11, 12:
			return 1
		13:
			return 10
		1, 2, 6:
			return 2
		4, 9:
			return 3
		3, 7, 8:
			return 5
	return 2

# ---------------------------------------------------------------- gameplay

func give_drop(t: int) -> void:
	match t:
		1, 2:
			inv[2] += 1
			msg = "+1 Dirt"
		6:
			inv[2] += 1
			msg = "+1 Sand (as dirt)"
		3:
			inv[3] += 1
			msg = "+1 Stone"
		7:
			inv[3] += 1
			coal += 1
			msg = "+1 Stone, +1 Coal"
		8:
			inv[3] += 1
			iron += 1
			msg = "+1 Stone, +1 Iron"
		4:
			inv[4] += 1
			msg = "+1 Wood"
		9:
			inv[9] += 1
			msg = "+1 Plank"
		10:
			inv[10] += 1
			msg = "+1 Torch"
		11:
			inv[11] += 1
			msg = "+1 Ladder"
		12:
			inv[12] += 1
			msg = "+1 Campfire"
		13:
			inv[13] += 1
			msg = "+1 Iron Block"
		_:
			msg = ""
	msg_t = 1.5

func world_tap(cell: Vector2i) -> void:
	if cell.x < 0 or cell.x >= W or cell.y < 0 or cell.y >= H:
		return
	var pc := Vector2(pos.x / T + 0.5, pos.y / T + 0.5)
	if Vector2(cell.x + 0.5, cell.y + 0.5).distance_to(pc) > 4.5:
		msg = "Too far away"
		msg_t = 1.5
		return
	var t := world[cell.x * H + cell.y]
	if t != 0:
		if cell.x != mine_x or cell.y != mine_y:
			mine_x = cell.x
			mine_y = cell.y
			mine_hits = 0
		mine_hits += 1 + pick_lvl
		if mine_hits >= block_hp(t):
			world[cell.x * H + cell.y] = 0
			mine_hits = 0
			suppress_cell = cell
			give_drop(t)
	else:
		var place_id: int = hotbar[sel]
		if inv[place_id] > 0:
			world[cell.x * H + cell.y] = place_id
			inv[place_id] -= 1
			suppress_cell = cell
		else:
			msg = "None of that block - mine or craft some"
			msg_t = 2.0

func craft(i: int) -> void:
	match i:
		0:
			if inv[4] >= 1:
				inv[4] -= 1
				inv[9] += 4
				msg = "Crafted 4 Planks"
			else:
				msg = "Need 1 Wood"
		1:
			if pick_lvl >= 1:
				msg = "Already have a better pick"
			elif inv[4] >= 3:
				inv[4] -= 3
				pick_lvl = 1
				msg = "Crafted Wood Pickaxe!"
			else:
				msg = "Need 3 Wood"
		2:
			if pick_lvl >= 2:
				msg = "Already have a better pick"
			elif inv[4] >= 3 and inv[3] >= 3:
				inv[4] -= 3
				inv[3] -= 3
				pick_lvl = 2
				msg = "Crafted Stone Pickaxe!"
			else:
				msg = "Need 3 Wood + 3 Stone"
		3:
			if pick_lvl >= 3:
				msg = "Already have it"
			elif inv[4] >= 3 and iron >= 3:
				inv[4] -= 3
				iron -= 3
				pick_lvl = 3
				msg = "Crafted Iron Pickaxe!"
			else:
				msg = "Need 3 Wood + 3 Iron (iron is the tan-flecked ore, deep down)"
		4:
			if inv[4] >= 1 and coal >= 1:
				inv[4] -= 1
				coal -= 1
				inv[10] += 2
				msg = "Crafted 2 Torches"
			else:
				msg = "Need 1 Wood + 1 Coal"
		5:
			if inv[4] >= 3:
				inv[4] -= 3
				inv[11] += 3
				msg = "Crafted 3 Ladders - place one, climb it anywhere"
			else:
				msg = "Need 3 Wood"
		6:
			if inv[4] >= 3 and inv[3] >= 2:
				inv[4] -= 3
				inv[3] -= 2
				inv[12] += 1
				msg = "Crafted a Campfire"
			else:
				msg = "Need 3 Wood + 2 Stone"
		7:
			if iron >= 2:
				iron -= 2
				inv[13] += 1
				msg = "Crafted an Iron Block"
			else:
				msg = "Need 2 Iron"
	msg_t = 2.5

func can_climb() -> bool:
	var x0 := int((pos.x - 6) / T)
	var x1 := int((pos.x + 36) / T)
	var y0 := int(pos.y / T)
	var y1 := int((pos.y + 42) / T)
	for tx in range(x0, x1 + 1):
		for ty in range(y0, y1 + 1):
			if tx >= 0 and tx < W and ty >= 0 and ty < H and world[tx * H + ty] == 11:
				return true
			if solid(tx, ty):
				return true
	return false

func box_free(bx: float, by: float) -> bool:
	var x0 := int(bx / T)
	var x1 := int((bx + 30) / T)
	var y0 := int(by / T)
	var y1 := int((by + 42) / T)
	for tx in range(x0, x1 + 1):
		for ty in range(y0, y1 + 1):
			if solid(tx, ty):
				return false
	return true

func collide(x_axis: bool) -> void:
	var x0 := int(pos.x / T)
	var x1 := int((pos.x + 30) / T)
	var y0 := int(pos.y / T)
	var y1 := int((pos.y + 42) / T)
	var tx := x0
	while tx <= x1:
		var ty := y0
		while ty <= y1:
			if solid(tx, ty):
				var player := Rect2(pos, Vector2(30, 42))
				var tile := Rect2(tx * T, ty * T, T, T)
				if player.intersects(tile):
					if x_axis:
						var step_y := tile.position.y - 42.01
						if step_y < pos.y and step_y >= pos.y - T - 2 and box_free(pos.x, step_y):
							pos.y = step_y
						elif vx > 0:
							pos.x = tile.position.x - 30.01
						elif vx < 0:
							pos.x = tile.position.x + T + 0.01
					else:
						if vy > 0:
							pos.y = tile.position.y - 42.01
							on_ground = true
							vy = 0
						elif vy < 0:
							pos.y = tile.position.y + T + 0.01
							vy = 0
					x0 = int(pos.x / T)
					x1 = int((pos.x + 30) / T)
					y0 = int(pos.y / T)
					y1 = int((pos.y + 42) / T)
			ty += 1
		tx += 1

func update_game(dt: float) -> void:
	day_t += dt / 120.0
	if day_t > 1.0:
		day_t -= 1.0
	if msg_t > 0:
		msg_t -= dt
	if confirm_t > 0:
		confirm_t -= dt
		if confirm_t <= 0:
			confirm_reset = false
			new_button.text = "NEW"
	save_timer += dt
	if save_timer > 5.0:
		save_timer = 0.0
		save_game()

	var kb_left := Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
	var kb_right := Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
	var kb_up := Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
	var kb_down := Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	var speed := 230.0
	vx = 0.0
	if left_held or kb_left:
		vx = -speed
	if right_held or kb_right:
		vx = speed
	var climbing := (up_held or down_held or kb_up or kb_down) and can_climb()
	if climbing:
		vy = -175.0 if (up_held or kb_up) else 175.0
	else:
		vy += 1500.0 * dt
		if vy > 900.0:
			vy = 900.0
	pos.x += vx * dt
	collide(true)
	pos.y += vy * dt
	on_ground = false
	collide(false)
	if pos.x < 0:
		pos.x = 0
	if pos.x > W * T - 30:
		pos.x = W * T - 30
	if pos.y > H * T:
		pos.y = (surface_at(int(pos.x / T)) - 3) * T
		vy = 0

	# held mouse keeps mining the hovered cell (placing is one-shot per cell)
	if mouse_held and not craft_open:
		var wp := get_global_mouse_position() + cam
		mouse_cell = Vector2i(int(wp.x / T), int(wp.y / T))
		mine_timer += dt
		if mine_timer >= 0.15:
			mine_timer = 0.0
			if mouse_cell != suppress_cell:
				world_tap(mouse_cell)
	else:
		mine_timer = 0.15 # first hit lands instantly on click

	var view := get_viewport_rect().size
	cam.x = clampf(pos.x - view.x / 2.0 + 15, 0, maxf(0, W * T - view.x))
	cam.y = clampf(pos.y - view.y / 2.0 + 20, 0, maxf(0, H * T - view.y))

func _process(delta: float) -> void:
	var dt := minf(0.05, delta)
	if not craft_open:
		update_game(dt)
	update_hud()
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			mouse_held = mb.pressed
			if not mb.pressed:
				suppress_cell = Vector2i(-999, -999)
				mine_x = -1
				mine_y = -1
				mine_hits = 0
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		if k.keycode >= KEY_1 and k.keycode <= KEY_8:
			sel = int(k.keycode - KEY_1)
		elif k.keycode == KEY_C or k.keycode == KEY_TAB:
			set_craft_open(not craft_open)

# ---------------------------------------------------------------- UI

func make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b

func build_ui() -> void:
	ui_layer = CanvasLayer.new()
	add_child(ui_layer)

	var top_panel := Panel.new()
	top_panel.name = "TopPanel"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.65)
	top_panel.add_theme_stylebox_override("panel", sb)
	ui_layer.add_child(top_panel)

	top_label = Label.new()
	top_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_label.add_theme_font_size_override("font_size", 24)
	ui_layer.add_child(top_label)

	msg_label = Label.new()
	msg_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_label.add_theme_font_size_override("font_size", 24)
	msg_label.add_theme_color_override("font_color", Color(1, 0.9, 0.3))
	ui_layer.add_child(msg_label)

	new_button = make_button("NEW")
	new_button.pressed.connect(on_new_pressed)
	ui_layer.add_child(new_button)

	craft_button = make_button("CRAFT")
	craft_button.pressed.connect(func() -> void: set_craft_open(not craft_open))
	ui_layer.add_child(craft_button)

	var bottom_panel := Panel.new()
	bottom_panel.name = "BottomPanel"
	bottom_panel.add_theme_stylebox_override("panel", sb)
	ui_layer.add_child(bottom_panel)

	touch_buttons["left"] = make_button("<")
	touch_buttons["right"] = make_button(">")
	touch_buttons["down"] = make_button("DOWN")
	touch_buttons["up"] = make_button("UP")
	(touch_buttons["left"] as Button).button_down.connect(func() -> void: left_held = true)
	(touch_buttons["left"] as Button).button_up.connect(func() -> void: left_held = false)
	(touch_buttons["right"] as Button).button_down.connect(func() -> void: right_held = true)
	(touch_buttons["right"] as Button).button_up.connect(func() -> void: right_held = false)
	(touch_buttons["down"] as Button).button_down.connect(func() -> void: down_held = true)
	(touch_buttons["down"] as Button).button_up.connect(func() -> void: down_held = false)
	(touch_buttons["up"] as Button).button_down.connect(func() -> void: up_held = true)
	(touch_buttons["up"] as Button).button_up.connect(func() -> void: up_held = false)
	for key in touch_buttons:
		ui_layer.add_child(touch_buttons[key])

	var hotbar_box := HBoxContainer.new()
	hotbar_box.name = "Hotbar"
	hotbar_box.add_theme_constant_override("separation", 6)
	ui_layer.add_child(hotbar_box)
	for i in 8:
		var b := make_button("")
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(56, 86)
		var idx := i
		b.pressed.connect(func() -> void: sel = idx)
		hotbar_box.add_child(b)
		hotbar_buttons.append(b)

	# crafting overlay
	craft_panel = CenterContainer.new()
	craft_panel.visible = false
	ui_layer.add_child(craft_panel)
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(560, 430)
	craft_panel.add_child(pc)
	var vbox := VBoxContainer.new()
	pc.add_child(vbox)
	var title := Label.new()
	title.text = "CRAFTING"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	vbox.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(520, 300)
	vbox.add_child(scroll)
	var recipe_box := VBoxContainer.new()
	recipe_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(recipe_box)
	for i in RECIPES.size():
		var rb := make_button("%s\nCost: %s" % [RECIPES[i][1], RECIPES[i][2]])
		rb.custom_minimum_size = Vector2(500, 54)
		var idx := i
		rb.pressed.connect(func() -> void: craft(idx))
		recipe_box.add_child(rb)
	var hint := Label.new()
	hint.text = "Scroll for all recipes - click a recipe to craft. C or CRAFT closes."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)

func layout_ui() -> void:
	var view := get_viewport_rect().size
	var top_panel := ui_layer.get_node("TopPanel") as Panel
	top_panel.position = Vector2.ZERO
	top_panel.size = Vector2(view.x, 72)
	top_label.position = Vector2(14, 20)
	msg_label.position = Vector2(0, 38)
	msg_label.size = Vector2(view.x, 30)
	new_button.position = Vector2(view.x - 370, 6)
	new_button.size = Vector2(170, 60)
	craft_button.position = Vector2(view.x - 180, 6)
	craft_button.size = Vector2(170, 60)
	var bottom_panel := ui_layer.get_node("BottomPanel") as Panel
	bottom_panel.position = Vector2(0, view.y - 110)
	bottom_panel.size = Vector2(view.x, 110)
	(touch_buttons["left"] as Button).position = Vector2(14, view.y - 96)
	(touch_buttons["left"] as Button).size = Vector2(90, 82)
	(touch_buttons["right"] as Button).position = Vector2(124, view.y - 96)
	(touch_buttons["right"] as Button).size = Vector2(90, 82)
	(touch_buttons["down"] as Button).position = Vector2(view.x - 224, view.y - 96)
	(touch_buttons["down"] as Button).size = Vector2(104, 82)
	(touch_buttons["up"] as Button).position = Vector2(view.x - 110, view.y - 96)
	(touch_buttons["up"] as Button).size = Vector2(100, 82)
	var hotbar_box := ui_layer.get_node("Hotbar") as HBoxContainer
	hotbar_box.position = Vector2(view.x / 2 - 248, view.y - 100)
	craft_panel.position = Vector2.ZERO
	craft_panel.size = view

func on_new_pressed() -> void:
	if confirm_reset:
		confirm_reset = false
		new_button.text = "NEW"
		set_craft_open(false)
		reset_world()
	else:
		confirm_reset = true
		confirm_t = 3.0
		new_button.text = "SURE?"
		msg = "Press NEW again to ERASE your save and start a fresh world"
		msg_t = 3.0

func set_craft_open(v: bool) -> void:
	craft_open = v
	craft_panel.visible = v
	craft_button.text = "CLOSE" if v else "CRAFT"

func pick_name() -> String:
	match pick_lvl:
		0:
			return "Hands"
		1:
			return "Wood Pick"
		2:
			return "Stone Pick"
	return "Iron Pick"

func tile_name(t: int) -> String:
	match t:
		2:
			return "Dirt"
		3:
			return "Stone"
		4:
			return "Wood"
		9:
			return "Plank"
		10:
			return "Torch"
		11:
			return "Ladder"
		12:
			return "Fire"
		13:
			return "IronBlk"
	return "?"

func update_hud() -> void:
	var day_word := "Day" if day_t > 0.28 and day_t < 0.78 else "Night"
	top_label.text = "Wood %d  Stone %d  Dirt %d  Plank %d  Coal %d  Iron %d  Pick: %s    %s" % [
		inv[4], inv[3], inv[2], inv[9], coal, iron, pick_name(), day_word]
	msg_label.visible = msg_t > 0
	msg_label.text = msg
	for i in 8:
		var id: int = hotbar[i]
		hotbar_buttons[i].text = "%s\n%d" % [tile_name(id), inv[id]]
		hotbar_buttons[i].set_pressed_no_signal(i == sel)

# ---------------------------------------------------------------- drawing

func speckle(x: int, y: int, i: int) -> int:
	var h := x * 374761 + y * 668265 + i * 12741
	h = (h ^ (h >> 13)) * 1274126
	h = h ^ (h >> 16)
	return absi(h) % 100

func block_color(t: int) -> Color:
	match t:
		1:
			return Color8(96, 176, 64)
		2:
			return Color8(134, 96, 67)
		3:
			return Color8(128, 128, 128)
		4:
			return Color8(110, 78, 45)
		5:
			return Color8(52, 140, 52)
		6:
			return Color8(219, 199, 138)
		7:
			return Color8(105, 105, 105)
		8:
			return Color8(150, 130, 120)
		9:
			return Color8(178, 138, 88)
		13:
			return Color8(185, 190, 195)
	return Color.WHITE

func draw_block(sx: float, sy: float, t: int, wx: int, wy: int) -> void:
	if t == 11: # ladder
		var c := Color8(130, 90, 50)
		draw_rect(Rect2(sx + 5, sy, 6, T), c)
		draw_rect(Rect2(sx + T - 11, sy, 6, T), c)
		for ry in [10, 24, 38]:
			draw_rect(Rect2(sx + 5, sy + ry, T - 10, 5), c)
		return
	if t == 12: # campfire
		draw_rect(Rect2(sx + 4, sy + T - 14, T - 8, 8), Color8(110, 70, 35))
		draw_rect(Rect2(sx + 10, sy + T - 22, T - 20, 8), Color8(110, 70, 35))
		draw_rect(Rect2(sx + T / 2 - 9, sy + 10, 18, T - 26), Color8(255, 110, 20))
		draw_rect(Rect2(sx + T / 2 - 4, sy + 18, 8, T - 34), Color8(255, 200, 60))
		return
	if t == 10: # torch
		draw_rect(Rect2(sx + T / 2 - 4, sy + 14, 8, T - 14), Color8(120, 80, 40))
		draw_rect(Rect2(sx + T / 2 - 8, sy + 2, 16, 14), Color8(255, 170, 30))
		draw_rect(Rect2(sx + T / 2 - 3, sy + 5, 6, 8), Color8(255, 230, 120))
		return
	var base := block_color(t)
	draw_rect(Rect2(sx, sy, T, T), base)
	for i in 4:
		for j in 4:
			var hh := speckle(wx, wy, i * 4 + j)
			if hh < 38:
				draw_rect(Rect2(sx + i * 12 + 2, sy + j * 12 + 2, 7, 7), Color(0, 0, 0, 0.27))
			elif hh > 82:
				draw_rect(Rect2(sx + i * 12 + 2, sy + j * 12 + 2, 7, 7), Color(1, 1, 1, 0.23))
	if t == 1: # grass: dirt below, green cap on top
		draw_rect(Rect2(sx, sy + 14, T, T - 14), Color8(134, 96, 67))
		for i in 4:
			if speckle(wx, wy, i) < 50:
				draw_rect(Rect2(sx + i * 12 + 2, sy + 24, 7, 7), Color(0, 0, 0, 0.27))
		draw_rect(Rect2(sx, sy, T, 14), Color8(80, 160, 50))
	if t == 4: # trunk grain
		draw_rect(Rect2(sx + 8, sy, 5, T), Color(60, 35, 10, 90))
		draw_rect(Rect2(sx + 30, sy, 5, T), Color(60, 35, 10, 90))
	if t == 7: # coal flecks
		draw_rect(Rect2(sx + 8, sy + 10, 12, 12), Color8(25, 25, 25))
		draw_rect(Rect2(sx + 26, sy + 26, 12, 12), Color8(25, 25, 25))
	if t == 8: # iron flecks (tan)
		draw_rect(Rect2(sx + 10, sy + 12, 12, 12), Color8(216, 160, 110))
		draw_rect(Rect2(sx + 26, sy + 28, 10, 10), Color8(216, 160, 110))
	if t == 13: # iron block trim + rivets
		draw_rect(Rect2(sx + 3, sy + 3, T - 6, 3), Color(90, 95, 100, 120))
		draw_rect(Rect2(sx + 3, sy + T - 6, T - 6, 3), Color(90, 95, 100, 120))
		for rx in [7, T - 12]:
			for ry in [7, T - 12]:
				draw_rect(Rect2(sx + rx, sy + ry, 5, 5), Color8(120, 125, 130))
	if t == 9: # plank seams
		draw_rect(Rect2(sx, sy + 14, T, 3), Color(90, 60, 25, 80))
		draw_rect(Rect2(sx, sy + 30, T, 3), Color(90, 60, 25, 80))
	draw_rect(Rect2(sx, sy + T - 2, T, 2), Color(0, 0, 0, 0.11))

func _draw() -> void:
	var view := get_viewport_rect().size
	var sun := maxf(0.0, sin(day_t * TAU - 1.2))
	draw_rect(Rect2(Vector2.ZERO, view), Color8(int(40 + 95 * sun), int(60 + 120 * sun), int(110 + 110 * sun)))
	# sun
	var sun_pos := Vector2((day_t * 1.4 - 0.2) * view.x, 90 + 60 * cos(day_t * TAU))
	draw_rect(Rect2(sun_pos, Vector2(36, 36)), Color8(255, 225, 90))
	# clouds
	var drift := Time.get_ticks_msec() / 1000.0 * 8.0
	for i in 7:
		var cx := fmod(i * 340.0 + drift - cam.x * 0.3, view.x + 300.0) - 150.0
		var cy := 30.0 + (i * 47) % 110
		draw_rect(Rect2(cx, cy, 90, 18), Color(1, 1, 1, 0.78))
		draw_rect(Rect2(cx + 18, cy - 12, 48, 12), Color(1, 1, 1, 0.78))
	# tiles
	var x0 := maxi(0, int(cam.x / T) - 1)
	var x1 := mini(W - 1, int((cam.x + view.x) / T) + 1)
	var y0 := maxi(0, int(cam.y / T) - 1)
	var y1 := mini(H - 1, int((cam.y + view.y) / T) + 1)
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			var t := world[x * H + y]
			if t == 0:
				continue
			var sx := x * T - cam.x
			var sy := y * T - cam.y
			if (t == 10 or t == 12) and sun < 0.4:
				draw_circle(Vector2(sx + T / 2, sy + T / 2), 62, Color(1, 0.75, 0.3, 0.10))
			draw_block(sx, sy, t, x, y)
			if x == mine_x and y == mine_y and mine_hits > 0:
				draw_rect(Rect2(sx, sy, T, 6), Color(0, 0, 0, 0.47))
				draw_rect(Rect2(sx, sy, 6, T), Color(0, 0, 0, 0.47))
	# player: chunky pixel character
	var sx := pos.x - cam.x
	var sy := pos.y - cam.y
	draw_rect(Rect2(sx + 4, sy + 24, 9, 18), Color8(40, 70, 160)) # legs
	draw_rect(Rect2(sx + 17, sy + 24, 9, 18), Color8(40, 70, 160))
	draw_rect(Rect2(sx + 2, sy + 12, 26, 14), Color8(30, 140, 90)) # shirt
	draw_rect(Rect2(sx + 5, sy, 20, 13), Color8(240, 200, 150)) # head
	draw_rect(Rect2(sx + 5, sy, 20, 4), Color8(90, 60, 25)) # hair
	draw_rect(Rect2(sx + 9, sy + 6, 3, 3), Color.BLACK)
	draw_rect(Rect2(sx + 18, sy + 6, 3, 3), Color.BLACK)
