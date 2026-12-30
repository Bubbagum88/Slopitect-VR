extends SlopitectModule

# Slopitect live module: multi.
# Multi-select and groups. Choose "Multi" in the tool window, point at
# shapes or models and pull the trigger to add or take them away (cyan
# boxes). Group them: a group then selects as one, and moving any member
# (grab, move, undo) moves the rest with it; while a member is held, the
# rest follow that one even if physics moves them too. Grouping, ungrouping,
# and the Delete / Hide / Grab buttons are each one undo. Groups are kept
# per project in saves/groups.json (lib.world_file), loaded again when
# another project opens. The outline is drawn only while Multi is the
# chosen tool; groups are kept together only while there are some.

const REACH := 20.0
const NO_COLOR := Color(0.2, 0.9, 1.0)

var _selection := []  # names
var _groups := {}  # group name -> Array of member names
var _last := {}  # member name -> Transform3D last seen
var _nodes := {}  # member name -> its node, kept between frames (_member)
var _chosen := false
var _outline: MeshInstance3D
var _file := ""  # "" until lib is there
var _lib: SlopitectModule
var _grab: SlopitectModule


func setup() -> String:
	process_physics_priority = 100  # after grab moves things
	_outline = MeshInstance3D.new()
	_outline.mesh = ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = NO_COLOR
	_outline.material_override = material
	_outline.top_level = true
	_outline.visible = false
	add_child(_outline)
	set_process(false)
	set_physics_process(false)
	register("multi_select", _select_command, "select several things: names [..], optional mode (add, remove, set; default add)")
	register("multi_clear", _clear_command, "select nothing")
	register("multi_status", _status, "the selection and the groups")
	register("multi_group", _group_command, "group things so they move together: optional names (default the selection), optional group (a name)")
	register("multi_ungroup", _ungroup_command, "break a group: optional group (default every group in the selection)")
	register("multi_move", _move_command, "move the selection (and its groups): offset [x, y, z] in m; one undo")
	register("multi_set", _set_command, "switches for every selected thing: grabbable and/or hidden (true/false)")
	register("multi_delete", _delete_command, "delete every selected thing (one undo)")
	return ""


func lib_ready(lib) -> void:
	_lib = lib
	if lib == null:
		_file = ""
		_grab = null
		return
	lib.watch(self, "grab", _grab_here, _grab_gone)
	lib.watch(self, "save", _world_changed)
	lib.follow(self, "projects", "project_changed", _world_changed)
	_world_changed()


func _grab_here(grab: SlopitectModule) -> void:
	_grab = grab if grab.has_method("held") else null


func _grab_gone(_grab_module) -> void:
	_grab = null


func _world_changed(_a = null, _b = null) -> void:
	var now: String = _lib.world_file("groups.json")
	if now != _file:  # another project opened
		_file = now
		_selection.clear()
		_load()


func _process(_delta: float) -> void:
	_draw_outline()


# Keeps each group together: when one member moved (or one is in a hand),
# the others follow it. Members are held as nodes between frames, and a
# group nothing moved in costs one transform check per member.
func _physics_process(_delta: float) -> void:
	var held: Array = _grab.call("held") if is_instance_valid(_grab) else []
	for g in _groups:
		var nodes: Array[Node3D] = []
		var moved: Node3D = null
		var moved_count := 0
		var leader: Node3D = null  # a member in a hand leads, whatever else moved
		for m: String in _groups[g]:
			var n := _member(m)
			if n == null:
				continue
			nodes.append(n)
			var last = _last.get(m)
			if last == null:
				_last[m] = n.global_transform  # first seen: nothing to follow yet
			elif not (last as Transform3D).is_equal_approx(n.global_transform):
				moved_count += 1
				moved = n
				if leader == null and n in held:
					leader = n
		if moved_count == 0:
			continue
		if leader != null:
			moved = leader
			moved_count = 1
		if moved_count == 1:
			var change: Transform3D = moved.global_transform * (_last[String(moved.name)] as Transform3D).affine_inverse()
			for n in nodes:
				if n != moved:
					n.global_transform = change * n.global_transform
		for n in nodes:
			_last[String(n.name)] = n.global_transform


# A group member's node, kept from the last frame while it's still that thing.
func _member(node_name: String) -> Node3D:
	var node = _nodes.get(node_name)
	if node != null and is_instance_valid(node) and node.is_inside_tree() and node.name == node_name:
		return node
	node = _find(node_name)
	if node:
		_nodes[node_name] = node
	else:
		_nodes.erase(node_name)
	return node


# --- For other modules ---------------------------------------------------------------

# The things that move with node_name: its group, or just itself.
func members(node_name: String) -> Array:
	var g := _group_of(node_name)
	return _groups[g].duplicate() if not g.is_empty() else [node_name]


# For save.gd's checkpoints.
func get_grouping() -> Dictionary:
	return _groups.duplicate(true)


func set_grouping(data) -> void:
	if typeof(data) != TYPE_DICTIONARY:
		return
	var groups := {}
	for g in data:
		if typeof(g) == TYPE_STRING and typeof(data[g]) == TYPE_ARRAY:
			groups[g] = data[g].filter(func(n): return typeof(n) == TYPE_STRING)
	_selection.clear()
	_put_groups(groups)


# For undoing a delete (tools.gd): its group, leaving it, and going back in.
func thing_state(node_name: String) -> Dictionary:
	var g := _group_of(node_name)
	return {"group": g, "members": _groups[g].duplicate()} if not g.is_empty() else {}


func thing_forget(node_name: String) -> void:
	take_out(node_name)


func thing_restore(node_name: String, state: Dictionary) -> void:
	put_in(node_name, state)


# Takes a deleted thing out of its group (a group left with one member
# goes); what put_in needs to put it back, or {} if it was in none.
func take_out(node_name: String) -> Dictionary:
	_selection.erase(node_name)
	_last.erase(node_name)
	var g := _group_of(node_name)
	if g.is_empty():
		return {}
	var info := {"group": g, "members": _groups[g].duplicate()}
	_groups[g].erase(node_name)
	if _groups[g].size() < 2:
		_groups.erase(g)
	_save()
	return info


func put_in(node_name: String, info: Dictionary) -> void:
	var g: String = info.get("group", "")
	if g.is_empty() or not _group_of(node_name).is_empty():
		return
	if not _groups.has(g):
		# It went when this one left: back with the members that aren't in
		# another group now.
		_groups[g] = (info.get("members", []) as Array).filter(func(m): return m == node_name or _group_of(m).is_empty())
	elif not node_name in _groups[g]:
		_groups[g].append(node_name)
	if _groups[g].size() < 2:
		_groups.erase(g)
	for m in _groups.get(g, []):
		var node := _find(m)
		if node:
			_last[m] = node.global_transform
	_save()


# --- The tool ------------------------------------------------------------------------

func tool_info() -> Dictionary:
	var buttons := []
	if _selection.size() >= 2:
		buttons.append({"label": "Group (%d)" % _selection.size(), "action": {"cmd": "multi_group"}})
	if not _groups_of(_selection).is_empty():
		buttons.append({"label": "Ungroup", "action": {"cmd": "multi_ungroup"}})
	if not _selection.is_empty():
		buttons.append({"label": "Grab off", "action": {"cmd": "multi_set", "grabbable": false}})
		buttons.append({"label": "Grab on", "action": {"cmd": "multi_set", "grabbable": true}})
		buttons.append({"label": "Hide", "action": {"cmd": "multi_set", "hidden": true}})
		buttons.append({"label": "Delete", "action": {"cmd": "multi_delete"}})
		buttons.append({"label": "Clear", "action": {"cmd": "multi_clear"}})
	return {"id": "multi", "label": "Multi", "order": 6, "buttons": buttons, "status": _line()}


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
	var names := [best]
	var g := _group_of(best)
	if not g.is_empty():
		names = _groups[g].duplicate()
	var all_in := names.all(func(n): return n in _selection)
	for n in names:
		if all_in:
			_selection.erase(n)
		elif not n in _selection:
			_selection.append(n)
	(ctx["right"] as XRController3D).trigger_haptic_pulse("haptic", 0.0, 0.3, 0.05, 0.0)


func _line() -> String:
	_prune()
	if _selection.is_empty():
		return "Point and pull the trigger to add things (%d groups)" % _groups.size()
	var shown := _selection.slice(0, 4)
	var text := "%d selected: %s" % [_selection.size(), ", ".join(PackedStringArray(shown))]
	if _selection.size() > 4:
		text += "..."
	var gs := _groups_of(_selection)
	if not gs.is_empty():
		text += " | groups: " + ", ".join(PackedStringArray(gs))
	return text


# --- Things --------------------------------------------------------------------------

# Shapes and models: lib's (nothing without it).
func _things() -> Array:
	return _lib.things() if _lib else []


func _find(node_name) -> Node3D:
	return _lib.thing(node_name) if _lib else null


func _box(thing: Node3D) -> AABB:
	return _lib.world_box(thing)


func _prune() -> void:
	_selection = _selection.filter(func(n): return _find(n) != null)


func _group_of(node_name: String) -> String:
	for g in _groups:
		if node_name in _groups[g]:
			return g
	return ""


func _groups_of(names: Array) -> Array:
	var found := []
	for n in names:
		var g := _group_of(n)
		if not g.is_empty() and not g in found:
			found.append(g)
	return found


var _drawn_boxes := []


# Runs each frame while the tool is chosen; the lines are made again only
# when a box moves, changes size, or the selection changes.
func _draw_outline() -> void:
	var mesh := _outline.mesh as ImmediateMesh
	var boxes := []
	if _chosen:
		for n in _selection:
			var node := _find(n)
			if node and node.is_visible_in_tree():
				boxes.append(_box(node).grow(0.015))
	_outline.visible = not boxes.is_empty()
	if boxes == _drawn_boxes and mesh.get_surface_count() > 0:
		return
	_drawn_boxes = boxes
	mesh.clear_surfaces()
	if boxes.is_empty():
		return
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for box: AABB in boxes:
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


# --- Keeping groups ------------------------------------------------------------------

func _load() -> void:
	_groups.clear()
	_last.clear()
	_nodes.clear()
	var data = _lib.read_json(_file)
	if typeof(data) == TYPE_DICTIONARY:
		for g in data:
			if typeof(g) == TYPE_STRING and typeof(data[g]) == TYPE_ARRAY:
				_groups[g] = data[g].filter(func(n): return typeof(n) == TYPE_STRING)
	set_physics_process(not _groups.is_empty())


# Every change to the groups ends here, so it's where keeping them
# together turns on and off.
func _save() -> void:
	set_physics_process(not _groups.is_empty())
	_touch()
	if _file.is_empty():
		return  # no lib yet
	DirAccess.make_dir_recursive_absolute(_file.get_base_dir())
	var problem: String = _lib.write_json(_file, _groups, "\t")
	if not problem.is_empty():
		push_error("Slopitect multi: " + problem)


# --- Commands ------------------------------------------------------------------------

func _names(request: Dictionary, fallback: Array) -> Array:
	# [names, error]
	if not request.has("names"):
		return [fallback.duplicate(), ""]
	var names = request["names"]
	if typeof(names) != TYPE_ARRAY:
		return [[], "\"names\" must be a list of names"]
	for n in names:
		if _find(n) == null:
			return [[], "no shape or model named %s (inspect_list shows them)" % JSON.stringify(n)]
	return [names.duplicate(), ""]


func _select_command(request: Dictionary) -> Dictionary:
	var got := _names(request, [])
	if not got[1].is_empty():
		return {"ok": false, "error": got[1]}
	var mode = request.get("mode", "add")
	if not mode in ["add", "remove", "set"]:
		return {"ok": false, "error": "\"mode\" must be add, remove or set"}
	if mode == "set":
		_selection.clear()
	for n in got[0]:
		if mode == "remove":
			_selection.erase(n)
		elif not n in _selection:
			_selection.append(n)
	_touch()
	return _status({})


func _clear_command(_request: Dictionary) -> Dictionary:
	_selection.clear()
	_touch()
	return _status({})


# The tool's buttons (Group, Delete...) follow the selection and groups.
func _touch() -> void:
	if _lib:
		_lib.touch(self)


func _group_command(request: Dictionary) -> Dictionary:
	var got := _names(request, _selection)
	if not got[1].is_empty():
		return {"ok": false, "error": got[1]}
	var names: Array = got[0]
	if names.size() < 2:
		return {"ok": false, "error": "a group needs 2 or more things (select them first, or give names)"}
	var g = request.get("group", "")
	if typeof(g) != TYPE_STRING:
		return {"ok": false, "error": "\"group\" must be a name"}
	var joining := _groups_of(names)
	if g.is_empty() and not joining.is_empty():
		g = joining[0]  # adding to a group keeps its name
	if g.is_empty():
		var i := 1
		while _groups.has("group%d" % i):
			i += 1
		g = "group%d" % i
	var before := _groups.duplicate(true)
	# A thing is in one group at most; grouping groups merges them.
	var members := []
	for n in names:
		var old := _group_of(n)
		var adding: Array = [n] if old.is_empty() else _groups[old].duplicate()
		if not old.is_empty():
			_groups.erase(old)
		for m in adding:
			if not m in members:
				members.append(m)
	if _groups.has(g):
		for m in _groups[g]:
			if not m in members:
				members.append(m)
	_groups[g] = members
	_put_groups(_groups)
	_undo("group %d things" % members.size(), before)
	return {"ok": true, "group": g, "members": members}


func _ungroup_command(request: Dictionary) -> Dictionary:
	var gs := []
	if request.has("group"):
		if not _groups.has(request["group"]):
			return {"ok": false, "error": "no group named %s (multi_status shows them)" % JSON.stringify(request["group"])}
		gs = [request["group"]]
	else:
		gs = _groups_of(_selection)
	if gs.is_empty():
		return {"ok": false, "error": "nothing selected is in a group"}
	var before := _groups.duplicate(true)
	for g in gs:
		_groups.erase(g)
	_put_groups(_groups)
	_undo("ungroup " + ", ".join(PackedStringArray(gs)), before)
	return {"ok": true, "ungrouped": gs}


# Groups as they are now become one undo back to before.
func _undo(label: String, before: Dictionary) -> void:
	var tools: SlopitectModule = ctx["modules"].module("tools")
	if tools:
		tools.call("push_undo", label, _put_groups.bind(before), _put_groups.bind(_groups.duplicate(true)))


func _put_groups(groups: Dictionary) -> void:
	_groups = groups.duplicate(true)
	_last.clear()  # seen afresh, so nothing counts as moved
	_nodes.clear()
	for g in _groups:
		for m in _groups[g]:
			var node := _find(m)
			if node:
				_last[m] = node.global_transform
	_save()


func _move_command(request: Dictionary) -> Dictionary:
	var offset = request.get("offset")
	if typeof(offset) != TYPE_ARRAY or offset.size() != 3 or not offset.all(func(v): return typeof(v) in [TYPE_INT, TYPE_FLOAT]):
		return {"ok": false, "error": "\"offset\" must be [x, y, z] in metres"}
	_prune()
	var names := _selection.duplicate()
	for g in _groups_of(_selection):
		for m in _groups[g]:
			if not m in names:
				names.append(m)
	if names.is_empty():
		return {"ok": false, "error": "nothing selected"}
	var shift := Vector3(offset[0], offset[1], offset[2])
	var before := {}
	var after := {}
	for n in names:
		var node := _find(n)
		if node == null:
			continue
		before[n] = node.global_transform
		node.global_position += shift
		after[n] = node.global_transform
		_last[n] = node.global_transform  # so the group sync doesn't move them twice
	var tools: SlopitectModule = ctx["modules"].module("tools")
	if tools:
		var put := func(where: Dictionary):
			for n in where:
				var node := _find(n)
				if node:
					node.global_transform = where[n]
					_last[n] = where[n]
		tools.call("push_undo", "move %d things" % before.size(), put.bind(before), put.bind(after))
	return {"ok": true, "moved": before.keys()}


func _set_command(request: Dictionary) -> Dictionary:
	_prune()
	if _selection.is_empty():
		return {"ok": false, "error": "nothing selected"}
	var request_out := {"cmd": "inspect_set"}
	for key in ["grabbable", "hidden"]:
		if request.has(key):
			if typeof(request[key]) != TYPE_BOOL:
				return {"ok": false, "error": "\"%s\" must be true or false" % key}
			request_out[key] = request[key]
	if request_out.size() == 1:
		return {"ok": false, "error": "multi_set needs grabbable and/or hidden"}
	var failed := []
	var tools: SlopitectModule = ctx["modules"].module("tools")
	if tools:
		var what := "grab on" if request_out.get("grabbable", false) else "grab off"
		if request_out.has("hidden"):
			what = "hide" if request_out["hidden"] else "show"
		tools.call("undo_batch_begin", "%s %d things" % [what, _selection.size()])  # inspect_set's undos, as one
	for n in _selection:
		var r: Dictionary = ctx["server"].run(request_out.merged({"name": n}))
		if not r.get("ok", false):
			failed.append("%s: %s" % [n, r.get("error")])
	if tools:
		tools.call("undo_batch_end")
	if request_out.get("hidden", false):
		_selection.clear()
	return {"ok": failed.is_empty(), "error": "; ".join(PackedStringArray(failed))} if not failed.is_empty() else {"ok": true}


func _delete_command(_request: Dictionary) -> Dictionary:
	_prune()
	if _selection.is_empty():
		return {"ok": false, "error": "nothing selected"}
	var deleted := []
	var failed := []
	var tools: SlopitectModule = ctx["modules"].module("tools")
	if tools:
		tools.call("undo_batch_begin", "delete %d things" % _selection.size())
	for n in _selection.duplicate():
		var r: Dictionary = ctx["server"].run({"cmd": "inspect_delete", "name": n})
		if r.get("ok", false):
			deleted.append(n)
		else:
			failed.append("%s: %s" % [n, r.get("error")])
	if tools:
		tools.call("undo_batch_end")
	_selection.clear()
	var reply := {"ok": failed.is_empty(), "deleted": deleted}
	if not failed.is_empty():
		reply["error"] = "; ".join(PackedStringArray(failed))
	return reply


func _status(_request: Dictionary) -> Dictionary:
	_prune()
	return {"ok": true, "selected": _selection.duplicate(), "groups": _groups.duplicate(true), "line": _line()}
