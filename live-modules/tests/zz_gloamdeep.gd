extends SlopitectModule
# Headless checks for gloamdeep.gd (the Gloamdeep dungeon crawler, step 1).
# Run: tests/run.sh lib controls vrui audio gloamdeep zz_gloamdeep
# Makes a dungeon from a fixed seed and checks every floor (all squares
# reachable, stairs, rooms with doors, hidden doors), then plays: the window
# and screen, the sticks held from walking, steps into walls and through
# doors, turning, searching out a hidden door, the stairs both ways, the
# map, the agent's floor text, settings, saving and loading, closing and
# unloading. The sticks themselves can only be tried on the headset.
var _fails := 0
var _passes := 0
var _g
const DX := [0, 1, 0, -1]
const DY := [-1, 0, 1, 0]


func setup() -> String:
	_go.call_deferred()
	return ""


func _check(what: String, ok: bool, detail = "") -> void:
	print(("PASS " if ok else "FAIL ") + what + ("" if ok else "  " + str(detail)))
	if ok: _passes += 1
	else: _fails += 1


func _run(q: Dictionary) -> Dictionary:
	return ctx["server"].run(q)


func _frames(n: int) -> void:
	for i in n: await get_tree().process_frame


func _i(at: Vector2i) -> int:
	return at.y * 20 + at.x


# Squares reachable from `from` (doors open, hidden doors not).
func _reach(f: Dictionary, from: Vector2i) -> int:
	var seen := {from: true}
	var queue: Array = [from]
	while not queue.is_empty():
		var at: Vector2i = queue.pop_back()
		for d in 4:
			if f["walls"][_i(at)] & (1 << d):
				continue
			var to: Vector2i = at + Vector2i(DX[d], DY[d])
			if to.x >= 0 and to.y >= 0 and to.x < 20 and to.y < 20 and not seen.has(to):
				seen[to] = true
				queue.append(to)
	return seen.size()


# The first square and side on the party's floor whose edge has `bits` set.
func _find_edge(key: String) -> Array:
	var f: Dictionary = _g._floor(_g.floor_number)
	for y in 20:
		for x in 20:
			for d in 4:
				var to := Vector2i(x + DX[d], y + DY[d])
				if to.x < 0 or to.y < 0 or to.x >= 20 or to.y >= 20:
					continue
				if f[key][y * 20 + x] & (1 << d):
					return [Vector2i(x, y), d]
	return []


func _go() -> void:
	await _frames(3)
	_g = ctx["modules"].module("gloamdeep")
	_check("gloamdeep loads", _g != null)
	if _g == null:
		print("RESULT %d passed, %d failed" % [_passes, _fails])
		get_tree().quit()
		return
	_check("gloamdeep_status", _run({"cmd": "gloamdeep_status"}).get("ok", false))
	_check("a party of four, ready-made", _g.party.size() == 4)
	_check("not playing until the window opens", not _g.playing and not _g.is_processing())

	# The dungeon from a seed.
	var made := _run({"cmd": "gloamdeep_new", "seed": 1234, "replace": true})
	_check("gloamdeep_new with a seed", made.get("ok", false) and _g.world_seed == 1234, made)
	var rows_a: Array = _run({"cmd": "gloamdeep_floor", "all": true})["rows"]
	_run({"cmd": "gloamdeep_new", "seed": 99, "replace": true})
	var rows_b: Array = _run({"cmd": "gloamdeep_floor", "all": true})["rows"]
	_run({"cmd": "gloamdeep_new", "seed": 1234, "replace": true})
	var rows_c: Array = _run({"cmd": "gloamdeep_floor", "all": true})["rows"]
	_check("the same seed makes the same floor", rows_a == rows_c)
	_check("another seed makes another floor", rows_a != rows_b)
	_check("floor text is 41 rows of 41", rows_a.size() == 41 and String(rows_a[0]).length() == 41, rows_a.size())
	var all_ok := true
	var stairs_ok := true
	var doors_ok := true
	var secrets_ok := true
	for n in range(1, 11):
		var f: Dictionary = _g._floor(n)
		if _reach(f, f["up"]) != 400:
			all_ok = false
		if (n < 10) != (f["down"] != Vector2i(-1, -1)) or f["down"] == f["up"]:
			stairs_ok = false
		var door_count := 0
		var secret_count := 0
		for i in 400:
			door_count += 1 if f["doors"][i] else 0
			secret_count += 1 if f["secret"][i] else 0
		if door_count < 4:
			doors_ok = false
		if secret_count < 2:
			secrets_ok = false
	_check("every square on all ten floors can be reached from the stairs", all_ok)
	_check("stairs down on floors 1 to 9, none on 10", stairs_ok)
	_check("every floor has doors", doors_ok)
	_check("every floor has hidden doors", secrets_ok)
	_check("a new dungeon starts on the stairs up", _g.cell == _g._floor(1)["up"] and _g.floor_number == 1)

	# Playing: the window and the screen.
	var shown := _run({"cmd": "gloamdeep_do", "act": "toggle"})
	await _frames(2)
	_check("the window opens", shown.get("ok", false) and _run({"cmd": "ui_get", "id_panel": "gloamdeep"}).get("panel", {}).get("visible", false), shown)
	_check("playing: processing on, the screen up", _g.playing and _g.is_processing() and _g._screen != null and _g._screen.visible)
	var controls = ctx["modules"].module("controls")
	_check("the sticks don't walk you while you play", controls.call("moving_held"))
	var mesh: ArrayMesh = _g._maze.mesh
	_check("the floor is one mesh with walls, floor, ceiling, doors and stairs", mesh != null and mesh.get_surface_count() >= 5, mesh.get_surface_count() if mesh else 0)

	# Walls, steps, turns.
	var f1: Dictionary = _g._floor(1)
	var wall_dir := -1
	var open_dir := -1
	for d in 4:
		if f1["walls"][_i(_g.cell)] & (1 << d):
			wall_dir = d
		else:
			open_dir = d
	if wall_dir >= 0:
		_g.facing = wall_dir
		var at: Vector2i = _g.cell
		var bumped := _run({"cmd": "gloamdeep_do", "act": "forward"})
		_check("a wall stops you", not bumped.get("moved", true) and _g.cell == at and _g.last_sound == "bump", bumped)
	_g.facing = open_dir
	var before: int = _g._explored_count(1)
	var stepped := _run({"cmd": "gloamdeep_do", "act": "forward"})
	_check("a step forward", stepped.get("moved", false) and _g.steps >= 1, stepped)
	_check("the square is marked walked", _g._explored_count(1) == before + 1)
	_run({"cmd": "gloamdeep_do", "act": "back"})
	_check("a step back returns you", _g.cell == f1["up"])
	_g.facing = 0
	_run({"cmd": "gloamdeep_do", "act": "turn_left"})
	_check("turn left from north faces west", _g.facing == 3)
	_run({"cmd": "gloamdeep_do", "act": "turn_around"})
	_check("turn around faces east", _g.facing == 1)
	_run({"cmd": "gloamdeep_do", "act": "turn_right"})
	_check("turn right faces south", _g.facing == 2)

	# A door.
	var door := _find_edge("doors")
	_g.cell = door[0]
	_g.facing = door[1]
	var through := _run({"cmd": "gloamdeep_do", "act": "forward"})
	_check("you walk through a door", through.get("moved", false) and through.get("door", false) and _g.last_sound == "door", through)

	# A hidden door: a wall until searched.
	var hidden := _find_edge("secret")
	_g.cell = hidden[0]
	_g.facing = hidden[1]
	var blocked := _run({"cmd": "gloamdeep_do", "act": "forward"})
	_check("a hidden door is a wall at first", not blocked.get("moved", true), blocked)
	var found := _run({"cmd": "gloamdeep_do", "act": "search"})
	_check("Search finds it", found.get("found", false), found)
	var after := _run({"cmd": "gloamdeep_do", "act": "forward"})
	_check("and you can go through", after.get("moved", false), after)
	var nothing := _run({"cmd": "gloamdeep_do", "act": "search"})
	_check("searching a plain wall finds nothing", not nothing.get("found", true))

	# Stairs.
	_g.cell = f1["down"]
	var down := _run({"cmd": "gloamdeep_do", "act": "stairs"})
	_check("stairs down to floor 2", down.get("floor", 0) == 2 and _g.cell == _g._floor(2)["up"], down)
	_check("floor 2's mesh is drawn", _g._maze_floor == 2)
	var up := _run({"cmd": "gloamdeep_do", "act": "stairs"})
	_check("and back up onto floor 1's stairs down", up.get("floor", 0) == 1 and _g.cell == f1["down"], up)
	_g.cell = f1["up"]
	var out := _run({"cmd": "gloamdeep_do", "act": "stairs"})
	_check("floor 1's stairs up lead to the town (step 2)", out.get("town", false))
	_g.cell = f1["up"] + (Vector2i(1, 0) if f1["up"].x < 19 else Vector2i(-1, 0))
	_check("no stairs, no stairs", not _run({"cmd": "gloamdeep_do", "act": "stairs"}).get("ok", true))

	await _shot("view")

	# The map.
	var map_on := _run({"cmd": "gloamdeep_do", "act": "map"})
	_check("the screen shows the map", map_on.get("map_shown", false) and _g._screen_mat.albedo_texture == _g._map_tex)
	await _shot("map")
	_run({"cmd": "gloamdeep_do", "act": "map"})
	_check("and the view again", not _g.map_shown and _g._screen_mat.albedo_texture == _g._view.get_texture())
	var walked: Array = _run({"cmd": "gloamdeep_floor"})["rows"]
	var text := "\n".join(walked)
	_check("the agent's floor text shows the party and only walked squares", text.contains("@") and text.length() > 0 and "\n".join(walked) != "\n".join(rows_a))

	# Settings.
	var set_reply := _run({"cmd": "gloamdeep_set", "pixel": false, "map": "full"})
	_check("settings: pixel look off makes a sharper screen", set_reply.get("ok", false) and _g._view.size == Vector2i(640, 400), set_reply)
	_check("a bad setting is refused", not _run({"cmd": "gloamdeep_set", "map": "everything"}).get("ok", true))
	_check("Settings has a Gloamdeep section, labels 40 characters or less", _labels_ok(_g.settings_info()))
	_run({"cmd": "gloamdeep_set", "pixel": true, "map": "explored"})

	# Saving and loading.
	var saved_cell: Vector2i = _g.cell
	var saved_steps: int = _g.steps
	_g._save_game()
	_check("the game is saved", FileAccess.file_exists("user://gloamdeep_save.json"))
	_g.cell = Vector2i(0, 0)
	_g.steps = 0
	_g._load_game()
	_check("and loads back where the party stood", _g.cell == saved_cell and _g.steps == saved_steps and _g.world_seed == 1234)
	_check("hidden doors found stay found", not (_g._floor(1)["secret"][_i(hidden[0])] & (1 << hidden[1])))
	_check("a new dungeon needs replace once the party has walked", not _run({"cmd": "gloamdeep_new"}).get("ok", true))

	# Closing and unloading.
	_run({"cmd": "gloamdeep_do", "act": "hide"})
	await _frames(2)
	_check("closing stops the game", not _g.playing and not _g.is_processing() and not _g._screen.visible)
	_check("the sticks walk you again", not controls.call("moving_held"))
	_run({"cmd": "gloamdeep_do", "act": "toggle"})
	await _frames(2)
	ctx["modules"].unload("gloamdeep")
	await _frames(3)
	_check("unload takes the window", not _run({"cmd": "ui_get", "id_panel": "gloamdeep"}).get("ok", true))
	_check("unload lets the sticks walk again", not controls.call("moving_held"))
	print("RESULT %d passed, %d failed" % [_passes, _fails])
	get_tree().quit()


# PICTURE=1 SHOTS=folder: the screen's picture, saved as a PNG.
func _shot(tag: String) -> void:
	var folder := OS.get_environment("SHOTS")
	if folder.is_empty():
		return
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var tex: Texture2D = _g._screen_mat.albedo_texture
	var img := tex.get_image() if tex else null
	if img:
		img.save_png(folder + "/gloamdeep-" + tag + ".png")
		print("INFO saved gloamdeep-" + tag + ".png")


func _labels_ok(info: Dictionary) -> bool:
	if info.get("title", "") != "Gloamdeep":
		return false
	for s in info.get("settings", []):
		if String(s.get("label", "")).length() > 40:
			return false
	return true
