extends SlopitectModule

# Slopitect live module: pause.
# The left home button (the "left_menu" action; this module takes it before
# the windows do) opens Home, vrui's launcher, on its World section. It
# doesn't stop the world. World's tiles come from here (menu_info()):
# - Save world keeps the whole world as a checkpoint (save.gd).
# - Load lists the newest checkpoints to go back to, and Worlds lists the
#   saved worlds (projects.gd) to open.
# Settings and Files & modules have their own tiles there (settings.gd,
# worlds.gd), and every other window is a tile in Home's other sections.
# The hand menu sits above the left controller (the left thumbstick
# pressed in, "left_stick", shows and hides it): Home, Undo / Redo
# (tools.gd's one list for every change), and a button for each module with
# hand_info() (see _hand_items): the quick bar. Each button that opens a
# window closes it again. Under them, "Open now" lists each module whose
# window is open (by its Home tile): its name brings the window to where
# you're looking, x closes it.
# The menus are vrui panels ("pause_load", "pause_worlds", "hand_menu"),
# kept by the window module like every panel; this fills them again each
# time they open. A part whose module isn't loaded says so.
# The hand menu is built again (once, the next frame) when lib says a module
# came, went or changed its hand_info() (lib.touch), or the window module
# says the hand menu changed; nothing runs per frame. It needs lib for that;
# without it the menus still work.

const HOME := "home"  # vrui's launcher
const HOME_SECTION := "World"
const LOAD_PANEL := "pause_load"
const WORLDS_PANEL := "pause_worlds"
const HAND_PANEL := "hand_menu"
const HAND_COLUMNS := 3  # the hand menu's buttons, three to a row
const WRIST_PANEL := "wrist"  # an old small hand panel: hidden, one hand menu
const MENUS := [LOAD_PANEL, WORLDS_PANEL]
const PAGES := {"main": HOME, "load": LOAD_PANEL, "worlds": WORLDS_PANEL}
const OLD_PANELS := ["pause", "pause_settings"]  # Home took the pause menu over, settings.gd its Settings page
const HAND_BUTTON := [0.16, 0.07]
const OPEN_ROW := 0.06  # the height of a row in the hand menu's "Open now" list
const CLOSE_WIDTH := 0.07
const MAX_OPEN := 6
const WIDTH := 0.7
const BUTTON := [0.7, 0.06]
const MAX_WORLDS := 6
const MAX_CHECKPOINTS := 6


var _lib: SlopitectModule
var _hand_signature := ""  # what the hand menu was last built from
var _hand_soon := false  # a rebuild is waiting for the next frame


func setup() -> String:
	set_process(false)
	register("pause_do", _do, "the pause menu: act = toggle, show (optional page: main, load, worlds), hide, hand_menu (show or hide it), toggle_panel (panel), refresh, save (optional label), open_world (name), restore (checkpoint)")
	register("pause_status", _status, "the world you're in and what the pause menu can reach, one line")
	return ""


func lib_ready(lib) -> void:
	_lib = lib
	if lib == null:
		return
	for signal_name in ["module_loaded", "module_unloaded", "info_changed"]:
		lib.follow(self, "lib", signal_name, _module_news)
	lib.follow(self, "vrui", "panel_changed", _panel_changed)
	lib.follow(self, "vrui", "panel_shown", _panel_shown)
	lib.follow(self, "vrui", "apps_changed", _check_hand)
	_check_hand()


func _exit_tree() -> void:
	if ctx["modules"].module(name) != null:
		return  # the app is closing, not unloading this: the menus stay for next time
	for id_panel in MENUS + [HAND_PANEL]:
		ctx["server"].run({"cmd": "ui_remove", "id_panel": id_panel})
	ctx["server"].run({"cmd": "ui_show", "id_panel": WRIST_PANEL, "visible": true})


func _module_news(_module_name: String) -> void:
	_check_hand()


func _panel_changed(id_panel: String) -> void:
	if id_panel == HAND_PANEL or id_panel == WRIST_PANEL:
		_check_hand()


func _panel_shown(id_panel: String, on: bool) -> void:
	if (id_panel == WRIST_PANEL and on) or id_panel != HAND_PANEL:
		_check_hand()  # the wrist panel hidden again (one hand menu), or the Open now list changed


# Many events in one frame (every module loading at the start) build it once.
func _check_hand() -> void:
	if not _hand_soon:
		_hand_soon = true
		_check_hand_now.call_deferred()


# The hand menu is built on whichever window module is there, again when
# it's reloaded or the panel is gone, and when a module with a button on it
# (tools.gd's Undo / Redo, settings.gd, any hand_info()) comes or goes.
func _check_hand_now() -> void:
	_hand_soon = false
	if not is_inside_tree():
		return
	var ui := _ui()
	if ui == null:
		return
	var tiles: Array = _run({"cmd": "ui_apps"}).get("apps", []).map(func(t): return t["id"])
	var signature := JSON.stringify([ui.get_instance_id(), _has("tools"), _hand_items(), tiles, _wrist_buttons(), _hand_statuses().map(func(st): return st["id"]), _open_tiles()])
	if signature != _hand_signature or not _run({"cmd": "ui_get", "id_panel": HAND_PANEL}).get("ok", false):
		_hand_signature = signature
		_build_hand()
	elif _shown(WRIST_PANEL):
		_run({"cmd": "ui_show", "id_panel": WRIST_PANEL, "visible": false})  # one hand menu


# The left home button opens and closes Home on its World section. This
# module asks before the windows (0).
func action_order() -> int:
	return -10


func on_action(action: String, down: bool) -> bool:
	if not action in ["left_menu", "left_stick"] or _ui() == null:
		return false
	if down:
		_do({"act": "toggle"} if action == "left_menu" else {"act": "hand_menu"})
	return true


# Home's World section: saving and going back.
func menu_info() -> Array:
	return [
		{"id": "pause_save", "label": "Save world", "order": 1, "group": "world", "action": {"cmd": "pause_do", "act": "save"}},
		{"id": "pause_load", "label": "Load", "order": 2, "group": "world", "action": {"cmd": "pause_do", "act": "show", "page": "load"}},
		{"id": "pause_worlds", "label": "Worlds", "order": 3, "group": "world", "action": {"cmd": "pause_do", "act": "show", "page": "worlds"}},
	]


func _run(request: Dictionary) -> Dictionary:
	return ctx["server"].run(request)


# A module by name: lib's cached lookup, or the loader's without lib.
func _module(module_name: String) -> SlopitectModule:
	return _lib.module(module_name) if _lib else ctx["modules"].module(module_name)


func _has(module_name: String) -> bool:
	return _module(module_name) != null


func _ui() -> SlopitectModule:
	return _module("vrui")


# --- Commands ------------------------------------------------------------------------

func _do(request: Dictionary) -> Dictionary:
	match request.get("act"):
		"toggle":
			if MENUS.any(_shown) or _shown(HOME):
				return _hide_all()
			return _open("main")
		"show":
			var page = request.get("page", "main")
			if not page in PAGES:
				return {"ok": false, "error": "\"page\" must be one of %s" % [PAGES.keys()]}
			return _open(page)
		"hand_menu":
			return _run({"cmd": "ui_show", "id_panel": HAND_PANEL, "visible": not _shown(HAND_PANEL)})
		"toggle_panel":
			var id_panel = request.get("panel")
			if typeof(id_panel) != TYPE_STRING or not _run({"cmd": "ui_get", "id_panel": id_panel}).get("ok", false):
				return {"ok": false, "error": "\"panel\" must be a window's id_panel (ui_list shows them)"}
			return _run({"cmd": "ui_show", "id_panel": id_panel, "visible": not _shown(id_panel)})
		"hide":
			return _hide_all()
		"refresh":
			var problem := _build_all()
			return {"ok": true} if problem.is_empty() else {"ok": false, "error": problem}
		"save":
			if not _has("save"):
				return {"ok": false, "error": "saving needs save.gd"}
			var label = request.get("label", "")
			if typeof(label) != TYPE_STRING or label.strip_edges().is_empty():
				label = "from the pause menu"
			var reply := _run({"cmd": "save_checkpoint", "label": label})
			_build_all()
			return reply
		"open_world":
			var reply := _run({"cmd": "projects_open", "name": request.get("name")})
			if reply.get("ok", false):
				_hide_all()
			return reply
		"restore":
			var reply := _run({"cmd": "save_restore", "checkpoint": request.get("checkpoint")})
			if reply.get("ok", false):
				_hide_all()
			return reply
	return {"ok": false, "error": "\"act\" must be toggle, show, hide, hand_menu, toggle_panel, refresh, save, open_world or restore"}


func _status(_request: Dictionary) -> Dictionary:
	var world := str(_run({"cmd": "projects_current"}).get("name", "")) if _has("projects") else ""
	var line := "World: %s" % (world if not world.is_empty() else "(projects.gd isn't loaded)")
	if _has("save"):
		var saved := _run({"cmd": "save_checkpoints"}).get("checkpoints", []) as Array
		line += "   Checkpoints: %d" % saved.size()
	return {"ok": true, "world": world, "line": line}


# Shows Home on World ("main") or one of the menus in front of you, and
# hides the others.
func _open(page: String) -> Dictionary:
	var problem := _build_all()
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	for id_panel in MENUS + [HOME]:
		if id_panel != PAGES[page]:
			_run({"cmd": "ui_show", "id_panel": id_panel, "visible": false})
	if page == "main":
		if not _run({"cmd": "ui_get", "id_panel": HOME}).get("ok", false):
			return {"ok": false, "error": "there's no Home window (vrui.gd adds it)"}
		_run({"cmd": "ui_page", "id_panel": HOME, "page": HOME_SECTION})  # fails only if World has nothing on it
	return _run({"cmd": "ui_show", "id_panel": PAGES[page], "visible": true})


func _hide_all() -> Dictionary:
	for id_panel in MENUS + [HOME]:
		if _shown(id_panel):
			_run({"cmd": "ui_show", "id_panel": id_panel, "visible": false})
	return {"ok": true}


func _shown(id_panel: String) -> bool:
	for panel in _run({"cmd": "ui_list"}).get("panels", []):
		if panel.get("id_panel") == id_panel:
			return panel.get("visible", false)
	return false


# --- The menus -----------------------------------------------------------------------

# Fills all three panels again (they're added the first time). Returns ""
# or what went wrong.
func _build_all() -> String:
	if _ui() == null:
		return "the pause menu needs the ui module"
	for old in OLD_PANELS:
		if _run({"cmd": "ui_get", "id_panel": old}).get("ok", false):
			_run({"cmd": "ui_remove", "id_panel": old})
	for built in [[LOAD_PANEL, "Load", _load_elements()], [WORLDS_PANEL, "Worlds", _worlds_elements()]]:
		var problem := _put(built[0], built[1], built[2])
		if not problem.is_empty():
			return problem
	return ""


func _put(id_panel: String, title: String, elements: Array) -> String:
	var reply: Dictionary
	if _run({"cmd": "ui_get", "id_panel": id_panel}).get("ok", false):
		# Only the elements: where you put it stays.
		reply = _run({"cmd": "ui_update", "id_panel": id_panel, "elements": elements})
	else:
		reply = _run({"cmd": "ui_add", "id_panel": id_panel, "title": title, "place": "front", "distance": 0.55, "height": -0.2,
			"chrome": true, "layout": "column", "visible": false, "elements": elements})
	return "" if reply.get("ok", false) else "%s: %s" % [id_panel, reply.get("error", "?")]


func _text(id: String, text: String, color := "text", font_size := 30, width := WIDTH) -> Dictionary:
	return {"type": "text", "id": id, "text": text.left(400), "width": width, "color": color, "font_size": font_size}


func _button(id: String, label: String, action: Dictionary, color := "button", size := BUTTON) -> Dictionary:
	return {"type": "button", "id": id, "label": label.left(40), "size": size, "action": action, "color": color}


func _worlds_elements() -> Array:
	var out := []
	if not _has("projects"):
		return [_text("worlds_missing", "Load projects.gd to switch worlds.", "muted", 26)]
	var projects: Array = _run({"cmd": "projects_list"}).get("projects", [])
	for i in mini(projects.size(), MAX_WORLDS):
		var project: Dictionary = projects[i]
		if project.get("current", false):
			out.append(_text("w%d" % i, "> %s (you're here)" % project["name"], "accent", 28))
		else:
			out.append(_button("w%d" % i, project["name"], {"cmd": "pause_do", "act": "open_world", "name": project["name"]}))
	if projects.size() > MAX_WORLDS:
		out.append(_text("worlds_more", "and %d more in Files & modules" % (projects.size() - MAX_WORLDS), "muted", 26))
	return out


# The hand menu, the quick bar: a few big buttons above the left
# controller, at the hand window's half scale: Home, Undo / Redo, then a
# button for each loaded module with hand_info() (the Tools menu, the
# Library, the terminal...). hand_info() returns {"id", "label",
# "order" (optional, lower first), and "panel": an id_panel it shows and
# hides, or "action": a command}, or a list of those for several buttons.
# Only the elements change after the menu is first added, so a hand menu
# you carried off stays where you put it.
func _hand_items() -> Array:
	var items := []
	for child in ctx["modules"].get_children():
		if child == self or not child.has_method("hand_info"):
			continue
		var infos = child.call("hand_info")
		for info in (infos if typeof(infos) == TYPE_ARRAY else [infos]):
			if typeof(info) != TYPE_DICTIONARY or typeof(info.get("id")) != TYPE_STRING or typeof(info.get("label")) != TYPE_STRING \
					or not (typeof(info.get("panel")) == TYPE_STRING or typeof(info.get("action")) == TYPE_DICTIONARY):
				push_error("Slopitect pause: %s's hand_info() needs id, label, and panel or action" % child.name)
				continue
			items.append(info)
	items.sort_custom(func(a, b): return [a.get("order", 100), a["id"]] < [b.get("order", 100), b["id"]])
	return items


# Status lines under the hand menu's buttons, from each loaded module with
# hand_status() -> {"id", "text", "color" (a theme colour name)}. The
# module keeps its line ("st_" + id) up to date itself (ui_element_update);
# only which modules have one makes the menu rebuild.
func _hand_statuses() -> Array:
	var out := []
	for child in ctx["modules"].get_children():
		if child == self or not child.has_method("hand_status"):
			continue
		var status = child.call("hand_status")
		if typeof(status) != TYPE_DICTIONARY or typeof(status.get("id")) != TYPE_STRING or typeof(status.get("text")) != TYPE_STRING:
			push_error("Slopitect pause: %s's hand_status() needs id and text" % child.name)
			continue
		out.append(status)
	out.sort_custom(func(a, b): return a["id"] < b["id"])
	return out


func _build_hand() -> void:
	var buttons := [_button("home", "Home", {"cmd": "pause_do", "act": "toggle"}, "accent", HAND_BUTTON)]
	if _has("tools"):
		buttons.append(_button("undo", "Undo", {"cmd": "tools_undo"}, "button", HAND_BUTTON))
		buttons.append(_button("redo", "Redo", {"cmd": "tools_redo"}, "button", HAND_BUTTON))
	# A button for a module that has a Home tile goes the same way in and
	# out as the tile (vrui's ui_toggle), so both open and close it alike.
	var tiles: Array = _run({"cmd": "ui_apps"}).get("apps", []).map(func(t): return t["id"])
	for info in _hand_items():
		var action: Dictionary = info["action"] if info.has("action") else {"cmd": "pause_do", "act": "toggle_panel", "panel": info["panel"]}
		if info["id"] in tiles:
			action = {"cmd": "ui_toggle", "id": info["id"]}
		buttons.append(_button("m_" + str(info["id"]).left(30), str(info["label"]), action, "button", HAND_BUTTON))
	for button in _wrist_buttons():
		buttons.append(_button("w_" + str(button["id"]).left(30), str(button.get("label", button["id"])), button["action"], "button", HAND_BUTTON))
	var elements := [{"type": "grid", "id": "buttons", "columns": HAND_COLUMNS, "children": buttons}]
	var open := _open_tiles()
	if not open.is_empty():
		var width: float = HAND_BUTTON[0] * HAND_COLUMNS + 0.01 * (HAND_COLUMNS - 1)
		elements.append(_text("open_title", "Open now", "muted", 24, width))
		for tile in open:
			var id := str(tile["id"]).left(30)
			elements.append({"type": "row", "id": "open_" + id, "children": [
				_button("o_" + id, str(tile["label"]), {"cmd": "ui_open", "id": tile["id"], "here": true}, "accent", [width - CLOSE_WIDTH - 0.01, OPEN_ROW]),
				_button("x_" + id, "x", {"cmd": "ui_close", "id": tile["id"]}, "button", [CLOSE_WIDTH, OPEN_ROW]),
			]})
	for status in _hand_statuses():
		elements.append(_text("st_" + str(status["id"]).left(30), str(status["text"]), str(status.get("color", "muted")), 24))
	var reply: Dictionary
	if _run({"cmd": "ui_get", "id_panel": HAND_PANEL}).get("ok", false):
		reply = _run({"cmd": "ui_update", "id_panel": HAND_PANEL, "elements": elements})
	else:
		reply = _run({"cmd": "ui_add", "id_panel": HAND_PANEL, "title": "Menu", "place": "hand", "hand": "left",
			"chrome": true, "layout": "column", "visible": true, "elements": elements})
	if not reply.get("ok", false):
		push_error("Slopitect pause: the hand menu could not be built: %s" % reply.get("error", "?"))
		return
	if _shown(WRIST_PANEL):
		_run({"cmd": "ui_show", "id_panel": WRIST_PANEL, "visible": false})


# The modules whose window is open now, by their Home tiles: [{id, label}].
func _open_tiles() -> Array:
	var out := []
	for tile in _run({"cmd": "ui_apps"}).get("apps", []):
		if tile.get("open", false) and out.size() < MAX_OPEN:
			out.append({"id": tile["id"], "label": tile["label"]})
	return out


# Buttons you added to the old wrist panel, to go on the hand menu (its
# shapes are on Home's Create section now).
func _wrist_buttons() -> Array:
	var out := []
	var stack: Array = _run({"cmd": "ui_get", "id_panel": WRIST_PANEL}).get("panel", {}).get("elements", []).duplicate()
	while not stack.is_empty():
		var element: Dictionary = stack.pop_front()
		stack.append_array(element.get("children", []))
		if element.get("type") == "button" and typeof(element.get("action")) == TYPE_DICTIONARY and not str(element.get("id")).begins_with("spawn_"):
			out.append(element)
	return out


func _load_elements() -> Array:
	var out := []
	out.append(_text("checkpoints_title", "Go back to a checkpoint", "accent"))
	if not _has("save"):
		out.append(_text("checkpoints_missing", "Load save.gd for checkpoints.", "muted", 26))
		return out
	var checkpoints: Array = _run({"cmd": "save_checkpoints"}).get("checkpoints", [])
	checkpoints.reverse()  # newest first
	if checkpoints.is_empty():
		out.append(_text("checkpoints_none", "No checkpoints yet: Save world makes one.", "muted", 26))
	for i in mini(checkpoints.size(), MAX_CHECKPOINTS):
		var checkpoint: Dictionary = checkpoints[i]
		var when := str(checkpoint.get("saved", "")).replace("T", " ").left(16)
		var label := ("%s %s" % [when, checkpoint.get("label", "")]).strip_edges()
		out.append(_button("c%d" % i, label, {"cmd": "pause_do", "act": "restore", "checkpoint": checkpoint["checkpoint"]}))
	return out
