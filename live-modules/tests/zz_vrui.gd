extends SlopitectModule
# Headless checks for vrui.gd's window signals. Run: tests/run.sh controls vrui lib zz_vrui
var _fails := 0
var _passes := 0
var _heard := []


func setup() -> String:
	_go.call_deferred()
	return ""


func lib_ready(lib) -> void:
	if lib:
		lib.follow(self, "vrui", "panel_shown", _shown)
		lib.follow(self, "vrui", "page_changed", _page)
		lib.follow(self, "vrui", "panel_changed", _changed)


func _shown(id_panel: String, on: bool) -> void:
	_heard.append(["shown", id_panel, on])


func _page(id_panel: String, page: String) -> void:
	_heard.append(["page", id_panel, page])


func _changed(id_panel: String) -> void:
	_heard.append(["changed", id_panel])


func _check(what: String, ok: bool, detail = "") -> void:
	print(("PASS " if ok else "FAIL ") + what + ("" if ok else "  " + str(detail)))
	if ok: _passes += 1
	else: _fails += 1


func _r(q: Dictionary) -> Dictionary:
	return ctx["server"].run(q)


func _go() -> void:
	await get_tree().process_frame
	var r := _r({"cmd": "ui_add", "id_panel": "zz_win", "title": "Test", "place": "front", "chrome": true,
		"pages": ["A", "B"], "elements": [{"id": "t", "type": "text", "text": "hi"}]})
	_check("added", r.get("ok"), r)
	_check("panel_changed on add, not shown", _heard == [["changed", "zz_win"]], _heard)
	_heard.clear()
	_r({"cmd": "ui_show", "id_panel": "zz_win", "visible": true})
	_check("panel_shown true", _heard == [["shown", "zz_win", true]], _heard)
	_heard.clear()
	_r({"cmd": "ui_show", "id_panel": "zz_win", "visible": true})
	_check("no repeat when already shown", _heard.is_empty(), _heard)
	_r({"cmd": "ui_page", "id_panel": "zz_win", "page": "B"})
	_check("page_changed", _heard == [["page", "zz_win", "B"]], _heard)
	_heard.clear()
	_r({"cmd": "ui_show", "id_panel": "zz_win", "visible": false})
	_check("panel_shown false", _heard == [["shown", "zz_win", false]], _heard)
	_heard.clear()
	_r({"cmd": "ui_update", "id_panel": "zz_win", "visible": true})
	_check("shown through ui_update", ["shown", "zz_win", true] in _heard and ["changed", "zz_win"] in _heard, _heard)
	# Several elements out in one call: one panel_changed, one save at the end of the frame.
	_r({"cmd": "ui_element_add", "id_panel": "zz_win", "element": {"id": "u", "type": "text", "text": "u"}})
	_r({"cmd": "ui_element_add", "id_panel": "zz_win", "element": {"id": "v", "type": "text", "text": "v"}})
	_heard.clear()
	r = _r({"cmd": "ui_element_remove", "id_panel": "zz_win", "ids": ["u", "v", "nope"]})
	var left: Array = _r({"cmd": "ui_get", "id_panel": "zz_win"}).get("panel", {}).get("elements", []).map(func(e): return e["id"])
	_check("ids: removed together, one change", r.get("removed") == ["u", "v"] and r.get("missing") == ["nope"]
		and _heard == [["changed", "zz_win"]] and left == ["t"], [r, _heard, left])
	_check("ids: none there is an error", not _r({"cmd": "ui_element_remove", "id_panel": "zz_win", "ids": ["nope"]}).get("ok", true))
	await get_tree().process_frame
	await get_tree().process_frame
	ctx["modules"].module("vrui").call("wait_for_save")
	var saved_ids := []
	var saved = JSON.parse_string(FileAccess.get_file_as_string("user://ui.json"))
	for panel in (saved if saved is Array else []):
		if panel.get("id_panel") == "zz_win":
			saved_ids = panel.get("elements", []).map(func(e): return e["id"])
	_check("ui.json written by the end of the frame", saved_ids == ["t"], saved_ids)
	# A text's words changed alone: the label takes them, the panel isn't built again.
	var vrui: SlopitectModule = ctx["modules"].module("vrui")
	var label: Node = vrui.call("_find_node", "zz_win", "t")
	_heard.clear()
	r = _r({"cmd": "ui_element_update", "id_panel": "zz_win", "id_element": "t", "text": "new words"})
	var same: Node = vrui.call("_find_node", "zz_win", "t")
	_check("text-only update: same label, new words, panel_changed", r.get("ok", false) and same == label and same is Label
		and (same as Label).text == "new words" and _heard == [["changed", "zz_win"]], [r, same, _heard])
	_check("text-only update: kept in the panel", _r({"cmd": "ui_get", "id_panel": "zz_win"})["panel"]["elements"][0]["text"] == "new words")
	_check("text-only update: a bad text is still refused", not _r({"cmd": "ui_element_update", "id_panel": "zz_win", "id_element": "t", "text": 5}).get("ok", true))
	r = _r({"cmd": "ui_element_update", "id_panel": "zz_win", "id_element": "t", "text": "bigger", "font_size": 40})
	var rebuilt: Node = vrui.call("_find_node", "zz_win", "t")
	_check("another field changed: the panel is built again", r.get("ok", false) and is_instance_valid(rebuilt) and rebuilt != label
		and (rebuilt as Label).text == "bigger", [r, rebuilt])
	await get_tree().process_frame
	await get_tree().process_frame
	vrui.call("wait_for_save")
	saved = JSON.parse_string(FileAccess.get_file_as_string("user://ui.json"))
	var saved_text := ""
	for panel in (saved if saved is Array else []):
		if panel.get("id_panel") == "zz_win":
			saved_text = panel["elements"][0].get("text", "")
	_check("text update saved in ui.json", saved_text == "bigger", saved_text)
	# Only changed windows are encoded again; the file still holds every window, in order.
	var cache: Dictionary = vrui.get("_save_cache")
	var before_text: Dictionary = {}
	for id in cache: before_text[id] = cache[id]
	r = _r({"cmd": "ui_element_update", "id_panel": "zz_win", "id_element": "t", "text": "again"})
	await get_tree().process_frame
	await get_tree().process_frame
	vrui.call("wait_for_save")
	var changed_ids := []
	for id in cache:
		if not before_text.has(id) or before_text[id] != cache[id]: changed_ids.append(id)
	_check("save: only the changed window is encoded again", changed_ids == ["zz_win"], changed_ids)
	saved = JSON.parse_string(FileAccess.get_file_as_string("user://ui.json"))
	var file_ids: Array = (saved if saved is Array else []).map(func(p): return p.get("id_panel"))
	var live_ids: Array = vrui.get("panels").map(func(p): return p["id_panel"])
	_check("save: the file holds every window in order", file_ids == live_ids, [file_ids, live_ids])
	_heard.clear()
	_r({"cmd": "ui_remove", "id_panel": "zz_win"})
	_check("removed: changed and hidden", ["changed", "zz_win"] in _heard and ["shown", "zz_win", false] in _heard, _heard)
	print("RESULT %d passed, %d failed" % [_passes, _fails])
	get_tree().quit()
