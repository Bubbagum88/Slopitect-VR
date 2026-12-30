extends SlopitectModule
# Headless checks for vrui.gd's feel (lift, press on release, window motion,
# sounds), Home (sidebar sections from menu_info groups) and previews.
# Run: tests/run.sh controls vrui audio lib zz_vrui_feel
# The look, the haptics and the sound can only be judged in the headset.
var _fails := 0
var _passes := 0
var _ran := 0  # times the test button's command ran


func setup() -> String:
	register("zz_feel_run", func(_q): _ran += 1; return {"ok": true}, "test: counts presses")
	_go.call_deferred()
	return ""


# Two tiles: one in Play, one in a section that doesn't exist (Other).
func menu_info() -> Array:
	return [
		{"id": "zz_game", "label": "Zz game", "order": 70, "group": "play", "action": {"cmd": "ping"}},
		{"id": "zz_odd", "label": "Zz odd", "order": 71, "group": "nowhere", "action": {"cmd": "ping"}},
	]


# A preview: a small box.
func preview(id: String) -> Node3D:
	if id != "box":
		return null
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	return mesh


func _check(what: String, ok: bool, detail = "") -> void:
	print(("PASS " if ok else "FAIL ") + what + ("" if ok else "  " + str(detail)))
	if ok: _passes += 1
	else: _fails += 1


func _r(q: Dictionary) -> Dictionary:
	return ctx["server"].run(q)


func _frames(n: int) -> void:
	for i in n: await get_tree().process_frame


func _go() -> void:
	await _frames(8)
	var ui = ctx["modules"].module("vrui")

	# --- Home ---
	var home: Dictionary = _r({"cmd": "ui_get", "id_panel": "home"}).get("panel", {})
	_check("Home is there", not home.is_empty() and home["sidebar"] and home["apps"] and home["toggle"] == "left_menu", home.keys())
	_check("no old Menu bar or wrist panel by default", not _r({"cmd": "ui_get", "id_panel": "bar"}).get("ok", false) and not _r({"cmd": "ui_get", "id_panel": "wrist"}).get("ok", false))
	var groups := {}
	for app in ui.get("_apps"):
		groups[app["id"]] = app["group"]
	_check("a list from menu_info: both tiles", groups.get("zz_game") == "Play" and groups.get("zz_odd") == "Other", groups)
	_check("chat window's tile is in Agent", groups.get("panel_chat") == "Agent", groups)
	_check("sections are the groups with tiles, in order, plus Create (its shapes)", home["pages"] == ["Create", "Play", "Agent", "Other"], home["pages"])
	_r({"cmd": "ui_show", "id_panel": "home", "visible": true})
	_r({"cmd": "ui_page", "id_panel": "home", "page": "Play"})
	await _frames(2)
	var view: Dictionary = ui.get("_views")["home"]
	var tiles: Array = view["pointables"].filter(func(c): return c.get_meta("kind") == "app").map(func(c): return c.get_meta("value"))
	_check("Play shows only its tiles", tiles == ["zz_game"], tiles)
	var sidebar: Array = view["pointables"].filter(func(c): return c.get_meta("kind") == "tab")
	_check("sidebar tabs are stacked down the side", sidebar.size() == 4 and sidebar[1].get_global_rect().position.y > sidebar[0].get_global_rect().position.y \
		and is_equal_approx(sidebar[1].get_global_rect().position.x, sidebar[0].get_global_rect().position.x))
	var tile: Control = view["pointables"].filter(func(c): return c.get_meta("kind") == "app")[0]
	_check("tiles sit right of the sidebar", tile.get_global_rect().position.x > sidebar[0].get_global_rect().end.x)
	_r({"cmd": "ui_page", "id_panel": "home", "page": "Create"})
	await _frames(1)
	_check("Create has the shapes", ui.get("_views")["home"]["controls"].has("spawn_box"))

	# An old saved Menu bar becomes a plain window with a tile.
	var bar: Dictionary = ui.call("_check_panel", {"id_panel": "bar", "title": "Menu", "apps": true, "toggle": "left_menu", "chrome": true, "elements": []}, true, false)["panel"]
	ui.get("panels").append(bar)
	ui.call("_bring_in_home", [])
	_check("old bar: no longer the launcher, keeps a tile", not bar["apps"] and bar["toggle"] == "" and bar["menu"] == "Old menu")
	_r({"cmd": "ui_remove", "id_panel": "bar"})

	# --- Press on release ---
	_r({"cmd": "ui_add", "id_panel": "zz_feel", "title": "Feel", "chrome": true, "layout": "column", "visible": true, "elements": [
		{"type": "button", "id": "go", "label": "Go", "action": {"cmd": "zz_feel_run"}},
		{"type": "button", "id": "other", "label": "Other", "action": {"cmd": "ping"}},
		{"type": "button", "id": "pic", "label": "Box", "preview": {"module": "zz_vrui_feel", "id": "box"}, "action": {"cmd": "ping"}},
	]})
	await _frames(2)
	var controls: Dictionary = ui.get("_views")["zz_feel"]["controls"]
	var go: Control = controls["go"]
	ui.set_physics_process(false)  # no controller here: the pointer is set by hand
	ui.set("_pointing", "zz_feel")
	ui.set("_hovered", go)
	ui.call("_set_hover", go, true)
	ui.call("_on_point_pressed")
	_check("trigger down: nothing runs yet", _ran == 0 and not ui.get("_press").is_empty())
	await get_tree().create_timer(0.2).timeout
	_check("the button is pushed in and lifted", float(go.get_meta("push")) > 0.9 and float(go.get_meta("lift")) > 0.9, [go.get_meta("push"), go.get_meta("lift")])
	ui.call("_release_press")
	_check("trigger up on it: it runs once", _ran == 1)
	await get_tree().create_timer(0.2).timeout
	_check("and comes back out", float(go.get_meta("push")) < 0.1)
	ui.call("_on_point_pressed")
	ui.set("_hovered", controls["other"])
	ui.call("_release_press")
	_check("slid off before letting go: cancelled", _ran == 1 and ui.get("_press").is_empty())
	ui.set("_hovered", null)
	ui.call("_set_hover", go, false)
	await get_tree().create_timer(0.3).timeout
	_check("settled: nothing left moving", ui.get("_moving").is_empty() and float(go.get_meta("lift")) == 0.0)
	ui.set_physics_process(true)
	_check("ui_press still runs at once", _r({"cmd": "ui_press", "id_panel": "zz_feel", "id_element": "go"}).get("ok", false) and _ran == 2)

	# --- Previews ---
	await get_tree().create_timer(0.3).timeout
	var pic: Control = ui.get("_views")["zz_feel"]["controls"]["pic"]
	_check("preview button knows its key", pic.get_meta("preview", "") == "zz_vrui_feel/box")
	_check("its picture is drawn, or left out headless", ui.preview_ready("zz_vrui_feel", "box") or DisplayServer.get_name() == "headless")
	ui.set_physics_process(false)
	ui.call("_set_hover", pic, true)
	await _frames(10)
	_check("hover lifts the box out", ui.popped() == "zz_vrui_feel/box")
	ui.call("_set_hover", pic, false)
	await get_tree().create_timer(0.35).timeout
	_check("and puts it back", ui.popped() == "" and ui.get("_pop") == null)
	ui.set_physics_process(true)
	var bad := _r({"cmd": "ui_element_add", "id_panel": "zz_feel", "element": {"type": "button", "id": "bad", "label": "x", "preview": {"module": "a/b", "id": "x"}, "action": {"cmd": "ping"}}})
	_check("a bad preview is refused", not bad.get("ok", true), bad)

	# --- Windows grow in and fade out ---
	var holder: Node3D = ui.get("_holders")["zz_feel"]
	_r({"cmd": "ui_show", "id_panel": "zz_feel", "visible": false})
	_check("closing: hidden in the data at once, still fading", not _r({"cmd": "ui_get", "id_panel": "zz_feel"})["panel"]["visible"] and holder.visible)
	await get_tree().create_timer(0.3).timeout
	_check("then gone", not holder.visible)
	_r({"cmd": "ui_show", "id_panel": "zz_feel", "visible": true})
	await _frames(1)
	_check("opening: starts a little smaller", holder.visible and holder.scale.x < 1.0, holder.scale)
	await get_tree().create_timer(0.3).timeout
	_check("and grows to full size", is_equal_approx(holder.scale.x, 1.0), holder.scale)

	# --- Sounds ---
	var names: Array = ui.sound_names()
	_check("sounds made for every touch", ["hover", "down", "click", "toggle", "open", "close", "step"].all(func(n): return n in names), names)
	var click: AudioStreamWAV = ui.get("_sounds")["click"]
	_check("a click is short and not silent", click.data.size() > 100 and click.get_length() < 0.1 and click.data.count(0) < click.data.size())
	var audio = ctx["modules"].module("audio")
	if audio:
		ui.call("_sound", "click")
		_check("played through audio.gd on the UI bus", audio.get("_voices").values().any(func(v): return v["bus"].begins_with("UI")))

	_r({"cmd": "ui_remove", "id_panel": "zz_feel"})
	print("RESULT %d passed, %d failed" % [_passes, _fails])
	get_tree().quit()
