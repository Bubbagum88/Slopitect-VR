extends SlopitectModule

# Shapes in the world that fall below FLOOR go back to where they last came
# to rest, and stop moving.
#
# It keeps a list of the world's shapes from lib's thing_entered and
# thing_exited (so a deleted shape is forgotten, and nothing walks the
# whole world looking for new ones), and checks that list a few times a
# second on a Timer that only runs while there are shapes to watch. Only
# shapes count: "move" puts back shapes, not placed models or apps' pieces.
# Needs lib (for the list); without it fall_respawn quietly does nothing.

const FLOOR := -20.0
const SCAN := 0.25  # seconds between checks
const STILL := 1.0  # seconds without moving before a spot counts as home

var _lib: SlopitectModule
var _timer: Timer
# shape node -> {"home": Vector3, "rot": Vector3, "has_home": bool, "pos": Vector3, "still": float}
var _seen := {}


func setup() -> String:
	set_process(false)
	_timer = Timer.new()
	_timer.name = "FallRespawnScan"
	_timer.wait_time = SCAN
	_timer.timeout.connect(_scan)
	add_child(_timer)
	return ""


func lib_ready(lib) -> void:
	if _lib != null and is_instance_valid(_lib):
		if _lib.thing_entered.is_connected(_thing_entered):
			_lib.thing_entered.disconnect(_thing_entered)
		if _lib.thing_exited.is_connected(_thing_exited):
			_lib.thing_exited.disconnect(_thing_exited)
	_lib = lib
	_seen.clear()
	if lib != null:
		lib.thing_entered.connect(_thing_entered)
		lib.thing_exited.connect(_thing_exited)
		for node in lib.things():
			_thing_entered(node)
	_update()


func _exit_tree() -> void:
	lib_ready(null)
	if is_instance_valid(_timer):
		_timer.queue_free()


# A shape is a MeshInstance3D straight under World (lib.thing's rule).
func _is_shape(node) -> bool:
	return is_instance_valid(node) and node is MeshInstance3D and node.get_parent() == ctx["world"]


func _thing_entered(node: Node3D) -> void:
	if _is_shape(node) and not _seen.has(node):
		var p := node.global_position
		_seen[node] = {"home": p, "rot": node.global_rotation_degrees, "has_home": false, "pos": p, "still": 0.0}
		_update()


func _thing_exited(_node_name: String) -> void:
	_forget_gone()


func _forget_gone() -> void:
	for node in _seen.keys():
		if not is_instance_valid(node) or not node.is_inside_tree():
			_seen.erase(node)
	_update()


# Idle means off: the timer runs only while there are shapes to watch.
func _update() -> void:
	if _timer == null:
		return
	if _seen.is_empty():
		_timer.stop()
	elif _timer.is_stopped() and _timer.is_inside_tree():
		_timer.start()


func _scan() -> void:
	var gone := false
	for node in _seen:
		if not is_instance_valid(node) or not node.is_inside_tree():
			gone = true
			continue
		var s: Dictionary = _seen[node]
		var p: Vector3 = node.global_position
		if p.y < FLOOR:
			_respawn(node, s)
		elif p.distance_squared_to(s.pos) < 0.000001:
			if not s.has_home or s.still < STILL:
				s.still += SCAN
				if s.still >= STILL:
					s.home = p
					s.rot = node.global_rotation_degrees
					s.has_home = true
		else:
			s.still = 0.0
			s.pos = p
	if gone:
		_forget_gone()


func _respawn(node: Node3D, s: Dictionary) -> void:
	if not s.has_home:
		return
	var h: Vector3 = s.home
	var r: Vector3 = s.rot
	var server = ctx["server"]
	server.run({"cmd": "move", "name": String(node.name), "position": [h.x, h.y, h.z], "rotation": [r.x, r.y, r.z]})
	server.run({"cmd": "physics_push", "name": String(node.name), "velocity": [0, 0, 0]})
	s.pos = h
	s.still = 0.0
