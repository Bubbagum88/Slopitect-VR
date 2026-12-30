extends SlopitectModule

# Slopitect live module: projects.
# A project is a world of its own, a folder in the Slopitect folder's
# projects/: its saves (the save module's world and checkpoints), notes/,
# and project.json (its name, which live modules it uses, and whether it's
# private). Opening a project saves the world you're in, then puts back
# that project's world and loads its modules. Back them up from the PC with
# slopi-backup.ps1, which leaves private projects alone and never takes
# assets/ (downloaded or game-ripped files stay on the headset).
#
# projects.gd owns which project you're in (user://projects.json); other
# modules follow project_changed or ask projects_current, never the file.
# It does nothing per frame. The current project's project.json is read
# once and kept, so projects_current (which the games ask often) doesn't
# go to the disk each time.

const STATE_PATH := "user://projects.json"
const FIRST := "start"  # the project the old saves/ folder becomes
const NAME_MAX := 40
const MODULES_MAX := 30

# You're in another project now (and at start, once the save module has put
# its world back). Modules that keep files per project follow this
# (lib.follow) instead of checking the save folder over and over.
signal project_changed(project: String, folder: String)

var _lib: SlopitectModule
var _root := ""  # the projects/ folder; "" until lib is here
var _current := ""
var _current_info := {}  # _current's project.json, kept
var _attached := false  # joined the save module


func setup() -> String:
	register("projects_list", _list, "every project: name, modules, private, last saved")
	register("projects_current", _current_command, "the project you're in")
	register("projects_new", _new, "make a new, empty project: name; optional modules (live modules it uses), open (true to go to it now)")
	register("projects_open", _open_command, "go to a project: name (your current world is saved first)")
	register("projects_modules", _modules, "set which live modules a project uses (they load when it opens): name, modules [names]")
	register("projects_config", _config, "from the PC only: mark a project private (never backed up) or not: name, private (true/false)")
	return ""


# Joins the save module whenever it's loaded, in whichever order they load.
func lib_ready(lib) -> void:
	_lib = lib
	_attached = false
	_root = ""
	_current_info = {}
	if lib == null:
		return
	var root: String = lib.home() + "/projects"
	if DirAccess.make_dir_recursive_absolute(root) != OK:
		push_error("Slopitect projects: can't make its folder %s" % root)
		return
	_root = root
	_current = _load_current()
	lib.watch(self, "save", _attach, _detach)


func _exit_tree() -> void:
	_lib = null
	_attached = false


func _detach(_save: SlopitectModule) -> void:
	_attached = false


func _attach(save: SlopitectModule) -> void:
	if _attached or _root.is_empty():
		return
	_attached = true
	if _current.is_empty():
		_current = FIRST
		_make(FIRST, [], false)
		_adopt_old_saves()
		_store_current()
	if not DirAccess.dir_exists_absolute(_folder(_current)):
		_make(_current, [], false)
	_current_info = _read_info(_current)
	var problem: String = save.call("use_folder", _folder(_current) + "/saves")
	if not problem.is_empty():
		push_error("Slopitect projects: " + problem)
	print("Slopitect projects: in project \"%s\"" % _current)
	project_changed.emit(_current, _folder(_current))


# The world saved before projects existed becomes the first project's.
func _adopt_old_saves() -> void:
	var old := _root.get_base_dir() + "/saves"
	var into := "%s/%s/saves" % [_root, FIRST]
	if FileAccess.file_exists(old + "/world.json") and not FileAccess.file_exists(into + "/world.json"):
		_remove_tree(into)
		DirAccess.rename_absolute(old, into)
		print("Slopitect projects: the existing saves are now project \"%s\"" % FIRST)


func _folder(project: String) -> String:
	return "%s/%s" % [_root, project]


func _good_name(project) -> bool:
	if typeof(project) != TYPE_STRING or project.is_empty() or project.length() > NAME_MAX:
		return false
	for c in project:
		if not (c == "_" or c == "-" or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9")):
			return false
	return true


# A project's project.json (the kept copy for the current project).
func _info(project: String) -> Dictionary:
	if project == _current and not _current_info.is_empty():
		return _current_info
	return _read_info(project)


func _read_info(project: String) -> Dictionary:
	var info = _lib.read_json(_folder(project) + "/project.json") if _lib and not _root.is_empty() else null
	if typeof(info) != TYPE_DICTIONARY:
		info = {"name": project, "modules": [], "private": false}
	return info


func _write_info(project: String, info: Dictionary) -> String:
	if not _not_ready().is_empty():
		return _not_ready()
	var problem: String = _lib.write_json(_folder(project) + "/project.json", info, "\t")
	if problem.is_empty() and project == _current:
		_current_info = info
	return problem


func _make(project: String, modules: Array, private: bool) -> String:
	for sub in ["saves/checkpoints", "notes"]:
		if DirAccess.make_dir_recursive_absolute("%s/%s" % [_folder(project), sub]) != OK:
			return "couldn't make %s/%s" % [_folder(project), sub]
	return _write_info(project, {"name": project, "created": Time.get_datetime_string_from_system(true), "modules": modules, "private": private})


# A list of live module names, or null when value isn't one.
func _module_list(value):
	if typeof(value) != TYPE_ARRAY or value.size() > MODULES_MAX or not value.all(_good_name):
		return null
	return value


# --- Commands ------------------------------------------------------------------------

# "" when the commands can work, or why not.
func _not_ready() -> String:
	return "" if not _root.is_empty() and _lib != null else "projects is waiting for the lib module (load lib.gd)"


# A request's "name" when it names a project that exists, or "" (and the
# reply to give in why[0]).
func _existing(request: Dictionary, why: Array) -> String:
	if not _not_ready().is_empty():
		why.append({"ok": false, "error": _not_ready()})
		return ""
	var project = request.get("name")
	if not _good_name(project) or not DirAccess.dir_exists_absolute(_folder(project)):
		why.append({"ok": false, "error": "no project named %s (projects_list shows them)" % JSON.stringify(project)})
		return ""
	return project


func _list(_request: Dictionary) -> Dictionary:
	if not _not_ready().is_empty():
		return {"ok": false, "error": _not_ready()}
	var listed := []
	for project in DirAccess.get_directories_at(_root):
		if not _good_name(project):
			continue
		var info := _info(project)
		var world := _folder(project) + "/saves/world.json"
		listed.append({"name": project, "modules": info.get("modules", []), "private": info.get("private", false),
			"current": project == _current,
			"last_saved": Time.get_datetime_string_from_unix_time(FileAccess.get_modified_time(world)) if FileAccess.file_exists(world) else null})
	return {"ok": true, "projects": listed}


func _current_command(_request: Dictionary) -> Dictionary:
	if not _not_ready().is_empty():
		return {"ok": false, "error": _not_ready()}
	var info := _info(_current)
	return {"ok": true, "name": _current, "folder": _folder(_current), "modules": info.get("modules", []), "private": info.get("private", false)}


func _new(request: Dictionary) -> Dictionary:
	if not _not_ready().is_empty():
		return {"ok": false, "error": _not_ready()}
	var project = request.get("name")
	if not _good_name(project):
		return {"ok": false, "error": "\"name\" must be 1 to %d letters, digits, - or _" % NAME_MAX}
	if DirAccess.dir_exists_absolute(_folder(project)):
		return {"ok": false, "error": "a project named \"%s\" already exists" % project}
	var modules = _module_list(request.get("modules", []))
	if modules == null:
		return {"ok": false, "error": "\"modules\" must be a list of live module names"}
	var problem := _make(project, modules, false)
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	print("Slopitect projects: made \"%s\"" % project)
	if request.get("open", false) == true:
		return _open(project)
	return {"ok": true, "made": project}


func _open_command(request: Dictionary) -> Dictionary:
	var why := []
	var project := _existing(request, why)
	return why[0] if project.is_empty() else _open(project)


func _open(project: String) -> Dictionary:
	var save: SlopitectModule = _lib.module("save") if _lib else null
	if save == null or not _attached:
		return {"ok": false, "error": "the save module isn't loaded, so projects can't switch worlds"}
	var info := _read_info(project)
	# Its modules first, so the world's parts that need them go straight back.
	var loaded := []
	var waiting := []
	for module_name in info.get("modules", []):
		if ctx["modules"].module(module_name) != null:
			continue
		var reply: Dictionary = ctx["server"].run({"cmd": "code_load", "name": module_name})
		if reply.get("wait") is SlopitectPending:
			waiting.append(module_name)  # waits for your Yes; its parts of the world follow once it loads
		elif reply.get("ok", false):
			loaded.append(module_name)
		else:
			push_error("Slopitect projects: %s didn't load: %s" % [module_name, reply.get("error")])
	var problem: String = save.call("use_folder", _folder(project) + "/saves")
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	_current = project
	_current_info = info
	_store_current()
	print("Slopitect projects: opened \"%s\"" % project)
	project_changed.emit(_current, _folder(_current))
	return {"ok": true, "opened": project, "modules_loaded": loaded, "modules_waiting_for_yes": waiting}


func _modules(request: Dictionary) -> Dictionary:
	var why := []
	var project := _existing(request, why)
	if project.is_empty():
		return why[0]
	var modules = _module_list(request.get("modules"))
	if modules == null:
		return {"ok": false, "error": "\"modules\" must be a list of live module names"}
	var info := _read_info(project)
	info["modules"] = modules
	var problem := _write_info(project, info)
	return {"ok": problem.is_empty(), "name": project, "modules": modules, "error": problem}


func _config(request: Dictionary) -> Dictionary:
	var why := []
	var project := _existing(request, why)
	if project.is_empty():
		return why[0]
	if typeof(request.get("private")) != TYPE_BOOL:
		return {"ok": false, "error": "\"private\" must be true or false"}
	var info := _read_info(project)
	info["private"] = request["private"]
	var problem := _write_info(project, info)
	return {"ok": problem.is_empty(), "name": project, "private": info["private"], "error": problem}


# --- Which project you're in ---------------------------------------------------------

func _load_current() -> String:
	var state = _lib.read_json(STATE_PATH) if _lib else null
	if typeof(state) == TYPE_DICTIONARY and _good_name(state.get("current")):
		return state["current"]
	return ""


func _store_current() -> void:
	if _lib == null:
		return
	var problem: String = _lib.write_json(STATE_PATH, {"current": _current})
	if not problem.is_empty():
		push_error("Slopitect projects: couldn't keep which project you're in: " + problem)


func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub in DirAccess.get_directories_at(path):
		_remove_tree(path + "/" + sub)
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path + "/" + file)
	DirAccess.remove_absolute(path)
