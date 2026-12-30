extends SlopitectModule

# Gives the person a column body at hip height: a hidden column collider
# that follows them, so things with physics on bump into them.
#
# Idle means off: only physics.gd and joints.gd make bodies that can bump
# into it, so the column follows you only while one of them is loaded. With
# no lib to say which modules are loaded, it follows you all the time.

const RADIUS := 0.11
const HEIGHT := 0.5
const HIP_Y := 0.95  # the column's middle, above the floor
const BODY_MAKERS := ["physics", "joints"]  # the modules whose bodies it bumps

var _collider: AnimatableBody3D
var _camera: Node3D
var _lib: SlopitectModule
var _makers := {}  # loaded body-making module name -> true


func setup() -> String:
	_camera = ctx["camera"]
	_collider = AnimatableBody3D.new()
	_collider.name = "PlayerColumn"
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = RADIUS
	cylinder.height = HEIGHT
	shape.shape = cylinder
	_collider.add_child(shape)
	add_child(_collider)
	set_physics_process(true)  # until lib says whether anything can bump into it
	return ""


func lib_ready(lib) -> void:
	_lib = lib
	_makers.clear()
	if lib != null:
		for maker in BODY_MAKERS:
			lib.watch(self, maker, _maker_here, _maker_gone)
	_update()


func _maker_here(m: SlopitectModule) -> void:
	_makers[String(m.name)] = true
	_update()


func _maker_gone(m: SlopitectModule) -> void:
	_makers.erase(String(m.name))
	_update()


func _update() -> void:
	var on := _lib == null or not _makers.is_empty()
	set_physics_process(on)
	if on:
		_follow()


func _exit_tree() -> void:
	set_physics_process(false)
	if is_instance_valid(_collider):
		_collider.queue_free()


func _physics_process(_delta: float) -> void:
	_follow()


func _follow() -> void:
	if _camera == null or not is_instance_valid(_collider) or not _collider.is_inside_tree():
		return
	var p := _camera.global_position
	_collider.global_position = Vector3(p.x, HIP_Y, p.z)
