extends SlopitectModule

# Wave at the avatar and it waves back. Make a finger gun near it (grip
# curled, trigger untouched) and it puts its hands up.
#
# Idle means off: a slow look (LOOK times a second) checks whether a hand is
# anywhere near the avatar, and only then does the per-frame gesture check
# run. With your hands away from it, greet costs nothing per frame.

const NEAR := 2.0  # m, how close a hand must be to the avatar (sideways)
const NEAR_UP := 1.5  # m, and up or down
const SWING := 0.1  # m a hand must travel to count as a swing
const WAVE_SWINGS := 3  # reversals within about 1.5 s make a wave
const WAVE_WINDOW := 1.5  # s
const GUN_GRIP := 0.6  # how far the grip must be squeezed
const GUN_HOLD := 0.4  # s the gun pose must hold
const COOL := 3.0  # s before the avatar reacts again
const LOOK := 0.25  # s between "is a hand near?" looks while idle
const HANDS := ["left", "right"]

var _lib: SlopitectModule
var _avatar: SlopitectModule
var _controls: SlopitectModule
var _grab: SlopitectModule = null  # grab.gd: holds the things the hands have picked up
var _look: Timer
var _cool := 0.0
var _hold := {"left": 0.0, "right": 0.0}
var _swing := {"left": {}, "right": {}}


func setup() -> String:
	set_process(false)
	_look = Timer.new()
	_look.name = "GreetLook"
	_look.wait_time = LOOK
	_look.timeout.connect(_look_for_hands)
	add_child(_look)
	return ""


func lib_ready(lib) -> void:
	_lib = lib
	if lib == null:
		_avatar = null
		_controls = null
		_grab = null
		_update()
		return
	lib.watch(self, "avatar", _avatar_here, _avatar_gone)
	lib.watch(self, "controls", _controls_here, _controls_gone)
	lib.watch(self, "grab", _grab_here, _grab_gone)


func _avatar_here(m: SlopitectModule) -> void:
	_avatar = m
	_update()


func _avatar_gone(_m: SlopitectModule) -> void:
	_avatar = null
	_update()


func _controls_here(m: SlopitectModule) -> void:
	_controls = m
	_update()


func _controls_gone(_m: SlopitectModule) -> void:
	_controls = null
	_update()


func _grab_here(m: SlopitectModule) -> void:
	_grab = m


func _grab_gone(_m: SlopitectModule) -> void:
	_grab = null


# Watching needs both the avatar and the controls; without them greet is off.
func _update() -> void:
	var can := _avatar != null and _controls != null
	if not can:
		set_process(false)
		_forget()
		if _look and not _look.is_stopped():
			_look.stop()
	elif _look and _look.is_stopped() and not is_processing():
		_look.start()


func _exit_tree() -> void:
	set_process(false)
	if is_instance_valid(_look):
		_look.stop()
		_look.queue_free()
	_avatar = null
	_controls = null
	_grab = null


# The avatar's spot, or null when it has none right now.
func _avatar_at():
	if _avatar == null:
		return null
	var root: Node3D = _avatar.root()
	return root.global_position if root != null and root.is_inside_tree() else null


func _near(p: Vector3, at: Vector3) -> bool:
	return Vector2(p.x - at.x, p.z - at.z).length() < NEAR and absf(p.y - at.y) < NEAR_UP


func _hand_near(at: Vector3) -> bool:
	for hand in HANDS:
		var c := ctx[hand] as XRController3D
		if c != null and _near(c.global_position, at):
			return true
	return false


# Idle: a hand came near, so watch every frame.
func _look_for_hands() -> void:
	var at = _avatar_at()
	if at != null and _hand_near(at):
		_look.stop()
		set_process(true)


func _forget() -> void:
	for hand in HANDS:
		_swing[hand].clear()
		_hold[hand] = 0.0


func _process(delta: float) -> void:
	var at = _avatar_at()
	if at == null or _controls == null:
		_go_idle()
		return
	_cool = maxf(_cool - delta, 0.0)
	var any_near := false
	for hand in HANDS:
		var c := ctx[hand] as XRController3D
		if c == null:
			continue
		var p := c.global_position
		if not _near(p, at):
			# Away from the avatar neither gesture can count.
			_swing[hand].clear()
			_hold[hand] = 0.0
			continue
		any_near = true
		# Wave: the hand swings side to side near the avatar.
		if _wave(hand, (ctx["camera"].global_transform.affine_inverse() * p).x, true) and _cool <= 0.0:
			_react("wave", "cute", 2.5)
		# Finger gun: grip curled, trigger untouched, aimed at the face, held a
		# moment. Not while a hand holds something (checked last: it's a list).
		var gun: bool = _controls.value(hand, "grip") >= GUN_GRIP \
			and _controls.value(hand, "trigger") < 0.1 \
			and _controls.value(hand, "trigger_touch") == 0.0 \
			and _aimed_at(c, at) and (_grab == null or _grab.held().is_empty())
		_hold[hand] = _hold[hand] + delta if gun else 0.0
		if _hold[hand] >= GUN_HOLD and _cool <= 0.0:
			_react("hands_up", "surprised", 3.0)
			_hold[hand] = 0.0
	if not any_near and _cool <= 0.0:
		_go_idle()


func _react(state: String, emotion: String, seconds: float) -> void:
	_avatar.set_state(state, seconds)
	_avatar.set_emotion(emotion, seconds)
	_cool = COOL


# Back to the slow look (the cool-down has run out, so nothing is lost).
func _go_idle() -> void:
	set_process(false)
	_forget()
	if _avatar != null and _controls != null and _look.is_stopped():
		_look.start()


# True when the hand points at the avatar's face.
func _aimed_at(c: XRController3D, at: Vector3) -> bool:
	return (-c.global_basis.z).dot((at + Vector3(0, 0.1, 0) - c.global_position).normalized()) > 0.9


# True once a hand has swung side to side enough times near the avatar.
func _wave(hand: String, x: float, near: bool) -> bool:
	var s: Dictionary = _swing[hand]
	if not near:
		s.clear()
		return false
	var now := Time.get_ticks_msec() / 1000.0
	if s.is_empty():
		s.merge({"dir": 0, "peak": x, "swings": 0, "t": now})
		return false
	if now - s.t > WAVE_WINDOW:
		s.swings = 0
		s.t = now
	var turned := false
	if s.dir == 0:
		if absf(x - s.peak) > SWING:
			s.dir = 1 if x > s.peak else -1
			s.peak = x
	elif s.dir > 0:
		if x > s.peak:
			s.peak = x
		elif s.peak - x > SWING:
			s.dir = -1
			s.peak = x
			turned = true
	else:
		if x < s.peak:
			s.peak = x
		elif x - s.peak > SWING:
			s.dir = 1
			s.peak = x
			turned = true
	if turned:
		s.swings += 1
		s.t = now
		if s.swings >= WAVE_SWINGS:
			s.swings = 0
			return true
	return false
