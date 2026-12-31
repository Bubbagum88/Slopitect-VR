extends SlopitectModule
# Every module's way into and out of the UI, with whatever modules are
# loaded: each Home tile opens something and the same tile closes it again,
# each hand-menu button runs, every module's Settings part shows, and no
# menu_info / hand_info / settings_info is refused. Loads nothing itself, so
# run it with as many modules as you like (tests/README.md has the full list).
# Run (all modules):
# tests/run.sh lib controls vrui audio save projects tools inspect shapes physics grab multi doors textures joints prefabs paths landscape jelly hands avatar holster tts vtt chat terminal keyboard textEdit settings pause worlds library net=net_stub assets extractor holdout stackwild soular gloamdeep beatsaber beatsaber_path perf edit memory aimsg agent_settings agent_tuning greet jump fall_respawn player_column tool_front sweet_potato zz_ui_hookups
var _fails := 0
var _passes := 0
var _errors := []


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


func _shown() -> Array:
	var out := []
	for panel in (await _r({"cmd": "ui_list"})).get("panels", []):
		if panel.get("visible", false) and panel.get("place") != "hand":
			out.append(panel["id_panel"])
	out.sort()
	return out


func _close_all() -> void:
	for id_panel in await _shown():
		await _r({"cmd": "ui_show", "id_panel": id_panel, "visible": false})
	await _frames(2)


func _go() -> void:
	await get_tree().create_timer(2.0).timeout
	var ui = ctx["modules"].module("vrui")
	var apps: Array = ui.get("_apps")
	var loaded: Array = ctx["modules"].get_children().map(func(c): return String(c.name))
	print("modules: ", loaded.size(), "  tiles: ", apps.map(func(a): return a["id"]))

	# Every module that declares a tile has one, in a known section.
	for child in ctx["modules"].get_children():
		if child == ui or not child.has_method("menu_info"):
			continue
		var infos = child.menu_info()
		for info in (infos if infos is Array else [infos]):
			var found: Array = apps.filter(func(a): return a["id"] == info.get("id"))
			_check("%s: tile %s is on Home" % [child.name, info.get("id")], found.size() == 1, info)
			if found.size() == 1 and child.name != "zz_ui_hookups":
				_check("%s: tile %s is in a section of its own (not Other)" % [child.name, info.get("id")], found[0]["group"] != "Other", found[0])

	# Every tile: pressing it opens a window (or does its one thing), and
	# pressing it again closes what it opened.
	for app in apps:
		if app["id"] in ["pause_save", "holster"]:
			continue  # a one-shot (save) and the avatar's holster aren't windows
		await _close_all()
		var before := await _shown()
		var reply: Dictionary = await ui.open_app(app["id"])
		await _frames(4)
		var after := await _shown()
		var opened := after.filter(func(p): return not p in before)
		_check("tile %s opens a window" % app["id"], reply.get("ok", false) and not opened.is_empty(), [reply, opened])
		if not reply.get("ok", false) or opened.is_empty():
			continue
		_check("tile %s knows its window" % app["id"], ui.app_window(app["id"]) in opened, [ui.app_window(app["id"]), opened])
		_check("tile %s is lit while it's open" % app["id"], ui.app_open(app["id"]), app)
		reply = await ui.open_app(app["id"], "toggle")
		await _frames(4)
		var left := await _shown()
		_check("tile %s closes it again" % app["id"], reply.get("ok", false) and opened.all(func(p): return not p in left), [reply, left])
	await _close_all()

	# The universal command: list, open, close by tile id.
	var listed := await _r({"cmd": "ui_apps"})
	_check("ui_apps lists every tile", listed.get("ok", false) and listed.get("apps", []).size() == apps.size(), listed)
	if apps.any(func(a): return a["id"] == "settings"):
		var r := await _r({"cmd": "ui_open", "id": "settings"})
		await _frames(3)
		_check("ui_open opens by tile id", r.get("ok", false) and "settings" in await _shown(), r)
		r = await _r({"cmd": "ui_close", "id": "settings"})
		await _frames(3)
		_check("ui_close closes it", r.get("ok", false) and not "settings" in await _shown(), r)
	_check("ui_open with a wrong id says so", not (await _r({"cmd": "ui_open", "id": "nope"})).get("ok", true))

	# Every hand-menu button runs.
	var hand: Dictionary = (await _r({"cmd": "ui_get", "id_panel": "hand_menu"})).get("panel", {})
	var buttons := []
	var stack: Array = hand.get("elements", []).duplicate()
	while not stack.is_empty():
		var element: Dictionary = stack.pop_front()
		stack.append_array(element.get("children", []))
		if element.get("type") == "button" and not element["id"] in ["undo", "redo"]:
			buttons.append(element["id"])
			var id_tile: String = element["id"].trim_prefix("m_")
			if element["id"].begins_with("m_") and apps.any(func(t): return t["id"] == id_tile):
				_check("hand button %s goes in and out the same way as its tile" % id_tile, element.get("action", {}) == {"cmd": "ui_toggle", "id": id_tile}, element.get("action"))
	for id in buttons:
		await _close_all()
		var r := await _r({"cmd": "ui_press", "id_panel": "hand_menu", "id_element": id})
		_check("hand button %s runs" % id, r.get("ok", false), r)
		await _r({"cmd": "ui_press", "id_panel": "hand_menu", "id_element": id})
	await _close_all()

	# Every module's settings show (none refused by the window).
	if ctx["modules"].module("settings"):
		await _r({"cmd": "settings_do", "act": "show"})
		await _frames(3)
		var settings: Dictionary = (await _r({"cmd": "ui_get", "id_panel": "settings"})).get("panel", {})
		var problems := JSON.stringify(settings.get("elements", [])).count("_problem\"")
		_check("every module's settings show", problems == 0, JSON.stringify(settings.get("elements", [])).left(400))
		_check("Settings has a section per kind", settings.get("pages", []).size() >= 2 and settings.get("sidebar", false), settings.get("pages"))
		await _r({"cmd": "settings_do", "act": "hide"})

	var errors: Array = (await _r({"cmd": "errors_recent"})).get("errors", [])
	var bad := errors.filter(func(e): return "menu_info" in str(e) or "hand_info" in str(e) or "settings_info" in str(e))
	_check("no module's menu_info, hand_info or settings_info was refused", bad.is_empty(), bad)
	print("RESULT %d passed, %d failed" % [_passes, _fails])
	get_tree().quit()
