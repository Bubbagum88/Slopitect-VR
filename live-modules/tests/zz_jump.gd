extends SlopitectModule
# Headless checks for jump.gd. Run: tests/run.sh controls jump lib landscape zz_jump
var _fails := 0


func setup() -> String:
	_go.call_deferred()
	return ""


func _check(what: String, ok: bool, detail = "") -> void:
	print(("PASS " if ok else "FAIL ") + what + ("" if ok else "  " + str(detail)))
	if not ok: _fails += 1


func _r(q: Dictionary) -> Dictionary:
	var r = ctx["server"].run(q)
	if r.get("wait") is SlopitectPending:
		var p: SlopitectPending = r["wait"]
		r = p.result if p.finished else await p.done
	return r


func _finish() -> void:
	print("RESULT done, %d failed" % _fails)
	get_tree().quit(_fails)

func _go() -> void:
	for i in 3: await get_tree().process_frame
	var m = ctx["modules"].module("jump")
	_check("loaded", m != null)
	var origin: Node3D = ctx["camera"].get_parent()
	var start := origin.global_position.y
	_check("A jumps", m.on_action("right_a", true))
	m.on_action("right_a", false)
	await get_tree().create_timer(0.25).timeout
	_check("rises", origin.global_position.y > start + 0.2, origin.global_position.y)
	await get_tree().create_timer(1.5).timeout
	_check("lands again", absf(origin.global_position.y - start) < 0.05, origin.global_position.y)
	_check("B on the ground isn't taken", not m.on_action("right_b", true))
	# The landscape is found through lib (not looked up every frame).
	var landscape = ctx["modules"].module("landscape")
	_check("landscape found through lib", landscape != null and m.get("_landscape") == landscape)
	# Flying: A in the air, then A again flies; B sinks and lands.
	_check("jump again", m.on_action("right_a", true))
	m.on_action("right_a", false)
	await get_tree().process_frame
	_check("second A in the air flies", m.on_action("right_a", true) and m.get("_flying"))
	await get_tree().create_timer(0.3).timeout
	m.on_action("right_a", false)
	var up := origin.global_position.y
	_check("holding A rose", up > start + 0.5, up)
	await get_tree().create_timer(0.3).timeout
	_check("hovers without A", absf(origin.global_position.y - up) < 0.01, origin.global_position.y)
	_check("B sinks while flying", m.on_action("right_b", true))
	await get_tree().create_timer(2.0).timeout
	m.on_action("right_b", false)
	_check("sank onto the ground and landed", not m.get("_flying") and absf(origin.global_position.y - start) < 0.05, [m.get("_flying"), origin.global_position.y])
	ctx["modules"].unload("landscape")
	await get_tree().process_frame
	_check("landscape gone: let go", m.get("_landscape") == null)
	await get_tree().create_timer(0.2).timeout
	_check("still on the floor without it", absf(origin.global_position.y - start) < 0.05, origin.global_position.y)
	# A teleport up with no landscape still falls back to the floor.
	origin.global_position.y = start + 3.0
	await get_tree().create_timer(1.2).timeout
	_check("moved up by something else: falls to the floor", absf(origin.global_position.y - start) < 0.05, origin.global_position.y)
	_finish()