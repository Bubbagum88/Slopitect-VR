extends SlopitectModule
# Headless checks for Home's search, Recent row and tile dragging, a
# window's own size and opacity (its title bar's "..."), and the hand
# menu's Open now list.
# Run: tests/run.sh lib controls vrui audio save projects tools settings worlds keyboard pause zz_ui_features
var _fails := 0
var _passes := 0


func setup() -> String:
	_go.call_deferred()
	return ""


func _check(what: String, ok: bool, detail = "") -> void:
	print(("PASS " if ok else "FAIL ") + what + ("" if ok else "  " + str(detail)))
	if ok: _passes += 1
	else: _fails += 1


func _r(q: Dictionary) -> Dictionary:
	var r = ctx["server"].run(q)
	if r.get("wait") is SlopitectPending:
		var p: SlopitectPending = r["wait"]
		r = p.result if p.finished else await p.done
	return r


func _frames(n: int) -> void:
	for i in n: await get_tree().process_frame


func _finish() -> void:
	print("RESULT %d passed, %d failed" % [_passes, _fails])
	get_tree().quit()


func _panel(id_panel: String) -> Dictionary:
	return (await _r({"cmd": "ui_get", "id_panel": id_panel})).get("panel", {})


# The tiles drawn on a window, by kind: [ids] in the order they're drawn.
func _tiles(ui, id_panel: String, kind := "app") -> Array:
	var out := []
	for control in ui._views[id_panel]["pointables"]:
		if is_instance_valid(control) and control.get_meta("kind", "") == kind:
			out.append(control.get_meta("value"))
	return out


func _pointable(ui, id_panel: String, kind: String, value := "") -> Control:
	for control in ui._views[id_panel]["pointables"]:
		if is_instance_valid(control) and control.get_meta("kind", "") == kind and (value.is_empty() or control.get_meta("value", "") == value):
			return control
	return null


func _ids(id_panel: String) -> Array:
	var out := []
	var stack: Array = (await _panel(id_panel)).get("elements", []).duplicate()
	while not stack.is_empty():
		var element: Dictionary = stack.pop_front()
		stack.append_array(element.get("children", []))
		out.append(element.get("id"))
	return out


func _go() -> void:
	await _frames(10)
	var ui = ctx["modules"].module("vrui")
	await _r({"cmd": "pause_do", "act": "show", "page": "main"})
	await _frames(2)

	# --- Search ---
	var home := await _panel("home")
	_check("Home has a search box", "search" in (await _ids("home")))
	_check("the search box is drawn above the tiles", ui._views["home"]["controls"].has("search"))
	_check("opening Home doesn't put the typing in the search box", ui.focus() != "home/search", ui.focus())
	var world_tiles := _tiles(ui, "home")
	_check("World's tiles before searching", "settings" in world_tiles and not "tools" in world_tiles, world_tiles)
	_check("typing in the search box", (await _r({"cmd": "ui_type", "id_panel": "home", "id_element": "search", "text": "too"})).get("ok", false))
	var found := _tiles(ui, "home")
	_check("search finds tiles in other sections", found == ["tools"], found)
	await _r({"cmd": "ui_key", "key": "clear"})
	await _r({"cmd": "ui_type", "text": "zzqq"})
	_check("nothing found: no tiles", _tiles(ui, "home").is_empty())
	await _r({"cmd": "ui_key", "key": "clear"})
	_check("an empty search shows the section again", _tiles(ui, "home") == world_tiles, _tiles(ui, "home"))
	await _r({"cmd": "ui_type", "text": "set"})
	await _r({"cmd": "ui_show", "id_panel": "home", "visible": false})
	_check("closing Home empties its search", ui.input_text("home/search").is_empty() and ui.focus() != "home/search")
	await _r({"cmd": "ui_show", "id_panel": "home", "visible": true})
	_check("and it opens on its section", _tiles(ui, "home") == world_tiles, _tiles(ui, "home"))
	# Pointing at the search box with the trigger: it takes the typing, and the keyboard opens.
	await _r({"cmd": "ui_close", "id": "keyboard"})
	ui._pointing = "home"
	ui._hovered = ui._views["home"]["controls"]["search"]
	ui._on_point_pressed()
	_check("picking the search box takes the typing", ui.focus() == "home/search", ui.focus())
	_check("and opens the keyboard", ui.app_open("keyboard"))
	_check("Home stays open beside it", (await _panel("home")).get("visible", false))
	ui._hovered = null
	ui._pointing = ""
	await _r({"cmd": "ui_close", "id": "keyboard"})

	# --- Recent ---
	await _r({"cmd": "ui_close", "id": "tools"})
	_check("ui_open tools", (await _r({"cmd": "ui_open", "id": "tools"})).get("ok", false))
	await _r({"cmd": "ui_open", "id": "settings"})
	home = await _panel("home")
	_check("Recent keeps the last opened first", home.get("recent", []).slice(0, 2) == ["settings", "tools"], home.get("recent"))
	await _r({"cmd": "ui_show", "id_panel": "home", "visible": true})
	_check("the Recent row is drawn on Home", _tiles(ui, "home", "recent").slice(0, 2) == ["settings", "tools"], _tiles(ui, "home", "recent"))
	for i in 6:
		await _r({"cmd": "ui_open", "id": ["tools", "settings", "worlds", "pause_load", "keyboard", "settings"][i]})
	_check("Recent holds at most 4, no repeats", (await _panel("home")).get("recent", []) == ["settings", "keyboard", "pause_load", "worlds"], (await _panel("home")).get("recent"))
	await _r({"cmd": "ui_show", "id_panel": "home", "visible": false})
	await _r({"cmd": "ui_show", "id_panel": "home", "visible": true})
	ui._press = {}
	var recent_tile := _pointable(ui, "home", "recent", "settings")
	ui._activate(recent_tile)
	await _frames(1)
	_check("a Recent tile toggles its window like its own tile", not ui.app_open("settings"))

	# --- Dragging tiles ---
	await _r({"cmd": "ui_show", "id_panel": "home", "visible": true})
	await _r({"cmd": "ui_page", "id_panel": "home", "page": "World"})
	var before := _tiles(ui, "home")
	var moved := await _r({"cmd": "ui_move_tile", "id": "settings", "to": before[0]})
	_check("ui_move_tile", moved.get("ok", false), moved)
	var after := _tiles(ui, "home")
	_check("the tile takes the other's place", after[0] == "settings" and after.size() == before.size(), after)
	_check("the order is kept on Home", (await _panel("home")).get("order", []).slice(0, after.size()) == after)
	# By hand: trigger down on one tile, up on another.
	var first: String = after[0]
	var last: String = after[after.size() - 1]
	ui._pointing = "home"
	ui._hovered = _pointable(ui, "home", "app", first)
	ui._on_point_pressed()
	ui._hovered = _pointable(ui, "home", "app", last)
	ui._release_press()
	after = _tiles(ui, "home")
	_check("dragging a tile onto the last moves it there", after[after.size() - 1] == first and after[0] != first, after)
	_check("dragging doesn't open anything", not ui.app_open(first))
	ui._hovered = null
	ui._pointing = ""
	await _r({"cmd": "ui_page", "id_panel": "home", "page": "Create"})
	_check("other sections keep their order", "tools" in _tiles(ui, "home"))
	_check("a tile can't move to another section", not (await _r({"cmd": "ui_move_tile", "id": "tools", "to": "settings"})).get("ok", true))
	await _r({"cmd": "ui_page", "id_panel": "home", "page": "World"})
	_check("the World order stays after changing sections", _tiles(ui, "home") == after, _tiles(ui, "home"))

	# --- A window's own size and opacity ---
	await _r({"cmd": "ui_open", "id": "tools"})
	var tools_window: String = ui.app_window("tools")
	_check("a window's title bar has its ... button", _pointable(ui, tools_window, "look") != null)
	var quad: Vector2 = ui._views[tools_window]["quad"]
	var sized := await _r({"cmd": "ui_window", "id_panel": tools_window, "size": 150})
	_check("ui_window size", sized.get("ok", false) and sized.get("size") == 150, sized)
	var bigger: Vector2 = ui._views[tools_window]["quad"]
	_check("the window is half as big again", absf(bigger.x / quad.x - 1.5) < 0.01, [quad, bigger])
	_check("its module's scale is left alone", is_equal_approx(float((await _panel(tools_window)).get("scale")), 1.0))
	await _r({"cmd": "ui_window", "id_panel": tools_window, "opacity": 40})
	var alpha: float = (ui._views[tools_window]["frame_style"] as StyleBoxFlat).bg_color.a
	_check("ui_window opacity makes the background see-through", absf(alpha - 0.94 * 0.4) < 0.01, alpha)
	_check("a size out of range is refused", not (await _r({"cmd": "ui_window", "id_panel": tools_window, "size": 500})).get("ok", true))
	_check("an opacity out of range is refused", not (await _r({"cmd": "ui_window", "id_panel": tools_window, "opacity": 5})).get("ok", true))
	ui._activate(_pointable(ui, tools_window, "look"))
	var look := await _panel("window_look")
	_check("... opens the Size and Opacity window", look.get("visible", false))
	var values := {}
	for element in look.get("elements", []):
		values[element["id"]] = element.get("value")
	_check("its sliders show the window's values", values.get("size") == 150.0 and values.get("opacity") == 40.0, values)
	await _r({"cmd": "ui_slide", "id_panel": "window_look", "id_element": "size", "value": 80})
	_check("its Size slider sizes the window", (await _panel(tools_window)).get("zoom") == 80)
	await _r({"cmd": "ui_press", "id_panel": "window_look", "id_element": "reset"})
	var reset := await _panel(tools_window)
	_check("Reset puts both back", reset.get("zoom") == 100 and reset.get("opacity") == 100, reset)
	_check("and its window shows it", (await _panel("window_look")).get("elements", [])[1].get("value") == 100.0)
	await _r({"cmd": "ui_window", "id_panel": tools_window, "size": 120})
	ui.wait_for_save()
	await _frames(2)
	ui.wait_for_save()
	var saved := FileAccess.get_file_as_string("user://ui.json")
	_check("the window's size is saved", "\"zoom\": 120" in saved)
	_check("the Size and Opacity window isn't saved", not "window_look" in saved)
	await _r({"cmd": "ui_window", "id_panel": tools_window, "reset": true})
	await _r({"cmd": "ui_show", "id_panel": "window_look", "visible": false})

	# --- The hand menu's Open now list ---
	for tile in (await _r({"cmd": "ui_apps"})).get("apps", []):
		if tile["open"]:
			await _r({"cmd": "ui_close", "id": tile["id"]})
	await _r({"cmd": "ui_open", "id": "tools"})
	await _r({"cmd": "ui_open", "id": "settings"})
	await _frames(2)
	var hand := await _ids("hand_menu")
	_check("Open now lists open windows", "o_settings" in hand and "x_settings" in hand and "o_tools" in hand, hand)
	_check("closed ones aren't listed", not "o_worlds" in hand, hand)
	_check("its x closes the window", (await _r({"cmd": "ui_press", "id_panel": "hand_menu", "id_element": "x_settings"})).get("ok", false) and not ui.app_open("settings"))
	await _frames(2)
	hand = await _ids("hand_menu")
	_check("and the list follows", not "o_settings" in hand and "o_tools" in hand, hand)
	_check("its name brings an open window here", (await _r({"cmd": "ui_press", "id_panel": "hand_menu", "id_element": "o_tools"})).get("ok", false) and ui.app_open("tools"))
	await _r({"cmd": "ui_close", "id": "tools"})
	await _frames(2)
	_check("nothing open: no Open now", not "open_title" in (await _ids("hand_menu")), await _ids("hand_menu"))

	# --- A Home saved before the search box gets one ---
	var index: int = ui._index_of("home")
	ui.panels[index]["elements"] = ui.panels[index]["elements"].filter(func(e): return e["id"] != "search")
	ui._bring_in_home(ui._checked_defaults())
	_check("an old Home gets its search box", "search" in (await _ids("home")))
	_check("nothing per frame from pause", not ctx["modules"].module("pause").is_processing())
	_finish()
