extends SlopitectModule

# Jump with the right A button. A second A press in the air starts flying:
# hold A to rise, hold B to sink, and sinking onto the ground lands you
# (a quick double A while flying drops you instead). On the ground you
# follow the landscape's height, and walking off a drop taller than STEP
# falls. Runs after controls, so it sets the play area's height last.
#
# Per frame it only does the work the state needs: with no landscape and
# your feet on the floor it just checks nothing else moved you.

const GRAVITY := 9.8
const JUMP_SPEED := 4.8  # m/s up: about 1.2 m, enough for a 1 m box
const FLY_SPEED := 3.0  # m/s up or down while flying
const STEP := 0.6  # a step up or down this high is walked, taller falls
const MOVED := 0.3  # m: moved this far by something else (a teleport) takes the new height
const DOUBLE_A := 350  # ms between two A presses that drop you out of flying

var _origin: Node3D = null
var _feet := 0.0  # the play area's height now
var _vy := 0.0
var _air := false
var _can_fly := false  # a second A press in the air starts flying
var _flying := false
var _a_down := false  # right A held
var _b_down := false  # right B held
var _lib: SlopitectModule
var _landscape: SlopitectModule  # through lib, rather than looking it up every frame
var _last_a := -10000  # ticks of the last A press while flying


func setup() -> String:
	set_process_priority(100)
	return ""


func lib_ready(lib) -> void:
	_lib = lib
	_landscape = null
	if lib != null:
		lib.watch(self, "landscape", _landscape_here, _landscape_gone)


func _landscape_here(landscape: SlopitectModule) -> void:
	_landscape = landscape


func _landscape_gone(_old: SlopitectModule) -> void:
	_landscape = null


func _exit_tree() -> void:
	_landscape = null
	_origin = null


func on_action(action: String, down: bool) -> bool:
	if action == "right_a":
		return _a(down)
	if action == "right_b":
		return _b(down)
	return false


func _a(down: bool) -> bool:
	if not down:
		var held := _a_down
		_a_down = false
		return held
	if _origin == null:
		return false
	if _flying:
		var now := Time.get_ticks_msec()
		if now - _last_a < DOUBLE_A:  # double A: stop flying and fall
			_flying = false
			_air = true
			_vy = 0.0
			_can_fly = false
			_last_a = -10000
			return true
		_last_a = now
		_a_down = true
		return true
	if _air:
		if _can_fly:  # second press in the air: fly
			_can_fly = false
			_flying = true
			_air = false
			_vy = 0.0
			_a_down = true
		return true
	_air = true
	_vy = JUMP_SPEED
	_can_fly = true
	return true


func _b(down: bool) -> bool:
	if not down:
		var held := _b_down
		_b_down = false
		return held
	if _flying:
		_b_down = true
		return true
	return false


func _process(delta: float) -> void:
	if _origin == null:
		_origin = (ctx["camera"] as Node3D).get_parent() as Node3D
		if _origin == null:
			return
		_feet = _origin.global_position.y
	var y := _origin.global_position.y
	# Moved by something else (a teleport): take the new height.
	if not _air and not _flying and absf(y - _feet) > MOVED:
		_feet = y
	var target := 0.0
	if _landscape != null:
		var head := (ctx["camera"] as Node3D).global_position
		target = _ground(head.x, head.z)
	elif not _air and not _flying and _feet == target and y == _feet:
		return  # on the floor and nothing moved you: nothing to do
	if _flying:
		_fly(delta, target)
	elif _air:
		_vy -= GRAVITY * delta
		_feet += _vy * delta
		if _vy <= 0.0 and _feet <= target:
			_feet = target
			_air = false
			_can_fly = false
	elif target < _feet - STEP:
		_air = true  # walked off an edge: fall
		_vy = 0.0
		_can_fly = true
	else:
		_feet = target
	_origin.global_position.y = _feet


# Flying: no gravity. A rises, B sinks; sinking onto the ground lands.
func _fly(delta: float, target: float) -> void:
	_vy = 0.0
	if _a_down:
		_feet += FLY_SPEED * delta
	if _b_down:
		_feet -= FLY_SPEED * delta
	if _feet <= target:
		_feet = target
		if _b_down:
			_flying = false
			_can_fly = false


# The landscape's height under (x, z), or the floor (0) off it.
func _ground(x: float, z: float) -> float:
	if is_instance_valid(_landscape) and _landscape.call("inside", x, z):
		return float(_landscape.call("height_at", x, z))
	return 0.0
