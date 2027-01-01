extends SlopitectModule

# Slopitect live module: extractor.
# Opens files you put on the headset yourself and pulls the pictures,
# sounds, models and text out of them, for testing in the workshop.
#
# Where things go (all inside the Slopitect folder, nothing else is read):
#   extract/in/       put sources here (an .apk, .zip, .obb, a folder...),
#                     from the PC with adb push, or files_copy (which asks
#                     your Yes for anything outside the Slopitect folder)
#   extract/out/NAME/ what's pulled out of source NAME, folders kept
#   extract/thumbs/   small pictures for the window's tiles
# What's pulled out stays on the headset: it's never in the repo, GitHub or
# a backup (backups copy projects/ only).
#
# Sources it opens, by their first bytes rather than their names:
#   zip and everything built on it (apk, jar, obb, pk3, aab...), gzip, tar,
#   plain folders, and archives inside archives (up to MAX_DEPTH deep).
#   With "carve" on, files it doesn't know are searched for PNG, JPEG,
#   WebP, Ogg and WAV files hidden inside them (pack files with no
#   directory of their own).
# What it lists, by kind: image (png jpg webp bmp tga dds ktx), sound (ogg
# wav mp3), model (glb gltf fbx obj), text, archive, other. Pictures get a
# thumbnail; sounds play through audio.gd straight from the source; a
# picture goes onto the shape picked with Inspect through textures.gd
# (copied as a PNG under downloads/extracted/); a glb, gltf or fbx model is
# copied out (a gltf with the files it points to) and placed in front of you
# through assets.gd (assets_place file), saved with the world like its own
# models. Only generic file formats:
# nothing here knows any one game's or engine's own pack format.
#
# The work (listing, thumbnails, extracting) runs on a worker thread, one
# job at a time, so a big APK doesn't stall the headset. Nothing runs per
# frame; idle is off.
#
# Commands: extract_sources, extract_open, extract_list, extract_run,
# extract_status, extract_do (the window), extract_set (settings).
# GDScript API: sources(), open(source) -> pending, entries(), bytes(entry),
# signal opened(source, count), signal extracted(source, count, folder).

signal opened(source: String, count: int)
signal extracted(source: String, count: int, folder: String)

const PANEL := "extractor"
const PAGES := ["Sources", "Files"]
const KINDS := ["image", "sound", "model", "text", "archive", "other"]
const KIND_LABELS := {"": "All", "image": "Pictures", "sound": "Sounds", "model": "Models", "text": "Text", "archive": "Archives", "other": "Other"}
const EXT_KIND := {
	"png": "image", "jpg": "image", "jpeg": "image", "webp": "image", "bmp": "image", "tga": "image", "dds": "image", "ktx": "image", "ktx2": "image", "astc": "image", "pkm": "image", "pvr": "image", "pcx": "image", "vag": "sound", "tpsheet": "text",
	"md2": "model", "md3": "model", "3ds": "model", "dae": "model", "ply": "model", "stl": "model", "flac": "other", "cab": "other",
	"ogg": "sound", "wav": "sound", "mp3": "sound",
	"glb": "model", "gltf": "model", "fbx": "model", "obj": "model", "mtl": "model",
	"txt": "text", "json": "text", "xml": "text", "csv": "text", "ini": "text", "cfg": "text", "md": "text", "yaml": "text", "yml": "text", "lua": "text", "html": "text", "properties": "text",
	"zip": "archive", "apk": "archive", "jar": "archive", "obb": "archive", "pk3": "archive", "aab": "archive", "gz": "archive", "tgz": "archive", "tar": "archive",
}
const COLUMNS := 4
const PER_PAGE := 12
const TILE := [0.11, 0.115]
const NAV_BUTTON := [0.1, 0.05]
const INFO_WIDTH := 0.14
const THUMB_PX := 128
const MAX_DEPTH := 3  # archives inside archives
const MAX_ENTRIES := 50000
const MAX_INNER_BYTES := 256 * 1024 * 1024  # an archive inside an archive is copied out to be opened
const MAX_GZIP_BYTES := 256 * 1024 * 1024
const MAX_CARVE_FILE := 2 * 1024 * 1024 * 1024
const MAX_CARVED := 5000
const CARVE_CHUNK := 1024 * 1024  # as hex text it's 8 MB while searched
const MAX_SEGMENT := 80
const SETTINGS_PATH := "user://extractor.json"
const DEFAULTS := {"carve": false, "thumbnails": true}

var settings := DEFAULTS.duplicate()
var _lib = null
var _home := ""  # the Slopitect folder, once lib is there
var _source := ""  # the source that's open
var _entries: Array = []  # its entries: {n, size, kind, ext, how, path, inner, off, len}
var _open_problems: PackedStringArray = []
var _status := ""
var _kind := ""  # the kind the Files tab shows ("" all)
var _page := {"Sources": 0, "Files": 0}
var _picked := -1  # the entry picked in the Files tab
var _cut := {}  # the picked picture's atlas beside it: {"atlas": index, "sprites": [...]}, or {}
var _task := -1  # the worker's task id, -1 when idle
var _cancel := false
var _job := ""  # what the worker does
var _job_pending: SlopitectPending = null
var _serial := 0  # which job's answer is current (a stopped one's is dropped)
var _thumb_failed := {}  # thumbnail path -> true: not a picture it can read
var _thumb_wanted := {}  # entry index -> true, made on the next thumbnail job
var _shown_page := ""
var _place_after := ""  # a model to place once its copy job is done (its path under extract/out/)


func setup() -> String:
	register("extract_sources", _sources_command, "the sources in the Slopitect folder's extract/in/ (files and folders you put there to pull assets out of)")
	register("extract_open", _open_command, "open a source from extract/in/ and list what's inside (archives inside archives too): source")
	register("extract_list", _list_command, "what the open source holds: optional kind (image, sound, model, text, archive, other), page (from 1), match (text in the name)")
	register("extract_run", _run_command, "copy files out of the open source into extract/out/SOURCE/: optional kind, match, or names [..]")
	register("extract_status", _status_command, "the open source, counts by kind, the job running and the last thing it did")
	register("extract_do", _do, "the Extractor window: act = toggle, show, hide, open (source), page (tab, page: next/prev/number), kind (optional kind; none cycles), pick (index), extract (the kind shown), play, texture (the picked picture on the shape picked with Inspect), stop")
	register("extract_set", _set_command, "extractor settings: carve (true/false: search unknown files for hidden pictures and sounds), thumbnails (true/false)")
	set_process(false)
	set_physics_process(false)
	return ""


func lib_ready(lib) -> void:
	_lib = lib
	if lib == null:
		_home = ""
		return
	_home = lib.home()
	_load_settings()
	for folder in ["/extract/in", "/extract/out", "/extract/thumbs", "/extract/tmp"]:
		var made := DirAccess.make_dir_recursive_absolute(_home + folder)
		if made != OK:
			push_error("Slopitect extractor: can't make %s%s (error %d)" % [_home, folder, made])
	lib.follow(self, "vrui", "page_changed", _on_page)


func _exit_tree() -> void:
	_cancel = true
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _job_pending:
		_job_pending.cancel("the extractor was unloaded")
	if not _home.is_empty():
		_clear_tmp()
	if ctx["modules"].module(name) != null:
		return  # the app is closing: the window stays for next time
	ctx["server"].run({"cmd": "ui_remove", "id_panel": PANEL})


func menu_info() -> Dictionary:
	return {"id": "extractor", "label": "Extractor", "order": 32, "group": "create", "action": {"cmd": "extract_do", "act": "toggle"}}


func settings_info() -> Dictionary:
	return {"title": "Extractor", "order": 70, "settings": [
		{"id": "carve", "type": "toggle", "label": "Search unknown files for assets", "value": settings["carve"], "set": {"cmd": "extract_set", "carve": "{value}"}},
		{"id": "thumbnails", "type": "toggle", "label": "Picture thumbnails", "value": settings["thumbnails"], "set": {"cmd": "extract_set", "thumbnails": "{value}"}},
	]}


# --- GDScript API -------------------------------------------------------------------------

func sources() -> Array:
	var out := []
	if _home.is_empty():
		return out
	var dir := DirAccess.open(_home + "/extract/in")
	if dir == null:
		return out
	for each in dir.get_directories():
		if not each.begins_with("."):
			out.append({"name": each, "folder": true})
	for each in dir.get_files():
		if not each.begins_with("."):
			out.append({"name": each, "folder": false, "size": FileAccess.get_size(_home + "/extract/in/" + each) if FileAccess.file_exists(_home + "/extract/in/" + each) else 0})
	out.sort_custom(func(a, b): return a["name"] < b["name"])
	return out


func open(source: String) -> SlopitectPending:
	var pending := SlopitectPending.new()
	var problem := _start_open(source)
	if not problem.is_empty():
		pending.finish({"ok": false, "error": problem})
		return pending
	_job_pending = pending
	return pending


func entries() -> Array:
	return _entries


# An entry's bytes, read from wherever it sits (a file, a zip, part of a file).
func bytes(entry: Dictionary) -> PackedByteArray:
	match entry.get("how"):
		"file":
			return FileAccess.get_file_as_bytes(entry["path"])
		"zip":
			var zip := ZIPReader.new()
			if zip.open(entry["path"]) != OK:
				return PackedByteArray()
			var out := zip.read_file(entry["inner"])
			zip.close()
			return out
		"range":
			var file := FileAccess.open(entry["path"], FileAccess.READ)
			if file == null:
				return PackedByteArray()
			file.seek(entry["off"])
			return file.get_buffer(entry["len"])
	return PackedByteArray()


# --- Commands --------------------------------------------------------------------------

func _waiting() -> Dictionary:
	return {"ok": false, "error": "the extractor is waiting for the lib module (load lib.gd)"}


func _sources_command(_request: Dictionary) -> Dictionary:
	if _home.is_empty():
		return _waiting()
	return {"ok": true, "folder": _home + "/extract/in", "sources": sources()}


func _open_command(request: Dictionary) -> Dictionary:
	var source = request.get("source")
	if typeof(source) != TYPE_STRING:
		return {"ok": false, "error": "\"source\" must be a name from extract_sources"}
	var pending := open(source)
	if pending.finished:
		return pending.result
	return {"ok": true, "wait": pending}


func _list_command(request: Dictionary) -> Dictionary:
	if _source.is_empty():
		return {"ok": false, "error": "no source is open (extract_open)"}
	var kind = request.get("kind", "")
	if typeof(kind) != TYPE_STRING or not (kind.is_empty() or kind in KINDS):
		return {"ok": false, "error": "\"kind\" must be one of %s" % [KINDS]}
	var match_text = request.get("match", "")
	if typeof(match_text) != TYPE_STRING:
		return {"ok": false, "error": "\"match\" must be text"}
	var shown := _filtered(kind, match_text)
	var pages := maxi(1, ceili(shown.size() / 50.0))
	var page = request.get("page", 1)
	if typeof(page) not in [TYPE_INT, TYPE_FLOAT] or page < 1 or page > pages:
		return {"ok": false, "error": "\"page\" must be 1 to %d" % pages}
	var out := []
	for i in range((int(page) - 1) * 50, mini(shown.size(), int(page) * 50)):
		var e: Dictionary = _entries[shown[i]]
		out.append({"index": shown[i], "name": e["n"], "kind": e["kind"], "size": e["size"]})
	return {"ok": true, "source": _source, "count": shown.size(), "page": int(page), "pages": pages, "entries": out}


func _run_command(request: Dictionary) -> Dictionary:
	if _source.is_empty():
		return {"ok": false, "error": "no source is open (extract_open)"}
	var kind = request.get("kind", "")
	if typeof(kind) != TYPE_STRING or not (kind.is_empty() or kind in KINDS):
		return {"ok": false, "error": "\"kind\" must be one of %s" % [KINDS]}
	var match_text = request.get("match", "")
	if typeof(match_text) != TYPE_STRING:
		return {"ok": false, "error": "\"match\" must be text"}
	var chosen := _filtered(kind, match_text)
	var names = request.get("names", null)
	if names != null:
		if typeof(names) != TYPE_ARRAY:
			return {"ok": false, "error": "\"names\" must be a list of names from extract_list"}
		var wanted := {}
		for each in names:
			wanted[str(each)] = true
		chosen = chosen.filter(func(i): return wanted.has(_entries[i]["n"]))
	if chosen.is_empty():
		return {"ok": false, "error": "nothing in %s matches" % _source}
	var pending := SlopitectPending.new()
	var problem := _start("extract", _extract_job.bind(_entries.duplicate(true), chosen, _out_folder()))
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	_job_pending = pending
	return {"ok": true, "wait": pending}


func _status_command(_request: Dictionary) -> Dictionary:
	return {"ok": true, "source": _source, "count": _entries.size(), "kinds": _counts(), "job": _job,
		"status": _status, "problems": _open_problems.slice(0, 20), "settings": settings,
		"out": "" if _source.is_empty() else _out_folder()}


func _set_command(request: Dictionary) -> Dictionary:
	var changed := false
	for key in request:
		if key in ["cmd", "id"]:
			continue
		if not DEFAULTS.has(key):
			return {"ok": false, "error": "extract_set changes %s" % ", ".join(DEFAULTS.keys())}
		if typeof(request[key]) != TYPE_BOOL:
			return {"ok": false, "error": "\"%s\" must be true or false" % key}
		settings[key] = request[key]
		changed = true
	if not changed:
		return {"ok": false, "error": "nothing to change (extract_set changes %s)" % ", ".join(DEFAULTS.keys())}
	_save_settings()
	return {"ok": true, "settings": settings}


func _do(request: Dictionary) -> Dictionary:
	match request.get("act"):
		"toggle":
			var panel := _panel()
			if panel.get("visible", false):
				return _run({"cmd": "ui_show", "id_panel": PANEL, "visible": false})
			return _show()
		"show":
			return _show()
		"hide":
			return _run({"cmd": "ui_show", "id_panel": PANEL, "visible": false})
		"open":
			var source = request.get("source")
			if typeof(source) != TYPE_STRING:
				return {"ok": false, "error": "\"source\" must be a name from extract_sources"}
			var problem := _start_open(source)
			if not problem.is_empty():
				_say(problem)
				return {"ok": false, "error": problem}
			return _built("Files")
		"page":
			var tab = request.get("tab", "Files")
			if not tab in PAGES:
				return {"ok": false, "error": "\"tab\" must be one of %s" % [PAGES]}
			var pages := _page_count(tab)
			var to = request.get("page")
			if to == "next":
				_page[tab] = (_page[tab] + 1) % pages
			elif to == "prev":
				_page[tab] = (_page[tab] - 1 + pages) % pages
			elif typeof(to) in [TYPE_INT, TYPE_FLOAT] and to >= 1 and to <= pages:
				_page[tab] = int(to) - 1
			else:
				return {"ok": false, "error": "\"page\" must be next, prev or 1 to %d" % pages}
			return _built()
		"kind":
			var kind = request.get("kind", null)
			if kind == null:
				var order := [""] + KINDS
				kind = order[(order.find(_kind) + 1) % order.size()]
			if typeof(kind) != TYPE_STRING or not (kind.is_empty() or kind in KINDS):
				return {"ok": false, "error": "\"kind\" must be one of %s" % [KINDS]}
			_kind = kind
			_page["Files"] = 0
			return _built()
		"pick":
			var index = request.get("index")
			if typeof(index) not in [TYPE_INT, TYPE_FLOAT] or index < 0 or index >= _entries.size():
				return {"ok": false, "error": "\"index\" must be an entry's index (extract_list shows them)"}
			_picked = int(index)
			_cut = _find_atlas(_picked)
			var e: Dictionary = _entries[_picked]
			_say("%s  (%s, %s)" % [e["n"].right(60), e["kind"], String.humanize_size(maxi(e["size"], 0))])
			if e["kind"] == "sound":
				return _play()
			return _built()
		"play":
			return _play()
		"texture":
			return _texture()
		"place":
			return _place()
		"extract":
			var reply := _run_command({"kind": _kind})
			if not reply.get("ok", false):
				_say(reply.get("error", ""))
			return reply
		"cut":
			return _cut_sprites()
		"stop":
			_cancel = true
			return {"ok": true}
	return {"ok": false, "error": "\"act\" must be toggle, show, hide, open, page, kind, pick, play, texture, place, cut, extract or stop"}


func _play() -> Dictionary:
	if _picked < 0 or _picked >= _entries.size() or _entries[_picked]["kind"] != "sound":
		return {"ok": false, "error": "pick a sound first"}
	var audio = _lib.module("audio") if _lib else null
	if audio == null:
		_say("Load audio.gd to play sounds.")
		return {"ok": false, "error": "playing needs audio.gd"}
	var stream := _stream(bytes(_entries[_picked]), _entries[_picked]["ext"])
	if stream == null:
		_say("That sound couldn't be read.")
		return {"ok": false, "error": "%s isn't a sound Godot can play" % _entries[_picked]["n"]}
	var id: int = audio.play(stream, {"bus": "effects"})
	return {"ok": id != -1, "id": id}


# The atlas beside a picked picture (same folder and name, .json, TexturePacker
# layout) as {"atlas": index, "sprites": [...]}, or {} when there's none.
func _find_atlas(index: int) -> Dictionary:
	var pic: Dictionary = _entries[index]
	if pic["kind"] != "image":
		return {}
	var folder: String = pic["n"].get_base_dir()
	var stem: String = pic["n"].get_file().get_basename()
	for i in _entries.size():
		var e: Dictionary = _entries[i]
		if not e["ext"] in ["json", "tpsheet"] or e["n"].get_base_dir() != folder or e["n"].get_file().get_basename() != stem:
			continue
		var sprites := atlas_sprites(bytes(e).get_string_from_utf8(), pic["n"].get_file())
		if not sprites.is_empty():
			return {"atlas": i, "sprites": sprites}
	return {}


# Cuts the picked picture into its atlas's sprites under extract/out/SOURCE/NAME_sprites/.
func _cut_sprites() -> Dictionary:
	if _cut.is_empty() or _picked < 0 or _picked >= _entries.size():
		return {"ok": false, "error": "pick a picture that has its atlas (a .json of the same name) beside it first"}
	var pic: Dictionary = _entries[_picked]
	var folder := _out_folder() + "/" + _safe_path(pic["n"].get_basename() + "_sprites", "")
	var pending := SlopitectPending.new()
	var problem := _start("cut", _cut_job.bind(bytes(pic), pic["ext"], _cut["sprites"], folder))
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	_job_pending = pending
	return {"ok": true, "wait": pending}


# Runs on the worker thread: decodes the picture once, crops each sprite and
# turns rotated ones back upright (TexturePacker turns them 90 degrees clockwise).
func _cut_job(data: PackedByteArray, family: String, sprites: Array, folder: String) -> Dictionary:
	var image := _image(data, family)
	if image == null:
		return {"count": 0, "failed": sprites.size(), "folder": folder, "problems": PackedStringArray(["couldn't read the picture"])}
	DirAccess.make_dir_recursive_absolute(folder)
	var count := 0
	var failed := 0
	var problems := PackedStringArray()
	for s in sprites:
		if _cancel:
			problems.append("stopped")
			break
		var r: Rect2i = s["rect"]
		if r.position.x < 0 or r.position.y < 0 or r.end.x > image.get_width() or r.end.y > image.get_height():
			failed += 1
			problems.append("%s is outside the picture" % s["name"])
			continue
		var part := image.get_region(r)
		if s["rotated"]:
			part.rotate_90(COUNTERCLOCKWISE)
		if part.save_png(folder + "/" + _safe_segment(s["name"].get_basename()) + ".png") == OK:
			count += 1
		else:
			failed += 1
	return {"count": count, "failed": failed, "folder": folder, "problems": problems}


# The picked picture, as a PNG under downloads/extracted/, on the shape
# picked with Inspect (textures.gd keeps it there with the world).
func _texture() -> Dictionary:
	if _picked < 0 or _picked >= _entries.size() or _entries[_picked]["kind"] != "image":
		return {"ok": false, "error": "pick a picture first"}
	if _lib == null or _lib.module("textures") == null or _lib.module("inspect") == null:
		_say("Load textures.gd and inspect.gd to put pictures on shapes.")
		return {"ok": false, "error": "texturing needs textures.gd and inspect.gd"}
	var selected: String = _run({"cmd": "inspect_status"}).get("selected", "")
	if selected.is_empty():
		_say("Pick a shape with the Inspect tool first.")
		return {"ok": false, "error": "no shape is picked (Inspect tool)"}
	var image := _image(bytes(_entries[_picked]), _entries[_picked]["ext"])
	if image == null:
		_say("That picture couldn't be read.")
		return {"ok": false, "error": "%s isn't a picture Godot can read" % _entries[_picked]["n"]}
	var relative := "extracted/%s/%s.png" % [_safe_segment(_source), _key(_entries[_picked])]
	DirAccess.make_dir_recursive_absolute((_home + "/downloads/" + relative).get_base_dir())
	if image.save_png(_home + "/downloads/" + relative) != OK:
		return {"ok": false, "error": "couldn't write downloads/" + relative}
	var reply := _run({"cmd": "textures_apply", "names": [selected], "texture": relative})
	_say("Put on %s." % selected if reply.get("ok", false) else "textures_apply: %s" % reply.get("error", "?"))
	return reply


# The picked model, copied out (with the files a .gltf points to) and placed
# in front of you through assets.gd once the copy is done.
func _place() -> Dictionary:
	if _picked < 0 or _picked >= _entries.size() or _entries[_picked]["kind"] != "model":
		return {"ok": false, "error": "pick a model first"}
	var e: Dictionary = _entries[_picked]
	if not e["ext"] in ["glb", "gltf", "fbx"]:
		_say("Only glb, gltf and fbx models can be placed.")
		return {"ok": false, "error": "%s can't be placed (glb, gltf and fbx can)" % e["n"]}
	if _lib == null or _lib.module("assets") == null:
		_say("Load assets.gd to place models.")
		return {"ok": false, "error": "placing needs assets.gd"}
	var chosen := [_picked]
	if e["ext"] == "gltf":
		chosen.append_array(_gltf_files(e))
	var problem := _start("extract", _extract_job.bind(_entries.duplicate(true), chosen, _out_folder()))
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	_place_after = _safe_segment(_source) + "/" + _safe_path(e["n"], e["ext"])
	var pending := SlopitectPending.new()
	_job_pending = pending
	return {"ok": true, "wait": pending}


# The entries a .gltf points to (its buffers and pictures), by their uris.
func _gltf_files(gltf: Dictionary) -> Array:
	var data = JSON.parse_string(bytes(gltf).get_string_from_utf8())
	var out := []
	if typeof(data) != TYPE_DICTIONARY:
		return out
	var folder: String = gltf["n"].get_base_dir()
	for list in ["buffers", "images"]:
		for item in data.get(list, []) if typeof(data.get(list)) == TYPE_ARRAY else []:
			var uri = item.get("uri", "") if typeof(item) == TYPE_DICTIONARY else ""
			if typeof(uri) != TYPE_STRING or uri.is_empty() or uri.begins_with("data:"):
				continue
			var wanted: String = (folder + "/" + uri.uri_decode()).simplify_path() if not folder.is_empty() else uri.uri_decode().simplify_path()
			for i in _entries.size():
				if _entries[i]["n"] == wanted:
					out.append(i)
					break
	return out


func _place_now(file: String) -> Dictionary:
	var at := Vector3(0, 0, -1.5)
	var camera := ctx.get("camera") as Node3D
	if camera:
		var forward := -camera.global_transform.basis.z
		forward.y = 0.0
		at = camera.global_position + (forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD) * 1.5
		at.y = maxf(0.0, camera.global_position.y - 0.6)
	var reply := _run({"cmd": "assets_place", "file": file, "position": [at.x, at.y, at.z]})
	_say("Placed %s." % reply["placed"]["name"] if reply.get("ok", false) else "assets_place: %s" % reply.get("error", "?"))
	return reply


# --- Jobs on the worker thread ----------------------------------------------------------------

func _start_open(source: String) -> String:
	if _home.is_empty():
		return _waiting()["error"]
	if source.is_empty() or "/" in source or "\\" in source or source.begins_with(".") or source.length() > 200:
		return "\"%s\" isn't a source in extract/in/ (extract_sources lists them)" % source
	var path := _home + "/extract/in/" + source
	if not FileAccess.file_exists(path) and not DirAccess.dir_exists_absolute(path):
		return "there's no %s in extract/in/" % source
	_clear_tmp()
	return _start("open", _open_job.bind(path, source, settings["carve"]))


func _start(job: String, work: Callable) -> String:
	if _task != -1 and _job == "thumbs" and job != "thumbs":
		_cancel = true  # thumbnails give way; the missing ones are asked for again
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _task != -1:
		return "the extractor is busy (%s); extract_do stop stops it" % _job
	_cancel = false
	_job = job
	_serial += 1
	var serial := _serial
	if job != "thumbs":
		_status = job.capitalize() + "..."
	_task = WorkerThreadPool.add_task(func(): _job_finished.call_deferred(serial, work.call()), false, "slopitect extractor")
	return ""


func _job_finished(serial: int, result: Dictionary) -> void:
	if serial != _serial:
		return  # a job that was stopped for another
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	var job := _job
	_job = ""
	var reply := {"ok": true}
	match job:
		"open":
			_source = result["source"]
			_entries = result["entries"]
			_open_problems = result["problems"]
			_picked = -1
			_page["Files"] = 0
			_cut = {}
			_say("%s: %d files%s" % [_source, _entries.size(), " (stopped early)" if _cancel else ""])
			reply = {"ok": true, "source": _source, "count": _entries.size(), "kinds": _counts(), "problems": _open_problems.slice(0, 20)}
			opened.emit(_source, _entries.size())
		"extract":
			_say("Copied %d files to extract/out/%s%s" % [result["count"], _safe_segment(_source), ", %d failed" % result["failed"] if result["failed"] else ""])
			reply = {"ok": true, "count": result["count"], "failed": result["failed"], "folder": result["folder"], "problems": result["problems"].slice(0, 20)}
			extracted.emit(_source, result["count"], result["folder"])
			if not _place_after.is_empty():
				var file := _place_after
				_place_after = ""
				reply = _place_now(file)
		"cut":
			_say("Cut %d sprites to %s%s" % [result["count"], result["folder"].get_file(), ", %d failed" % result["failed"] if result["failed"] else ""])
			reply = {"ok": true, "count": result["count"], "failed": result["failed"], "folder": result["folder"], "problems": result["problems"].slice(0, 20)}
		"thumbs":
			var ui := _ui()
			for path in result["failed"]:
				_thumb_failed[path] = true
			for path in result["made"]:
				if ui and ui.has_method("reload_image"):
					ui.call("reload_image", path)
	var pending := _job_pending
	_job_pending = null
	if pending:
		pending.finish(reply)
	if job != "thumbs":
		_build()
	elif not _thumb_wanted.is_empty():
		_queue_thumbs()


# Lists everything in a source. Runs on the worker thread: touches nothing
# but its own arguments and what it returns.
func _open_job(path: String, source: String, carve: bool) -> Dictionary:
	var state := {"entries": [], "problems": PackedStringArray(), "carve": carve, "tmp": 0}
	if DirAccess.dir_exists_absolute(path):
		_walk_folder(state, path, "", 0)
	else:
		_add_file(state, path, source, 0)
	state["entries"].sort_custom(func(a, b): return a["n"] < b["n"])
	return {"source": source, "entries": state["entries"], "problems": state["problems"]}


func _walk_folder(state: Dictionary, path: String, shown: String, depth: int) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		state["problems"].append("couldn't open the folder " + shown)
		return
	dir.include_hidden = false
	for each in dir.get_directories():
		if _cancel or state["entries"].size() >= MAX_ENTRIES:
			return
		_walk_folder(state, path + "/" + each, shown + each + "/", depth)
	for each in dir.get_files():
		if _cancel or state["entries"].size() >= MAX_ENTRIES:
			return
		_add_file(state, path + "/" + each, shown + each, depth)


# A real file: listed, opened when it's an archive, searched when carving.
func _add_file(state: Dictionary, path: String, shown: String, depth: int) -> void:
	var size := 0
	var head := PackedByteArray()
	var file := FileAccess.open(path, FileAccess.READ)
	if file:
		size = file.get_length()
		head = file.get_buffer(mini(size, 512))
		file.close()
	var sniffed := _sniff(head, shown.get_extension().to_lower())
	var entry := {"n": shown, "size": size, "kind": sniffed[0], "ext": sniffed[1], "how": "file", "path": path, "inner": "", "off": 0, "len": size}
	_add_entry(state, entry, depth)


func _add_entry(state: Dictionary, entry: Dictionary, depth: int) -> void:
	if state["entries"].size() >= MAX_ENTRIES:
		return
	state["entries"].append(entry)
	if entry["kind"] == "archive" and depth < MAX_DEPTH:
		_open_archive(state, entry, depth + 1)
	elif entry["kind"] == "other" and state["carve"]:
		_carve(state, entry)


func _open_archive(state: Dictionary, entry: Dictionary, depth: int) -> void:
	var real := _real_file(state, entry)
	if real.is_empty():
		return
	var prefix: String = entry["n"] + "!/"
	match entry["ext"]:
		"zip":
			_list_zip(state, real, prefix, depth)
		"tar":
			_list_tar(state, real, prefix, depth)
		"pck":
			_list_pck(state, real, prefix, depth)
		"unity":
			_list_unity(state, real, prefix, depth)
		"7z":
			_list_7z(state, real, prefix, depth)
		"pak":
			_list_pak(state, real, prefix, depth)
		"fsb":
			_list_fsb(state, real, prefix, depth)
		"gz":
			var packed := FileAccess.get_file_as_bytes(real)
			var unpacked := packed.decompress_dynamic(MAX_GZIP_BYTES, FileAccess.COMPRESSION_GZIP)
			if unpacked.is_empty():
				state["problems"].append("%s isn't gzip Godot can unpack, or is over %s unpacked" % [entry["n"], String.humanize_size(MAX_GZIP_BYTES)])
				return
			var inner := _tmp_file(state, unpacked)
			var name_inside: String = entry["n"].get_file().get_basename()
			if entry["n"].get_extension().to_lower() == "tgz":
				name_inside += ".tar"
			var sniffed := _sniff(unpacked.slice(0, 512), name_inside.get_extension().to_lower())
			_add_entry(state, {"n": prefix + name_inside, "size": unpacked.size(), "kind": sniffed[0], "ext": sniffed[1], "how": "file", "path": inner, "inner": "", "off": 0, "len": unpacked.size()}, depth)


# An entry as a file of its own on disk (copied out to extract/tmp when it
# sits inside an archive), or "" when it's too big or unreadable.
func _real_file(state: Dictionary, entry: Dictionary) -> String:
	if entry["how"] == "file":
		return entry["path"]
	if entry["size"] > MAX_INNER_BYTES:
		state["problems"].append("%s is over %s, so it isn't opened" % [entry["n"], String.humanize_size(MAX_INNER_BYTES)])
		return ""
	var data := bytes(entry)
	if data.is_empty():
		state["problems"].append("couldn't read " + entry["n"])
		return ""
	return _tmp_file(state, data)


func _tmp_file(state: Dictionary, data: PackedByteArray) -> String:
	state["tmp"] += 1
	var path := "%s/extract/tmp/%d_%d.bin" % [_home, Time.get_ticks_usec(), state["tmp"]]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_buffer(data)
	file.close()
	return path


# A Unity AssetBundle (UnityFS, format 6 and up): its blocks are read and
# joined, and each file in it (a serialized file, or a .resS / .resource
# data file) is listed and copied out as it is. Blocks are plain or LZ4 (the
# format's LZ4 and LZ4HC are the same to read). The serialized files are not
# decoded: their objects (textures, sounds, meshes) need Unity's type data,
# which isn't read yet. LZMA blocks are listed as a problem, not read.
const UNITY_MAX_BYTES := 256 * 1024 * 1024
const MAX_7Z_BYTES := 512 * 1024 * 1024


func _list_unity(state: Dictionary, path: String, prefix: String, depth: int) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 64:
		return
	var total := file.get_length()
	file.seek(8)
	var version := _be(file.get_buffer(4), 0, 4)
	_cstring(file)  # Unity version
	_cstring(file)  # Unity revision
	var size := _be(file.get_buffer(8), 0, 8)
	var info_size := _be(file.get_buffer(4), 0, 4)
	var info_raw_size := _be(file.get_buffer(4), 0, 4)
	var flags := _be(file.get_buffer(4), 0, 4)
	var header_end := file.get_position()
	var info_at_end := (flags & 0x80) != 0
	if version >= 7 and not info_at_end:
		header_end = (header_end + 15) & ~15
	if size != total or info_size <= 0 or info_size > total or info_raw_size <= 0:
		state["problems"].append("%s is an AssetBundle this can't read" % prefix.trim_suffix("!/"))
		return
	file.seek(total - info_size if info_at_end else header_end)
	var info := file.get_buffer(info_size)
	if (flags & 0x3F) == 1:
		state["problems"].append("%s uses LZMA, not read yet" % prefix.trim_suffix("!/"))
		return
	if (flags & 0x3F) >= 2:
		info = lz4_block(info, info_raw_size)
	if info.is_empty():
		state["problems"].append("%s has broken block info" % prefix.trim_suffix("!/"))
		return
	var data_at := header_end + info_size if not info_at_end else header_end
	if version >= 7 and not info_at_end:
		data_at = (data_at + 15) & ~15
	var p := 16
	var blocks := _be(info.slice(p, p + 4), 0, 4)
	p += 4
	var block_list := []
	for i in blocks:
		if p + 10 > info.size():
			return
		block_list.append([_be(info.slice(p, p + 4), 0, 4), _be(info.slice(p + 4, p + 8), 0, 4), _be(info.slice(p + 8, p + 10), 0, 2)])
		p += 10
	var stream := PackedByteArray()
	file.seek(data_at)
	for b in block_list:
		if _cancel:
			return
		var raw := file.get_buffer(b[1])
		var kind: int = b[2] & 0x3F
		if kind == 1:
			state["problems"].append("%s has LZMA blocks, not read yet" % prefix.trim_suffix("!/"))
			return
		if kind >= 2:
			raw = lz4_block(raw, b[0])
		if raw.size() != b[0] or stream.size() + raw.size() > UNITY_MAX_BYTES:
			state["problems"].append("%s has a block that doesn't read" % prefix.trim_suffix("!/"))
			return
		stream.append_array(raw)
	var nodes := _be(info.slice(p, p + 4), 0, 4)
	p += 4
	for i in nodes:
		if _cancel or state["entries"].size() >= MAX_ENTRIES:
			break
		if p + 20 > info.size():
			break
		var at := _be(info.slice(p, p + 8), 0, 8)
		var n_size := _be(info.slice(p + 8, p + 16), 0, 8)
		p += 20
		var end := p
		while end < info.size() and info[end] != 0:
			end += 1
		var name := info.slice(p, end).get_string_from_utf8()
		p = end + 1
		if at < 0 or n_size < 0 or at + n_size > stream.size():
			state["problems"].append("%s%s is out of range" % [prefix, name])
			continue
		var bytes := stream.slice(at, at + n_size)
		var sniffed := _sniff(bytes.slice(0, 512), name.get_extension().to_lower())
		_add_entry(state, {"n": prefix + name, "size": n_size, "kind": sniffed[0], "ext": sniffed[1], "how": "file", "path": _tmp_file(state, bytes), "inner": "", "off": 0, "len": n_size}, depth)


# LZ4 block format (the public spec): literals, then matches copied from the
# output. Returns the decoded bytes, or an empty array when the input is bad.
func lz4_block(src: PackedByteArray, out_size: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(out_size)
	var i := 0
	var o := 0
	var n := src.size()
	while i < n:
		var token := src[i]
		i += 1
		var lit := token >> 4
		if lit == 15:
			while true:
				if i >= n:
					return PackedByteArray()
				var extra := src[i]
				i += 1
				lit += extra
				if extra != 255:
					break
		if i + lit > n or o + lit > out_size:
			return PackedByteArray()
		for k in lit:
			out[o + k] = src[i + k]
		o += lit
		i += lit
		if i >= n:
			break
		if i + 2 > n:
			return PackedByteArray()
		var offset := src[i] | (src[i + 1] << 8)
		i += 2
		if offset == 0 or offset > o:
			return PackedByteArray()
		var mlen := (token & 0xF) + 4
		if (token & 0xF) == 15:
			while true:
				if i >= n:
					return PackedByteArray()
				var extra := src[i]
				i += 1
				mlen += extra
				if extra != 255:
					break
		if o + mlen > out_size:
			return PackedByteArray()
		for k in mlen:
			out[o] = out[o - offset]
			o += 1
	return out if o == out_size else PackedByteArray()


# A big-endian number of n bytes from data at from.
func _be(data: PackedByteArray, from: int, n: int) -> int:
	var v := 0
	for k in n:
		v = (v << 8) | data[from + k]
	return v


func _cstring(file: FileAccess) -> String:
	var bytes := PackedByteArray()
	while file.get_position() < file.get_length():
		var b := file.get_8()
		if b == 0:
			break
		bytes.append(b)
	return bytes.get_string_from_utf8()


# --- Older formats: PCX, IFF/ILBM pictures and Sony VAG sounds ----------------------------

# A PCX picture (ZSoft spec): RLE scan lines, 8-bit with a palette at the end,
# or 24-bit as three 8-bit planes. Other depths: null.
func pcx_image(data: PackedByteArray) -> Image:
	if data.size() < 128 or data[0] != 0x0A or data[2] != 1:
		return null
	var w := (data[8] | (data[9] << 8)) - (data[4] | (data[5] << 8)) + 1
	var h := (data[10] | (data[11] << 8)) - (data[6] | (data[7] << 8)) + 1
	var planes := data[65]
	var bpl := data[66] | (data[67] << 8)
	if data[3] != 8 or w <= 0 or h <= 0 or w > 16384 or h > 16384 or (planes != 1 and planes != 3) or bpl < w:
		return null
	var rows := bpl * planes
	var total := rows * h
	var raw := PackedByteArray()
	raw.resize(total)
	var p := 128
	var o := 0
	while o < total:
		if p >= data.size():
			return null
		var b := data[p]
		p += 1
		var run := 1
		var value := b
		if (b & 0xC0) == 0xC0:
			run = b & 0x3F
			if p >= data.size():
				return null
			value = data[p]
			p += 1
		for k in run:
			if o >= total:
				break
			raw[o] = value
			o += 1
	var palette := PackedByteArray()
	if planes == 1:
		if data.size() < 769 or data[data.size() - 769] != 0x0C:
			return null
		palette = data.slice(data.size() - 768)
	var image := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var color := Color.BLACK
			if planes == 1:
				var idx := raw[y * rows + x] * 3
				color = Color8(palette[idx], palette[idx + 1], palette[idx + 2])
			else:
				color = Color8(raw[y * rows + x], raw[y * rows + bpl + x], raw[y * rows + 2 * bpl + x])
			image.set_pixel(x, y, color)
	return image


# An IFF ILBM picture (Amiga): bit planes per row, uncompressed or ByteRun1,
# colours from CMAP. Up to 8 planes.
func ilbm_image(data: PackedByteArray) -> Image:
	if data.size() < 12 or _ascii(data, 0, 4) != "FORM" or _ascii(data, 8, 4) != "ILBM":
		return null
	var w := 0
	var h := 0
	var planes := 0
	var comp := 0
	var palette := PackedByteArray()
	var body := PackedByteArray()
	var p := 12
	while p + 8 <= data.size():
		var id := _ascii(data, p, 4)
		var len := _be(data, p + 4, 4)
		var start := p + 8
		var end := start + len
		if end > data.size():
			break
		if id == "BMHD" and len >= 11:
			w = _be(data, start, 2)
			h = _be(data, start + 2, 2)
			planes = data[start + 8]
			comp = data[start + 10]
		elif id == "CMAP":
			palette = data.slice(start, end)
		elif id == "BODY":
			body = data.slice(start, end)
		p = end + (len & 1)
	if w <= 0 or h <= 0 or w > 16384 or h > 16384 or planes < 1 or planes > 8 or body.is_empty():
		return null
	var row_bytes := ((w + 15) / 16) * 2
	var total := row_bytes * planes * h
	var raw := PackedByteArray()
	if comp == 0:
		if body.size() < total:
			return null
		raw = body.slice(0, total)
	elif comp == 1:
		var i := 0
		while raw.size() < total and i < body.size():
			var n := body[i]
			if n > 127:
				n -= 256
			i += 1
			if n >= 0:
				for k in n + 1:
					if i < body.size() and raw.size() < total:
						raw.append(body[i])
						i += 1
			elif n != -128 and i < body.size():
				for k in 1 - n:
					if raw.size() < total:
						raw.append(body[i])
				i += 1
		if raw.size() < total:
			return null
	else:
		return null
	var image := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var idx := 0
			for plane in planes:
				var byte := raw[y * row_bytes * planes + plane * row_bytes + x / 8]
				idx |= ((byte >> (7 - x % 8)) & 1) << plane
			var color := Color8(idx * 255 / maxi((1 << planes) - 1, 1), idx * 255 / maxi((1 << planes) - 1, 1), idx * 255 / maxi((1 << planes) - 1, 1))
			if palette.size() >= idx * 3 + 3:
				color = Color8(palette[idx * 3], palette[idx * 3 + 1], palette[idx * 3 + 2])
			image.set_pixel(x, y, color)
	return image


# A Sony VAG sound (PlayStation ADPCM): 48-byte header (sample rate big-endian
# at 16), then 16-byte blocks of 14 samples, each with its own predictor and
# shift. As a 16-bit stereo-free AudioStreamWAV.
const VAG_PREDICT := [[0, 0], [60, 0], [115, -52], [98, -55], [122, -60]]


func vag_stream(data: PackedByteArray) -> AudioStreamWAV:
	if data.size() < 48 or _ascii(data, 0, 4) != "VAGp":
		return null
	var size := mini(_be(data, 12, 4), data.size() - 48)
	var rate := _be(data, 16, 4)
	var pcm := PackedByteArray()
	var s1 := 0
	var s2 := 0
	var b := 48
	while b + 16 <= 48 + size:
		var shift := data[b] & 0xF
		var predict := mini((data[b] >> 4) & 0xF, 4)
		var f0: int = VAG_PREDICT[predict][0]
		var f1: int = VAG_PREDICT[predict][1]
		for i in 14:
			var byte := data[b + 2 + i]
			for nib in [byte & 0xF, byte >> 4]:
				var raw: int = nib - 16 if nib >= 8 else nib
				var scaled: int = raw << (12 - shift) if shift <= 12 else raw >> (shift - 12)
				var sample := clampi(scaled + ((s1 * f0 + s2 * f1) >> 6), -32768, 32767)
				pcm.append_array(PackedByteArray([sample & 0xFF, (sample >> 8) & 0xFF]))
				s2 = s1
				s1 = sample
		if data[b + 1] == 7:
			break
		b += 16
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = maxi(rate, 1)
	stream.stereo = false
	stream.data = pcm
	return stream


# --- 7z: LZMA, LZMA2 and the 7z container -------------------------------------------------------
# The LZMA decoder follows the public LZMA spec (range decoder, literal, match
# and rep coders). It's an inner class so the module stays one file.

class Lzma:
	extends RefCounted
	var lc := 3
	var lp := 0
	var pb := 2
	var out := PackedByteArray()
	var src := PackedByteArray()
	var ipos := 0
	var range_v := 0
	var code := 0
	var ok := true
	var state := 0
	var rep0 := 0
	var rep1 := 0
	var rep2 := 0
	var rep3 := 0
	var is_match := PackedInt32Array()
	var is_rep := PackedInt32Array()
	var is_rep_g0 := PackedInt32Array()
	var is_rep_g1 := PackedInt32Array()
	var is_rep_g2 := PackedInt32Array()
	var is_rep0_long := PackedInt32Array()
	var pos_slot := PackedInt32Array()
	var pos_dec := PackedInt32Array()
	var align_p := PackedInt32Array()
	var len_p := PackedInt32Array()
	var rep_len_p := PackedInt32Array()
	var literal := PackedInt32Array()

	func set_props(d: int) -> bool:
		if d >= 9 * 5 * 5:
			return false
		lc = d % 9
		d = d / 9
		lp = d % 5
		pb = d / 5
		literal = _filled(0x300 << (lc + lp))
		return true

	func reset() -> void:
		is_match = _filled(192)
		is_rep = _filled(12)
		is_rep_g0 = _filled(12)
		is_rep_g1 = _filled(12)
		is_rep_g2 = _filled(12)
		is_rep0_long = _filled(192)
		pos_slot = _filled(256)
		pos_dec = _filled(115)
		align_p = _filled(16)
		len_p = _filled(514)
		rep_len_p = _filled(514)
		literal = _filled(literal.size())
		state = 0
		rep0 = 0
		rep1 = 0
		rep2 = 0
		rep3 = 0

	func _filled(n: int) -> PackedInt32Array:
		var a := PackedInt32Array()
		a.resize(n)
		a.fill(1024)
		return a

	# Starts the range decoder on data at from (the first byte is always 0).
	func start(data: PackedByteArray, from: int) -> void:
		src = data
		code = 0
		for k in 4:
			code = (code << 8) | _byte_at(from + 1 + k)
		ipos = from + 5
		range_v = 0xFFFFFFFF

	func _byte_at(i: int) -> int:
		return src[i] if i >= 0 and i < src.size() else 0

	func _normalize() -> void:
		if range_v < 0x1000000:
			range_v = (range_v << 8) & 0xFFFFFFFF
			code = ((code << 8) | _byte_at(ipos)) & 0xFFFFFFFF
			ipos += 1

	func _bit(probs: PackedInt32Array, i: int) -> int:
		var p := probs[i]
		var bound := (range_v >> 11) * p
		var b := 0
		if code < bound:
			range_v = bound
			probs[i] = p + ((2048 - p) >> 5)
		else:
			range_v -= bound
			code -= bound
			probs[i] = p - (p >> 5)
			b = 1
		_normalize()
		return b

	func _direct(n: int) -> int:
		var res := 0
		for k in n:
			range_v >>= 1
			var b := 0
			if code >= range_v:
				code -= range_v
				b = 1
			res = (res << 1) | b
			_normalize()
		return res

	func _tree(probs: PackedInt32Array, base: int, n: int) -> int:
		var m := 1
		for k in n:
			m = (m << 1) | _bit(probs, base + m)
		return m - (1 << n)

	func _tree_rev(probs: PackedInt32Array, base: int, n: int) -> int:
		var m := 1
		var sym := 0
		for k in n:
			var b := _bit(probs, base + m)
			m = (m << 1) | b
			sym |= b << k
		return sym

	func _len(probs: PackedInt32Array, ps: int) -> int:
		if _bit(probs, 0) == 0:
			return _tree(probs, 2 + ps * 8, 3)
		if _bit(probs, 1) == 0:
			return 8 + _tree(probs, 130 + ps * 8, 3)
		return 16 + _tree(probs, 258, 8)

	func _distance(len_state: int) -> int:
		var slot := _tree(pos_slot, len_state * 64, 6)
		if slot < 4:
			return slot
		var direct_bits := (slot >> 1) - 1
		var dist := (2 | (slot & 1)) << direct_bits
		if slot < 14:
			dist += _tree_rev(pos_dec, dist - slot, direct_bits)
		else:
			dist += _direct(direct_bits - 4) << 4
			dist += _tree_rev(align_p, 0, 4)
		return dist

	# Decodes until out holds target bytes (or the end marker). Returns ok.
	func decode(target: int) -> bool:
		while ok and out.size() < target:
			var pos := out.size()
			var ps := pos & ((1 << pb) - 1)
			if _bit(is_match, state * 16 + ps) == 0:
				var prev := out[pos - 1] if pos > 0 else 0
				var lit_state := ((pos & ((1 << lp) - 1)) << lc) + (prev >> (8 - lc))
				var base := 0x300 * lit_state
				var sym := 1
				if state >= 7:
					var match_byte := out[pos - rep0 - 1] if pos - rep0 - 1 >= 0 else -1
					if match_byte < 0:
						ok = false
						break
					var same := true
					while sym < 0x100:
						var match_bit := (match_byte >> 7) & 1
						match_byte = (match_byte << 1) & 0xFF
						var b := _bit(literal, base + ((1 + match_bit) << 8) + sym) if same else _bit(literal, base + sym)
						sym = (sym << 1) | b
						if same and match_bit != b:
							same = false
				while sym < 0x100:
					sym = (sym << 1) | _bit(literal, base + sym)
				out.append(sym & 0xFF)
				state = 0 if state < 4 else (state - 3 if state < 10 else state - 6)
				continue
			var len_v := 0
			if _bit(is_rep, state) == 0:
				len_v = _len(len_p, ps)
				state = 7 if state < 7 else 10
				var dist := _distance(mini(len_v, 3))
				if dist == 0xFFFFFFFF:
					break
				rep3 = rep2
				rep2 = rep1
				rep1 = rep0
				rep0 = dist
			else:
				if _bit(is_rep_g0, state) == 0:
					if _bit(is_rep0_long, state * 16 + ps) == 0:
						state = 9 if state < 7 else 11
						_copy(rep0 + 1, 1, target)
						continue
				else:
					var dist2 := 0
					if _bit(is_rep_g1, state) == 0:
						dist2 = rep1
					else:
						if _bit(is_rep_g2, state) == 0:
							dist2 = rep2
						else:
							dist2 = rep3
							rep3 = rep2
						rep2 = rep1
					rep1 = rep0
					rep0 = dist2
				len_v = _len(rep_len_p, ps)
				state = 8 if state < 7 else 11
			_copy(rep0 + 1, len_v + 2, target)
		return ok

	func _copy(distance: int, length: int, target: int) -> void:
		var from := out.size() - distance
		if from < 0 or distance <= 0:
			ok = false
			return
		for k in length:
			if out.size() >= target:
				break
			out.append(out[from + k])

	# LZMA2: chunks of LZMA data, or stored ones, with resets. src is the whole
	# stream; returns the output (empty when broken).
	func decode2(data: PackedByteArray, out_size: int) -> PackedByteArray:
		src = data
		ipos = 0
		ok = true
		var stop := false
		while ok and not stop:
			if ipos >= data.size():
				break
			var ctrl := data[ipos]
			ipos += 1
			if ctrl == 0:
				break
			if ctrl == 1 or ctrl == 2:
				var n := (_byte_at(ipos) << 8 | _byte_at(ipos + 1)) + 1
				ipos += 2
				for k in n:
					out.append(_byte_at(ipos + k))
				ipos += n
				continue
			if ctrl < 0x80:
				ok = false
				break
			var unpacked := ((ctrl & 0x1F) << 16) + (_byte_at(ipos) << 8 | _byte_at(ipos + 1)) + 1
			var packed := (_byte_at(ipos + 2) << 8 | _byte_at(ipos + 3)) + 1
			ipos += 4
			var mode := (ctrl >> 5) & 3
			if mode >= 2:
				var d := _byte_at(ipos)
				ipos += 1
				if not set_props(d):
					ok = false
					break
			if mode >= 1:
				reset()
			var chunk_end := ipos + packed
			start(data, ipos)
			ok = decode(out.size() + unpacked) and out.size() <= out_size
			ipos = chunk_end
		return out if ok and out.size() == out_size else PackedByteArray()


# A cursor over 7z header bytes: 7z numbers, bit vectors and little-endian ints.
class SzReader:
	extends RefCounted
	var d := PackedByteArray()
	var p := 0
	var bad := false

	func byte() -> int:
		if p >= d.size():
			bad = true
			return 0
		p += 1
		return d[p - 1]

	func num() -> int:
		var first := byte()
		var mask := 0x80
		var value := 0
		for i in 8:
			if (first & mask) == 0:
				return value | ((first & (mask - 1)) << (8 * i))
			value |= byte() << (8 * i)
			mask >>= 1
		return value

	func raw_bits(n: int) -> Array:
		var out := []
		var cur := 0
		for k in n:
			if k % 8 == 0:
				cur = byte()
			out.append((((cur >> (7 - k % 8)) & 1)) == 1)
		return out

	func bits(n: int) -> Array:
		if byte() != 0:
			var all := []
			all.resize(n)
			all.fill(true)
			return all
		return raw_bits(n)

	func u32() -> int:
		var v := 0
		for k in 4:
			v |= byte() << (8 * k)
		return v

	func skip(n: int) -> void:
		p += n
		if p > d.size():
			bad = true

	func digests(n: int) -> Array:
		var defined := bits(n)
		var out := []
		for i in n:
			out.append(u32() if defined[i] else -1)
		return out


# 7z container: unpacked streams of one folder with a single LZMA, LZMA2 or copy coder.
func _7z_folder(data: PackedByteArray, info: Dictionary, index: int, first_pack: int) -> PackedByteArray:
	var folder: Dictionary = info["folders"][index]
	if folder["coders"].size() != 1:
		return PackedByteArray()
	var coder: Dictionary = folder["coders"][0]
	var offset: int = 32 + info["pack_pos"]
	for i in first_pack:
		offset += info["pack_sizes"][i]
	var size: int = info["pack_sizes"][first_pack]
	if offset < 0 or offset + size > data.size():
		return PackedByteArray()
	var packed := data.slice(offset, offset + size)
	var out_size: int = folder["unpack"][0]
	var id: PackedByteArray = coder["id"]
	if id == PackedByteArray([0x00]):
		return packed.slice(0, out_size)
	if id == PackedByteArray([0x21]):
		return lzma2_unpack(packed, out_size)
	if id == PackedByteArray([0x03, 0x01, 0x01]):
		var props: PackedByteArray = coder["props"]
		if props.size() < 5:
			return PackedByteArray()
		return lzma_unpack(packed, out_size, props)
	return PackedByteArray()


# A 7z file's streams info: pack position and sizes, folders and their coders,
# unpacked sizes, and the substreams (files) of each folder.
func _7z_streams(r: SzReader) -> Dictionary:
	var info := {"pack_pos": 0, "pack_sizes": [], "folders": [], "subs": [], "sub_sizes": []}
	var id := r.byte()
	while not r.bad and id != 0:
		if id == 0x06:
			info["pack_pos"] = r.num()
			var n := r.num()
			while not r.bad:
				var pid := r.byte()
				if pid == 0x00:
					break
				if pid == 0x09:
					for i in n:
						info["pack_sizes"].append(r.num())
				elif pid == 0x0A:
					r.digests(n)
				else:
					return {}
		elif id == 0x07:
			if r.byte() != 0x0B:
				return {}
			var folders := r.num()
			if r.byte() != 0:
				return {}
			for f in folders:
				var coders := []
				var total_in := 0
				var total_out := 0
				for c in r.num():
					var flag := r.byte()
					var cid := PackedByteArray()
					for k in flag & 0xF:
						cid.append(r.byte())
					var nin := 1
					var nout := 1
					if flag & 0x10:
						nin = r.num()
						nout = r.num()
					var props := PackedByteArray()
					if flag & 0x20:
						var psz := r.num()
						for k in psz:
							props.append(r.byte())
					coders.append({"id": cid, "props": props, "nin": nin, "nout": nout})
					total_in += nin
					total_out += nout
				var bind := []
				for k in total_out - 1:
					bind.append([r.num(), r.num()])
				var packed_in := []
				var n_packed := total_in - bind.size()
				if n_packed == 1:
					for i in total_in:
						var used := false
						for b in bind:
							used = used or b[0] == i
						if not used:
							packed_in.append(i)
							break
				else:
					for k in n_packed:
						packed_in.append(r.num())
				info["folders"].append({"coders": coders, "bind": bind, "packed_in": packed_in, "unpack": [], "total_out": total_out, "crc": -1})
			if r.byte() != 0x0C:
				return {}
			for f in folders:
				var folder: Dictionary = info["folders"][f]
				for k in folder["total_out"]:
					folder["unpack"].append(r.num())
			var pid2 := r.byte()
			if pid2 == 0x0A:
				var crcs := r.digests(folders)
				for f in folders:
					info["folders"][f]["crc"] = crcs[f]
				pid2 = r.byte()
			if pid2 != 0x00:
				return {}
		elif id == 0x08:
			var counts := []
			for f in info["folders"].size():
				counts.append(1)
			var pid3 := r.byte()
			if pid3 == 0x0D:
				for f in counts.size():
					counts[f] = r.num()
				pid3 = r.byte()
			info["subs"] = counts
			var sizes := []
			if pid3 == 0x09:
				for f in counts.size():
					var sum := 0
					for k in counts[f] - 1:
						var sz := r.num()
						sizes.append(sz)
						sum += sz
					if counts[f] > 0:
						sizes.append(info["folders"][f]["unpack"][-1] - sum)
				pid3 = r.byte()
			else:
				for f in counts.size():
					if counts[f] == 1:
						sizes.append(info["folders"][f]["unpack"][-1])
			info["sub_sizes"] = sizes
			if pid3 == 0x0A:
				var count := 0
				for f in counts.size():
					var folder_crc: int = info["folders"][f]["crc"]
					if not (counts[f] == 1 and folder_crc != -1):
						count += counts[f]
				r.digests(count)
				pid3 = r.byte()
			if pid3 != 0x00:
				return {}
		else:
			return {}
		id = r.byte()
	return info


# Reads a 7z archive's header and lists its files (and copies them out).
func _list_7z(state: Dictionary, path: String, prefix: String, depth: int) -> void:
	var data := FileAccess.get_file_as_bytes(path)
	if data.size() < 32 or data.size() > MAX_7Z_BYTES:
		state["problems"].append("%s is too big or isn't read" % prefix.trim_suffix("!/"))
		return
	var next_off := 0
	var next_size := 0
	for k in 8:
		next_off |= data[12 + k] << (8 * k)
		next_size |= data[20 + k] << (8 * k)
	if next_size <= 0 or 32 + next_off + next_size > data.size():
		state["problems"].append("%s has no readable header" % prefix.trim_suffix("!/"))
		return
	var r := SzReader.new()
	r.d = data.slice(32 + next_off, 32 + next_off + next_size)
	var first := r.byte()
	if first == 0x17:
		var streams := _7z_streams(r)
		if streams.is_empty() or streams["folders"].is_empty():
			state["problems"].append("%s has a header this can't read" % prefix.trim_suffix("!/"))
			return
		var decoded := _7z_folder(data, streams, 0, 0)
		if decoded.is_empty():
			state["problems"].append("%s is packed with a method not read yet" % prefix.trim_suffix("!/"))
			return
		r = SzReader.new()
		r.d = decoded
		first = r.byte()
	if first != 0x01:
		state["problems"].append("%s has no header this can read" % prefix.trim_suffix("!/"))
		return
	var info := {"pack_pos": 0, "pack_sizes": [], "folders": [], "subs": [], "sub_sizes": []}
	var id := r.byte()
	if id == 0x02:
		while not r.bad and r.byte() != 0:
			r.skip(r.num())
		id = r.byte()
	if id == 0x04:
		info = _7z_streams(r)
		id = r.byte()
	if info["folders"].is_empty() and id != 0x05:
		id = 0x00
	var names := []
	var empty_stream := []
	var empty_file := []
	var n_files := 0
	if id == 0x05:
		n_files = r.num()
		var pid := r.byte()
		while not r.bad and pid != 0x00:
			var size := r.num()
			var end := r.p + size
			if pid == 0x0E:
				empty_stream = r.raw_bits(n_files)
			elif pid == 0x0F:
				var n_empty := 0
				for b in empty_stream:
					n_empty += 1 if b else 0
				empty_file = r.raw_bits(n_empty)
			elif pid == 0x11:
				r.byte()
				var bytes := PackedByteArray()
				var parts := []
				for i in n_files:
					bytes.clear()
					while not r.bad:
						var lo := r.byte()
						var hi := r.byte()
						if lo == 0 and hi == 0:
							break
						bytes.append(lo)
						bytes.append(hi)
					parts.append(bytes.get_string_from_utf16())
				names = parts
			r.p = end
			pid = r.byte()
	if r.bad or names.size() != n_files:
		state["problems"].append("%s has names this can't read" % prefix.trim_suffix("!/"))
		return
	# Folder by folder, the files take their substreams in order.
	var sub_index := 0
	var file_bytes := []
	for f in info["folders"].size():
		var n_sub: int = info["subs"][f] if f < info["subs"].size() else 1
		var unpacked := _7z_folder(data, info, f, f)
		if unpacked.is_empty() and info["folders"][f]["coders"].size() == 1:
			state["problems"].append("%s has a folder packed with a method not read yet" % prefix.trim_suffix("!/"))
		var at := 0
		for s in n_sub:
			var size: int = info["sub_sizes"][sub_index] if sub_index < info["sub_sizes"].size() else unpacked.size()
			file_bytes.append(unpacked.slice(at, at + size))
			at += size
			sub_index += 1
	var stream_file := 0
	var empty_i := 0
	for i in n_files:
		var is_empty: bool = empty_stream.size() > i and empty_stream[i]
		var content := PackedByteArray()
		if is_empty:
			var is_empty_file := false
			if empty_file.size() > empty_i:
				is_empty_file = empty_file[empty_i]
			empty_i += 1
			if not is_empty_file:
				continue
		else:
			if stream_file < file_bytes.size():
				content = file_bytes[stream_file]
			stream_file += 1
		if _cancel or state["entries"].size() >= MAX_ENTRIES:
			break
		var name: String = names[i]
		var sniffed := _sniff(content.slice(0, 512), name.get_extension().to_lower())
		_add_entry(state, {"n": prefix + name, "size": content.size(), "kind": sniffed[0], "ext": sniffed[1], "how": "file", "path": _tmp_file(state, content) if content.size() > 0 else "", "inner": "", "off": 0, "len": content.size()}, depth)

# Public for tests and other code: LZMA1 (props as in 7z, 5 bytes) and LZMA2 unpacking.
func lzma_unpack(packed: PackedByteArray, out_size: int, props: PackedByteArray) -> PackedByteArray:
	if props.size() < 1:
		return PackedByteArray()
	var lz := Lzma.new()
	if not lz.set_props(props[0]):
		return PackedByteArray()
	lz.reset()
	lz.start(packed, 0)
	if not lz.decode(out_size) or lz.out.size() != out_size:
		return PackedByteArray()
	return lz.out


func lzma2_unpack(packed: PackedByteArray, out_size: int) -> PackedByteArray:
	return Lzma.new().decode2(packed, out_size)


# An AIFF sound (Apple, big-endian PCM): COMM gives channels, bit depth and the
# rate (an 80-bit float), SSND the samples. 8, 16 and 24 bit; 16 and 24 are
# turned into little-endian 16-bit for the stream (24 keeps its top 16 bits).
func aiff_stream(data: PackedByteArray) -> AudioStreamWAV:
	if data.size() < 12 or _ascii(data, 0, 4) != "FORM" or _ascii(data, 8, 4) != "AIFF":
		return null
	var channels := 0
	var bits := 0
	var rate := 0
	var frames := 0
	var samples := PackedByteArray()
	var p := 12
	while p + 8 <= data.size():
		var id := _ascii(data, p, 4)
		var len := _be(data, p + 4, 4)
		var start := p + 8
		var end := mini(start + len, data.size())
		if id == "COMM" and len >= 18:
			channels = _be(data, start, 2)
			frames = _be(data, start + 2, 4)
			bits = _be(data, start + 6, 2)
			var e := ((data[start + 8] & 0x7F) << 8) | data[start + 9]
			var m := (_be(data, start + 10, 8) >> 11) & 0x1FFFFFFFFFFFFF  # logical shift: the top bit is set
			rate = int(float(m) * pow(2.0, e - 16383 - 52))
		elif id == "SSND" and len >= 8:
			var at := start + 8 + _be(data, start, 4)
			samples = data.slice(mini(at, end), end)
		p = start + len + (len & 1)
	if channels < 1 or channels > 2 or rate <= 0 or samples.is_empty():
		return null
	var stream := AudioStreamWAV.new()
	stream.mix_rate = rate
	stream.stereo = channels == 2
	var pcm := PackedByteArray()
	match bits:
		8:
			stream.format = AudioStreamWAV.FORMAT_8_BITS
			pcm = samples
		16:
			stream.format = AudioStreamWAV.FORMAT_16_BITS
			for i in range(0, samples.size() - 1, 2):
				pcm.append(samples[i + 1])
				pcm.append(samples[i])
		24:
			stream.format = AudioStreamWAV.FORMAT_16_BITS
			for i in range(0, samples.size() - 2, 3):
				pcm.append(samples[i + 2])
				pcm.append(samples[i + 1])
		_:
			return null
	stream.data = pcm
	return stream


# --- Unreal .pak (versions 3 to 9) and Quake PAK -------------------------------------------------
# Unreal: the footer sits at the end (magic E1 12 6F 5A), the index lists each
# entry's name and header, and each entry has its own header before its data.
# Uncompressed and zlib entries are read; encrypted indexes, versions 1-2 and 10+
# (path-hash index) are reported, not read. Layout from the public format notes
# (AstroTechies/unrealmodding, MIT), written here.
# Quake: "PACK", a directory of 64-byte records (name, offset, size).

const UNREAL_PAK_MAGIC := [0xE1, 0x12, 0x6F, 0x5A]
const PAK_MAX_ENTRY := 256 * 1024 * 1024


func _list_pak(state: Dictionary, path: String, prefix: String, depth: int) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var total := file.get_length()
	if total >= 12 and file.get_buffer(4) == PackedByteArray([0x50, 0x41, 0x43, 0x4B]):
		_list_quake_pak(state, file, prefix, depth)
		return
	var magic_off := 0
	for off in [0x2C, 0xAC, 0xCC, 0xCD]:
		if total < off:
			continue
		file.seek(total - off)
		if file.get_buffer(4) == PackedByteArray(UNREAL_PAK_MAGIC):
			magic_off = off
	if magic_off == 0:
		state["problems"].append("%s isn't a pak this can read" % prefix.trim_suffix("!/"))
		return
	file.seek(total - magic_off + 4)
	var version := file.get_32()
	var index_off := file.get_64()
	var index_size := file.get_64()
	file.seek(file.get_position() + 20)  # index hash
	if version == 9:
		file.seek(file.get_position() + 1)  # frozen index flag
	var names := []
	if version >= 8:
		for k in 5:
			var raw := file.get_buffer(32)
			names.append(raw.slice(0, raw.find(0)).get_string_from_ascii() if raw.find(0) >= 0 else raw.get_string_from_ascii())
	if version < 3 or version > 9:
		state["problems"].append("%s is pak version %d, not read yet" % [prefix.trim_suffix("!/"), version])
		return
	if version >= 4:
		file.seek(total - magic_off - 1)
		if file.get_8() != 0:
			state["problems"].append("%s has an encrypted index, not read" % prefix.trim_suffix("!/"))
			return
	if index_off <= 0 or index_off + index_size > total:
		state["problems"].append("%s has an index this can't read" % prefix.trim_suffix("!/"))
		return
	file.seek(index_off)
	_pak_fstring(file)  # mount point
	var count := file.get_32()
	for i in count:
		if _cancel or state["entries"].size() >= MAX_ENTRIES:
			break
		var name := _pak_fstring(file)
		var h := _pak_header(file, version, names)
		if h.is_empty():
			state["problems"].append("%s has an entry header this can't read" % prefix.trim_suffix("!/"))
			break
		name = name.trim_prefix("/")
		var next := file.get_position()  # reading an entry's data moves the cursor; the index walk resumes here
		_add_pak_entry(state, file, path, prefix, name, h, depth)
		file.seek(next)


# An FString: a 32-bit count, then ASCII (positive, with the NUL) or UTF-16 (negative).
func _pak_fstring(file: FileAccess) -> String:
	var n := file.get_32()
	if n >= 0x80000000:
		n = n - 0x100000000
	if n == 0:
		return ""
	if n > 0 and n <= 65536:
		var raw := file.get_buffer(n)
		return raw.slice(0, raw.find(0) if raw.find(0) >= 0 else raw.size()).get_string_from_utf8()
	if n < 0 and -n <= 65536:
		var raw16 := file.get_buffer(-n * 2)
		return raw16.slice(0, raw16.size() - 2).get_string_from_utf16()
	return ""


# One entry's header (the same in the index and before the data): offset, sizes,
# method, the hash, and for versions 3+ the compression blocks. Returns {} when broken.
func _pak_header(file: FileAccess, version: int, names: Array) -> Dictionary:
	var hdr_at := file.get_position()
	var h := {"offset": file.get_64(), "comp": file.get_64(), "size": file.get_64(), "blocks": [], "block_size": 0}
	var method_num := file.get_32()
	file.seek(file.get_position() + 20)
	h["method"] = _pak_method(method_num, version, names)
	if h["method"] == "unknown":
		return {}
	if version >= 3 and h["method"] != "":
		var count := file.get_32()
		if count > 1000000:
			return {}
		for i in count:
			var start := file.get_64()
			var end := file.get_64()
			if version < 5:
				start -= h["offset"]
			h["blocks"].append([start, end])
	if version >= 3:
		file.seek(file.get_position() + 1)  # encrypted flag
		h["block_size"] = file.get_32()
	h["hdr_len"] = file.get_position() - hdr_at  # the same header sits in front of the entry's data
	return h


func _pak_method(num: int, version: int, names: Array) -> String:
	if version >= 8:
		if num == 0:
			return ""
		if num <= 5 and names.size() >= num and names[num - 1] == "Zlib":
			return "Zlib"
		return "unknown"
	return "Zlib" if num == 1 or num == 0x10 or num == 0x20 else ""


func _add_pak_entry(state: Dictionary, file: FileAccess, path: String, prefix: String, name: String, h: Dictionary, depth: int) -> void:
	var size: int = h["size"]
	if size < 0 or size > PAK_MAX_ENTRY:
		state["problems"].append("%s%s is too big or broken, not read" % [prefix, name])
		return
	var data: PackedByteArray
	var data_at: int = h["offset"] + h["hdr_len"]
	var entry := {"n": prefix + name, "size": size, "how": "range", "path": path, "inner": "", "off": data_at, "len": size}
	if h["method"] == "":
		file.seek(data_at)
		var head := file.get_buffer(mini(size, 512))
		var sniffed := _sniff(head, name.get_extension().to_lower())
		entry["kind"] = sniffed[0]
		entry["ext"] = sniffed[1]
	else:
		data = _pak_unpack(file, h, size)
		if data.size() != size:
			state["problems"].append("%s%s didn't unpack" % [prefix, name])
			return
		var sniffed2 := _sniff(data.slice(0, 512), name.get_extension().to_lower())
		entry["kind"] = sniffed2[0]
		entry["ext"] = sniffed2[1]
		entry["how"] = "file"
		entry["path"] = _tmp_file(state, data)
		entry["off"] = 0
		entry["len"] = size
	_add_entry(state, entry, depth)


# A compressed entry's bytes: its zlib blocks, joined, in the order they sit after the header.
func _pak_unpack(file: FileAccess, h: Dictionary, size: int) -> PackedByteArray:
	var out := PackedByteArray()
	for b in h["blocks"]:
		file.seek(h["offset"] + b[0])  # block starts are relative to the entry's header (version 5+)
		var raw := file.get_buffer(b[1] - b[0])
		var want := mini(h["block_size"], size - out.size())
		if want <= 0:
			break
		out.append_array(zlib_inflate(raw, want))
	return out.slice(0, size)


# zlib data (2-byte header, Adler-32 at the end) inflated to n bytes; empty when broken.
func zlib_inflate(raw: PackedByteArray, n: int) -> PackedByteArray:
	if raw.size() < 6 or n <= 0:
		return PackedByteArray()
	return raw.decompress(n, FileAccess.COMPRESSION_DEFLATE)  # Godot's DEFLATE is the zlib format, header included


# Quake's PAK: 12-byte header (PACK, directory offset and length), then 64-byte
# records: a 56-byte name, the offset and the size. Stored, not compressed.
func _list_quake_pak(state: Dictionary, file: FileAccess, prefix: String, depth: int) -> void:
	file.seek(4)
	var dir_off := file.get_32()
	var dir_len := file.get_32()
	var count := dir_len / 64
	if dir_off + dir_len > file.get_length():
		state["problems"].append("%s has a directory this can't read" % prefix.trim_suffix("!/"))
		return
	var path := file.get_path()
	for i in count:
		if _cancel or state["entries"].size() >= MAX_ENTRIES:
			break
		file.seek(dir_off + i * 64)
		var raw := file.get_buffer(56)
		var name := raw.slice(0, raw.find(0) if raw.find(0) >= 0 else 56).get_string_from_utf8()
		var off := file.get_32()
		var size := file.get_32()
		if off + size > file.get_length():
			state["problems"].append("%s%s is out of range" % [prefix, name])
			continue
		file.seek(off)
		var head := file.get_buffer(mini(size, 512))
		var sniffed := _sniff(head, name.get_extension().to_lower())
		_add_entry(state, {"n": prefix + name, "size": size, "kind": sniffed[0], "ext": sniffed[1], "how": "range", "path": path, "inner": "", "off": off, "len": size}, depth)


# --- FMOD sound banks (FSB5) ----------------------------------------------------------------
# A header (60 bytes, version 1; 64 for version 0), a table of samples (frequency, channels,
# data offset, sample count and optional chunks), an optional name table, then the audio.
# Uncompressed PCM (8, 16, 24, 32 bit and float) is written out as WAV. Vorbis, XMA, ATRAC9,
# MPEG and the other codecs are reported, not converted. Layout from the public format notes.
const FSB_RATES := [0, 8000, 11000, 11025, 16000, 22050, 24000, 32000, 44100, 48000]
const FSB_CODECS := ["none", "PCM8", "PCM16", "PCM24", "PCM32", "PCMFLOAT", "GCADPCM", "IMAADPCM", "VAG", "HEVAG", "XMA", "MPEG", "CELT", "AT9", "XWMA", "VORBIS"]


func _list_fsb(state: Dictionary, path: String, prefix: String, depth: int) -> void:
	var label := prefix.trim_suffix("!/")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var total := file.get_length()
	if total < 60:
		state["problems"].append("%s is too short to be an FSB" % label)
		return
	file.seek(4)
	var version := file.get_32()
	if version > 1:
		state["problems"].append("%s is FSB version %d, not read" % [label, version])
		return
	var header_size := 60 if version == 1 else 64
	var count := file.get_32()
	var sh_size := file.get_32()
	var nt_size := file.get_32()
	var data_size := file.get_32()
	var mode := file.get_32()
	var data_base := header_size + sh_size + nt_size
	if count <= 0 or data_base + data_size > total or sh_size < count * 8:
		state["problems"].append("%s has a header this can't read" % label)
		return
	if mode < 1 or mode > 5:
		var what: String = FSB_CODECS[mode] if mode < FSB_CODECS.size() else "codec %d" % mode
		state["problems"].append("%s is %s, not read (only PCM is converted)" % [label, what])
		return
	var bytes_per: int = [1, 2, 3, 4, 4][mode - 1]
	file.seek(header_size)
	var hdr := file.get_buffer(sh_size)
	var names := _fsb_names(file, header_size + sh_size, nt_size, count)
	var p := 0
	for i in mini(count, MAX_ENTRIES):
		if p + 8 > hdr.size():
			break
		var bits := hdr.decode_u64(p)
		p += 8
		var rate: int = FSB_RATES[(bits >> 1) & 0xF] if ((bits >> 1) & 0xF) < FSB_RATES.size() else 0
		var channels := 2 if (bits >> 5) & 1 else 1
		var at := (bits >> 6) & 0xFFFFFFF  # data offset, in 16-byte units from the audio start
		var frames := (bits >> 34) & 0x3FFFFFFF
		var more := bits & 1
		while more == 1 and p + 4 <= hdr.size():
			var cw := hdr.decode_u32(p)
			p += 4
			var ctype := (cw >> 25) & 0x7F
			var csize := (cw >> 1) & 0xFFFFFF
			if ctype == 1 and csize >= 1 and p < hdr.size():
				channels = hdr[p]
			elif ctype == 2 and csize >= 4 and p + 4 <= hdr.size():
				rate = hdr.decode_u32(p)
			p += csize
			more = cw & 1
		var name: String = names[i] if i < names.size() and names[i] != "" else "sample_%04d" % i
		var start := at * 16
		var size := frames * channels * bytes_per
		if start + size > data_size or frames <= 0:
			state["problems"].append("%s%s is out of range, not read" % [label + "!/", name])
			continue
		file.seek(data_base + start)
		var pcm := file.get_buffer(size)
		if mode == 1:
			for k in pcm.size():  # FMOD stores 8-bit samples signed; WAV wants unsigned
				pcm[k] = pcm[k] ^ 0x80
		var wav := _fsb_wav(pcm, channels, maxi(rate, 1), bytes_per * 8, mode == 5)
		var tmp := _tmp_file(state, wav)
		_add_entry(state, {"n": prefix + name + ".wav", "size": wav.size(), "kind": "sound", "ext": "wav", "how": "file", "path": tmp, "inner": "", "off": 0, "len": wav.size()}, depth)


func _fsb_names(file: FileAccess, at: int, size: int, count: int) -> Array:
	var out := []
	if size <= 0:
		return out
	file.seek(at)
	var table := file.get_buffer(size)
	for i in mini(count, size / 4):
		var off := table.decode_u32(i * 4)
		if off >= size:
			out.append("")
			continue
		var end := table.find(0, off)
		out.append(table.slice(off, end if end >= 0 else size).get_string_from_utf8())
	return out


func _fsb_wav(pcm: PackedByteArray, channels: int, rate: int, bits: int, float_fmt: bool) -> PackedByteArray:
	var block := channels * bits / 8
	var head := PackedByteArray()
	head.resize(44)
	head.encode_u8(0, 0x52); head.encode_u8(1, 0x49); head.encode_u8(2, 0x46); head.encode_u8(3, 0x46)  # RIFF
	head.encode_u32(4, 36 + pcm.size())
	var tag := "WAVEfmt ".to_ascii_buffer()
	for k in 8: head[8 + k] = tag[k]
	head.encode_u32(16, 16)
	head.encode_u16(20, 3 if float_fmt else 1)
	head.encode_u16(22, channels)
	head.encode_u32(24, rate)
	head.encode_u32(28, rate * block)
	head.encode_u16(32, block)
	head.encode_u16(34, bits)
	head.encode_u8(36, 0x64); head.encode_u8(37, 0x61); head.encode_u8(38, 0x74); head.encode_u8(39, 0x61)  # data
	head.encode_u32(40, pcm.size())
	head.append_array(pcm)
	return head


# A Godot .pck pack (format 2, the layout Godot 4 writes): a header with the
# base of its file data and its directory, then each file's path, offset
# (from the base), size and flags. Encrypted files are listed but not read.
func _list_pck(state: Dictionary, path: String, prefix: String, depth: int) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 104:
		return
	file.seek(4)
	if file.get_32() != 2:
		state["problems"].append("%s is a Godot pack this can't read yet" % prefix.trim_suffix("!/"))
		return
	file.seek(24)
	var base := file.get_64()
	var dir := file.get_64()
	file.seek(dir)
	var count := file.get_32()
	for i in count:
		if _cancel or state["entries"].size() >= MAX_ENTRIES or file.get_position() >= file.get_length():
			break
		var name_len := file.get_32()
		if name_len == 0 or name_len > 4096:
			break
		var name := file.get_buffer(name_len).get_string_from_utf8()
		file.seek(file.get_position() + (4 - name_len % 4) % 4)
		var offset := file.get_64()
		var size := file.get_64()
		file.seek(file.get_position() + 16)  # md5
		var flags := file.get_32()
		name = name.trim_prefix("res://").trim_prefix("/")
		var at := base + offset
		if flags & 1 or at + size > file.get_length() or size < 0:
			state["problems"].append("%s%s is encrypted or out of range, not read" % [prefix, name])
			_add_entry(state, {"n": prefix + name, "size": maxi(size, 0), "kind": "other", "ext": name.get_extension().to_lower(), "how": "range", "path": path, "inner": "", "off": 0, "len": 0}, depth)
			continue
		var head := PackedByteArray()
		var resume := file.get_position()
		file.seek(at)
		head = file.get_buffer(mini(size, 512))
		file.seek(resume)
		var sniffed := _sniff(head, name.get_extension().to_lower())
		_add_entry(state, {"n": prefix + name, "size": size, "kind": sniffed[0], "ext": sniffed[1], "how": "range", "path": path, "inner": "", "off": at, "len": size}, depth)


# A zip's files with their sizes, from its central directory; ZIPReader's
# list (no sizes) when that can't be read (zip64, damaged).
func _list_zip(state: Dictionary, path: String, prefix: String, depth: int) -> void:
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		state["problems"].append("%s isn't a zip Godot can open" % prefix.trim_suffix("!/"))
		return
	var sizes := _zip_sizes(path)
	for inner in zip.get_files():
		if _cancel or state["entries"].size() >= MAX_ENTRIES:
			break
		if inner.ends_with("/"):
			continue
		var ext := inner.get_extension().to_lower()
		var size: int = sizes.get(inner, -1)
		var sniffed: Array
		if EXT_KIND.has(ext) and ext != "obb":
			sniffed = [EXT_KIND[ext], _ext_family(ext)]
		else:  # no name to go by: look at its first bytes
			var data := zip.read_file(inner)
			size = data.size()
			sniffed = _sniff(data.slice(0, 512), ext)
		_add_entry(state, {"n": prefix + inner, "size": size, "kind": sniffed[0], "ext": sniffed[1], "how": "zip", "path": path, "inner": inner, "off": 0, "len": size}, depth)
	zip.close()


func _zip_sizes(path: String) -> Dictionary:
	var out := {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return out
	var length := file.get_length()
	var back := mini(length, 65557)
	file.seek(length - back)
	var tail := file.get_buffer(back)
	var at := -1
	for i in range(tail.size() - 22, -1, -1):
		if tail[i] == 0x50 and tail[i + 1] == 0x4B and tail[i + 2] == 0x05 and tail[i + 3] == 0x06:
			at = i
			break
	if at == -1:
		return out
	var count := tail.decode_u16(at + 10)
	var cd_size := tail.decode_u32(at + 12)
	var cd_at := tail.decode_u32(at + 16)
	if cd_at + cd_size > length:
		return out
	file.seek(cd_at)
	var cd := file.get_buffer(cd_size)
	var p := 0
	for _i in count:
		if p + 46 > cd.size() or cd.decode_u32(p) != 0x02014B50:
			break
		var size := cd.decode_u32(p + 24)
		var name_len := cd.decode_u16(p + 28)
		var extra_len := cd.decode_u16(p + 30)
		var comment_len := cd.decode_u16(p + 32)
		out[cd.slice(p + 46, p + 46 + name_len).get_string_from_utf8()] = size
		p += 46 + name_len + extra_len + comment_len
	return out


func _list_tar(state: Dictionary, path: String, prefix: String, depth: int) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var long_name := ""
	while file.get_position() + 512 <= file.get_length():
		if _cancel or state["entries"].size() >= MAX_ENTRIES:
			break
		var header := file.get_buffer(512)
		if header.count(0) == 512:
			break
		var entry_name := _text(header.slice(0, 100))
		var size := _octal(header.slice(124, 136))
		var type := char(header[156]) if header[156] != 0 else "0"
		var magic := header.slice(257, 262).get_string_from_ascii()
		if magic == "ustar":
			var pre := _text(header.slice(345, 500))
			if not pre.is_empty():
				entry_name = pre + "/" + entry_name
		var data_at := file.get_position()
		if type == "L":  # GNU long name: the next entry's name
			long_name = file.get_buffer(size).get_string_from_utf8()
		elif type in ["0", "7"]:
			if not long_name.is_empty():
				entry_name = long_name
			long_name = ""
			var head := file.get_buffer(mini(size, 512))
			var sniffed := _sniff(head, entry_name.get_extension().to_lower())
			_add_entry(state, {"n": prefix + entry_name, "size": size, "kind": sniffed[0], "ext": sniffed[1], "how": "range", "path": path, "inner": "", "off": data_at, "len": size}, depth)
		file.seek(data_at + ((size + 511) / 512) * 512)


# A NUL-ended name field as text.
func _text(field: PackedByteArray) -> String:
	var end := field.find(0)
	return (field if end == -1 else field.slice(0, end)).get_string_from_utf8()


func _octal(field: PackedByteArray) -> int:
	var out := 0
	for b in field:
		if b >= 0x30 and b <= 0x37:
			out = out * 8 + (b - 0x30)
		elif out > 0 or (b != 0x20 and b != 0):
			break
	return out


# What a file is, from its first bytes (its name when they don't say):
# [kind, family] where family is the loader to use (png, jpg, zip, ogg...).
func _sniff(head: PackedByteArray, ext: String) -> Array:
	var n := head.size()
	if n >= 8 and head[0] == 0x89 and head[1] == 0x50 and head[2] == 0x4E and head[3] == 0x47:
		return ["image", "png"]
	if n >= 3 and head[0] == 0xFF and head[1] == 0xD8 and head[2] == 0xFF:
		return ["image", "jpg"]
	if n >= 12 and _ascii(head, 0, 4) == "RIFF":
		match _ascii(head, 8, 4):
			"WEBP":
				return ["image", "webp"]
			"WAVE":
				return ["sound", "wav"]
	if n >= 4 and _ascii(head, 0, 4) == "DDS ":
		return ["image", "dds"]
	if n >= 4 and head[0] == 0xAB and _ascii(head, 1, 3) == "KTX":
		return ["image", "ktx"]
	if n >= 4 and _ascii(head, 0, 4) == "GDPC":
		return ["archive", "pck"]
	if n >= 6 and head.slice(0, 6) == PackedByteArray([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]):
		return ["archive", "7z"]
	if ext == "pak" or (n >= 4 and _ascii(head, 0, 4) == "PACK"):
		return ["archive", "pak"]
	if n >= 4 and _ascii(head, 0, 4) == "FSB5":
		return ["archive", "fsb"]
	if n >= 128 and head[0] == 0x0A and head[2] == 1 and head[1] in [0, 2, 3, 4, 5]:
		return ["image", "pcx"]
	if n >= 12 and _ascii(head, 0, 4) == "FORM":
		return ["image", "iff"] if _ascii(head, 8, 4) == "ILBM" else (["sound", "aiff"] if _ascii(head, 8, 4) == "AIFF" else ["other", "form"])
	if n >= 4 and _ascii(head, 0, 4) == "VAGp":
		return ["sound", "vag"]
	if n >= 4 and _ascii(head, 0, 4) == "fLaC":
		return ["other", "flac"]
	if n >= 17 and _ascii(head, 0, 17) == "Extended Module: ":
		return ["other", "xm"]
	if n >= 48 and _ascii(head, 44, 4) == "SCRM":
		return ["other", "s3m"]
	if n >= 4 and _ascii(head, 0, 4) == "MSCF":
		return ["other", "cab"]
	if n >= 4 and _ascii(head, 0, 4) == "IDP2":
		return ["model", "md2"]
	if n >= 4 and _ascii(head, 0, 4) == "IDP3":
		return ["model", "md3"]
	if n >= 4 and _ascii(head, 0, 4) == "ply\n":
		return ["model", "ply"]
	if n >= 2 and head[0] == 0x4D and head[1] == 0x4D:
		return ["model", "3ds"]
	if n >= 9 and head.get_string_from_utf8().contains("<COLLADA"):
		return ["model", "dae"]
	if n >= 8 and _ascii(head, 0, 7) == "UnityFS" and head[7] == 0:
		return ["archive", "unity"]
	if n >= 16 and head.slice(0, 4) == PackedByteArray(ASTC_MAGIC):
		return ["image", "astc"]
	if n >= 16 and _ascii(head, 0, 4) == "PKM ":
		return ["image", "pkm"]
	if n >= 52 and head.decode_u32(0) == PVR_MAGIC:
		return ["image", "pvr"]
	if n >= 4 and _ascii(head, 0, 4) == "OggS":
		# Vorbis plays; another codec in Ogg (Opus) is listed as other
		return ["sound", "ogg"] if head.slice(0, mini(n, 64)).get_string_from_ascii().contains("vorbis") else ["other", "ogg"]
	if n >= 3 and (_ascii(head, 0, 3) == "ID3" or (ext == "mp3" and head[0] == 0xFF and (head[1] & 0xE0) == 0xE0)):
		return ["sound", "mp3"]
	if n >= 4 and _ascii(head, 0, 4) == "glTF":
		return ["model", "glb"]
	if n >= 18 and _ascii(head, 0, 18) == "Kaydara FBX Binary":
		return ["model", "fbx"]
	if n >= 4 and head[0] == 0x50 and head[1] == 0x4B and (head[2] == 0x03 or head[2] == 0x05) and (head[3] == 0x04 or head[3] == 0x06):
		return ["archive", "zip"]
	if n >= 2 and head[0] == 0x1F and head[1] == 0x8B:
		return ["archive", "gz"]
	if n >= 262 and _ascii(head, 257, 5) == "ustar":
		return ["archive", "tar"]
	if n >= 2 and head[0] == 0x42 and head[1] == 0x4D and ext == "bmp":
		return ["image", "bmp"]
	if EXT_KIND.has(ext) and not EXT_KIND[ext] in ["archive"]:
		return [EXT_KIND[ext], _ext_family(ext)]
	return ["other", ext]


func _ext_family(ext: String) -> String:
	match ext:
		"jpeg":
			return "jpg"
		"ktx2":
			return "ktx"
		"apk", "jar", "obb", "pk3", "aab":
			return "zip"
		"tgz":
			return "gz"
	return ext


func _ascii(data: PackedByteArray, from: int, count: int) -> String:
	if from + count > data.size():
		return ""
	return data.slice(from, from + count).get_string_from_ascii()


# Sprites listed by a TexturePacker JSON atlas (hash or array layout), as
# [{name, rect: Rect2i, rotated}]; [] when the text isn't one. The rect is the
# frame in the picture. A rotated frame is stored turned 90 degrees.
func atlas_sprites(text: String, picture := "") -> Array:
	var data = JSON.parse_string(text)
	if data is Dictionary and data.get("textures") is Array:
		return _tpsheet_sprites(data, picture)
	if not data is Dictionary or not data.has("frames"):
		return []
	var frames = data["frames"]
	var items := []
	if frames is Dictionary:
		for name in frames:
			items.append([str(name), frames[name]])
	elif frames is Array:
		for f in frames:
			if f is Dictionary:
				items.append([str(f.get("filename", "")), f])
	var sprites := []
	for item in items:
		var f = item[1]
		var r = f.get("frame") if f is Dictionary else null
		if not r is Dictionary or not (r.has("x") and r.has("y") and r.has("w") and r.has("h")):
			continue
		var size := Vector2i(int(r["w"]), int(r["h"]))
		if size.x <= 0 or size.y <= 0:
			continue
		sprites.append({"name": item[0], "rect": Rect2i(Vector2i(int(r["x"]), int(r["y"])), size), "rotated": bool(f.get("rotated", false))})
	return sprites


# Godot's .tpsheet (the TexturePacker plugin's layout): sprites listed under
# each texture; the picture's own file name picks the texture. A rotated
# sprite is stored turned 90 degrees, as in the JSON layout.
func _tpsheet_sprites(data: Dictionary, picture: String) -> Array:
	var sprites := []
	for texture in data["textures"]:
		if not texture is Dictionary or not texture.get("sprites") is Array:
			continue
		if not picture.is_empty() and str(texture.get("image", "")).get_file() != picture.get_file():
			continue
		for sprite in texture["sprites"]:
			if not sprite is Dictionary or not sprite.get("region") is Dictionary:
				continue
			var r: Dictionary = sprite["region"]
			if not (r.has("x") and r.has("y") and r.has("w") and r.has("h")):
				continue
			var size := Vector2i(int(r["w"]), int(r["h"]))
			if size.x <= 0 or size.y <= 0:
				continue
			sprites.append({"name": str(sprite.get("filename", "")), "rect": Rect2i(Vector2i(int(r["x"]), int(r["y"])), size), "rotated": bool(sprite.get("rotated", false))})
	return sprites


# --- Carving: pictures and sounds hidden inside files it doesn't know -----------------------------

func _carve(state: Dictionary, entry: Dictionary) -> void:
	if entry["size"] < 64 or entry["size"] > MAX_CARVE_FILE:
		return
	var real := _real_file(state, entry)
	if real.is_empty():
		return
	var file := FileAccess.open(real, FileAccess.READ)
	if file == null:
		return
	var base := 0 if entry["how"] != "range" or real != entry["path"] else int(entry["off"])
	var length: int = entry["len"] if entry["how"] == "range" and real == entry["path"] else file.get_length()
	var found := 0
	var at := 0
	while at < length and not _cancel and found < MAX_CARVED:
		file.seek(base + at)
		var chunk := file.get_buffer(mini(CARVE_CHUNK + 16, length - at))
		var limit := mini(chunk.size(), CARVE_CHUNK)
		var next := at + limit
		var skip_to := at
		for off in _signatures(chunk, limit):
			var where: int = at + off
			if where < skip_to:
				continue  # inside the last thing found
			var hit := _carved_size(file, chunk, off, base + where, base + length)
			if hit[1] <= 0:
				continue
			found += 1
			var family: String = hit[0]
			state["entries"].append({"n": "%s#%06x.%s" % [entry["n"], where, family], "size": hit[1], "kind": "sound" if family in ["wav", "ogg"] else "image",
				"ext": family, "how": "range", "path": real, "inner": "", "off": base + where, "len": hit[1]})
			if found >= MAX_CARVED:
				break
			skip_to = where + hit[1]
			if skip_to > next:
				next = skip_to  # it runs past this chunk: go on after it
				break
		at = maxi(next, at + 1)


# Where in chunk[0, limit) a picture or sound might start, in order: found
# with the engine's own text search on the chunk as hex (quick even for
# hundreds of MB), only at whole bytes.
func _signatures(chunk: PackedByteArray, limit: int) -> Array:
	var hex := chunk.hex_encode()
	var out := []
	for mark in ["89504e470d0a1a0a", "ffd8ff", "52494646", "4f676753"]:
		var from := 0
		while true:
			var i := hex.find(mark, from)
			if i == -1 or i / 2 >= limit:
				break
			if i % 2 == 0:
				out.append(i / 2)
			from = i + 1
	out.sort()
	return out


# [family, size] of what starts at chunk[off] (size 0 when nothing does).
func _carved_size(file: FileAccess, chunk: PackedByteArray, off: int, from: int, end: int) -> Array:
	match chunk[off]:
		0x89:
			return ["png", _png_size(file, from, end)]
		0xFF:
			return ["jpg", _jpg_size(file, from, end)]
		0x52:
			var riff_type := _ascii(chunk, off + 8, 4)
			if not riff_type in ["WAVE", "WEBP"] or off + 8 > chunk.size():
				return ["", 0]
			var riff := chunk.decode_u32(off + 4) + 8
			return ["wav" if riff_type == "WAVE" else "webp", riff if from + riff <= end else 0]
		0x4F:
			return ["ogg", _ogg_size(file, from, end)]
	return ["", 0]


# A PNG's length, walking its chunks to IEND; 0 when it isn't one.
func _png_size(file: FileAccess, from: int, end: int) -> int:
	var p := from + 8
	while p + 12 <= end:
		file.seek(p)
		var header := file.get_buffer(8)
		var length := (header[0] << 24) | (header[1] << 16) | (header[2] << 8) | header[3]
		var type := header.slice(4, 8).get_string_from_ascii()
		if length < 0 or length > end - p:
			return 0
		p += 12 + length
		if type == "IEND":
			return p - from
		if type.length() != 4:
			return 0
	return 0


# A JPEG's length: its segments, then the coded data to the end marker.
func _jpg_size(file: FileAccess, from: int, end: int) -> int:
	var p := from + 2
	while p + 4 <= end:
		file.seek(p)
		var marker := file.get_buffer(4)
		if marker[0] != 0xFF:
			return 0
		var kind := marker[1]
		if kind == 0xD9:
			return p + 2 - from
		if kind >= 0xD0 and kind <= 0xD7 or kind == 0x01:
			p += 2
			continue
		var length := (marker[2] << 8) | marker[3]
		if length < 2:
			return 0
		p += 2 + length
		if kind == 0xDA:  # start of scan: coded data runs to the next real marker
			while p < end:
				file.seek(p)
				var data := file.get_buffer(mini(65536, end - p))
				var k := data.find(0xFF)
				while k != -1 and k < data.size() - 1:
					var after := data[k + 1]
					if after != 0x00 and not (after >= 0xD0 and after <= 0xD7):
						break
					k = data.find(0xFF, k + 1)
				if k != -1 and k < data.size() - 1:
					p += k
					break
				p += maxi(1, data.size() - 1)
	return 0


# An Ogg stream's length: its pages, to the one marked last; 0 when it
# isn't a Vorbis stream that starts here.
func _ogg_size(file: FileAccess, from: int, end: int) -> int:
	var p := from
	var first := true
	while p + 27 <= end:
		file.seek(p)
		var header := file.get_buffer(27)
		if header.slice(0, 4).get_string_from_ascii() != "OggS":
			return 0
		var flags := header[5]
		if first and (flags & 0x02) == 0:
			return 0  # not the start of a stream
		var segments := header[26]
		var table := file.get_buffer(segments)
		var body := 0
		for s in table:
			body += s
		if first:
			var packet := file.get_buffer(mini(body, 8))
			if packet.slice(1, 7).get_string_from_ascii() != "vorbis":
				return 0
		first = false
		p += 27 + segments + body
		if p > end:
			return 0
		if flags & 0x04:
			return p - from
	return 0


func _extract_job(all: Array, chosen: Array, folder: String) -> Dictionary:
	var count := 0
	var failed := 0
	var problems := PackedStringArray()
	for i in chosen:
		if _cancel:
			problems.append("stopped")
			break
		var e: Dictionary = all[i]
		var path := folder + "/" + _safe_path(e["n"], e["ext"])
		var data := bytes(e)
		if data.is_empty() and e["size"] != 0:
			failed += 1
			problems.append("couldn't read " + e["n"])
			continue
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var out := FileAccess.open(path, FileAccess.WRITE)
		if out == null:
			failed += 1
			problems.append("couldn't write " + path)
			continue
		out.store_buffer(data)
		out.close()
		count += 1
	return {"count": count, "failed": failed, "folder": folder, "problems": problems}


func _thumbs_job(work: Array) -> Dictionary:
	var made := []
	var failed := []
	for item in work:
		if _cancel:
			break
		var image := _image(bytes(item["entry"]), item["entry"]["ext"])
		if image == null:
			failed.append(item["path"])
			continue
		var longest := maxi(image.get_width(), image.get_height())
		if longest > THUMB_PX:
			image.resize(maxi(1, image.get_width() * THUMB_PX / longest), maxi(1, image.get_height() * THUMB_PX / longest), Image.INTERPOLATE_BILINEAR)
		if image.save_png(item["path"]) == OK:
			made.append(item["path"])
		else:
			failed.append(item["path"])
	return {"made": made, "failed": failed}


# --- Reading pictures and sounds --------------------------------------------------------------

func _image(data: PackedByteArray, family: String) -> Image:
	if data.is_empty():
		return null
	var sniffed := _sniff(data.slice(0, 512), family)
	if sniffed[0] == "image":
		family = sniffed[1]  # its bytes say better than its name
	if family in ["astc", "pkm", "pvr"]:
		return container_image(data)
	if family == "pcx":
		return pcx_image(data)
	if family == "iff":
		return ilbm_image(data)
	var image := Image.new()
	var loaded := ERR_FILE_UNRECOGNIZED
	match family:
		"png":
			loaded = image.load_png_from_buffer(data)
		"jpg":
			loaded = image.load_jpg_from_buffer(data)
		"webp":
			loaded = image.load_webp_from_buffer(data)
		"bmp":
			loaded = image.load_bmp_from_buffer(data)
		"tga":
			loaded = image.load_tga_from_buffer(data)
		"dds":
			loaded = image.load_dds_from_buffer(data)
		"ktx":
			var ktx2 := ktx2_image(data)
			if ktx2 != null:
				return ktx2
			loaded = image.load_ktx_from_buffer(data)
	if loaded != OK or image.is_empty():
		return null
	if image.is_compressed() and image.decompress() != OK:
		return null
	return image


# KTX2 (Khronos spec 2.0): the first mip level of a 2D texture, as an Image.
# Reads uncompressed RGB/RGBA/RG/R, BC1, BC3 and BC7 (decoded to RGBA), with
# no supercompression or zstd. null for anything else (BGRA, Basis, zlib,
# cube maps, arrays, 3D). Mip levels after the first are not loaded yet.
const KTX2_ID := [0xAB, 0x4B, 0x54, 0x58, 0x20, 0x32, 0x30, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A]
# vkFormat: [Image format, bytes per pixel (or per 4x4 block), block compressed]
const KTX2_FORMATS := {
	9: [Image.FORMAT_R8, 1, false], 16: [Image.FORMAT_RG8, 2, false],
	23: [Image.FORMAT_RGB8, 3, false], 29: [Image.FORMAT_RGB8, 3, false],
	37: [Image.FORMAT_RGBA8, 4, false], 43: [Image.FORMAT_RGBA8, 4, false],
	131: [Image.FORMAT_DXT1, 8, true], 132: [Image.FORMAT_DXT1, 8, true],
	137: [Image.FORMAT_DXT5, 16, true], 138: [Image.FORMAT_DXT5, 16, true],
	145: [Image.FORMAT_BPTC_RGBA, 16, true], 146: [Image.FORMAT_BPTC_RGBA, 16, true],
}
const KTX2_ZSTD := 2


func ktx2_image(data: PackedByteArray) -> Image:
	if data.size() < 80 or data.slice(0, 12) != PackedByteArray(KTX2_ID):
		return null
	var vk := data.decode_u32(12)
	var w := data.decode_u32(20)
	var h := data.decode_u32(24)
	var depth := data.decode_u32(28)
	var layers := data.decode_u32(32)
	var faces := data.decode_u32(36)
	var scheme := data.decode_u32(44)
	if not KTX2_FORMATS.has(vk) or w <= 0 or h <= 0 or w > 16384 or h > 16384:
		return null
	if depth > 1 or layers > 1 or faces != 1:
		return null
	var info: Array = KTX2_FORMATS[vk]
	var offset := data.decode_u64(80)
	var length := data.decode_u64(88)
	var uncompressed := data.decode_u64(96)
	if offset + length > data.size():
		return null
	var bytes := data.slice(offset, offset + length)
	if scheme == KTX2_ZSTD:
		bytes = bytes.decompress(uncompressed, FileAccess.COMPRESSION_ZSTD)
	elif scheme != 0:
		return null
	var expected: int
	if info[2]:
		expected = ceili(w / 4.0) * ceili(h / 4.0) * info[1]
	else:
		expected = w * h * info[1]
	if bytes.size() != expected:
		return null
	var image := Image.create_from_data(w, h, false, info[0], bytes)
	if image == null or image.is_empty():
		return null
	if image.is_compressed() and image.decompress() != OK:
		return null
	return image


# GPU texture containers: ASTC (4x4 and 8x8 blocks), PKM (ETC1 and ETC2, the
# first level), and PVR v3 (ETC1, DXT1, DXT5 pixel formats; the first level,
# taken as the largest). The blocks are decoded by the engine's own
# decompressor. Other block sizes, PVRTC and other PVR pixel formats: null.
const ASTC_MAGIC := [0x13, 0xAB, 0xA1, 0x5C]
const PVR_MAGIC := 0x03525650
const PKM_FORMATS := {0: [Image.FORMAT_ETC, 8], 1: [Image.FORMAT_ETC2_RGB8, 8], 3: [Image.FORMAT_ETC2_RGBA8, 16]}
const PVR_FORMATS := {6: [Image.FORMAT_ETC, 8], 7: [Image.FORMAT_DXT1, 8], 11: [Image.FORMAT_DXT5, 16]}


func container_image(data: PackedByteArray) -> Image:
	var layout = _container_layout(data)
	if layout == null:
		return null
	var bw: int = layout["bw"]
	var bh: int = layout["bh"]
	var ew: int = layout["ew"]
	var eh: int = layout["eh"]
	var need: int = ceili(ew / float(bw)) * ceili(eh / float(bh)) * layout["bytes"]
	if ew <= 0 or eh <= 0 or ew > 16384 or eh > 16384 or data.size() < layout["at"] + need:
		return null
	var image := Image.create_from_data(ew, eh, false, layout["format"], data.slice(layout["at"], layout["at"] + need))
	if image == null or image.is_empty():
		return null
	if image.is_compressed() and image.decompress() != OK:
		return null
	if ew != layout["ow"] or eh != layout["oh"]:
		image = image.get_region(Rect2i(0, 0, layout["ow"], layout["oh"]))
	return image


# [format, block width, block height, bytes per block, data start, extended w, h, real w, h], or null.
func _container_layout(data: PackedByteArray):
	if data.size() >= 16 and data.slice(0, 4) == PackedByteArray(ASTC_MAGIC):
		var bw := data[4]
		var bh := data[5]
		var w := data[7] | (data[8] << 8) | (data[9] << 16)
		var h := data[10] | (data[11] << 8) | (data[12] << 16)
		var fmt := -1
		if bw == 4 and bh == 4:
			fmt = Image.FORMAT_ASTC_4x4
		elif bw == 8 and bh == 8:
			fmt = Image.FORMAT_ASTC_8x8
		else:
			return null
		return {"format": fmt, "bw": bw, "bh": bh, "bytes": 16, "at": 16, "ew": w, "eh": h, "ow": w, "oh": h}
	if data.size() >= 16 and _ascii(data, 0, 4) == "PKM " and (_ascii(data, 4, 2) == "10" or _ascii(data, 4, 2) == "20"):
		var kind := (data[6] << 8) | data[7]
		if not PKM_FORMATS.has(kind):
			return null
		var ew := (data[8] << 8) | data[9]
		var eh := (data[10] << 8) | data[11]
		var ow := (data[12] << 8) | data[13]
		var oh := (data[14] << 8) | data[15]
		return {"format": PKM_FORMATS[kind][0], "bw": 4, "bh": 4, "bytes": PKM_FORMATS[kind][1], "at": 16, "ew": ew, "eh": eh, "ow": ow, "oh": oh}
	if data.size() >= 52 and data.decode_u32(0) == PVR_MAGIC:
		var pixel := data.decode_u32(8)
		var height := data.decode_u32(24)
		var width := data.decode_u32(28)
		var depth := data.decode_u32(32)
		var surfaces := data.decode_u32(36)
		var faces := data.decode_u32(40)
		var meta := data.decode_u32(48)
		if not PVR_FORMATS.has(pixel) or depth > 1 or surfaces > 1 or faces > 1 or width <= 0 or height <= 0:
			return null
		return {"format": PVR_FORMATS[pixel][0], "bw": 4, "bh": 4, "bytes": PVR_FORMATS[pixel][1], "at": 52 + meta, "ew": width, "eh": height, "ow": width, "oh": height}
	return null


func _stream(data: PackedByteArray, family: String) -> AudioStream:
	if data.is_empty():
		return null
	match family:
		"ogg":
			return AudioStreamOggVorbis.load_from_buffer(data)
		"wav":
			return AudioStreamWAV.load_from_buffer(data)
		"mp3":
			var mp3 := AudioStreamMP3.new()
			mp3.data = data
			return mp3
		"vag":
			return vag_stream(data)
		"aiff":
			return aiff_stream(data)
	return null


# --- Names on disk -----------------------------------------------------------------------------

func _out_folder() -> String:
	return _home + "/extract/out/" + _safe_segment(_source)


# A name from inside a source as a path under its out folder: never above
# it ("..", "/" at the start, drive letters), only plain characters, and an
# archive's insides in NAME.d/.
func _safe_path(shown: String, family: String) -> String:
	var parts := PackedStringArray()
	var pieces := shown.replace("\\", "/").split("!/")
	for p in pieces.size():
		var segments := Array(pieces[p].split("/", false)).filter(func(x): return x != "." and x != "..")
		for k in segments.size():
			var last_of_archive: bool = p < pieces.size() - 1 and k == segments.size() - 1
			parts.append(_safe_segment(segments[k]) + (".d" if last_of_archive else ""))
	if parts.is_empty():
		parts.append("file")
	while parts.size() > 12:
		parts.remove_at(0)
	var last := parts[parts.size() - 1]
	if last.get_extension().is_empty() and not family.is_empty() and _ascii_name(family):
		parts[parts.size() - 1] = last + "." + family
	return "/".join(parts)


func _safe_segment(segment: String) -> String:
	var out := ""
	for c in segment:
		out += c if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c in "._- #" else "_"
	out = out.strip_edges().left(MAX_SEGMENT)
	while out.begins_with("."):
		out = "_" + out.substr(1)
	return out if not out.is_empty() else "_"


func _ascii_name(text: String) -> bool:
	return _safe_segment(text) == text and text.length() <= 8


func _key(entry: Dictionary) -> String:
	return (_source + "|" + entry["n"]).md5_text()


func _clear_tmp() -> void:
	var dir := DirAccess.open(_home + "/extract/tmp")
	if dir == null:
		return
	for each in dir.get_files():
		dir.remove(each)


# --- The window -----------------------------------------------------------------------------

func _run(request: Dictionary) -> Dictionary:
	return ctx["server"].run(request)


func _ui() -> SlopitectModule:
	return _lib.module("vrui") if _lib else null


func _panel() -> Dictionary:
	return _run({"cmd": "ui_get", "id_panel": PANEL}).get("panel", {}) if _ui() else {}


func _say(text: String) -> void:
	_status = text
	var ui := _ui()
	if ui != null and ui.has_method("set_text"):
		ui.call("set_text", PANEL, "status", text)


func _on_page(id_panel: String, page: String) -> void:
	if id_panel == PANEL and page != _shown_page:
		_shown_page = page
		_build()


func _show() -> Dictionary:
	var problem := _build("Files" if not _source.is_empty() else "Sources")
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	return _run({"cmd": "ui_show", "id_panel": PANEL, "visible": true})


func _built(tab := "") -> Dictionary:
	var problem := _build(tab)
	return {"ok": true} if problem.is_empty() else {"ok": false, "error": problem}


func _filtered(kind: String, match_text := "") -> Array:
	var out := []
	var low := match_text.to_lower()
	for i in _entries.size():
		var e: Dictionary = _entries[i]
		if (kind.is_empty() or e["kind"] == kind) and (low.is_empty() or e["n"].to_lower().contains(low)):
			out.append(i)
	return out


func _counts() -> Dictionary:
	var out := {}
	for e in _entries:
		out[e["kind"]] = out.get(e["kind"], 0) + 1
	return out


func _page_count(tab: String) -> int:
	var count := sources().size() if tab == "Sources" else _filtered(_kind).size()
	return maxi(1, ceili(count / float(PER_PAGE)))


func _build(open_tab := "") -> String:
	if _ui() == null:
		return "the Extractor window needs vrui.gd"
	if _home.is_empty():
		return _waiting()["error"]
	var panel := _panel()
	if panel.is_empty() and open_tab.is_empty():
		return ""  # not made yet: nothing to refresh
	var tab: String = open_tab if not open_tab.is_empty() else panel.get("page", PAGES[0])
	_shown_page = tab
	var width := COLUMNS * TILE[0] + (COLUMNS - 1) * 0.01
	var elements := _sources_elements(width) + _files_elements(width)
	elements.append({"type": "text", "id": "status", "text": _status, "width": width, "font_size": 24, "color": "muted"})
	var reply: Dictionary
	if panel.is_empty():
		reply = _run({"cmd": "ui_add", "id_panel": PANEL, "title": "Extractor", "place": "front", "chrome": true,
			"pages": PAGES, "page": tab, "layout": "column", "elements": elements})
	else:
		var change := {"cmd": "ui_update", "id_panel": PANEL, "elements": elements}
		if not open_tab.is_empty():
			change["page"] = open_tab
		reply = _run(change)
	if not reply.get("ok", false):
		return "the Extractor window could not be built: %s" % reply.get("error", "?")
	return ""


func _nav(tab: String, key: String, info: String) -> Array:
	return [
		{"type": "button", "id": key + "_prev", "label": "< Prev", "size": NAV_BUTTON, "action": {"cmd": "extract_do", "act": "page", "tab": tab, "page": "prev"}},
		{"type": "text", "id": key + "_info", "text": info, "width": INFO_WIDTH, "font_size": 26, "align": "center", "color": "muted"},
		{"type": "button", "id": key + "_next", "label": "Next >", "size": NAV_BUTTON, "action": {"cmd": "extract_do", "act": "page", "tab": tab, "page": "next"}},
	]


func _sources_elements(width: float) -> Array:
	var all := sources()
	_page["Sources"] = clampi(_page["Sources"], 0, _page_count("Sources") - 1)
	var out := [{"type": "row", "id": "s_top", "page": "Sources", "children": _nav("Sources", "s", "Page %d of %d" % [_page["Sources"] + 1, _page_count("Sources")])}]
	if all.is_empty():
		out.append({"type": "text", "id": "s_empty", "page": "Sources", "width": width, "font_size": 26, "color": "muted",
			"text": "Put an APK, zip or folder in Slopitect/extract/in/ (adb push from the PC), then reopen this window."})
		return out
	var tiles := []
	for i in range(_page["Sources"] * PER_PAGE, mini(all.size(), (_page["Sources"] + 1) * PER_PAGE)):
		var s: Dictionary = all[i]
		var tile := {"type": "button", "id": "s_i%d" % (i % PER_PAGE), "size": TILE,
			"label": ("[%s]" % s["name"] if s["folder"] else s["name"]).left(40),
			"action": {"cmd": "extract_do", "act": "open", "source": s["name"]}}
		if s["name"] == _source:
			tile["color"] = "ok"
		tiles.append(tile)
	out.append({"type": "grid", "id": "s_grid", "page": "Sources", "columns": COLUMNS, "children": tiles})
	return out


func _files_elements(width: float) -> Array:
	if _source.is_empty():
		return [{"type": "text", "id": "f_none", "page": "Files", "width": width, "font_size": 26, "color": "muted", "text": "Open a source from the Sources tab."}]
	var shown := _filtered(_kind)
	_page["Files"] = clampi(_page["Files"], 0, _page_count("Files") - 1)
	var top := _nav("Files", "f", "%d of %d" % [_page["Files"] + 1, _page_count("Files")])
	top.append({"type": "button", "id": "f_kind", "label": KIND_LABELS[_kind], "size": NAV_BUTTON, "color": "accent", "action": {"cmd": "extract_do", "act": "kind"}})
	var tiles := []
	var thumbs := false
	for i in range(_page["Files"] * PER_PAGE, mini(shown.size(), (_page["Files"] + 1) * PER_PAGE)):
		var index: int = shown[i]
		var e: Dictionary = _entries[index]
		var tile := {"type": "button", "id": "f_i%d" % (i % PER_PAGE), "size": TILE, "label": e["n"].get_file().left(40),
			"action": {"cmd": "extract_do", "act": "pick", "index": index}}
		if e["kind"] == "image" and settings["thumbnails"]:
			var thumb := "%s/extract/thumbs/%s.png" % [_home, _key(e)]
			tile["image"] = thumb
			if not FileAccess.file_exists(thumb) and not _thumb_failed.has(thumb):
				_thumb_wanted[index] = true
				thumbs = true
		if index == _picked:
			tile["color"] = "ok"
		tiles.append(tile)
	var actions := [{"type": "button", "id": "f_extract", "label": "Extract " + KIND_LABELS[_kind].to_lower(), "size": [0.16, 0.05], "action": {"cmd": "extract_do", "act": "extract"}}]
	if _picked >= 0 and _picked < _entries.size():
		match _entries[_picked]["kind"]:
			"sound":
				actions.append({"type": "button", "id": "f_play", "label": "Play", "size": NAV_BUTTON, "action": {"cmd": "extract_do", "act": "play"}})
			"image":
				actions.append({"type": "button", "id": "f_texture", "label": "On shape", "size": NAV_BUTTON, "action": {"cmd": "extract_do", "act": "texture"}})
			"model":
				if _entries[_picked]["ext"] in ["glb", "gltf", "fbx"]:
					actions.append({"type": "button", "id": "f_place", "label": "Place", "size": NAV_BUTTON, "action": {"cmd": "extract_do", "act": "place"}})
	if not _cut.is_empty():
		actions.append({"type": "button", "id": "f_cut", "label": "Cut sprites", "size": [0.14, 0.05], "action": {"cmd": "extract_do", "act": "cut"}})
	if _task != -1:
		actions.append({"type": "button", "id": "f_stop", "label": "Stop", "size": NAV_BUTTON, "color": "danger", "action": {"cmd": "extract_do", "act": "stop"}})
	var out := [{"type": "row", "id": "f_top", "page": "Files", "children": top}]
	if tiles.is_empty():
		out.append({"type": "text", "id": "f_empty", "page": "Files", "width": width, "font_size": 26, "color": "muted", "text": "Nothing of this kind in %s." % _source})
	else:
		out.append({"type": "grid", "id": "f_grid", "page": "Files", "columns": COLUMNS, "children": tiles})
	out.append({"type": "row", "id": "f_actions", "page": "Files", "children": actions})
	if thumbs:
		_queue_thumbs.call_deferred()
	return out


func _queue_thumbs() -> void:
	if _task != -1 or _thumb_wanted.is_empty():
		return
	var work := []
	for index in _thumb_wanted:
		if index < _entries.size():
			work.append({"entry": _entries[index], "path": "%s/extract/thumbs/%s.png" % [_home, _key(_entries[index])]})
	_thumb_wanted.clear()
	_start("thumbs", _thumbs_job.bind(work))


# --- Settings ----------------------------------------------------------------------------------

func _load_settings() -> void:
	var saved = _lib.read_json(SETTINGS_PATH)
	if typeof(saved) != TYPE_DICTIONARY:
		return
	for key in DEFAULTS:
		if typeof(saved.get(key)) == TYPE_BOOL:
			settings[key] = saved[key]


func _save_settings() -> void:
	if _lib:
		var problem: String = _lib.write_json(SETTINGS_PATH, settings, "\t")
		if not problem.is_empty():
			push_error("Slopitect extractor: " + problem)
		_lib.touch(self)
