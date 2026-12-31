extends SlopitectModule

# Slopitect live module: gloamdeep, the "Gloamdeep" dungeon crawler.
# An old-school, first-person grid crawler of our own design (in the genre
# of the early party crawlers; none of their maps, names, art or data). A
# party of four goes down ten floors under a lantern-lit town, one square
# at a time, mapping as it goes.
#
# Build step 1 of 4 (the design doc's plan): the crawl.
#   - Ten floors of 20 x 20 squares, made from the save's seed (the same
#     seed always makes the same floors, so a map stays true): a maze with
#     some loops, a few rooms with doors, a few hidden doors, stairs up and
#     down.
#   - The crawl cabinet: a screen in front of you shows the corridor in
#     first person (a small 3D scene drawn only when something changes, a
#     pixel look by default); under it the Gloamdeep window (vrui) has the
#     party, the last messages and the move buttons.
#   - Moving: one square per step, 90 degree turns. Left stick: up steps
#     forward, down steps back, left and right step sideways. Right stick:
#     left and right turn, down turns around. Holding a stick keeps going.
#     While you play, the sticks don't walk or turn you in the world
#     (controls.gd's hold_moving). The window's buttons do the same.
#   - Doors open as you walk into them. Search looks at the wall you face
#     for a hidden door. Stairs takes the stairs you stand on.
#   - Map: the screen shows the floor on graph paper instead of the view:
#     the squares you've walked on (Settings: Explored), or all of it (Full).
# Party making, the town, fights and spells are steps 2 to 4; until then the
# party is a ready-made four (the Tavern's, in step 2).
#
# Saved in user://gloamdeep_save.json (this module owns it): the seed, where
# the party stands, the squares walked on and the hidden doors found, on
# every floor. Settings in user://gloamdeep.json.
#
# For the agent: gloamdeep_floor gives a floor as rows of text, so it can
# read the maze; gloamdeep_do moves the party.
#
# Quest 1: the screen's picture is 320 x 200 (Pixel look) or 640 x 400, drawn
# once per step, never every frame; one mesh per floor, unshaded, darker with distance (no lights).
# Nothing runs while the window is closed.
#
# Signals: started(), stopped(), moved(floor, cell, facing), floor_changed(floor).

signal started()
signal stopped()
signal moved(floor_number: int, cell: Vector2i, facing: int)
signal floor_changed(floor_number: int)

const TITLE := "Gloamdeep"
const PANEL := "gloamdeep"
const PANEL_SIZE := Vector2(0.95, 0.46)
const SETTINGS_PATH := "user://gloamdeep.json"
const SAVE_PATH := "user://gloamdeep_save.json"
const SAVE_VERSION := 1
const DEFAULTS := {"map": "explored", "pixel": true, "sounds": true}
const MAP_LEVELS := ["explored", "full"]
const MAP_LABELS := {"explored": "Explored", "full": "Full"}

const W := 20                  # squares across a floor
const H := 20
const FLOORS := 10
const CELL := 2.0              # metres a square is, in the screen's little world
const WALL_H := 2.0
const EYE := 0.95
const NORTH := 0
const EAST := 1
const SOUTH := 2
const WEST := 3
const DX := [0, 1, 0, -1]
const DY := [-1, 0, 1, 0]
const FACING_NAMES := ["north", "east", "south", "west"]
const ROOMS := 3
const CORRIDOR_DOORS := 6
const SECRETS := 4
const STICK_ON := 0.7          # a stick past this makes a move...
const STICK_OFF := 0.3         # ...and must come back under this for the next
const REPEAT := 0.35           # seconds between moves while a stick is held
const LOG_LINES := 4
const SCREEN_SIZE := Vector2(1.0, 0.625)
const VIEW_PX := {true: Vector2i(320, 200), false: Vector2i(640, 400)}
const MAP_PX := Vector2i(400, 250)
const MAP_CELL := 11
const TEX := 32
# The lantern: unshaded, each pixel darker the farther it is from the eye
# (no lights, so it costs next to nothing).
const LANTERN_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
uniform sampler2D tex : filter_nearest, repeat_enable;
void fragment() {
	float d = length(VERTEX);
	ALBEDO = texture(tex, UV).rgb * vec3(1.0, 0.93, 0.8) * clamp(1.2 - d * 0.12, 0.06, 1.0);
}
"""

# The ready-made party (the Tavern's in step 2). Own names and callings.
const START_PARTY := [
	{"name": "Bram", "kin": "Human", "calling": "Warden", "hp": 16, "max_hp": 16, "row": "front"},
	{"name": "Wren", "kin": "Fenkin", "calling": "Cutpurse", "hp": 11, "max_hp": 11, "row": "front"},
	{"name": "Ilse", "kin": "Duskling", "calling": "Hexer", "hp": 8, "max_hp": 8, "row": "back"},
	{"name": "Odo", "kin": "Stoneborn", "calling": "Lamplighter", "hp": 12, "max_hp": 12, "row": "back"},
]

var playing := false
var settings := DEFAULTS.duplicate(true)
var world_seed := 0
var floor_number := 1
var cell := Vector2i.ZERO
var facing := NORTH
var steps := 0
var party: Array = []
var messages: Array = []
var map_shown := false
var last_sound := ""           # the last one played, for tests and the agent

var _lib: SlopitectModule
var _controls: SlopitectModule
var _audio: SlopitectModule
var _floors := {}              # floor number -> the floor (see _make_floor)
var _explored := {}            # floor number -> PackedByteArray, 1 = walked on
var _found := {}               # floor number -> [[x, y, dir], ...] hidden doors found
var _view: SubViewport
var _camera: Camera3D
var _maze: MeshInstance3D
var _maze_floor := 0           # the floor _maze shows
var _screen: MeshInstance3D
var _screen_mat: StandardMaterial3D
var _cabinet: MeshInstance3D
var _map_tex: ImageTexture
var _mats := {}
var _shader: Shader
var _sounds := {}
var _stick_dir := ""           # the move a held stick makes
var _repeat_t := 0.0
var _confirm_new := false
var _built := false            # the window exists


func setup() -> String:
	register("gloamdeep_do", _do, "the game: act = toggle (the window), show, hide, start, stop, forward, back, left, right (side steps), turn_left, turn_right, turn_around, search, stairs, map (the screen shows the map or the view)")
	register("gloamdeep_status", _status, "the game: playing, seed, floor, where the party stands and faces, steps, the party, the last messages")
	register("gloamdeep_set", _set_command, "the game's settings (usable in the headset): any of map (explored, full), pixel (true/false), sounds (true/false)")
	register("gloamdeep_new", _new_command, "a new dungeon: optional seed (a number); replace true is needed when the party has already walked")
	register("gloamdeep_floor", _floor_command, "a floor as rows of text, for reading the maze: floor (1 to %d, default the party's), all (true: the whole floor, not just what's been walked)" % FLOORS)
	set_process(false)
	return ""


func lib_ready(lib) -> void:
	_lib = lib
	if lib == null:
		_controls = null
		_audio = null
		return
	_load_settings()
	_load_game()
	lib.watch(self, "controls", _controls_here, _controls_gone)
	lib.watch(self, "audio", _audio_here, _audio_gone)
	for ui_name in ["vrui", "ui"]:
		lib.follow(self, ui_name, "panel_shown", _panel_shown)
	lib.touch(self)


func _controls_here(controls: SlopitectModule) -> void:
	_controls = controls
	if playing and controls.has_method("hold_moving"):
		controls.call("hold_moving", self, true)


func _controls_gone(_old: SlopitectModule) -> void:
	_controls = null


func _audio_here(audio: SlopitectModule) -> void:
	_audio = audio


func _audio_gone(_old: SlopitectModule) -> void:
	_audio = null


func _exit_tree() -> void:
	_set_playing(false)
	_save_game()
	_free_view()
	ctx["server"].run({"cmd": "ui_remove", "id_panel": PANEL})


# --- Menu, Settings -----------------------------------------------------------------

func menu_info() -> Dictionary:
	return {"id": "gloamdeep", "label": "Gloamdeep", "order": 64, "group": "play", "action": {"cmd": "gloamdeep_do", "act": "toggle"}}


func hand_info() -> Dictionary:
	return {"id": "gloamdeep", "label": "Gloamdeep", "order": 64, "action": {"cmd": "gloamdeep_do", "act": "toggle"}}


func settings_info() -> Dictionary:
	var maps := []
	for m in MAP_LEVELS:
		maps.append({"label": MAP_LABELS[m], "value": m})
	return {"title": TITLE, "order": 48, "section": "Games", "settings": [
		{"id": "map", "type": "choice", "label": "Map shows", "value": settings["map"], "options": maps, "columns": 2,
			"set": {"cmd": "gloamdeep_set", "map": "{value}"}},
		{"id": "pixel", "type": "toggle", "label": "Pixel look", "value": settings["pixel"],
			"set": {"cmd": "gloamdeep_set", "pixel": "{value}"}},
		{"id": "sounds", "type": "toggle", "label": "Game sounds", "value": settings["sounds"],
			"set": {"cmd": "gloamdeep_set", "sounds": "{value}"}},
		{"id": "play", "type": "button", "label": "Play", "set": {"cmd": "gloamdeep_do", "act": "show"}},
	]}


# --- Commands -----------------------------------------------------------------------

func _run(request: Dictionary) -> Dictionary:
	return ctx["server"].run(request)


func _has_ui() -> bool:
	return ctx["modules"].module("vrui") != null or ctx["modules"].module("ui") != null


func _panel_exists() -> bool:
	return _has_ui() and _run({"cmd": "ui_get", "id_panel": PANEL}).get("ok", false)


func _shown() -> bool:
	var got := _run({"cmd": "ui_get", "id_panel": PANEL}) if _has_ui() else {}
	return got.get("ok", false) and got.get("panel", {}).get("visible", false)


func _do(request: Dictionary) -> Dictionary:
	var act = request.get("act")
	match act:
		"toggle":
			if _shown():
				_hide()
				return {"ok": true, "shown": false}
			return _show_window()
		"show":
			return _show_window()
		"hide":
			_hide()
			return {"ok": true, "shown": false}
		"start":
			_set_playing(true)
			if _has_ui():
				_show_window()
			return {"ok": true, "playing": playing}
		"stop":
			_hide()
			_set_playing(false)
			return {"ok": true, "playing": false}
		"new":
			# The window's New dungeon: the first press asks, the second makes it.
			if not _confirm_new:
				_confirm_new = true
				_refresh()
				return {"ok": true, "asking": true}
			_confirm_new = false
			return _new_command({"replace": true})
		"forward", "back", "left", "right", "turn_left", "turn_right", "turn_around", "search", "stairs", "map":
			var reply := _act(act)
			reply.merge(_where(), false)
			return reply
	return {"ok": false, "error": "\"act\" must be toggle, show, hide, start, stop, new, forward, back, left, right, turn_left, turn_right, turn_around, search, stairs or map"}


func _status(_request: Dictionary) -> Dictionary:
	var out := {"ok": true, "playing": playing, "seed": world_seed, "steps": steps, "map_shown": map_shown,
		"party": party.duplicate(true), "messages": messages.duplicate(), "last_sound": last_sound}
	out.merge(_where())
	return out


func _where() -> Dictionary:
	var f := _floor(floor_number)
	var on := ""
	if cell == f["up"]:
		on = "stairs up"
	elif cell == f["down"]:
		on = "stairs down"
	return {"floor": floor_number, "cell": [cell.x, cell.y], "facing": FACING_NAMES[facing], "on": on,
		"explored": _explored_count(floor_number)}


func _set_command(request: Dictionary) -> Dictionary:
	var changed := []
	if request.has("map"):
		if not request["map"] in MAP_LEVELS:
			return {"ok": false, "error": "\"map\" must be explored or full"}
		settings["map"] = request["map"]
		changed.append("map")
	for key in ["pixel", "sounds"]:
		if request.has(key):
			var v = request[key]
			if typeof(v) == TYPE_STRING:
				v = v == "true"
			if typeof(v) != TYPE_BOOL:
				return {"ok": false, "error": "\"%s\" must be true or false" % key}
			settings[key] = v
			changed.append(key)
	if changed.is_empty():
		return {"ok": false, "error": "give map, pixel or sounds"}
	_save_settings()
	if "pixel" in changed and _view != null:
		_view.size = VIEW_PX[settings["pixel"]]
		_set_screen_filter()
	_redraw()
	if _lib:
		_lib.touch(self)
	return {"ok": true, "settings": settings.duplicate()}


func _new_command(request: Dictionary) -> Dictionary:
	if (steps > 0 or floor_number > 1) and not request.get("replace", false):
		return {"ok": false, "error": "the party has already explored this dungeon; give replace true to start a new one (the maps are lost)"}
	var s = request.get("seed", null)
	if s != null and typeof(s) not in [TYPE_INT, TYPE_FLOAT]:
		return {"ok": false, "error": "\"seed\" must be a number"}
	_new_dungeon(int(s) if s != null else randi() % 1000000)
	_save_game()
	_redraw()
	return {"ok": true, "seed": world_seed}


func _floor_command(request: Dictionary) -> Dictionary:
	var n := int(request.get("floor", floor_number))
	if n < 1 or n > FLOORS:
		return {"ok": false, "error": "\"floor\" must be 1 to %d" % FLOORS}
	var everything: bool = request.get("all", false) == true
	return {"ok": true, "floor": n, "rows": _floor_text(n, everything),
		"key": "# wall, | and - doors, + corner, . walked (or known) square, space not walked, < stairs up, > stairs down, @ the party (on its floor)"}


# --- The window (vrui) -------------------------------------------------------------

func _show_window() -> Dictionary:
	if not is_inside_tree():
		return {"ok": false, "error": "Gloamdeep is unloading"}
	if not _has_ui():
		return {"ok": false, "error": "the Gloamdeep window needs the vrui module"}
	var problem := _build()
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	_run({"cmd": "ui_show", "id_panel": PANEL, "visible": true})
	if not playing:  # without the panel_shown signal (no lib yet)
		_set_playing(true)
	return {"ok": true, "shown": true}


func _hide() -> void:
	if _panel_exists():
		_run({"cmd": "ui_show", "id_panel": PANEL, "visible": false})
	_set_playing(false)


func _panel_shown(id_panel: String, on: bool) -> void:
	if id_panel == PANEL:
		_set_playing(on)


func _build() -> String:
	if not _has_ui():
		return "the Gloamdeep window needs the vrui module"
	var els := []
	var w := PANEL_SIZE.x - 0.06
	var y := PANEL_SIZE.y / 2.0 - 0.075
	els.append({"type": "text", "id": "where", "text": _where_text(), "at": [0.0, y], "width": w, "color": "title"})
	y -= 0.065
	var card_w := w / 4.0
	for i in 4:
		els.append({"type": "text", "id": "card%d" % i, "text": _card_text(i), "at": [(i - 1.5) * card_w, y], "width": card_w - 0.01,
			"font_size": 26, "align": "center"})
	y -= 0.085
	els.append({"type": "text", "id": "log", "text": "\n".join(messages.slice(-2)), "at": [0.0, y], "width": w, "font_size": 26, "color": "muted"})
	y -= 0.075
	var bw := w / 5.0
	var size := [bw - 0.012, 0.05]
	var row1 := [["turn_left", "Turn left"], ["forward", "Forward"], ["turn_right", "Turn right"], ["search", "Search"], ["map", "View" if map_shown else "Map"]]
	var row2 := [["left", "Step left"], ["back", "Back"], ["right", "Step right"], ["stairs", "Stairs"], ["new", "Sure? Again" if _confirm_new else "New dungeon"]]
	for row in [row1, row2]:
		for i in 5:
			var a: String = row[i][0]
			var color := "button"
			if a == "stairs" and _on_stairs():
				color = "accent"
			elif a == "new" and _confirm_new:
				color = "danger"
			els.append({"type": "button", "id": "b_" + a, "label": row[i][1], "at": [(i - 2) * bw, y], "size": size, "color": color,
				"action": {"cmd": "gloamdeep_do", "act": a}})
		y -= 0.058
	els.append({"type": "text", "id": "help", "color": "muted", "at": [0.0, y + 0.005], "width": w, "font_size": 24, "align": "center",
		"text": "Left stick: step   Right stick: turn (down: turn around)"})
	var request := {"id_panel": PANEL, "elements": els}
	if _panel_exists():
		request["cmd"] = "ui_update"
	else:
		request.merge({"cmd": "ui_add", "title": TITLE, "size": [PANEL_SIZE.x, PANEL_SIZE.y], "chrome": true, "visible": false,
			"distance": 0.8, "height": -0.32})
	var reply := _run(request)
	_built = reply.get("ok", false)
	return "" if _built else "%s: %s" % [PANEL, reply.get("error", "couldn't be drawn")]


func _refresh() -> void:
	if _built and _has_ui():
		_build()


func _where_text() -> String:
	var on := ""
	if _on_stairs():
		on = "   Stairs %s here." % ("up" if cell == _floor(floor_number)["up"] else "down")
	return "Floor %d, facing %s.%s" % [floor_number, FACING_NAMES[facing].capitalize(), on]


func _card_text(i: int) -> String:
	if i >= party.size():
		return ""
	var p: Dictionary = party[i]
	return "%s\n%s  %d/%d" % [p["name"], p["calling"], int(p["hp"]), int(p["max_hp"])]


func _on_stairs() -> bool:
	var f := _floor(floor_number)
	return cell == f["up"] or cell == f["down"]


# --- Playing ------------------------------------------------------------------------

func _set_playing(on: bool) -> void:
	if on == playing:
		return
	if on and not is_inside_tree():
		return
	playing = on
	_stick_dir = ""
	if _controls and is_instance_valid(_controls) and _controls.has_method("hold_moving"):
		_controls.call("hold_moving", self, on)
	if on:
		_make_view()
		_place_screen()
		_redraw()
		set_process(true)
		started.emit()
	else:
		set_process(false)
		if _screen:
			_screen.visible = false
			_cabinet.visible = false
		if _view:
			_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_save_game()
		stopped.emit()


func _process(delta: float) -> void:
	if not playing:
		set_process(false)
		return
	var controls: SlopitectModule = _controls
	if controls == null or not is_instance_valid(controls):
		return
	var walk: Vector2 = controls.call("stick", "walk")
	var turn: Vector2 = controls.call("stick", "turn")
	var want := ""
	if walk.y > STICK_ON:
		want = "forward"
	elif walk.y < -STICK_ON:
		want = "back"
	elif walk.x < -STICK_ON:
		want = "left"
	elif walk.x > STICK_ON:
		want = "right"
	elif turn.x < -STICK_ON:
		want = "turn_left"
	elif turn.x > STICK_ON:
		want = "turn_right"
	elif turn.y < -STICK_ON:
		want = "turn_around"
	if want.is_empty():
		if walk.length() < STICK_OFF and turn.length() < STICK_OFF:
			_stick_dir = ""
		return
	if want != _stick_dir:
		_stick_dir = want
		_repeat_t = REPEAT
		_act(want)
	elif not want.begins_with("turn"):
		_repeat_t -= delta
		if _repeat_t <= 0.0:
			_repeat_t = REPEAT
			_act(want)


# One move or action; the screen and window follow.
func _act(act: String) -> Dictionary:
	var reply := {"ok": true}
	match act:
		"forward":
			reply = _step(facing)
		"back":
			reply = _step((facing + 2) % 4)
		"left":
			reply = _step((facing + 3) % 4)
		"right":
			reply = _step((facing + 1) % 4)
		"turn_left":
			facing = (facing + 3) % 4
			_sound("turn")
		"turn_right":
			facing = (facing + 1) % 4
			_sound("turn")
		"turn_around":
			facing = (facing + 2) % 4
			_sound("turn")
		"search":
			reply = _search()
		"stairs":
			reply = _stairs()
		"map":
			map_shown = not map_shown
			reply["map_shown"] = map_shown
	if act.begins_with("turn"):
		moved.emit(floor_number, cell, facing)
	_confirm_new = false
	_redraw()
	return reply


func _step(dir: int) -> Dictionary:
	var f := _floor(floor_number)
	var i := _i(cell)
	if f["walls"][i] & (1 << dir):
		_say("A wall.")
		_sound("bump")
		return {"ok": true, "moved": false, "blocked": "wall"}
	var through_door: bool = f["doors"][i] & (1 << dir)
	cell += Vector2i(DX[dir], DY[dir])
	steps += 1
	_mark(floor_number, cell)
	if through_door:
		_say("You push through a door.")
		_sound("door")
	else:
		_sound("step")
	if cell == f["down"]:
		_say("Stairs lead down.")
	elif cell == f["up"]:
		_say("Stairs lead up.")
	moved.emit(floor_number, cell, facing)
	return {"ok": true, "moved": true, "door": through_door}


func _search() -> Dictionary:
	steps += 1
	var f := _floor(floor_number)
	var i := _i(cell)
	if f["secret"][i] & (1 << facing):
		_open_secret(floor_number, cell, facing)
		_found[floor_number] = _found.get(floor_number, []) + [[cell.x, cell.y, facing]]
		_maze_floor = 0  # the mesh shows the new door
		_say("You find a hidden door!")
		_sound("found")
		return {"ok": true, "found": true}
	_say("You search the wall. Nothing.")
	_sound("search")
	return {"ok": true, "found": false}


func _stairs() -> Dictionary:
	var f := _floor(floor_number)
	if cell == f["down"]:
		_go_to_floor(floor_number + 1, true)
		_say("You go down to floor %d." % floor_number)
		_sound("stairs")
		return {"ok": true, "floor": floor_number}
	if cell == f["up"]:
		if floor_number == 1:
			_say("Daylight above: the town (coming in the next build step).")
			return {"ok": true, "floor": 1, "town": true}
		_go_to_floor(floor_number - 1, false)
		_say("You climb to floor %d." % floor_number)
		_sound("stairs")
		return {"ok": true, "floor": floor_number}
	_say("No stairs here.")
	return {"ok": false, "error": "no stairs here"}


func _go_to_floor(n: int, going_down: bool) -> void:
	floor_number = clampi(n, 1, FLOORS)
	var f := _floor(floor_number)
	cell = f["up"] if going_down else f["down"]
	facing = _open_side(f, cell)
	_mark(floor_number, cell)
	floor_changed.emit(floor_number)
	moved.emit(floor_number, cell, facing)


# The first way out of a square that isn't a wall, so you arrive facing it.
func _open_side(f: Dictionary, at: Vector2i) -> int:
	for d in 4:
		if not (f["walls"][_i(at)] & (1 << d)):
			return d
	return NORTH


func _say(text: String) -> void:
	messages.append(text)
	if messages.size() > LOG_LINES:
		messages = messages.slice(-LOG_LINES)


# --- The dungeon ------------------------------------------------------------------

func _i(at: Vector2i) -> int:
	return at.y * W + at.x


func _inside(at: Vector2i) -> bool:
	return at.x >= 0 and at.y >= 0 and at.x < W and at.y < H


func _new_dungeon(new_seed: int) -> void:
	world_seed = new_seed
	_floors.clear()
	_explored.clear()
	_found.clear()
	party = START_PARTY.duplicate(true)
	messages = []
	steps = 0
	map_shown = false
	_maze_floor = 0
	floor_number = 1
	var f := _floor(1)
	cell = f["up"]
	facing = _open_side(f, cell)
	_mark(1, cell)
	_say("The party stands at the foot of the stairs. The lantern hisses.")
	floor_changed.emit(1)


func _floor(n: int) -> Dictionary:
	if not _floors.has(n):
		_floors[n] = _make_floor(n)
		for s in _found.get(n, []):
			_open_secret(n, Vector2i(int(s[0]), int(s[1])), int(s[2]))
	return _floors[n]


# A floor from the seed: a maze (every square reachable), some loops, rooms
# with doors on their ways out, a few doors in corridors, hidden doors in a
# few walls, stairs up and (but on the last floor) stairs down at the far end.
func _make_floor(n: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, n, "gloamdeep"])
	var walls := PackedByteArray()
	walls.resize(W * H)
	walls.fill(15)
	var doors := PackedByteArray()
	doors.resize(W * H)
	var secret := PackedByteArray()
	secret.resize(W * H)
	var seen := PackedByteArray()
	seen.resize(W * H)
	var start := Vector2i(rng.randi_range(0, W - 1), rng.randi_range(0, H - 1))
	var stack: Array[Vector2i] = [start]
	seen[_i(start)] = 1
	while not stack.is_empty():
		var at: Vector2i = stack.back()
		var ways := []
		for d in 4:
			var to := at + Vector2i(DX[d], DY[d])
			if _inside(to) and not seen[_i(to)]:
				ways.append(d)
		if ways.is_empty():
			stack.pop_back()
			continue
		var d: int = ways[rng.randi_range(0, ways.size() - 1)]
		var next := at + Vector2i(DX[d], DY[d])
		_open(walls, at, d)
		seen[_i(next)] = 1
		stack.append(next)
	# Loops, so there's more than one way round.
	for k in (W * H) / 10:
		var at := Vector2i(rng.randi_range(0, W - 1), rng.randi_range(0, H - 1))
		var d := rng.randi_range(0, 3)
		if _inside(at + Vector2i(DX[d], DY[d])):
			_open(walls, at, d)
	# Rooms: their inside opened up, a door on each way out.
	var in_room := PackedByteArray()
	in_room.resize(W * H)
	var rooms := []
	for r in ROOMS:
		var rw := rng.randi_range(3, 4)
		var rh := rng.randi_range(3, 4)
		var rx := rng.randi_range(1, W - rw - 1)
		var ry := rng.randi_range(1, H - rh - 1)
		rooms.append([rx, ry, rw, rh])
		for y in range(ry, ry + rh):
			for x in range(rx, rx + rw):
				in_room[y * W + x] = 1
				if x < rx + rw - 1:
					_open(walls, Vector2i(x, y), EAST)
				if y < ry + rh - 1:
					_open(walls, Vector2i(x, y), SOUTH)
	for y in H:
		for x in W:
			var at := Vector2i(x, y)
			if not in_room[_i(at)]:
				continue
			for d in 4:
				var to := at + Vector2i(DX[d], DY[d])
				if _inside(to) and not in_room[_i(to)] and not (walls[_i(at)] & (1 << d)):
					_set_edge(doors, at, d)
	var placed := 0
	var tries := 0
	while placed < CORRIDOR_DOORS and tries < 400:
		tries += 1
		var at := Vector2i(rng.randi_range(0, W - 1), rng.randi_range(0, H - 1))
		var d := rng.randi_range(0, 3)
		var to := at + Vector2i(DX[d], DY[d])
		if _inside(to) and not (walls[_i(at)] & (1 << d)) and not (doors[_i(at)] & (1 << d)) and not in_room[_i(at)] and not in_room[_i(to)]:
			_set_edge(doors, at, d)
			placed += 1
	# Hidden doors: in walls between two squares, found by searching.
	placed = 0
	tries = 0
	while placed < SECRETS and tries < 400:
		tries += 1
		var at := Vector2i(rng.randi_range(0, W - 1), rng.randi_range(0, H - 1))
		var d := rng.randi_range(0, 3)
		var to := at + Vector2i(DX[d], DY[d])
		if _inside(to) and (walls[_i(at)] & (1 << d)) and not (secret[_i(at)] & (1 << d)):
			_set_edge(secret, at, d)
			placed += 1
	var up := Vector2i(rng.randi_range(0, W - 1), rng.randi_range(0, H - 1))
	var down := Vector2i(-1, -1)
	if n < FLOORS:
		down = _farthest(walls, up)
	return {"walls": walls, "doors": doors, "secret": secret, "rooms": rooms, "up": up, "down": down}


func _open(walls: PackedByteArray, at: Vector2i, d: int) -> void:
	var to := at + Vector2i(DX[d], DY[d])
	walls[_i(at)] &= ~(1 << d) & 15
	walls[_i(to)] &= ~(1 << ((d + 2) % 4)) & 15


func _set_edge(bits: PackedByteArray, at: Vector2i, d: int) -> void:
	var to := at + Vector2i(DX[d], DY[d])
	bits[_i(at)] |= 1 << d
	bits[_i(to)] |= 1 << ((d + 2) % 4)


func _clear_edge(bits: PackedByteArray, at: Vector2i, d: int) -> void:
	var to := at + Vector2i(DX[d], DY[d])
	bits[_i(at)] &= ~(1 << d) & 15
	bits[_i(to)] &= ~(1 << ((d + 2) % 4)) & 15


func _open_secret(n: int, at: Vector2i, d: int) -> void:
	var f: Dictionary = _floors[n]
	if not _inside(at + Vector2i(DX[d], DY[d])):
		return
	_clear_edge(f["secret"], at, d)
	_open(f["walls"], at, d)
	_set_edge(f["doors"], at, d)


# The square farthest from `from` on foot (hidden doors don't count).
func _farthest(walls: PackedByteArray, from: Vector2i) -> Vector2i:
	var dist := PackedInt32Array()
	dist.resize(W * H)
	dist.fill(-1)
	dist[_i(from)] = 0
	var queue: Array[Vector2i] = [from]
	var head := 0
	var best := from
	while head < queue.size():
		var at: Vector2i = queue[head]
		head += 1
		if dist[_i(at)] > dist[_i(best)]:
			best = at
		for d in 4:
			if walls[_i(at)] & (1 << d):
				continue
			var to := at + Vector2i(DX[d], DY[d])
			if _inside(to) and dist[_i(to)] == -1:
				dist[_i(to)] = dist[_i(at)] + 1
				queue.append(to)
	return best


func _mark(n: int, at: Vector2i) -> void:
	if not _explored.has(n):
		var b := PackedByteArray()
		b.resize(W * H)
		_explored[n] = b
	_explored[n][_i(at)] = 1


func _explored_count(n: int) -> int:
	var count := 0
	for v in _explored.get(n, PackedByteArray()):
		count += v
	return count


func _known(n: int, at: Vector2i, everything: bool) -> bool:
	return everything or (_explored.has(n) and _explored[n][_i(at)] == 1)


# Rows of text: each square is 2 x 2 characters in a (2W + 1) x (2H + 1) grid.
func _floor_text(n: int, everything: bool) -> Array:
	var f := _floor(n)
	var grid := []
	for gy in 2 * H + 1:
		var row := []
		row.resize(2 * W + 1)
		row.fill(" ")
		grid.append(row)
	for y in H:
		for x in W:
			var at := Vector2i(x, y)
			if not _known(n, at, everything) and not (n == floor_number and at == cell):
				continue
			var gx := 2 * x + 1
			var gy := 2 * y + 1
			var c := "."
			if at == f["up"]:
				c = "<"
			elif at == f["down"]:
				c = ">"
			if n == floor_number and at == cell:
				c = "@"
			grid[gy][gx] = c
			for d in 4:
				var ex: int = gx + DX[d]
				var ey: int = gy + DY[d]
				if f["walls"][_i(at)] & (1 << d):
					grid[ey][ex] = "#"
				elif f["doors"][_i(at)] & (1 << d):
					grid[ey][ex] = "|" if d % 2 == 1 else "-"
				elif grid[ey][ex] == " ":
					grid[ey][ex] = "."
			for corner in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
				if grid[gy + corner.y][gx + corner.x] == " ":
					grid[gy + corner.y][gx + corner.x] = "+"
	var rows := []
	for row in grid:
		rows.append("".join(row))
	return rows


# --- The screen: the view and the map -----------------------------------------------

func _make_view() -> void:
	if _view != null:
		_view.render_target_update_mode = SubViewport.UPDATE_ONCE
		return
	_view = SubViewport.new()
	_view.name = "GloamdeepView"
	_view.own_world_3d = true
	_view.size = VIEW_PX[settings["pixel"]]
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_view)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.018, 0.015)
	var we := WorldEnvironment.new()
	we.environment = env
	_view.add_child(we)
	_camera = Camera3D.new()
	_camera.fov = 72.0
	_camera.near = 0.05
	_camera.far = 30.0
	_view.add_child(_camera)
	_camera.current = true
	_maze = MeshInstance3D.new()
	_view.add_child(_maze)
	_make_materials()
	_screen_mat = StandardMaterial3D.new()
	_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_set_screen_filter()
	var quad := QuadMesh.new()
	quad.size = SCREEN_SIZE
	_screen = MeshInstance3D.new()
	_screen.name = "GloamdeepScreen"
	_screen.mesh = quad
	_screen.material_override = _screen_mat
	_screen.top_level = true
	add_child(_screen)
	var box := BoxMesh.new()
	box.size = Vector3(SCREEN_SIZE.x + 0.07, SCREEN_SIZE.y + 0.07, 0.04)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.16, 0.1, 0.06)
	_cabinet = MeshInstance3D.new()
	_cabinet.name = "GloamdeepCabinet"
	_cabinet.mesh = box
	_cabinet.material_override = wood
	_cabinet.top_level = true
	add_child(_cabinet)
	_map_tex = ImageTexture.create_from_image(Image.create(MAP_PX.x, MAP_PX.y, false, Image.FORMAT_RGB8))


func _free_view() -> void:
	for n in [_view, _screen, _cabinet]:
		if n != null and is_instance_valid(n):
			n.queue_free()
	_view = null
	_screen = null
	_cabinet = null
	_camera = null
	_maze = null
	_maze_floor = 0


func _set_screen_filter() -> void:
	if _screen_mat:
		_screen_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if settings["pixel"] else BaseMaterial3D.TEXTURE_FILTER_LINEAR


# The screen above the window, in front of you, facing you.
func _place_screen() -> void:
	if _screen == null:
		return
	var head: Transform3D = (ctx["camera"] as Node3D).global_transform
	var forward := -head.basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	var at: Vector3 = head.origin + forward * 1.15 + Vector3(0, 0.12, 0)
	var t := Transform3D(Basis.looking_at(head.origin - at, Vector3.UP, true), at)
	_screen.global_transform = t
	_cabinet.global_transform = t.translated_local(Vector3(0, 0, -0.025))
	_screen.visible = true
	_cabinet.visible = true


# Everything the party sees changed: the screen, then the window.
func _redraw() -> void:
	if playing and _view != null:
		if map_shown:
			_draw_map()
			_screen_mat.albedo_texture = _map_tex
		else:
			if _maze_floor != floor_number:
				_maze.mesh = _floor_mesh(floor_number)
				_maze_floor = floor_number
			_camera.transform = Transform3D(Basis(Vector3.UP, -facing * PI / 2.0),
				Vector3((cell.x + 0.5) * CELL, EYE, (cell.y + 0.5) * CELL))
			_view.render_target_update_mode = SubViewport.UPDATE_ONCE
			_screen_mat.albedo_texture = _view.get_texture()
	_refresh()


func _floor_mesh(n: int) -> ArrayMesh:
	var f := _floor(n)
	var tools := {}
	for key in ["wall", "door", "floor", "ceiling", "up", "down"]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		tools[key] = st
	for y in H:
		for x in W:
			var at := Vector2i(x, y)
			var i := _i(at)
			var x0 := x * CELL
			var z0 := y * CELL
			var tile := "floor"
			if at == f["up"]:
				tile = "up"
			elif at == f["down"]:
				tile = "down"
			_quad(tools[tile], Vector3(x0, 0, z0), Vector3(x0 + CELL, 0, z0), Vector3(x0 + CELL, 0, z0 + CELL), Vector3(x0, 0, z0 + CELL))
			_quad(tools["ceiling"], Vector3(x0, WALL_H, z0 + CELL), Vector3(x0 + CELL, WALL_H, z0 + CELL), Vector3(x0 + CELL, WALL_H, z0), Vector3(x0, WALL_H, z0))
			# Each edge once: north and west of every square, and the far sides.
			var edges := [NORTH, WEST]
			if x == W - 1:
				edges.append(EAST)
			if y == H - 1:
				edges.append(SOUTH)
			for d in edges:
				var kind := ""
				if f["walls"][i] & (1 << d):
					kind = "wall"
				elif f["doors"][i] & (1 << d):
					kind = "door"
				if kind.is_empty():
					continue
				var a: Vector3
				var b: Vector3
				match d:
					NORTH:
						a = Vector3(x0, 0, z0)
						b = Vector3(x0 + CELL, 0, z0)
					SOUTH:
						a = Vector3(x0 + CELL, 0, z0 + CELL)
						b = Vector3(x0, 0, z0 + CELL)
					EAST:
						a = Vector3(x0 + CELL, 0, z0)
						b = Vector3(x0 + CELL, 0, z0 + CELL)
					_:
						a = Vector3(x0, 0, z0 + CELL)
						b = Vector3(x0, 0, z0)
				var up := Vector3(0, WALL_H, 0)
				_quad(tools[kind], a + up, b + up, b, a)
	var mesh := ArrayMesh.new()
	for key in tools:
		var st: SurfaceTool = tools[key]
		var arrays := st.commit_to_arrays()
		if arrays[Mesh.ARRAY_VERTEX] == null or (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _mats[key])
	return mesh


# A quad from its four corners, clockwise seen from the front (top left first).
func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for v in [[a, Vector2(0, 0)], [b, Vector2(1, 0)], [c, Vector2(1, 1)], [a, Vector2(0, 0)], [c, Vector2(1, 1)], [d, Vector2(0, 1)]]:
		st.set_uv(v[1])
		st.add_vertex(v[0])


# Textures drawn in code: stone blocks, a plank door, flagstones, a dark
# ceiling, stairs going down and up.
func _make_materials() -> void:
	if not _mats.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_mats["wall"] = _material(_stone_texture(rng, Color(0.42, 0.38, 0.33), 8, 2))
	_mats["floor"] = _material(_stone_texture(rng, Color(0.3, 0.28, 0.25), 16, 2))
	_mats["ceiling"] = _material(_stone_texture(rng, Color(0.16, 0.15, 0.14), 16, 1))
	_mats["door"] = _material(_door_texture(rng))
	_mats["down"] = _material(_stairs_texture(true))
	_mats["up"] = _material(_stairs_texture(false))


func _material(img: Image) -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = LANTERN_SHADER
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("tex", ImageTexture.create_from_image(img))
	return m


func _stone_texture(rng: RandomNumberGenerator, base: Color, block_h: int, rows_offset: int) -> Image:
	var img := Image.create(TEX, TEX, false, Image.FORMAT_RGB8)
	var mortar := base.darkened(0.55)
	img.fill(mortar)
	var bw := 16
	for row in TEX / block_h:
		var shift := (row % rows_offset) * (bw / 2)
		for col in range(-1, TEX / bw + 1):
			var x0 := col * bw + shift
			var shade := base.darkened(rng.randf_range(-0.12, 0.18))
			for y in range(row * block_h + 1, (row + 1) * block_h):
				for x in range(x0 + 1, x0 + bw):
					if x >= 0 and x < TEX and y < TEX:
						img.set_pixel(x, y, shade.darkened(rng.randf_range(0.0, 0.08)))
	return img


func _door_texture(rng: RandomNumberGenerator) -> Image:
	var img := Image.create(TEX, TEX, false, Image.FORMAT_RGB8)
	var frame := Color(0.18, 0.16, 0.14)
	img.fill(frame)
	for x in range(4, TEX - 4):
		var plank := Color(0.45, 0.28, 0.14).darkened(0.12 * ((x - 4) / 6 % 2))
		for y in range(3, TEX):
			var c := plank.darkened(rng.randf_range(0.0, 0.1))
			if (x - 4) % 6 == 0:
				c = plank.darkened(0.5)
			img.set_pixel(x, y, c)
	for x in range(4, TEX - 4):  # iron bands
		for y in [8, 9, 24, 25]:
			img.set_pixel(x, y, Color(0.22, 0.22, 0.24))
	for p in [Vector2i(22, 16), Vector2i(23, 16), Vector2i(22, 17), Vector2i(23, 17)]:  # the ring
		img.set_pixelv(p, Color(0.7, 0.62, 0.3))
	return img


func _stairs_texture(down: bool) -> Image:
	var img := Image.create(TEX, TEX, false, Image.FORMAT_RGB8)
	img.fill(Color(0.3, 0.28, 0.25))
	for s in 4:
		var c := Color(0.5, 0.46, 0.4).darkened(0.22 * s) if down else Color(0.32, 0.3, 0.27).lightened(0.15 * s)
		img.fill_rect(Rect2i(4, 4 + s * 6, TEX - 8, 6), c)
		img.fill_rect(Rect2i(4, 4 + s * 6, TEX - 8, 1), c.darkened(0.4))
	return img


# The map on graph paper: every square faintly, walked ones filled, walls and
# doors drawn, stairs marked, the party an arrow.
func _draw_map() -> void:
	var img := Image.create(MAP_PX.x, MAP_PX.y, false, Image.FORMAT_RGB8)
	var paper := Color(0.86, 0.81, 0.68)
	var grid := Color(0.74, 0.78, 0.8)
	var ink := Color(0.16, 0.13, 0.1)
	var walked := Color(0.95, 0.92, 0.82)
	var door := Color(0.6, 0.35, 0.12)
	img.fill(paper)
	var ox := (MAP_PX.x - W * MAP_CELL) / 2
	var oy := (MAP_PX.y - H * MAP_CELL) / 2
	for k in W + 1:
		img.fill_rect(Rect2i(ox + k * MAP_CELL, oy, 1, H * MAP_CELL), grid)
	for k in H + 1:
		img.fill_rect(Rect2i(ox, oy + k * MAP_CELL, W * MAP_CELL + 1, 1), grid)
	var f := _floor(floor_number)
	var everything: bool = settings["map"] == "full"
	for y in H:
		for x in W:
			var at := Vector2i(x, y)
			if not _known(floor_number, at, everything):
				continue
			var px := ox + x * MAP_CELL
			var py := oy + y * MAP_CELL
			if _known(floor_number, at, false):
				img.fill_rect(Rect2i(px + 1, py + 1, MAP_CELL - 1, MAP_CELL - 1), walked)
			if at == f["up"] or at == f["down"]:
				for s in 3:
					img.fill_rect(Rect2i(px + 3, py + 3 + s * 2, MAP_CELL - 5, 1), ink if at == f["down"] else door)
			for d in 4:
				var bit := 1 << d
				var col := Color()
				if f["walls"][_i(at)] & bit:
					col = ink
				elif f["doors"][_i(at)] & bit:
					col = door
				else:
					continue
				match d:
					NORTH:
						img.fill_rect(Rect2i(px, py, MAP_CELL + 1, 2), col)
					SOUTH:
						img.fill_rect(Rect2i(px, py + MAP_CELL - 1, MAP_CELL + 1, 2), col)
					WEST:
						img.fill_rect(Rect2i(px, py, 2, MAP_CELL + 1), col)
					EAST:
						img.fill_rect(Rect2i(px + MAP_CELL - 1, py, 2, MAP_CELL + 1), col)
	# The party: a red arrow pointing the way it faces.
	var cx := ox + cell.x * MAP_CELL + MAP_CELL / 2
	var cy := oy + cell.y * MAP_CELL + MAP_CELL / 2
	var red := Color(0.8, 0.12, 0.08)
	for k in 4:
		var along := Vector2i(DX[facing], DY[facing])
		var side := Vector2i(-along.y, along.x)
		var tip := Vector2i(cx, cy) + along * (2 - k)
		for s in range(-k, k + 1):
			var p := tip + side * s
			if p.x >= 0 and p.y >= 0 and p.x < MAP_PX.x and p.y < MAP_PX.y:
				img.set_pixelv(p, red)
	_map_tex.update(img)


# --- Sounds (made in code, played through audio.gd) ---------------------------------

func _sound(kind: String) -> void:
	last_sound = kind
	if not settings["sounds"]:
		return
	if not _sounds.has(kind):
		_sounds[kind] = _make_sound(kind)
	var pitch := randf_range(0.92, 1.08)
	if _audio and is_instance_valid(_audio):
		_audio.call("play_2d", _sounds[kind], "effects", 0.7, pitch)


func _make_sound(kind: String) -> AudioStreamWAV:
	var rate := 22050
	var length: float = {"step": 0.16, "bump": 0.22, "turn": 0.09, "door": 0.55, "stairs": 0.9, "search": 0.35, "found": 0.5}.get(kind, 0.2)
	var n := int(rate * length)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	var low := 0.0
	for i in n:
		var t := float(i) / rate
		var k := float(i) / n
		var v := 0.0
		match kind:
			"step", "stairs":
				var tt := fmod(t, 0.22) if kind == "stairs" else t
				low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.08)
				v = (low * 2.5 + sin(TAU * 70.0 * tt) * 0.6) * exp(-tt * 28.0)
			"bump":
				v = sin(TAU * (55.0 - 20.0 * k) * t) * exp(-t * 18.0)
			"turn":
				low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.3)
				v = low * 0.5 * sin(PI * k)
			"door":
				v = sin(TAU * (180.0 + 90.0 * sin(TAU * 3.0 * t)) * t) * 0.5 * (0.5 + 0.5 * sin(TAU * 23.0 * t)) * sin(PI * k)
			"search":
				low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.5)
				v = low * 0.35 * (0.5 + 0.5 * sin(TAU * 9.0 * t)) * sin(PI * k)
			"found":
				v = (sin(TAU * 523.0 * t) + sin(TAU * (784.0 if k > 0.4 else 659.0) * t)) * 0.3 * exp(-fmod(t, 0.25) * 8.0)
		var s := int(clampf(v, -1.0, 1.0) * 30000.0)
		data.encode_s16(i * 2, s)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav


# --- Saving ---------------------------------------------------------------------

func _load_settings() -> void:
	var got = _lib.read_json(SETTINGS_PATH) if _lib else null
	if got is Dictionary:
		for key in DEFAULTS:
			if got.has(key) and typeof(got[key]) == typeof(DEFAULTS[key]):
				settings[key] = got[key]
		if not settings["map"] in MAP_LEVELS:
			settings["map"] = DEFAULTS["map"]


func _save_settings() -> void:
	if _lib:
		_lib.write_json(SETTINGS_PATH, settings)


func _load_game() -> void:
	var got = _lib.read_json(SAVE_PATH) if _lib else null
	if not (got is Dictionary) or int(got.get("version", 0)) != SAVE_VERSION:
		_new_dungeon(randi() % 1000000)
		return
	world_seed = int(got.get("seed", 0))
	_floors.clear()
	_explored.clear()
	_found.clear()
	for key in got.get("found", {}):
		_found[int(key)] = got["found"][key]
	for key in got.get("explored", {}):
		var b := Marshalls.base64_to_raw(String(got["explored"][key]))
		if b.size() == W * H:
			_explored[int(key)] = b
	floor_number = clampi(int(got.get("floor", 1)), 1, FLOORS)
	var at = got.get("cell", [])
	cell = Vector2i(int(at[0]), int(at[1])) if at is Array and at.size() == 2 else _floor(floor_number)["up"]
	if not _inside(cell):
		cell = _floor(floor_number)["up"]
	facing = clampi(int(got.get("facing", 0)), 0, 3)
	steps = int(got.get("steps", 0))
	party = got.get("party", START_PARTY.duplicate(true)) if got.get("party") is Array else START_PARTY.duplicate(true)
	messages = got.get("messages", []) if got.get("messages") is Array else []
	_mark(floor_number, cell)


func _save_game() -> void:
	if _lib == null:
		return
	var explored := {}
	for key in _explored:
		explored[str(key)] = Marshalls.raw_to_base64(_explored[key])
	var found := {}
	for key in _found:
		found[str(key)] = _found[key]
	_lib.write_json(SAVE_PATH, {"version": SAVE_VERSION, "seed": world_seed, "floor": floor_number, "cell": [cell.x, cell.y],
		"facing": facing, "steps": steps, "party": party, "messages": messages, "explored": explored, "found": found})
