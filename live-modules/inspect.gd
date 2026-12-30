extends SlopitectModule

# Slopitect live module: inspect.
# A tool for one thing at a time. Choose Inspect in the tool window, point
# at a shape or a placed model and pull the trigger: it's selected (a white
# box shows round it) and the tool window gets its switches: physics (none,
# static, dynamic, with the physics module loaded), grabbable or not,
# hide, and delete. Hidden things can't be pointed at, so "Show hidden"
# brings them all back. Delete is one undo in the tool window.
# The switches are kept with the world (the save module keeps them in each
# project's saves and checkpoints). A thing made or put back gets its
# switches as it joins the world (lib's thing_entered); the outline is drawn
# only while Inspect is the chosen tool.

const REACH := 20.0  # metres the pointer reaches
const NO_GRAB := "slopitect_no_grab"  # meta the grab module checks

var settings := {}  # thing's name -> {"grabbable": false, "hidden": true}; only switches that aren't the default
var _selected := ""
var _chosen := false  # the tool is chosen in the tool window
var _outline: MeshInstance3D
var _lib: SlopitectModule


func setup() -> String:
	_outline = MeshInstance3D.new()
	_outline.mesh = ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color.WHITE
	_outline.material_override = material
	_outline.top_level = true
	_outline.visible = false
	add_child(_outline)
	set_process(false)
	register("inspect_select", _select_command, "select a shape or model to change: name (\"\" for none)")
	register("inspect_set", _set_command, "change a thing's switches: optional name (default: the selected one), grabbable (true/false), hidden (true/false)")
	register("inspect_delete", _delete_command, "delete a shape or model (one undo in the tool window): optional name (default: the selected one)")
	register("inspect_show_all", _show_all, "show every hidden thing again")
	register("inspect_status", _status, "the selected thing and its switches")
	register("inspect_list", _list, "every shape, model and app piece (kind: shape, model, or the app's name, like holdout) with its switches")
	return ""


func _exit_tree() -> void:
	# Taken out, it leaves nothing hidden or unholdable behind.
	for node_name in settings:
		var node := _find(node_name)
		if node:
			node.visible = true
			node.remove_meta(NO_GRAB)


func lib_ready(lib) -> void:
	_lib = lib
	if lib:
		lib.follow(self, "lib", "thing_entered", _joined)
		_apply_all()


# Things made or put back keep their switches.
func _joined(node: Node3D) -> void:
	if settings.has(String(node.name)):
		_apply(String(node.name))


func _process(_delta: float) -> void:
	_draw_outline()


# --- The tool ------------------------------------------------------------------------

func tool_info() -> Dictionary:
	var hidden := settings.keys().filter(func(n): return settings[n].get("hidden", false)).size()
	var buttons := []
	var node := _find(_selected)
	if node:
		var physics: SlopitectModule = ctx["modules"].module("physics")
		if physics:
			var mode := _physics_mode(_selected)
			for choice in [["off", "No physics"], ["static", "Static"], ["dynamic", "Dynamic"]]:
				buttons.append({"label": ("> " if mode == choice[0] else "") + choice[1],
					"action": {"cmd": "physics_set", "name": _selected, "mode": choice[0]}})
		var grabbable := _flag(_selected, "grabbable")
		buttons.append({"label": "Grab: " + ("on" if grabbable else "off"),
			"action": {"cmd": "inspect_set", "name": _selected, "grabbable": not grabbable}})
		buttons.append({"label": "Hide", "action": {"cmd": "inspect_set", "name": _selected, "hidden": true}})
		buttons.append({"label": "Delete", "action": {"cmd": "inspect_delete", "name": _selected}})
		buttons.append({"label": "Unselect", "action": {"cmd": "inspect_select", "name": ""}})
	if hidden > 0:
		buttons.append({"label": "Show hidden (%d)" % hidden, "action": {"cmd": "inspect_show_all"}})
	return {"id": "inspect", "label": "Inspect", "order": 5, "buttons": buttons, "status": _line()}


func tool_selected(on: bool) -> void:
	_chosen = on
	set_process(on)
	if not on:
		_draw_outline()  # takes the outline away


func tool_trigger(down: bool) -> void:
	if not down:
		return
	var hand: Node3D = ctx["right"]
	var from := hand.global_position
	var direction := -hand.global_basis.z.normalized()
	var best := ""
	var best_distance := REACH
	for thing in _things():
		if not thing.is_visible_in_tree():
			continue
		var box := _box(thing)
		var hit = box.intersects_ray(from, direction) if box.size != Vector3.ZERO else null
		if box.has_point(from):
			hit = from
		if hit != null and from.distance_to(hit) <= best_distance:
			best = String(thing.name)
			best_distance = from.distance_to(hit)
	if best.is_empty():
		return
	_selected = best
	(ctx["right"] as XRController3D).trigger_haptic_pulse("haptic", 0.0, 0.3, 0.05, 0.0)
	print("Slopitect inspect: selected %s" % best)


func _line() -> String:
	var node := _find(_selected)
	if node == null:
		return "Point at a shape or model and pull the trigger"
	var parts := PackedStringArray([_selected + " (%s)" % _kind(node)])
	if ctx["modules"].module("physics"):
		parts.append("physics " + _physics_mode(_selected))
	parts.append("grabbable" if _flag(_selected, "grabbable") else "not grabbable")
	if _flag(_selected, "hidden"):
		parts.append("hidden")
	return ", ".join(parts)


# --- Things --------------------------------------------------------------------------

# The shapes and placed models (lib's; none without it).
func _things() -> Array:
	return _lib.things() if _lib else []


func _find(node_name) -> Node3D:
	return _lib.thing(node_name) if _lib else null


# "shape", "model", or the app a piece belongs to ("holdout").
func _kind(node: Node3D) -> String:
	var app: String = _lib.app_of(node) if _lib and _lib.has_method("app_of") else ""
	if not app.is_empty():
		return app
	return "model" if node.get_parent().name == "PolyHaven" else "shape"


func _box(thing: Node3D) -> AABB:
	return _lib.world_box(thing)


func _physics_mode(node_name: String) -> String:
	var physics: SlopitectModule = _lib.module("physics") if _lib else null
	return physics.call("mode_of", node_name) if physics and physics.has_method("mode_of") else "off"


func _flag(node_name: String, key: String) -> bool:
	var defaults := {"grabbable": true, "hidden": false}
	return settings.get(node_name, {}).get(key, defaults[key])


func _apply(node_name: String) -> void:
	var node := _find(node_name)
	if node == null:
		return
	var hidden := _flag(node_name, "hidden")
	if node.visible == hidden:
		node.visible = not hidden
	if _flag(node_name, "grabbable"):
		node.remove_meta(NO_GRAB)
	else:
		node.set_meta(NO_GRAB, true)
	if hidden and node_name == _selected:
		_selected = ""


func _apply_all() -> void:
	for node_name in settings:
		_apply(node_name)


func _store(node_name: String, flags: Dictionary) -> void:
	var kept := {}
	if flags.get("grabbable", true) == false:
		kept["grabbable"] = false
	if flags.get("hidden", false) == true:
		kept["hidden"] = true
	if kept.is_empty():
		settings.erase(node_name)
	else:
		settings[node_name] = kept
	_apply(node_name)
	_touch()


# The tool's buttons follow the selection and the switches.
func _touch() -> void:
	if _lib:
		_lib.touch(self)


var _drawn_box := AABB()


# Runs each frame while the tool is chosen; the lines are made again only
# when the box moves or changes size.
func _draw_outline() -> void:
	var node := _find(_selected)
	var mesh := _outline.mesh as ImmediateMesh
	_outline.visible = _chosen and node != null and node.is_visible_in_tree()
	if not _outline.visible:
		mesh.clear_surfaces()
		return
	var box := _box(node).grow(0.01)
	if box == _drawn_box and mesh.get_surface_count() > 0:
		return  # it hasn't moved: the lines already there stay
	_drawn_box = box
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for a in 8:
		for axis in 3:
			var bit := 1 << axis
			if a & bit:
				continue
			for corner in [a, a | bit]:
				var p := box.position
				for k in 3:
					if corner & (1 << k):
						p[k] += box.size[k]
				mesh.surface_add_vertex(p)
	mesh.surface_end()


# --- For the save module ---------------------------------------------------------------

func get_settings() -> Dictionary:
	return settings.duplicate(true)


func set_settings(data: Dictionary) -> void:
	for node_name in settings.keys():
		_store(node_name, {})
	for node_name in data:
		if typeof(node_name) == TYPE_STRING and typeof(data[node_name]) == TYPE_DICTIONARY:
			_store(node_name, data[node_name])


# --- A thing's switches, for undoing its delete (tools.gd) ------------------------------

func thing_state(node_name: String) -> Dictionary:
	return {"switches": settings[node_name].duplicate()} if settings.has(node_name) else {}


func thing_forget(node_name: String) -> void:
	settings.erase(node_name)
	if _selected == node_name:
		_selected = ""


func thing_restore(node_name: String, state: Dictionary) -> void:
	if typeof(state.get("switches")) == TYPE_DICTIONARY:
		_store(node_name, state["switches"])


# --- Commands ------------------------------------------------------------------------

func _named(request: Dictionary) -> Array:
	var node_name = request.get("name", _selected)
	if _find(node_name) == null:
		return ["", "no shape or model named %s (inspect_list shows them)" % JSON.stringify(node_name)]
	return [node_name, ""]


func _select_command(request: Dictionary) -> Dictionary:
	var node_name = request.get("name", "")
	if typeof(node_name) == TYPE_STRING and node_name.is_empty():
		_selected = ""
		_touch()
		return _status({})
	var named := _named(request)
	if not named[1].is_empty():
		return {"ok": false, "error": named[1]}
	_selected = named[0]
	_touch()
	return _status({})


func _set_command(request: Dictionary) -> Dictionary:
	var named := _named(request)
	if not named[1].is_empty():
		return {"ok": false, "error": named[1]}
	for key in ["grabbable", "hidden"]:
		if request.has(key) and typeof(request[key]) != TYPE_BOOL:
			return {"ok": false, "error": "\"%s\" must be true or false" % key}
	if not (request.has("grabbable") or request.has("hidden")):
		return {"ok": false, "error": "inspect_set needs grabbable and/or hidden"}
	var node_name: String = named[0]
	var flags := {"grabbable": _flag(node_name, "grabbable"), "hidden": _flag(node_name, "hidden")}
	var before := flags.duplicate()
	for key in ["grabbable", "hidden"]:
		if request.has(key):
			flags[key] = request[key]
	_store(node_name, flags)
	if flags != before:
		var what := ("hide " if flags["hidden"] else "show ") if flags["hidden"] != before["hidden"] else ("grab on " if flags["grabbable"] else "grab off ")
		_undo_switches(what + node_name, {node_name: before}, {node_name: flags.duplicate()})
	print("Slopitect inspect: %s is %s" % [node_name, JSON.stringify(flags)])
	return {"ok": true, "name": node_name, "grabbable": flags["grabbable"], "hidden": flags["hidden"]}


func _delete_command(request: Dictionary) -> Dictionary:
	var named := _named(request)
	if not named[1].is_empty():
		return {"ok": false, "error": named[1]}
	var node_name: String = named[0]
	var kind := _kind(_find(node_name))
	if not kind in ["shape", "model"]:
		return {"ok": false, "error": "%s is part of %s, which builds it again each time; hide it instead (inspect_set hidden true)" % [node_name, kind]}
	var is_model: bool = kind == "model"
	# What it takes to put it back exactly.
	var again := {}
	for item in ctx["server"].run({"cmd": "assets_placed" if is_model else "list"}).get("placed" if is_model else "objects", []):
		if item.get("name") == node_name:
			again = item
	if again.is_empty():
		return {"ok": false, "error": "couldn't read %s's details, so it wasn't deleted" % node_name}
	var make := {"name": node_name, "position": again["position"], "rotation": again["rotation"], "scale": again["scale"]}
	if is_model:
		make.merge({"cmd": "assets_place", "id": again["id"], "resolution": again["resolution"]})
	else:
		make.merge({"cmd": "spawn", "shape": again["shape"]})
		if again.get("color") != null:
			make["color"] = again["color"]
	var remove := {"cmd": "assets_remove" if is_model else "delete", "name": node_name}
	# The undo brings it back whole (its recipe, switches, group, joints,
	# texture and the rest): tools.gd asks each module what it keeps.
	var tools: SlopitectModule = ctx["modules"].module("tools")
	var snapshot: Dictionary = tools.call("thing_snapshot", node_name) if tools else {}
	var reply: Dictionary = tools.call("quiet", ctx["server"].run.bind(remove)) if tools else ctx["server"].run(remove)
	if not reply.get("ok", false):
		return {"ok": false, "error": "%s wasn't deleted: %s" % [node_name, reply.get("error")]}
	if tools:
		tools.call("thing_removed", node_name, snapshot, make, remove)
	else:
		thing_forget(node_name)
	print("Slopitect inspect: deleted %s" % node_name)
	return {"ok": true, "deleted": node_name, "undo": tools != null}


func _show_all(_request: Dictionary) -> Dictionary:
	var shown := []
	var before := {}
	var after := {}
	for node_name in settings.keys():
		if _flag(node_name, "hidden"):
			before[node_name] = {"grabbable": _flag(node_name, "grabbable"), "hidden": true}
			after[node_name] = {"grabbable": _flag(node_name, "grabbable"), "hidden": false}
			_store(node_name, after[node_name])
			shown.append(node_name)
	if not shown.is_empty():
		_undo_switches("show %d hidden" % shown.size(), before, after)
	return {"ok": true, "shown": shown}


# name -> {grabbable, hidden} before and after, as one undo.
func _undo_switches(label: String, before: Dictionary, after: Dictionary) -> void:
	var tools: SlopitectModule = ctx["modules"].module("tools")
	if tools == null:
		return
	var put := func(where: Dictionary):
		for node_name in where:
			_store(node_name, where[node_name])
	tools.call("push_undo", label, put.bind(before), put.bind(after))


func _status(_request: Dictionary) -> Dictionary:
	var reply := {"ok": true, "selected": _selected if _find(_selected) else "", "line": _line()}
	if not reply["selected"].is_empty():
		reply["grabbable"] = _flag(_selected, "grabbable")
		reply["hidden"] = _flag(_selected, "hidden")
	return reply


func _list(_request: Dictionary) -> Dictionary:
	var listed := []
	for thing in _things():
		var node_name := String(thing.name)
		listed.append({"name": node_name, "kind": _kind(thing),
			"grabbable": _flag(node_name, "grabbable"), "hidden": _flag(node_name, "hidden")})
	return {"ok": true, "things": listed}
