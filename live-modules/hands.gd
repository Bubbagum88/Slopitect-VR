extends SlopitectModule

# Slopitect live module: hands.
# Drawn hands with coloured nails on both controllers (one smooth skinned
# mesh per hand, built in code; see "Building a hand"), in place of the
# APK's box on each one. They pose like the Oculus Home hands, from what
# each finger touches: the index finger points when it is off the trigger,
# rests curled on it when touching and closes as it is pulled; the thumb
# lies on the buttons or thumbstick when touching them and lifts off them
# when not (a thumbs-up with the grip held); the middle, ring and little
# fingers close with the grip. What each finger touches and presses comes
# from the controls module (value()); without it the hands stay open. The
# boxes come back when the module is unloaded.
# Hide hands: a switch in the Settings window (hands_hide, also usable by the
# agent); it hides the beatsaber module's sabers too.
# Hands or sabers: a choice in the Settings window (hands_style, also usable
# by the agent; isaac's choice, 2026-10-29, taking over from the headset
# agent's hand_style.gd). With sabers chosen and the beatsaber module
# loaded, its sabers show and the hands hide; with hands chosen, the hands
# show and beatsaber's sabers hide (and cut nothing). Without beatsaber the
# hands show either way. beatsaber asks sabers_shown().
# The colours and the hide switch are kept in the app's own storage (user://hands.json).
# How the hands sit on the controllers (grip_angle, grip_offset, rest_curl) is
# tuned from the PC with hands_config and kept there too.

const SETTINGS_PATH := "user://hands.json"
const DEFAULTS := {
	"skin": "#e0ac80",
	"nails_left": ["#ff3b7a", "#ff3b7a", "#ff3b7a", "#ff3b7a", "#ff3b7a"],
	"nails_right": ["#ff3b7a", "#ff3b7a", "#ff3b7a", "#ff3b7a", "#ff3b7a"],
	"hidden": false,
	"style": "hand",
	"grip_angle": 45.0,
	"grip_offset": [0.0, -1.8, 1.8],
	"rest_curl": 0.5,
}
const FINGER_LEN := [0.072, 0.08, 0.075, 0.06]  # index to pinky, metres
const FINGER_R := [0.0095, 0.0095, 0.009, 0.008]
const SPLIT := [0.45, 0.3, 0.25]  # how a finger's length splits into its three bones
const CURL := [75.0, 95.0, 70.0]  # degrees each bone bends when fully curled
const FOLLOW := 18.0  # how fast a finger catches up with the press
const SETTLED := 0.001  # a finger this close to where it's going counts as there
const INDEX_ON := 0.35  # index curl when it rests on the trigger without pulling
const THUMB_ON := 0.75  # thumb curl when it rests on a button or the thumbstick

# Fitting a hand to the controller. The controller nodes follow the "aim"
# pose (Godot's default action map binds the default pose to aim): -Z where
# the controller points, +Y up, origin near its front. The handle is that
# turned up by grip_angle degrees, its middle at grip_offset (cm, right hand,
# x mirrored for the left). The defaults are the Touch numbers Chromium
# uses for WebXR: 45 degrees and 2.5 cm down the handle. The hand is built
# flat with fingers along -Z, then laid on the handle: back of the hand
# outward, fingers round the front, index finger at the top, and turned by
# HAND_TILT so the handle runs across the palm and the wrist drops back
# (a real fist holds a handle slanted, not square). PALM_AT is where the
# hand's own origin sits (metres, right hand): outward from the handle's
# middle, forward, along it.
const PALM_AT := Vector3(0.032, 0.002, 0.004)
const HAND_TILT := 40.0
const THUMB_SPREAD := 35.0  # degrees the thumb is built turned away from the fingers (its rest pose in the mesh)
const THUMB_UP := 75.0  # degrees it turns away when lifted off the buttons (a thumbs-up with the grip held)
const GRIP_ANGLE_RANGE := [-30.0, 90.0]
const GRIP_OFFSET_MAX := 15.0  # cm, each of x, y, z

# The colours the Settings window offers (isaac's comfort settings, 2026-10-29).
const SKINS := {"Light": "#f1c9a5", "Tan": "#e0ac80", "Brown": "#a86b45", "Dark": "#5c3a24", "Blue": "#5b7bd6"}
const NAILS := {"Pink": "#ff3b7a", "Red": "#d1263b", "Blue": "#3b6bff", "Black": "#16161c", "Clear": "#f4e6e0"}

var settings := DEFAULTS.duplicate(true)
var _hands := []  # {"node", "hand", "side", "skel", "mesh", "fingers", "thumb" (bone ids), "curl", ...}
var _skin: StandardMaterial3D
var _boxes := []  # the APK's controller boxes we hid
var _beat := false  # true while the beatsaber module is loaded
var _controls: SlopitectModule  # the controls module while it's loaded
var _lib: SlopitectModule


func setup() -> String:
	_skin = StandardMaterial3D.new()
	_skin.roughness = 0.7
	_skin.metallic_specular = 0.35
	_skin.vertex_color_use_as_albedo = true
	_skin.vertex_color_is_srgb = true
	_skin.rim_enabled = true  # a soft light round the edges, so the skin doesn't look like plastic
	_skin.rim = 0.45
	_skin.rim_tint = 0.65
	_nail_mat = StandardMaterial3D.new()
	_nail_mat.roughness = 0.2
	_nail_mat.metallic_specular = 0.9
	_nail_mat.vertex_color_use_as_albedo = true
	_nail_mat.vertex_color_is_srgb = true
	_apply_colours()
	_hands.append(_make_hand("left", 1.0))
	_hands.append(_make_hand("right", -1.0))
	for hand in ["left", "right"]:
		var box := (ctx[hand] as Node).get_node_or_null("Mesh") as Node3D
		if box != null and box.visible:
			box.visible = false
			_boxes.append(box)
	_apply_visible()
	register("hands_status", _status, "the hands' colours")
	register("hands_colours", _colours_command, "change the hands' colours in the headset (a comfort setting): any of skin (#rrggbb), nails (#rrggbb, every nail)")
	register("hands_style", _style_command, "hands or the beatsaber sabers in the headset (a comfort setting): style (hand or saber)")
	register("hands_hide", _hide_command, "show or hide the hands in the headset (a comfort setting): hidden (true or false)")
	register("hands_config", _config, "from the PC only: any of skin (#rrggbb), nails (#rrggbb, or 1 to 5 of them thumb to pinky, for both hands), nails_left, nails_right, hidden (true/false), style (hand or saber), grip_angle (degrees the handle tilts up, -30 to 90), grip_offset ([x, y, z] cm from the controller's point to the handle, right hand), rest_curl (0 to 1, how far the fingers wrap with nothing pressed), or reset true")
	return ""


# The saved colours and fit, and the modules the hands follow.
func lib_ready(lib) -> void:
	_lib = lib
	if lib == null:
		return
	_load()
	_refresh()
	lib.watch(self, "controls", _controls_here, _controls_gone)
	lib.watch(self, "beatsaber", _beat_here, _beat_gone)


func _controls_here(controls: SlopitectModule) -> void:
	_controls = controls
	_apply_visible()


func _controls_gone(_controls_module: SlopitectModule) -> void:
	_controls = null
	_apply_visible()


func _beat_here(_beatsaber: SlopitectModule) -> void:
	_beat = true
	_apply_visible()


func _beat_gone(_beatsaber: SlopitectModule) -> void:
	_beat = false
	_apply_visible()


func _exit_tree() -> void:
	for box in _boxes:
		if is_instance_valid(box):
			box.visible = true
	_boxes.clear()
	for h in _hands:
		if is_instance_valid(h["node"]):
			h["node"].queue_free()
	_hands.clear()


func _process(delta: float) -> void:
	var controls := _controls
	var k := clampf(delta * FOLLOW, 0.0, 1.0)
	for h in _hands:
		var grip := 0.0
		var trigger := 0.0
		var thumb_on := 0.0
		var finger_on := 0.0
		if controls:
			grip = controls.call("value", h["hand"], "grip")
			trigger = controls.call("value", h["hand"], "trigger")
			thumb_on = controls.call("value", h["hand"], "thumb_touch")
			finger_on = controls.call("value", h["hand"], "trigger_touch")
		# The fingers rest round the handle a little even when nothing is pressed.
		var rest: float = settings["rest_curl"]
		var held := lerpf(rest, 1.0, grip)
		# Off the trigger the index points; off the buttons the thumb lifts.
		var index := lerpf(INDEX_ON, 1.0, trigger) if finger_on > 0.5 or trigger > 0.0 else 0.0
		var targets := [THUMB_ON * thumb_on, index, held, held, held]
		var curl: Array = h["curl"]
		# Fingers already where they're going (a hand at rest, most of the
		# time) aren't set again: 15 joints a hand every frame for nothing.
		var still := true
		for i in 5:
			if absf(curl[i] - targets[i]) > SETTLED:
				still = false
		if still and h.get("settled", false):
			continue
		for i in 5:
			curl[i] = targets[i] if still else lerpf(curl[i], targets[i], k)
		h["settled"] = still
		_pose(h, curl)


# --- Hiding ----------------------------------------------------------------------------

# The hands show unless the person hid them in Settings or beatsaber is
# loaded. The fingers move only while they show and controls is loaded.
func _apply_visible() -> void:
	var show: bool = not (settings["hidden"] == true or (_beat and settings["style"] == "saber"))
	for h in _hands:
		if is_instance_valid(h["node"]):
			(h["node"] as Node3D).visible = show
	set_process(show and _controls != null)


func _refresh() -> void:
	if _lib:
		_lib.touch(self)  # the Settings window shows the new values
	_apply_colours()
	_apply_visible()
	for h in _hands:
		_fit(h)


# For the beatsaber module: whether its sabers should show.
func sabers_shown() -> bool:
	return settings["style"] == "saber" and settings["hidden"] != true


# --- Building a hand -------------------------------------------------------------------

# Each hand is one smooth skin, drawn in code (no model files): a palm with a
# thumb pad and knuckles, tapered fingers with rounded tips, and nails, bent
# by a skeleton (16 bones) so the fingers bend smoothly at the joints. Two
# draw calls a hand (skin and nails), where the old capsules were 22.
# The hand is built flat in the same frame as before: palm down (-Y), fingers
# along -Z, wrist toward +Z, thumb on the side toward +X for the left hand.
const SEGS := 14  # points round a finger
const PALM_SEGS := 44  # points round the palm (enough for its lines)
const PALM_RINGS := 32  # rings wrist to knuckles
const KNUCKLE_X := [0.0285, 0.0095, -0.0095, -0.0285]  # index to pinky (left hand; mirrored for the right)
const KNUCKLE_Z := [-0.023, -0.025, -0.022, -0.016]  # the knuckles make an arc, middle finger furthest forward
const SPLAY := [-3.0, 0.0, 3.0, 6.0]  # degrees each finger turns out (outward is + for the pinky side)
const SPLAY_OPEN := [-4.0, -1.0, 2.0, 5.0]  # more spread when the finger is open, none when it's curled
const THUMB_AT := Vector3(0.038, -0.01, 0.025)
const THUMB_LEN := 0.065
const THUMB_R := 0.0115
# The palm, wrist to knuckles: [z, half width, half thickness, y, squareness].
const PALM := [
	[0.082, 0.018, 0.0115, 0.0, 2.2], [0.076, 0.022, 0.014, 0.0, 2.3], [0.062, 0.029, 0.0155, 0.0, 2.5],
	[0.044, 0.037, 0.0158, 0.0, 2.7], [0.022, 0.042, 0.0148, 0.0, 2.9], [0.002, 0.0432, 0.0138, 0.001, 3.0],
	[-0.014, 0.0425, 0.0125, 0.002, 3.0], [-0.022, 0.039, 0.0105, 0.002, 2.8], [-0.028, 0.031, 0.0072, 0.002, 2.5],
]
# The palm's lines, as points [across toward the thumb, z] in metres: the
# heart line, the head line and the life line round the thumb pad.
const PALM_LINES := [
	[Vector2(-0.044, 0.002), Vector2(-0.02, -0.002), Vector2(0.0, -0.006), Vector2(0.014, -0.014)],
	[Vector2(0.04, 0.004), Vector2(0.02, 0.012), Vector2(0.0, 0.02), Vector2(-0.022, 0.03)],
	[Vector2(0.04, 0.006), Vector2(0.026, 0.02), Vector2(0.02, 0.04), Vector2(0.022, 0.06), Vector2(0.026, 0.074)],
]
# Skin shading painted into the mesh (multiplies the chosen skin colour).
const TINT_BACK := Color(0.93, 0.92, 0.92)
const TINT_PALM := Color(1.0, 0.96, 0.94)
const TINT_TIP := Color(1.0, 0.84, 0.82)
const TINT_KNUCKLE := Color(0.97, 0.82, 0.79)
const TINT_CREASE := Color(0.77, 0.69, 0.67)
const TINT_LINE := Color(0.8, 0.68, 0.65)
const NAIL_TIP := Color(1.0, 0.97, 0.93)  # the free edge of a nail, lighter than its colour

var _nail_mat: StandardMaterial3D


func _make_hand(hand: String, side: float) -> Dictionary:
	var root := Node3D.new()
	root.name = "hands_" + hand
	var skel := Skeleton3D.new()
	skel.name = "Skeleton"
	root.add_child(skel)
	var palm := skel.add_bone("palm")
	var fingers := []
	for i in 4:
		var at := Transform3D(Basis(Vector3.UP, deg_to_rad(side * SPLAY[i])), Vector3(side * KNUCKLE_X[i], 0.002, KNUCKLE_Z[i]))
		fingers.append(_bone_chain(skel, "f%d" % i, palm, at, FINGER_LEN[i]))
	var thumb_rest := Transform3D(Basis.from_euler(Vector3(deg_to_rad(-10.0), deg_to_rad(-THUMB_SPREAD * side), 0.0)),
		Vector3(side * THUMB_AT.x, THUMB_AT.y, THUMB_AT.z))
	var thumb := _bone_chain(skel, "t", palm, thumb_rest, THUMB_LEN)
	skel.reset_bone_poses()

	# The skin, then the nails, each as its own surface.
	var skin := _new_build()
	var nails := _new_build()
	_palm_tube(skin, palm, side)
	for i in 4:
		_finger_tube(skin, nails, skel, palm, fingers[i], FINGER_LEN[i], FINGER_R[i], i + 1, false)
	_finger_tube(skin, nails, skel, palm, thumb, THUMB_LEN, THUMB_R, 0, true)
	var mesh_node := MeshInstance3D.new()
	mesh_node.name = "Mesh"
	mesh_node.custom_aabb = AABB(Vector3(-0.15, -0.15, -0.15), Vector3(0.3, 0.3, 0.3))  # fingers move outside the rest box
	skel.add_child(mesh_node)
	mesh_node.skeleton = NodePath("..")
	mesh_node.skin = skel.create_skin_from_rest_transforms()
	(ctx[hand] as Node3D).add_child(root)
	var made := {"node": root, "hand": hand, "side": side, "skel": skel, "mesh": mesh_node, "fingers": fingers, "thumb": thumb,
		"skin_arrays": _commit(skin), "nail_arrays": _commit(nails), "nail_of": nails["f"], "nail_shade": nails["c"], "curl": [0.0, 0.0, 0.0, 0.0, 0.0]}
	_paint(made)
	_fit(made)
	return made


# Three bones in a row along -Z, the first at `at` under `parent`.
func _bone_chain(skel: Skeleton3D, name_prefix: String, parent: int, at: Transform3D, length: float) -> Array:
	var bones := []
	for j in 3:
		var b := skel.add_bone("%s_%d" % [name_prefix, j])
		skel.set_bone_parent(b, parent)
		skel.set_bone_rest(b, at if j == 0 else Transform3D(Basis(), Vector3(0.0, 0.0, -length * SPLIT[j - 1])))
		bones.append(b)
		parent = b
	return bones


# Poses the bones from how far each finger is curled (0 open to 1 closed),
# thumb first.
func _pose(h: Dictionary, curl: Array) -> void:
	var skel: Skeleton3D = h["skel"]
	var side: float = h["side"]
	for i in 4:
		var bones: Array = h["fingers"][i]
		for j in 3:
			var q := Quaternion(Vector3.RIGHT, -deg_to_rad(CURL[j]) * curl[i + 1])
			if j == 0:
				q = Quaternion(Vector3.UP, deg_to_rad(side * (SPLAY[i] + SPLAY_OPEN[i] * (1.0 - curl[i + 1])))) * q
			skel.set_bone_pose_rotation(bones[j], q)
	var t: Array = h["thumb"]
	skel.set_bone_pose_rotation(t[0], Quaternion.from_euler(Vector3(deg_to_rad(-20.0 * curl[0]), deg_to_rad(side * THUMB_UP * (curl[0] - 1.0)), 0.0)))
	skel.set_bone_pose_rotation(t[1], Quaternion(Vector3.RIGHT, -deg_to_rad(30.0) * curl[0]))
	skel.set_bone_pose_rotation(t[2], Quaternion(Vector3.RIGHT, -deg_to_rad(45.0) * curl[0]))


# Lays a hand on its controller's handle (see PALM_AT).
func _fit(h: Dictionary) -> void:
	var side: float = h["side"]  # +1 left, -1 right
	var offset: Array = settings["grip_offset"]
	var grip := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(settings["grip_angle"])),
		Vector3(-side * offset[0], offset[1], offset[2]) / 100.0)
	# The hand's own axes on the handle: across the knuckles runs along the
	# handle (index at the top), the back of the hand faces out, the fingers
	# point forward.
	var lay := Basis(Vector3(0.0, 0.0, -side), Vector3(-side, 0.0, 0.0), Vector3(0.0, 1.0, 0.0))
	(h["node"] as Node3D).transform = grip * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(HAND_TILT)), Vector3.ZERO) \
		* Transform3D(lay, Vector3(-side * PALM_AT.x, PALM_AT.y, PALM_AT.z))


# --- The mesh ----------------------------------------------------------------------------

func _new_build() -> Dictionary:
	return {"v": PackedVector3Array(), "b": [], "w": [], "c": PackedColorArray(), "i": PackedInt32Array(), "f": PackedInt32Array()}


func _vert(m: Dictionary, p: Vector3, bw: Array, colour: Color, finger := 0) -> void:
	m["v"].append(p)
	m["b"].append(bw[0])
	m["w"].append(bw[1])
	m["c"].append(colour)
	m["f"].append(finger)


func _commit(m: Dictionary) -> Array:
	var st := SurfaceTool.new()
	st.set_skin_weight_count(SurfaceTool.SKIN_4_WEIGHTS)
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for n in m["v"].size():
		st.set_bones(m["b"][n])
		st.set_weights(m["w"][n])
		st.set_color(m["c"][n])
		st.add_vertex(m["v"][n])
	for n in m["i"]:
		st.add_index(n)
	st.generate_normals()
	return st.commit_to_arrays()


func _solid(bone: int) -> Array:
	return [PackedInt32Array([bone, 0, 0, 0]), PackedFloat32Array([1.0, 0.0, 0.0, 0.0])]


# Weights for a point `s` along a chain whose joints are at `joints`
# (bones[k] before joint k, bones[k + 1] after it), blended over `width`.
func _blend(s: float, joints: Array, bones: Array, width: float) -> Array:
	var k := 0
	for n in joints.size():
		if absf(s - joints[n]) < absf(s - joints[k]):
			k = n
	var t := smoothstep(joints[k] - width, joints[k] + width, s)
	return [PackedInt32Array([bones[k], bones[k + 1], 0, 0]), PackedFloat32Array([1.0 - t, t, 0.0, 0.0])]


func _spow(v: float, e: float) -> float:
	return signf(v) * pow(absf(v), 2.0 / e)


# A tube of rings joined by quads, with a rounded point closing each end.
# Each ring: {"c": centre, "x", "y": its axes (the tube runs along x cross y
# reversed), "rx", "ry", "e" (2 round, higher squarer), "bw": weights,
# "tint", "crease" / "pcrease" (a wrinkle line on the back / palm side),
# "knuckle" (redden and raise the back)}. `paint` recolours points:
# (ring, x, y, tint) -> tint. `mod` nudges points: (ring, x, y) ->
# Vector3 offset in the ring's frame (x, y, back along the tube).
func _tube(m: Dictionary, rings: Array, segs: int, start: Vector3, end: Vector3, mod: Callable, finger := 0, paint := Callable()) -> void:
	var first: int = m["v"].size()
	for r in rings:
		for k in segs:
			var a := TAU * k / segs
			var lx: float = r["rx"] * _spow(cos(a), r["e"])
			var ly: float = r["ry"] * _spow(sin(a), r["e"])
			var off := mod.call(r, lx, ly) as Vector3 if mod.is_valid() else Vector3.ZERO
			var along := (r["y"] as Vector3).cross(r["x"])
			var p: Vector3 = r["c"] + r["x"] * (lx + off.x) + r["y"] * (ly + off.y) + along * off.z
			var tint: Color = r["tint"]
			var up := sin(a)
			if up < 0.0:
				tint = tint.lerp(TINT_PALM, -up * 0.7 * r.get("palm_tint", 1.0)).lerp(TINT_CREASE, pow(-up, 1.5) * r.get("pcrease", 0.0))
			else:
				tint = tint.lerp(TINT_CREASE, pow(up, 1.5) * r.get("crease", 0.0)).lerp(TINT_KNUCKLE, up * up * r.get("knuckle", 0.0) * 0.5)
			if paint.is_valid():
				tint = paint.call(r, lx, ly, tint)
			_vert(m, p, r["bw"], tint, finger)
	var last: int = first + (rings.size() - 1) * segs
	for i in rings.size() - 1:
		for k in segs:
			var a0 := first + i * segs + k
			var a1 := first + i * segs + (k + 1) % segs
			m["i"].append_array([a0, a1, a0 + segs, a1, a1 + segs, a0 + segs])
	var pole: int = m["v"].size()
	_vert(m, start, rings[0]["bw"], rings[0]["tint"], finger)
	_vert(m, end, rings[-1]["bw"], rings[-1]["tint"], finger)
	for k in segs:
		m["i"].append_array([pole, first + (k + 1) % segs, first + k])
		m["i"].append_array([last + k, last + (k + 1) % segs, pole + 1])


func _palm_tube(m: Dictionary, palm: int, side: float) -> void:
	var rings := []
	for n in PALM_RINGS:
		var z := lerpf(PALM[0][0], PALM[-1][0], float(n) / (PALM_RINGS - 1))
		var k := 1
		while k < PALM.size() - 1 and z < PALM[k][0]:
			k += 1
		var t := inverse_lerp(PALM[k - 1][0], PALM[k][0], z)
		var row := []
		for c in 5:
			row.append(lerpf(PALM[k - 1][c], PALM[k][c], t))
		rings.append({"c": Vector3(0.0, row[3], z), "x": Vector3.RIGHT, "y": Vector3.UP, "rx": row[1], "ry": row[2],
			"e": row[4], "bw": _solid(palm), "tint": TINT_BACK, "z": z})
	_tube(m, rings, PALM_SEGS, Vector3(0.0, 0.0, 0.086), Vector3(0.0, 0.002, -0.031), _palm_shape.bind(side), 0, _palm_lines.bind(side))


# The palm's lines and the wrist crease, drawn into the palm side's shading.
func _palm_lines(r: Dictionary, x: float, y: float, tint: Color, side: float) -> Color:
	var under := clampf((-y / r["ry"] - 0.3) / 0.4, 0.0, 1.0)
	if under <= 0.0:
		return tint
	var at := Vector2(x * side, r["z"])
	var d := absf(at.y - 0.071) * 1.4
	for line in PALM_LINES:
		for n in line.size() - 1:
			d = minf(d, at.distance_to(Geometry2D.get_closest_point_to_segment(at, line[n], line[n + 1])))
	return tint.lerp(TINT_LINE, (1.0 - smoothstep(0.0008, 0.0026, d)) * under * 0.65)


# The palm's shape beyond its rings: the pad under the thumb, a smaller one on
# the little-finger side, a slight cup, and the knuckle line slanting back
# toward the little finger.
func _palm_shape(r: Dictionary, x: float, y: float, side: float) -> Vector3:
	var z: float = r["z"]
	var out: float = x * side / r["rx"]  # 1 at the thumb's edge, -1 at the little finger's
	var under: float = clampf(-y / r["ry"] * 0.5 + 0.5, 0.0, 1.0)  # 1 on the palm side
	var thenar: float = 0.009 * exp(-pow((z - 0.035) / 0.03, 2.0)) * pow(maxf(out, 0.0), 2.0) * under
	var hypo: float = 0.004 * exp(-pow((z - 0.04) / 0.035, 2.0)) * pow(maxf(-out, 0.0), 2.0) * under
	var cup: float = 0.0025 * (1.0 - out * out) * under * exp(-pow((z - 0.025) / 0.035, 2.0))
	var slant: float = 0.006 * clampf(-out, 0.0, 1.0) * clampf(-z / 0.028, 0.0, 1.0)
	return Vector3(side * (thenar * 0.7) - side * hypo * 0.5, -thenar * 0.6 - hypo * 0.6 + cup, -slant)


# A finger (or the thumb) from inside the palm to its rounded tip, and its nail.
func _finger_tube(m: Dictionary, nails: Dictionary, skel: Skeleton3D, palm: int, bones: Array, length: float, radius: float, finger: int, thumb: bool) -> void:
	var g := skel.get_bone_global_rest(bones[0])
	var j1: float = length * SPLIT[0]
	var j2: float = length * (SPLIT[0] + SPLIT[1])
	var joints := [0.0, j1, j2]
	var chain := [palm, bones[0], bones[1], bones[2]]
	var tip_r := (0.9 if thumb else 0.86) * radius
	var tip_c := length - tip_r
	# [s along the finger, radius scale, back wrinkle, palm crease, knuckle]
	var profile: Array
	if thumb:
		profile = [[-0.032, 1.45], [-0.018, 1.35], [-0.006, 1.18], [0.004, 1.08, 0.0, 0.5], [j1 * 0.6, 1.0]]
		profile += _wrinkles(j1, 1.02) + [[(j1 + j2) * 0.5, 0.95]] + _wrinkles(j2 - 0.002, 0.96)
		profile += [[(j2 - 0.002 + tip_c) * 0.5 + 0.002, 0.93], [tip_c, 0.9]]
	else:
		profile = [[-0.014, 1.16], [-0.004, 1.13, 0.0, 0.0, 1.0], [0.005, 1.02, 0.0, 0.8], [j1 * 0.55, 0.95]]
		profile += _wrinkles(j1, 0.99) + [[(j1 + j2) * 0.5, 0.9]] + _wrinkles(j2, 0.92)
		profile += [[(j2 + tip_c) * 0.5, 0.88], [tip_c, 0.86]]
	var rings := []
	for row in profile:
		var ring := _finger_ring(g, row[0], radius * row[1], joints, chain, radius, length)
		if row.size() > 2:
			ring.merge({"crease": row[2], "pcrease": row[3], "knuckle": row[4] if row.size() > 4 else 0.0}, true)
		rings.append(ring)
	for deg in [25.0, 50.0, 70.0]:
		var a := deg_to_rad(deg)
		rings.append(_finger_ring(g, tip_c + tip_r * sin(a), tip_r * cos(a), joints, chain, radius, length))
	var back := g * Vector3(0.0, 0.0, -profile[0][0] + radius)
	_tube(m, rings, SEGS, back, g * Vector3(0.0, 0.0, -(tip_c + tip_r)), _knuckle_bump, finger)
	_nail(nails, g, bones[2], radius, tip_c, tip_r, j2, length, profile, finger)


func _finger_ring(g: Transform3D, s: float, r: float, joints: Array, chain: Array, radius: float, length: float) -> Dictionary:
	var tint := TINT_BACK.lerp(TINT_TIP, smoothstep(length * 0.8, length, s))
	return {"c": g * Vector3(0.0, 0.0, -s), "x": g.basis.x, "y": g.basis.y, "rx": r * 1.05, "ry": r * 0.92, "e": 2.2,
		"bw": _blend(s, joints, chain, radius), "tint": tint, "palm_tint": smoothstep(0.002, 0.01, s),  # no light patch where it meets the hand
		"pad": _pad(s, length)}


# How much of a fingertip's shape a point at s has: flatter under the nail,
# a fuller pad underneath.
func _pad(s: float, length: float) -> float:
	return smoothstep(length * 0.7, length * 0.88, s)


# The fine lines over a finger joint: rings close together, alternately
# darker and dipped on the back, with a crease on the palm side.
func _wrinkles(at: float, scale: float) -> Array:
	return [[at - 0.0034, scale, 0.25, 0.0], [at - 0.0013, scale * 0.985, 0.9, 0.6], [at, scale, 0.35, 0.9],
		[at + 0.0013, scale * 0.985, 0.9, 0.6], [at + 0.0034, scale, 0.25, 0.0]]


# Raises the back of a finger where it meets the hand, the knuckle.
# Also shapes the fingertip: flatter on top, a fuller pad below.
func _knuckle_bump(r: Dictionary, _x: float, y: float) -> Vector3:
	var k: float = r.get("knuckle", 0.0)
	var pad: float = r.get("pad", 0.0)
	return Vector3(0.0, k * 0.0018 * pow(maxf(y / r["ry"], 0.0), 3.0) + y * pad * (-0.1 if y > 0.0 else 0.1), 0.0)


# A finger's radius scale at s, from its profile and the rounded tip.
func _radius_at(s: float, profile: Array, tip_c: float, tip_r: float, radius: float) -> float:
	if s >= tip_c:
		return sqrt(maxf(tip_r * tip_r - (s - tip_c) * (s - tip_c), 0.0))
	for n in range(1, profile.size()):
		if s <= profile[n][0]:
			var t: float = inverse_lerp(profile[n - 1][0], profile[n][0], s)
			return radius * lerpf(profile[n - 1][1], profile[n][1], t)
	return radius * profile[-1][1]


# A nail: a thin curved shell on the back of the last bone, from just past
# the last joint to just short of the tip, rounded at the cuticle.
func _nail(m: Dictionary, g: Transform3D, bone: int, radius: float, tip_c: float, tip_r: float, j2: float, length: float, profile: Array, finger: int) -> void:
	const NU := 6
	const NV := 6
	var s1 := tip_c + tip_r * 0.45
	var s0 := s1 - (length - j2) * 0.62
	var first: int = m["v"].size()
	for v in NV + 1:
		var fv := float(v) / NV
		var s := lerpf(s0, s1, fv)
		var r := _radius_at(s, profile, tip_c, tip_r, radius)
		var half := 0.9 * (0.55 + 0.45 * sqrt(clampf(fv * 3.0, 0.0, 1.0)))  # narrower at the cuticle
		for u in NU + 1:
			var fu := float(u) / NU * 2.0 - 1.0
			var a := PI / 2.0 - fu * half
			var lift := 1.0 + 0.1 * (1.0 - fu * fu) * (0.4 + 0.6 * sqrt(fv)) + 0.02
			var p := Vector3(r * 1.05 * _spow(cos(a), 2.2) * lift, r * 0.92 * _spow(sin(a), 2.2) * lift * (1.0 - 0.1 * _pad(s, length)), -s)
			_vert(m, g * p, _solid(bone), Color(smoothstep(0.72, 0.95, fv) * 0.8, 0.0, 0.0), finger)  # r: how far toward the free edge
	for v in NV:
		for u in NU:
			var a0 := first + v * (NU + 1) + u
			var b0 := a0 + NU + 1
			m["i"].append_array([a0, b0, a0 + 1, a0 + 1, b0, b0 + 1])


# Puts the skin and nail surfaces on a hand's mesh, nails in their colours.
func _paint(h: Dictionary) -> void:
	var nails: Array = (h["nail_arrays"] as Array).duplicate()
	var colours := PackedColorArray()
	var chosen: Array = settings["nails_" + h["hand"]]
	var shade: PackedColorArray = h["nail_shade"]
	for n in h["nail_of"].size():
		colours.append(Color.html(chosen[h["nail_of"][n]]).lerp(NAIL_TIP, shade[n].r))
	nails[Mesh.ARRAY_COLOR] = colours
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, h["skin_arrays"])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, nails)
	mesh.surface_set_material(0, _skin)
	mesh.surface_set_material(1, _nail_mat)
	(h["mesh"] as MeshInstance3D).mesh = mesh


func _apply_colours() -> void:
	_skin.albedo_color = Color.html(settings["skin"])
	for h in _hands:
		var now := [settings["nails_left"], settings["nails_right"]]
		if h.get("painted") != now:
			h["painted"] = now.duplicate(true)
			_paint(h)


# --- Commands and settings -------------------------------------------------------------

func _status(_request: Dictionary) -> Dictionary:
	return {"ok": true, "settings": settings, "controls": _controls != null}


# Its section of the Settings window (settings.gd): a few skin and nail
# colours to pick from, and a switch to hide the hands; any other colour is
# hands_colours or hands_config.
func settings_info() -> Dictionary:
	var out := []
	for part in [["skin", "Skin", SKINS, settings["skin"]], ["nails", "Nails", NAILS, settings["nails_left"][0]]]:
		var options := []
		for colour_name in part[2]:
			options.append({"label": colour_name, "value": part[2][colour_name], "color": part[2][colour_name]})
		out.append({"id": part[0], "type": "choice", "label": part[1], "value": part[3], "options": options, "columns": 3,
			"set": {"cmd": "hands_colours", part[0]: "{value}"}})
	out.append({"id": "style", "type": "choice", "label": "Hands or sabers", "value": settings["style"], "columns": 2,
		"options": [{"label": "Hands", "value": "hand"}, {"label": "Sabers", "value": "saber"}],
		"set": {"cmd": "hands_style", "style": "{value}"}})
	out.append({"id": "hidden", "type": "toggle", "label": "Hide hands", "value": settings["hidden"],
		"set": {"cmd": "hands_hide", "hidden": "{value}"}})
	return {"title": "Hands", "order": 30, "section": "Look", "settings": out}


# Skin and nail colours can change in the headset (isaac's choice,
# 2026-10-29); one colour per nail, reset and the hide switch stay with hands_config.
func _colours_command(request: Dictionary) -> Dictionary:
	var changes := {}
	for key in request:
		if key in ["cmd", "id"]:
			continue
		if not key in ["skin", "nails"] or typeof(request[key]) != TYPE_STRING:
			return {"ok": false, "error": "hands_colours changes skin or nails, each a colour like \"#e0ac80\""}
		changes[key] = request[key]
	return _config(changes)


# Hands or sabers, in the headset and from the agent.
func _style_command(request: Dictionary) -> Dictionary:
	if not request.get("style") in ["hand", "saber"]:
		return {"ok": false, "error": "hands_style needs style: hand or saber"}
	return _config({"style": request["style"]})


# The hide switch, in the headset and from the agent.
func _hide_command(request: Dictionary) -> Dictionary:
	var on = request.get("hidden")
	if typeof(on) == TYPE_STRING:
		on = on == "true"
	if typeof(on) != TYPE_BOOL:
		return {"ok": false, "error": "hands_hide needs hidden: true or false"}
	return _config({"hidden": on})


func _config(request: Dictionary) -> Dictionary:
	if request.get("reset", false) == true:
		settings = DEFAULTS.duplicate(true)
		_refresh()
		_save()
		return _status({})
	var changed := settings.duplicate(true)
	for key in request:
		if key in ["cmd", "id"]:
			continue
		match key:
			"skin":
				if not _colour(request[key]):
					return {"ok": false, "error": "\"skin\" must be a colour like \"#e0ac80\""}
				changed["skin"] = request[key]
			"nails", "nails_left", "nails_right":
				var colours = request[key]
				if typeof(colours) == TYPE_STRING:
					colours = [colours, colours, colours, colours, colours]
				if typeof(colours) != TYPE_ARRAY or colours.is_empty() or colours.size() > 5 or not colours.all(_colour):
					return {"ok": false, "error": "\"%s\" must be a colour like \"#ff3b7a\", or 1 to 5 of them, thumb to pinky" % key}
				for hand in (["left", "right"] if key == "nails" else [key.trim_prefix("nails_")]):
					for i in colours.size():
						changed["nails_" + hand][i] = colours[i]
			"hidden":
				var on = request[key]
				if typeof(on) == TYPE_STRING:
					on = on == "true"
				if typeof(on) != TYPE_BOOL:
					return {"ok": false, "error": "\"hidden\" must be true or false"}
				changed["hidden"] = on
			"style":
				if not request[key] in ["hand", "saber"]:
					return {"ok": false, "error": "\"style\" must be hand or saber"}
				changed["style"] = request[key]
			"grip_angle":
				if not _number(request[key]) or float(request[key]) < GRIP_ANGLE_RANGE[0] or float(request[key]) > GRIP_ANGLE_RANGE[1]:
					return {"ok": false, "error": "\"grip_angle\" must be %d to %d degrees" % GRIP_ANGLE_RANGE}
				changed["grip_angle"] = float(request[key])
			"grip_offset":
				if not _offset(request[key]):
					return {"ok": false, "error": "\"grip_offset\" must be [x, y, z] in cm, each -%d to %d" % [GRIP_OFFSET_MAX, GRIP_OFFSET_MAX]}
				changed["grip_offset"] = (request[key] as Array).map(func(v): return float(v))
			"rest_curl":
				if not _number(request[key]) or float(request[key]) < 0.0 or float(request[key]) > 1.0:
					return {"ok": false, "error": "\"rest_curl\" must be 0 to 1"}
				changed["rest_curl"] = float(request[key])
			_:
				return {"ok": false, "error": "unknown setting \"%s\" (one of: skin, nails, nails_left, nails_right, hidden, style, grip_angle, grip_offset, rest_curl, reset)" % key}
	settings = changed
	_refresh()
	_save()
	return _status({})


func _number(value) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT]


func _offset(value) -> bool:
	return typeof(value) == TYPE_ARRAY and value.size() == 3 and value.all(func(v): return _number(v) and absf(v) <= GRIP_OFFSET_MAX)


func _colour(value) -> bool:
	return typeof(value) == TYPE_STRING and value.begins_with("#") and Color.html_is_valid(value)


func _save() -> void:
	var problem: String = _lib.write_json(SETTINGS_PATH, settings, "\t") if _lib else "the lib module isn't loaded"
	if not problem.is_empty():
		push_error("Slopitect hands: couldn't save %s: %s" % [SETTINGS_PATH, problem])


func _load() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var saved = _lib.read_json(SETTINGS_PATH)
	if typeof(saved) != TYPE_DICTIONARY:
		push_error("Slopitect hands: %s isn't readable; using the default colours" % SETTINGS_PATH)
		return
	if _colour(saved.get("skin")):
		settings["skin"] = saved["skin"]
	for key in ["nails_left", "nails_right"]:
		var colours = saved.get(key)
		if typeof(colours) == TYPE_ARRAY and colours.size() == 5 and colours.all(_colour):
			settings[key] = colours.duplicate()
	if typeof(saved.get("hidden")) == TYPE_BOOL:
		settings["hidden"] = saved["hidden"]
	if saved.get("style") in ["hand", "saber"]:
		settings["style"] = saved["style"]
	var angle = saved.get("grip_angle")
	if _number(angle) and angle >= GRIP_ANGLE_RANGE[0] and angle <= GRIP_ANGLE_RANGE[1]:
		settings["grip_angle"] = float(angle)
	if _offset(saved.get("grip_offset")):
		settings["grip_offset"] = (saved["grip_offset"] as Array).map(func(v): return float(v))
	var rest = saved.get("rest_curl")
	if _number(rest) and rest >= 0.0 and rest <= 1.0:
		settings["rest_curl"] = float(rest)
