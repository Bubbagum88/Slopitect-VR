extends SlopitectModule
# Speed check for the four games (not a pass/fail test): times each game's
# own _process, called directly, over a busy stretch of play.
# Run: GAME=holdout tests/run.sh lib controls vrui save projects audio holdout bench_games
#      GAME=stackwild ... stackwild bench_games, GAME=soular ... soular bench_games,
#      GAME=beatsaber tests/run.sh lib controls vrui save projects audio beatsaber bench_games
# Prints "BENCH game scenario: mean us, p95 us, max us over N frames".
# Headless on a PC, so only the relative numbers mean much (the Quest 1 is
# several times slower); calling _process directly leaves out perf.gd's
# marker cost, which inflates small modules.

const FRAMES := 600
const DT := 1.0 / 72.0
var _g


func setup() -> String:
	_go.call_deferred()
	return ""


func _r(q: Dictionary) -> Dictionary:
	var r = ctx["server"].run(q)
	if r.get("wait") is SlopitectPending:
		var p: SlopitectPending = r["wait"]
		r = p.result if p.finished else await p.done
	return r


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


# Times FRAMES calls of the game's _process (its own processing off, so it
# doesn't run twice a frame), letting the engine tick between them.
func _time(game: String, scenario: String, each := Callable()) -> void:
	_g.set_process(false)
	var times := PackedFloat64Array()
	for i in FRAMES:
		if each.is_valid():
			each.call(i)
		var t := Time.get_ticks_usec()
		_g._process(DT)
		times.append(Time.get_ticks_usec() - t)
		if OS.get_environment("SLOW") != "" and times[-1] > 1500:
			print("SLOW frame %d: %d us %s" % [i, times[-1], ("day %d" % _g.day) if "day" in _g else ""])
		_g.set_process(false)
		if i % 4 == 0:
			await get_tree().process_frame
	var sorted := times.duplicate()
	sorted.sort()
	var total := 0.0
	for t in times:
		total += t
	print("BENCH %s %s: mean %.1f us, p95 %.0f us, max %.0f us over %d frames" % [
		game, scenario, total / times.size(), sorted[int(sorted.size() * 0.95)], sorted[-1], times.size()])


func _go() -> void:
	await _frames(10)
	var game := OS.get_environment("GAME")
	_g = ctx["modules"].module(game)
	if _g == null:
		print("BENCH no module ", game)
	else:
		match game:
			"holdout": await _holdout()
			"stackwild": await _stackwild()
			"soular": await _soular()
			"beatsaber": await _beatsaber()
	print("RESULT bench done, 0 failed")
	get_tree().quit()


func _holdout() -> void:
	await _r({"cmd": "holdout_start", "map": "lodge", "difficulty": "normal"})
	await _frames(5)
	_g.settings["max_zombies"] = 24
	# Every room open, so the walls and the field cover the whole lodge.
	for room in _g._map["rooms"]:
		_g.open_rooms[room] = true
	_g._in_dirty = true
	_g.health = 1.0e9  # nobody dies during the timing
	var rooms: Array = _g._map["rooms"].keys()
	for i in 24:
		var r: Array = _g._map["rooms"][rooms[i % rooms.size()]]
		_g.add_zombie_inside(Vector3(r[0] + 0.5 + fmod(i * 0.7, maxf(r[2] - 1.0, 0.5)), 0, r[1] + 0.5 + fmod(i * 1.3, maxf(r[3] - 1.0, 0.5))),
			rooms[i % rooms.size()], 1.0e9)
	await _time("holdout", "24 dead chasing", func(_i): _g.health = 1.0e9)
	if OS.get_environment("PARTS") != "":
		var parts := {"move_dead": func(): _g._move_dead(DT, _g._cam_local()), "spread_out": func(): _g._spread_out(),
			"keep_in": func(): _g._keep_in(), "use_frame": func(): _g._use_frame(DT, _g._cam_local()),
			"in_field": func(): _g._make_in_field(_g._cell_of(_g._cam_local())), "knife": func(): _g._knife_frame(DT),
			"each_place": func(): _each(func(z): _g._place_zombie(z)),
			"each_path_step": func(): _each(func(z): _g._path_step(_g._in_field, z["pos"])),
			"each_room_at": func(): _each(func(z): _g._room_at(z["pos"])),
			"each_stuck": func(): _each(func(z): _g._stuck(z, 0.0, Vector3.ZERO)),
			"each_nothing": func(): _each(func(_z): pass)}
		for k in parts:
			var t := Time.get_ticks_usec()
			for i in 200:
				parts[k].call()
			print("BENCH holdout part %s: %.1f us" % [k, (Time.get_ticks_usec() - t) / 200.0])
		print("BENCH holdout alive: ", _g._zombies.size(), " states ", _g._zombies.map(func(z): return z["state"]))


func _each(f: Callable) -> void:
	for z in _g._zombies:
		f.call(z)


func _stackwild() -> void:
	await _r({"cmd": "stackwild_new", "seed": 4242, "size": "medium", "replace": true})
	var t := Time.get_ticks_msec()
	# The game's own frames while the land is made and meshed (workers do
	# the making; the main thread takes in their results).
	var busy := PackedFloat64Array()
	_g.set_process(false)
	while not (_g._ready_now and _g._queue.is_empty() and _g._urgent.is_empty() and _g._busy.is_empty()):
		var t1 := Time.get_ticks_usec()
		_g._process(DT)
		busy.append(Time.get_ticks_usec() - t1)
		_g.set_process(false)
		await _frames(1)
		if Time.get_ticks_msec() - t > 60000:
			break
	busy.sort()
	print("BENCH stackwild world made and meshed: %d ms, %d frames, main-thread frame p95 %.0f us, max %.0f us" % [
		Time.get_ticks_msec() - t, busy.size(), busy[int(busy.size() * 0.95)], busy[-1]])
	await _r({"cmd": "stackwild_start", "mode": "build"})
	await _frames(5)
	var hand := ctx.get("right") as Node3D
	await _time("stackwild", "walking and aiming", func(i):
		if hand:
			hand.rotation = Vector3(-0.6 + 0.3 * sin(i * 0.05), i * 0.01, 0))


func _soular() -> void:
	_r({"cmd": "soular_new", "seed": 4242, "size": "large", "shape": "spiral", "climate": "ocean", "color": 1})
	await _r({"cmd": "soular_start"})
	await _frames(5)
	_g.speed = 0
	await _time("soular", "paused, galaxy view")
	_r({"cmd": "soular_speed", "speed": 4})
	# A day every frame, the most the game can be asked for.
	await _time("soular", "a day each frame, galaxy view", func(_i): _g._day_t = 0.999)
	_g.speed = 0
	if OS.get_environment("PARTS") != "":
		var parts := {"day": func(): _g._day(), "month": func(): _g._month(), "refresh_galaxy": func(): _g._refresh_galaxy(),
			"refresh_ships": func(): _g._refresh_ships(), "combat": func(): _g._combat(),
			"fly_all": func(): for_ships(), "work_planets": func(): work_all(), "top_line": func(): _g._update_top_line(),
			"save_bg": func(): _g._save_game(false, true)}
		for k in parts:
			var t := 0
			var worst := 0
			for i in 30:
				_g._wait_for_save()
				var t1 := Time.get_ticks_usec()
				parts[k].call()
				t += Time.get_ticks_usec() - t1
				worst = maxi(worst, Time.get_ticks_usec() - t1)
			print("BENCH soular part %s: %.1f us, worst %d us" % [k, t / 30.0, worst])
		print("BENCH soular size: %d stars, %d ships, %d empires, day %d" % [_g.stars.size(), _g.ships.size(), _g.empires.size(), _g.day])


func for_ships() -> void:
	for ship in _g.ships.duplicate():
		_g._fly(ship)


func work_all() -> void:
	for e in _g.empires.size():
		for c in _g._colonies_of(e):
			_g._work_planet(e, c[0], c[1])


func _beatsaber() -> void:
	_r({"cmd": "beatsaber_set", "difficulty": "expert", "speed": 14})
	_r({"cmd": "beatsaber_start", "song": "free"})
	await _frames(5)
	await _time("beatsaber", "free play, expert")
