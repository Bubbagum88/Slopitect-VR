extends SlopitectModule
# Headless checks for landscape.gd. Run: tests/run.sh landscape lib tools zz_landscape
var _fails := 0
var _passes := 0


func setup() -> String:
	_go.call_deferred()
	return ""


func _check(what: String, ok: bool, detail = "") -> void:
	print(("PASS " if ok else "FAIL ") + what + ("" if ok else "  " + str(detail)))
	if ok: _passes += 1
	else: _fails += 1


func _r(q: Dictionary) -> Dictionary:
	var r = ctx["server"].run(q)
	if r.get("wait") is SlopitectPending:
		var p: SlopitectPending = r["wait"]
		r = p.result if p.finished else await p.done
	return r


func _frames(n: int) -> void:
	for i in n: await get_tree().physics_frame


func _go() -> void:
	await _frames(5)
	var land = ctx["modules"].module("landscape")
	_check("idle until chosen", not land.is_physics_processing())
	land.tool_selected(true)
	_check("chosen: on", land.is_physics_processing())
	land.tool_selected(false)
	_check("not chosen: off", not land.is_physics_processing())

	var r := await _r({"cmd": "landscape_sculpt", "position": [1, 1], "mode": "raise", "size": 1.0, "amount": 0.5})
	_check("sculpt", r.get("ok"), r)
	var h: float = (await _r({"cmd": "landscape_height", "position": [1, 1]})).get("height", 0.0)
	_check("ground raised", h > 0.3, h)
	var undo := await _r({"cmd": "tools_undo"})
	_check("one undo through tools (via lib)", undo.get("ok"), undo)
	h = (await _r({"cmd": "landscape_height", "position": [1, 1]})).get("height", 1.0)
	_check("undone", absf(h) < 0.001, h)

	# ground_hit: where a ray meets the ground, against a fine step-by-step march.
	await _r({"cmd": "landscape_sculpt", "position": [2, 0], "mode": "raise", "size": 2.0, "amount": 1.5})
	await _r({"cmd": "landscape_sculpt", "position": [-2, 1], "mode": "lower", "size": 1.5, "amount": 1.0})
	_check("straight down on flat ground", land.ground_hit(Vector3(-6, 2, -6), Vector3.DOWN, 15.0).distance_to(Vector3(-6, 0, -6)) < 0.001)
	_check("pointing up: no ground", land.ground_hit(Vector3(0, 1.5, 0), Vector3(0, 1, -1).normalized(), 15.0) == null)
	_check("too far: no ground", land.ground_hit(Vector3(0, 30, 0), Vector3(1, -0.1, 0).normalized(), 15.0) == null)
	var outside = land.ground_hit(Vector3(12, 1, 0), Vector3(1, -1, 0).normalized(), 15.0)
	_check("outside the area: the flat floor", outside != null and outside.distance_to(Vector3(13, 0, 0)) < 0.001, outside)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var worst := 0.0
	var misses := 0
	for n in 200:
		var from := Vector3(rng.randf_range(-6, 6), rng.randf_range(0.5, 3.0), rng.randf_range(-6, 6))
		var along := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 0.3), rng.randf_range(-1, 1)).normalized()
		var want = _march(land, from, along)
		var got = land.ground_hit(from, along, 15.0)
		if (want == null) != (got == null):
			misses += 1
		elif want != null:
			worst = maxf(worst, (want as Vector3).distance_to(got))
	_check("matches a fine march (200 rays)", misses == 0 and worst < 0.02, [misses, worst])
	print("RESULT %d passed, %d failed" % [_passes, _fails])
	get_tree().quit()


func _march(land, from: Vector3, along: Vector3):
	var t := 0.0
	while t < 15.0:
		t += 0.002
		var p := from + along * t
		var g: float = land.height_at(p.x, p.z) if land.inside(p.x, p.z) else 0.0
		if p.y <= g:
			return Vector3(p.x, g, p.z)
	return null
