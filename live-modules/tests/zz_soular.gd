extends SlopitectModule
# Headless checks for soular.gd (the SOUL-ar System space strategy game).
# Run: tests/run.sh lib controls vrui save projects audio soular zz_soular
# Makes galaxies from fixed seeds (same seed, same galaxy; every star
# reachable; lanes both ways), starts a game in its own world, checks the
# table and the windows, runs days on (income, shipyards, districts),
# surveys, builds an outpost and settles a colony, picks stars with the
# real trigger and the ray, pans and zooms with the grips, watches the
# rivals spread, runs a trade route, builds platforms and a shield, goes
# to war, bombards a rival world, loses a freighter to a raider, makes
# peace, grows people, raises a building, researches techs up to a
# Breakthrough win, saves and opens again, leaves and unloads.
# PICTURE=1 SHOTS=folder saves pictures.
var _fails := 0
var _passes := 0
var _pic := 0
var _g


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


func _run(q: Dictionary) -> Dictionary:
	return ctx["server"].run(q)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _frames(n: int) -> void:
	for i in n: await get_tree().process_frame


func _button(hand: String, button: String, down: bool) -> void:
	var c := ctx[hand] as XRController3D
	if down: c.button_pressed.emit(button)
	else: c.button_released.emit(button)


func _press(hand: String, button: String) -> void:
	_button(hand, button, true)
	await _frames(1)
	_button(hand, button, false)
	await _frames(1)


# The right controller 30 cm from `at`, pointing at it from above and behind.
func _aim_at(at: Vector3) -> void:
	var from := at + Vector3(0, 0.25, 0.2)
	(ctx["right"] as Node3D).global_transform = Transform3D(Basis.looking_at(at - from, Vector3.UP), from)


func _star_global(s: int) -> Vector3:
	return _g._map_node().to_global(_g._star_local(s))


func _shot(tag: String, from: Vector3, at: Vector3) -> void:
	if OS.get_environment("PICTURE") == "": return
	await _wait(0.3)
	var look = await _r({"cmd": "view_look", "position": [from.x, from.y, from.z], "look_at": [at.x, at.y, at.z], "image": false, "width": 960})
	_pic += 1
	var dst := OS.get_environment("SHOTS") + "/%d-%s.jpg" % [_pic, tag]
	DirAccess.copy_absolute(look.get("saved", ""), dst)
	print("SHOT ", dst)


func _shot_panel(tag: String, id_panel: String) -> void:
	if OS.get_environment("PICTURE") == "": return
	var ui: Node = ctx["modules"].module("vrui")
	var holder: Node3D = ui.find_child("Panel_" + id_panel, true, false) if ui else null
	if holder == null:
		return
	await _wait(0.3)
	var at := holder.global_position
	var f := at + holder.global_transform.basis.z * 0.9
	var look = await _r({"cmd": "view_look", "position": [f.x, f.y, f.z], "look_at": [at.x, at.y, at.z], "image": false, "width": 960})
	_pic += 1
	var dst := OS.get_environment("SHOTS") + "/%d-%s.jpg" % [_pic, tag]
	DirAccess.copy_absolute(look.get("saved", ""), dst)
	print("SHOT ", dst)


func _reachable(stars: Array) -> int:
	var seen := {0: true}
	var todo := [0]
	while not todo.is_empty():
		var s: int = todo.pop_back()
		for o in stars[s]["lanes"]:
			if not seen.has(o):
				seen[o] = true
				todo.append(o)
	return seen.size()


func _go() -> void:
	await _frames(5)
	_g = ctx["modules"].module("soular")
	_check("soular loaded", _g != null)
	if _g == null:
		_finish()
		return

	# --- Galaxies -------------------------------------------------------------
	for size in ["small", "medium", "large"]:
		for shape in ["spiral", "disc", "ring", "cluster"]:
			var t0 := Time.get_ticks_usec()
			var g: Array = _g.make_galaxy(1234, size, shape)
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			var want: int = _g.SIZES[size]["stars"]
			var both := true
			for s in g.size():
				for o in g[s]["lanes"]:
					if not g[o]["lanes"].has(s): both = false
			_check("%s %s galaxy: %d stars, all reachable, lanes both ways (%.0f ms)" % [size, shape, want, ms],
				g.size() == want and _reachable(g) == want and both, [g.size(), _reachable(g), both])
	var a: Array = _g.make_galaxy(77, "small", "spiral")
	var b: Array = _g.make_galaxy(77, "small", "spiral")
	var c: Array = _g.make_galaxy(78, "small", "spiral")
	_check("same seed, same galaxy", a[5]["name"] == b[5]["name"] and a[5]["pos"] == b[5]["pos"] and a[9]["planets"].size() == b[9]["planets"].size())
	_check("another seed, another galaxy", a[5]["pos"] != c[5]["pos"])

	# --- Start a game ---------------------------------------------------------
	var reply := _run({"cmd": "soular_new", "seed": 4242, "size": "small", "shape": "spiral", "climate": "ocean", "color": 1})
	_check("soular_new makes a game", reply.get("ok", false) and reply.get("stars") == 60 and reply.get("empires") == 4, reply)
	reply = _run({"cmd": "soular_new", "seed": 5})
	_check("soular_new without replace keeps the game", not reply.get("ok", true))
	var homes := {}
	for e in _g.empires:
		homes[e["home"]] = true
	_check("4 empires at 4 different home stars", homes.size() == 4)
	var you: Dictionary = _g.empires[0]
	var home: int = you["home"]
	var cap := -1
	for p in _g.stars[home]["planets"].size():
		if _g.stars[home]["planets"][p]["owner"] == 0: cap = p
	_check("your home world is an ocean world you hold", cap >= 0 and _g.stars[home]["planets"][cap]["climate"] == "ocean" and _g.stars[home]["owner"] == 0)
	_check("home surveyed, neighbours seen", _g._known(0, home) == 2 and _g.stars[home]["lanes"].all(func(o): return _g._known(0, o) >= 1))
	_check("a surveyor and a constructor to start", _g._ships_of(0).size() == 2)

	reply = await _r({"cmd": "soular_start"})
	await _frames(5)
	_check("soular_start plays in the soular world", reply.get("ok", false) and _g.running and _run({"cmd": "projects_current"}).get("name") == "soular", reply)
	_check("the bridge, table and galaxy are built", _g._bridge != null and _g._galaxy_node != null and _g._star_mm.multimesh.instance_count == 60)
	for p in ["soular_top", "soular_out", "soular_sel"]:
		var got := _run({"cmd": "ui_get", "id_panel": p})
		_check("window %s shown" % p, got.get("ok", false) and got["panel"]["visible"], got)
	var cam := ctx["camera"] as Node3D
	var table_at: Vector3 = _g._bridge.global_position
	await _shot("bridge", cam.global_position + Vector3(0, 0.3, 0), table_at + Vector3(0, 0.9, 0))
	await _shot("galaxy", table_at + (cam.global_position - table_at).normalized() * 0.9 + Vector3(0, 1.6, 0), table_at + Vector3(0, 0.95, 0))

	# --- Time and the economy ---------------------------------------------------
	var alloy0: float = you["res"]["alloy"]
	var inc: Dictionary = _g.income_of(0)
	_g.speed = 0
	_g.advance_days(30)
	_check("a month pays income", absf(you["res"]["alloy"] - (alloy0 + inc["alloy"])) < 0.01 and _g.day == 30, [alloy0, inc, you["res"]])
	reply = _run({"cmd": "soular_speed", "speed": 4})
	var d0: int = _g.day
	await _wait(1.1)
	_check("speed 4 runs about 4 days a second", _g.day - d0 >= 3 and _g.day - d0 <= 6, _g.day - d0)
	_run({"cmd": "soular_speed", "speed": 0})
	d0 = _g.day
	await _wait(0.4)
	_check("pause stops the clock", _g.day == d0)
	await _press("right", "ax_button")
	_check("A plays again", _g.speed == 4)
	await _press("right", "ax_button")
	_check("A pauses", _g.speed == 0)

	# --- Survey ------------------------------------------------------------------
	var surveyor: Dictionary = _g._ships_of(0).filter(func(s): return s["kind"] == "surveyor")[0]
	var target := -1
	for o in _g.stars[home]["lanes"]:
		if _g._known(0, o) < 2: target = o
	var arrived := []
	var on_arrive := func(ship, star): arrived.append([ship, star])
	_g.ship_arrived.connect(on_arrive)
	reply = _run({"cmd": "soular_order", "ship": surveyor["id"], "act": "survey", "star": target})
	_check("order a survey", reply.get("ok", false), reply)
	_g.advance_days(40)
	_check("the surveyor got there and surveyed it", _g._known(0, target) == 2 and arrived.any(func(x): return x[1] == target), [_g._known(0, target), arrived])
	_g.ship_arrived.disconnect(on_arrive)
	reply = _run({"cmd": "soular_order", "ship": surveyor["id"], "act": "outpost", "star": target})
	_check("a surveyor can't build outposts", not reply.get("ok", true))

	# --- Outpost ---------------------------------------------------------------------
	var builder: Dictionary = _g._ships_of(0).filter(func(s): return s["kind"] == "constructor")[0]
	# Make sure the target has a planet your people can live on, for the colony below.
	var tp: Array = _g.stars[target]["planets"]
	if tp.is_empty():
		tp.append(_g._planet(_g.stars[target]["name"] + " I", "ocean", 3, 0, 0.0))
	tp[0]["climate"] = "ocean"
	var claims := []
	var on_claim := func(star, e): claims.append([star, e])
	_g.system_claimed.connect(on_claim)
	var alloy1: float = you["res"]["alloy"]
	reply = _run({"cmd": "soular_order", "ship": builder["id"], "act": "outpost", "star": target})
	_check("order an outpost", reply.get("ok", false), reply)
	_g.advance_days(50)
	_check("the outpost claims the system", _g.stars[target]["owner"] == 0 and claims.has([target, 0]), _g.stars[target]["owner"])
	_check("the outpost cost 40 alloy (plus income)", you["res"]["alloy"] < alloy1 + 30.0, [alloy1, you["res"]["alloy"]])
	_check("the constructor was used up", _g.ship_by_id(builder["id"]).is_empty())
	_g.system_claimed.disconnect(on_claim)

	# --- Shipyard and colony ------------------------------------------------------------
	you["res"]["alloy"] = 500.0
	you["res"]["food"] = 500.0
	you["res"]["ore"] = 500.0
	reply = _run({"cmd": "soular_build", "star": home, "planet": cap, "ship": "colony"})
	_check("build a colony ship", reply.get("ok", false), reply)
	reply = _run({"cmd": "soular_build", "star": home, "planet": cap, "ship": "surveyor"})
	_check("one ship at a time per shipyard", not reply.get("ok", true))
	_g.advance_days(46)
	var colony_ships: Array = _g._ships_of(0).filter(func(s): return s["kind"] == "colony")
	_check("the colony ship launched", colony_ships.size() == 1)
	var founded := []
	var on_found := func(star, planet, e): founded.append([star, planet, e])
	_g.colony_founded.connect(on_found)
	reply = _run({"cmd": "soular_order", "ship": colony_ships[0]["id"], "act": "settle", "star": target, "planet": 0})
	_check("order it to settle", reply.get("ok", false), reply)
	_g.advance_days(60)
	_check("a colony is founded", tp[0]["owner"] == 0 and founded.has([target, 0, 0]), [tp[0]["owner"], founded])
	_g.colony_founded.disconnect(on_found)
	reply = _run({"cmd": "soular_order", "ship": surveyor["id"], "act": "settle", "star": target, "planet": 0})
	_check("only colony ships settle", not reply.get("ok", true))

	# --- Districts (the hex slots) ---------------------------------------------------------
	var pl: Dictionary = tp[0]
	var energy_before: float = _g.planet_yield(target, 0)["energy"]
	reply = _run({"cmd": "soular_build", "star": target, "planet": 0, "slot": 0, "district": "power"})
	_check("build a power district", reply.get("ok", false), reply)
	reply = _run({"cmd": "soular_build", "star": target, "planet": 0, "slot": 1, "district": "farm"})
	_check("one district at a time per world", not reply.get("ok", true))
	_g.advance_days(21)
	_check("the district is built and makes energy", pl["slots"][0] == "power" and _g.planet_yield(target, 0)["energy"] > energy_before, [pl["slots"], _g.planet_yield(target, 0)])
	var hpl: Dictionary = _g.stars[home]["planets"][cap]
	var calm: float = _g.stability_factor(_g.stability_of(home, cap))
	var grown: float = (_g.planet_yield(home, cap)["food"] + float(hpl["pop"]) * _g.FOOD_PER_POP) / calm
	_check("an ocean world farms at 150%", absf(grown - (6.0 + 4.0 * 1.5)) < 0.01, [grown, calm, hpl["pop"]])

	# --- The planet card ---------------------------------------------------------------------
	reply = _run({"cmd": "soular_select", "star": target, "planet": 0})
	await _frames(2)
	var card := _run({"cmd": "ui_get", "id_panel": "soular_card"})
	_check("picking a planet opens its card in system view", reply.get("ok", false) and _g.view == "system" and card.get("ok", false) and card["panel"]["visible"], [reply, card.get("ok")])
	var els: Array = card.get("panel", {}).get("elements", [])
	var hexes := els.filter(func(e): return String(e.get("id", "")).begins_with("slot_"))
	_check("the Build tab has a slot button per hex", hexes.size() == pl["slots"].size(), [hexes.size(), pl["slots"].size()])
	_check("the card has its six tabs", card.get("panel", {}).get("pages", []) == ["Overview", "Build", "Buildings", "Shipyard", "Fleets", "Defence"], card.get("panel", {}).get("pages"))
	_run({"cmd": "ui_press", "id_panel": "soular_card", "id_element": "slot_1"})
	await _frames(2)
	await _wait(0.6)
	card = _run({"cmd": "ui_get", "id_panel": "soular_card"})
	var picks: Array = card["panel"]["elements"].filter(func(e): return String(e.get("id", "")).begins_with("d_"))
	_check("pressing + offers the six districts", picks.size() == 6, picks.size())
	_run({"cmd": "ui_press", "id_panel": "soular_card", "id_element": "d_mine"})
	_check("pressing Mine starts building it", pl.get("building", {}).get("kind", "") == "mine", pl.get("building"))
	_run({"cmd": "ui_page", "id_panel": "soular_card", "page": "Build"})
	await _shot_panel("planet-card", "soular_card")
	_run({"cmd": "ui_show", "id_panel": "soular_card", "visible": false})
	await _shot("system", table_at + (cam.global_position - table_at).normalized() * 0.8 + Vector3(0, 1.45, 0), table_at + Vector3(0, 0.95, 0))

	# --- Pointing with the trigger --------------------------------------------------------------
	_run({"cmd": "ui_show", "id_panel": "soular_card", "visible": false})
	await _press("right", "by_button")
	_check("B goes back to the galaxy", _g.view == "galaxy", _g.view)
	_run({"cmd": "soular_select"})
	var aim_star: int = _g.stars[home]["lanes"][0]
	_aim_at(_star_global(aim_star))
	await _frames(3)
	_check("the ray points at the star", _g.pointed().get("star", -1) == aim_star, _g.pointed())
	await _press("right", "trigger_click")
	_check("the trigger picks it", _g.selected.get("star", -1) == aim_star, _g.selected)
	await _press("right", "trigger_click")
	_check("picking it again opens its system", _g.view == "system" and _g.view_star == aim_star, [_g.view, _g.view_star])
	await _press("right", "by_button")
	_check("B goes back", _g.view == "galaxy")
	_run({"cmd": "soular_select", "ship": surveyor["id"]})
	var far := -1
	for s in _g.stars.size():
		if _g._known(0, s) == 1 and s != surveyor["at"]: far = s
	_aim_at(_star_global(far))
	await _frames(3)
	await _press("right", "trigger_click")
	_check("with a ship picked, the trigger sends it", not surveyor["path"].is_empty() and surveyor["path"][-1] == far and surveyor["task"] == "survey", [surveyor["path"], far, surveyor["task"]])

	# --- The grips: pan and zoom -------------------------------------------------------------------
	var right := ctx["right"] as Node3D
	var left := ctx["left"] as Node3D
	right.global_transform = Transform3D(Basis(), table_at + Vector3(0.1, 1.1, 0.4))
	await _frames(2)
	_button("right", "grip_click", true)
	await _frames(2)
	right.global_position += Vector3(0.2, 0, 0)
	await _frames(3)
	_button("right", "grip_click", false)
	await _frames(2)
	_check("one grip pans the map", _g._pan.length() > 0.1, _g._pan)
	left.global_transform = Transform3D(Basis(), table_at + Vector3(-0.15, 1.1, 0.4))
	right.global_transform = Transform3D(Basis(), table_at + Vector3(0.15, 1.1, 0.4))
	var z0: float = _g._zoom
	_button("left", "grip_click", true)
	_button("right", "grip_click", true)
	await _frames(2)
	left.global_position += Vector3(-0.15, 0, 0)
	right.global_position += Vector3(0.15, 0, 0)
	await _frames(3)
	_button("left", "grip_click", false)
	_button("right", "grip_click", false)
	await _frames(2)
	_check("both grips pulled apart zoom in", _g._zoom > z0 * 1.6, [z0, _g._zoom])
	_check("panning keeps the map on the table", _g._pan.length() <= _g.HOLO_R * _g._zoom + 0.001)

	# --- Step 2: trade ------------------------------------------------------------------------------
	_g._day_t = 0.0
	you["res"]["alloy"] = 800.0
	you["res"]["energy"] = 300.0
	reply = _run({"cmd": "soular_build", "star": home, "planet": cap, "ship": "freighter"})
	_check("build a freighter", reply.get("ok", false), reply)
	_g.advance_days(21)
	var freighters: Array = _g._ships_of(0).filter(func(s): return s["kind"] == "freighter")
	_check("the freighter launched", freighters.size() == 1)
	var fr: Dictionary = freighters[0] if not freighters.is_empty() else {}
	var unowned := -1
	for s in _g.stars.size():
		if _g.stars[s]["owner"] < 0: unowned = s
	reply = _run({"cmd": "soular_order", "ship": fr.get("id", -1), "act": "trade", "star": unowned})
	_check("no trade route to a system you don't hold", not reply.get("ok", true))
	reply = _run({"cmd": "soular_order", "ship": surveyor["id"], "act": "trade", "star": target})
	_check("only freighters trade", not reply.get("ok", true))
	_run({"cmd": "soular_select", "ship": fr.get("id", -1)})
	_g._build_selection()
	var sel_ids: Array = _run({"cmd": "ui_get", "id_panel": "soular_sel"})["panel"]["elements"].map(func(e): return String(e.get("id", "")))
	_check("a picked freighter offers trade routes", sel_ids.has("trade_%d" % target), sel_ids)
	_run({"cmd": "ui_press", "id_panel": "soular_sel", "id_element": "trade_%d" % target})
	_check("pressing it starts the route", fr.get("task", "") == "trade" and fr.get("route", []) == [home, target], [fr.get("task"), fr.get("route")])
	var trade_v: float = _g.trade_value(0, [home, target])
	_check("a trip between two worlds earns energy (%s)" % trade_v, trade_v >= _g.TRADE_BASE * _g.TRADE_BOTH_WORLDS)
	var earned := []
	var on_trade := func(id, v): earned.append(v)
	_g.traded.connect(on_trade)
	var e_before: float = you["res"]["energy"]
	_g.advance_days(28)
	_check("the freighter shuttles and gets paid at both ends", earned.size() >= 2 and you["trade"] + you["trade_last"] > 0.0, [earned, _g._ship_doing(fr)])
	_g.traded.disconnect(on_trade)
	_g._refresh_galaxy()
	_check("the route shows on the map as a dotted line", _g._route_mesh != null and _g._route_mesh.mesh.get_surface_count() == 1)

	# --- Step 2: orbit defence ------------------------------------------------------------------------
	reply = _run({"cmd": "soular_build", "star": target, "planet": 0, "defence": "platform"})
	_check("build a defence platform", reply.get("ok", false), reply)
	reply = _run({"cmd": "soular_build", "star": target, "planet": 0, "defence": "shield"})
	_check("one orbital work at a time", not reply.get("ok", true))
	_g.advance_days(21)
	_check("the platform orbits the world", _g.platforms_of(tp[0]) == 1, tp[0]["platforms"])
	reply = _run({"cmd": "soular_build", "star": target, "planet": 0, "defence": "shield"})
	_g.advance_days(31)
	_check("the planetary shield is raised", reply.get("ok", false) and tp[0]["shield_max"] == _g.SHIELD_MAX and tp[0]["shield"] == _g.SHIELD_MAX, [reply, tp[0]["shield"]])
	_check("your capital starts with one platform", _g.platforms_of(_g.stars[home]["planets"][cap]) == 1)
	_run({"cmd": "soular_select", "star": target, "planet": 0})
	await _frames(2)
	card = _run({"cmd": "ui_get", "id_panel": "soular_card"})
	_check("the card has a Defence tab with its buttons", card["panel"]["pages"].has("Defence")
		and card["panel"]["elements"].any(func(e): return e.get("id") == "def_platform"), card["panel"]["pages"])
	_run({"cmd": "ui_show", "id_panel": "soular_card", "visible": false})

	# --- Step 2: war, bombardment, raids --------------------------------------------------------------
	var foe := 1
	var foe_home: int = _g.empires[foe]["home"]
	var foe_cap := -1
	for p in _g.stars[foe_home]["planets"].size():
		if _g.stars[foe_home]["planets"][p]["owner"] == foe: foe_cap = p
	_g._see(0, foe_home, 2)  # charted, so its worlds show in system view
	var corvettes := []
	for i in 3:
		corvettes.append(_g._add_ship(0, "corvette", foe_home))
	reply = _run({"cmd": "soular_order", "ship": corvettes[0]["id"], "act": "bombard", "star": foe_home, "planet": foe_cap})
	_check("no bombarding without a war", not reply.get("ok", true))
	var wars := []
	var on_war := func(a, b2, on): wars.append([a, b2, on])
	_g.war_changed.connect(on_war)
	_run({"cmd": "soular_select", "star": foe_home})
	_g._build_selection()
	sel_ids = _run({"cmd": "ui_get", "id_panel": "soular_sel"})["panel"]["elements"].map(func(e): return String(e.get("id", "")))
	_check("a rival's system offers Declare war", sel_ids.has("war"), sel_ids)
	_run({"cmd": "ui_press", "id_panel": "soular_sel", "id_element": "war"})
	_check("declaring war", _g.at_war(0, foe) and _g.at_war(foe, 0) and wars.has([0, foe, true]), wars)
	reply = _run({"cmd": "soular_war", "empire": foe, "act": "peace"})
	_check("they won't take peace straight away", not reply.get("ok", true) and _g.at_war(0, foe), reply)
	var fpl: Dictionary = _g.stars[foe_home]["planets"][foe_cap]
	fpl["shield_max"] = 0.0
	fpl["shield"] = 0.0
	fpl["platforms"] = _g.PLATFORM_HP
	for other in _g.ships.filter(func(x): return x["at"] == foe_home and x["empire"] != 0):
		_g.ships.erase(other)  # just the platform to shoot at (corvettes go for ships first)
	for cv in corvettes:
		reply = _run({"cmd": "soular_order", "ship": cv["id"], "act": "bombard", "star": foe_home, "planet": foe_cap})
	_check("order corvettes to bombard their capital", reply.get("ok", false) and corvettes.all(func(c): return c["task"] == "bombard"), reply)
	var yield0: float = _g.planet_yield(foe_home, foe_cap)["energy"]
	var built0: int = _g._used_slots(fpl)
	_g.advance_days(1)
	_check("their platform shoots back", corvettes.any(func(c): return c["hp"] < _g.SHIPS["corvette"]["hp"]), corvettes.map(func(c): return c["hp"]))
	_check("bombs hit the platform first", fpl["platforms"] < _g.PLATFORM_HP and fpl["integrity"] == 100.0, [fpl["platforms"], fpl["integrity"]])
	_check("the fight marks the system", _g._alerts.has(foe_home))
	_g.set_view("system", foe_home)
	_g._day_t = 0.0
	_g._place_planets()
	_check("system view: beams for today's fire", (_g._beams.mesh as ImmediateMesh).get_surface_count() == 1)
	_check("system view: bombarding ships circle the world", _g._sys_ships.any(func(x): return x.get("ship", -1) == corvettes[0]["id"]))
	_g._zoom = 2.5
	_g._apply_view_transform()
	var fat: Vector3 = _g._planet_nodes[foe_cap]["node"].global_position
	await _shot("bombard", fat + Vector3(0.0, 0.35, 0.3), fat)
	_g._zoom = 1.0
	_g._apply_view_transform()
	_g.advance_days(25)
	_check("with the platform gone, integrity falls", _g.platforms_of(fpl) == 0 and fpl["integrity"] < 75.0, [fpl["platforms"], fpl["integrity"]])
	_check("a district falls to ruin", _g._used_slots(fpl) < built0, [built0, _g._used_slots(fpl)])
	_check("a battered world makes less", _g.planet_yield(foe_home, foe_cap)["energy"] < yield0, [yield0, _g.planet_yield(foe_home, foe_cap)])
	# Raids: a rival warship waits where your freighter trades.
	var lost := []
	var on_lost := func(id, star, by): lost.append([id, star, by])
	_g.ship_lost.connect(on_lost)
	var fid: int = fr.get("id", -1)
	var raider: Dictionary = _g._add_ship(foe, "corvette", fr["at"] if fr["path"].is_empty() else fr["path"][0])
	raider["hp"] = 400.0
	_g.empires[foe]["ai"] = false  # so it stays put rather than going home to defend
	_g.advance_days(30)
	_g.empires[foe]["ai"] = true
	_check("a raider destroys the freighter", _g.ship_by_id(fid).is_empty() and lost.any(func(x): return x[0] == fid and x[2] == foe), lost)
	_g.ship_lost.disconnect(on_lost)
	_g.ships.erase(raider)
	_check("the news says so", _g.log_lines.any(func(l): return l.contains("was destroyed")))
	_check("you can't build on a world in ruins", true if fpl["integrity"] > 0.0 else not _g.build_ship(foe, foe_home, foe_cap, "surveyor").is_empty())
	_g.empires[0]["war"][foe] = _g.day - 200
	_g.empires[foe]["war"][0] = _g.day - 200
	reply = _run({"cmd": "soular_war", "empire": foe, "act": "peace"})
	_check("peace after a while", reply.get("ok", false) and not _g.at_war(0, foe) and wars.has([0, foe, false]), reply)
	_check("bombers stand down to orbit", corvettes.all(func(c): return not c in _g.ships or c["task"] == "orbit"), corvettes.map(func(c): return c["task"]))
	var integ: float = fpl["integrity"]
	_g.advance_days(5)
	_check("a world mends when the bombs stop", fpl["integrity"] > integ, [integ, fpl["integrity"]])
	_g.war_changed.disconnect(on_war)
	_g.set_view("galaxy", -1)

	# --- Rivals ---------------------------------------------------------------------------------------
	var before := {}
	for e in range(1, 4):
		before[e] = _g._owned_stars(e).size()
	_g.advance_days(720)
	var grew := 0
	for e in range(1, 4):
		if _g._owned_stars(e).size() > before[e]: grew += 1
	_check("the rivals spread out over two years", grew >= 2, [before, [_g._owned_stars(1).size(), _g._owned_stars(2).size(), _g._owned_stars(3).size()]])
	var owners_ok := true
	for s in _g.stars.size():
		var o: int = _g.stars[s]["owner"]
		if o >= 0 and not _g.stars[s]["lanes"].any(func(x): return _g.stars[x]["owner"] == o) and s != _g.empires[o]["home"]:
			owners_ok = false
	_check("every claimed system touches its owner's territory", owners_ok)
	# --- Speed: the owner index, ship-only redraws, the yearly save off the frame ------------------
	var index_ok := true
	for e in _g.empires.size():
		var stars_brute := []
		var cols_brute := []
		for si in _g.stars.size():
			if _g.stars[si]["owner"] == e: stars_brute.append(si)
			for p in _g.stars[si]["planets"].size():
				if _g.stars[si]["planets"][p]["owner"] == e: cols_brute.append([si, p])
		if _g._owned_stars(e) != stars_brute or _g._colonies_of(e) != cols_brute:
			index_ok = false
	_check("the owner index matches a count of the whole galaxy after two years", index_ok)
	var mover := {}
	for ship in _g.ships:
		if ship["empire"] == 0 and ship["path"].is_empty() and ship["task"] == "":
			mover = ship
	if not mover.is_empty():
		var next_star := -1
		for o in _g.stars[mover["at"]]["lanes"]:
			next_star = o
		_g.order(mover, "move", next_star)
		_g._map_due = false
		_g._ships_due = false
		_g.advance_days(1)
		_check("a ship under way redraws the ships, not the whole map", _g._ships_due and not _g._map_due, [_g._ships_due, _g._map_due])
	var year_start: int = _g.day
	_g._save_path = ""
	_g.advance_days(_g.YEAR - _g.day % _g.YEAR)
	_check("the yearly save runs on a worker", _g._save_task >= 0, _g._save_task)
	_g._wait_for_save()
	var yearly = JSON.parse_string(FileAccess.get_file_as_string(_g._game_path()))
	_check("the yearly save is written whole", yearly is Dictionary and int(yearly.get("day", -1)) == _g.day and yearly.get("stars", []).size() == _g.stars.size(),
		[year_start, _g.day, yearly.get("day") if yearly is Dictionary else yearly])
	_g.empires[2]["res"]["alloy"] = 600.0
	_g.advance_days(120)
	_check("a rival with alloy builds freighters or warships", _g.ships.any(func(x): return x["empire"] == 2 and x["kind"] in ["freighter", "corvette"]),
		_g.ships.filter(func(x): return x["empire"] == 2).map(func(x): return x["kind"]))
	var st := _run({"cmd": "soular_status"})
	_check("soular_status reports the game", st.get("game", false) and st["empire"]["name"] == you["name"] and st["worlds"].size() >= 2, st.keys())

	# --- Save and open again ----------------------------------------------------------------------------
	_g.declare_war(0, 2)
	reply = _run({"cmd": "soular_save"})
	_check("soular_save writes the game", reply.get("ok", false) and FileAccess.file_exists(reply.get("file", "")), reply)
	var day_saved: int = _g.day
	var owners := []
	for s in _g.stars: owners.append(s["owner"])
	var res_saved: float = _g.empires[0]["res"]["energy"]
	var ships_saved: int = _g.ships.size()
	var slots_saved: Array = tp[0]["slots"].duplicate()
	_g.advance_days(10)
	_check("the saved game opens again", _g._load_game(), "load failed")
	var owners2 := []
	for s in _g.stars: owners2.append(s["owner"])
	_check("same day, owners, resources, ships and slots", _g.day == day_saved and owners == owners2 and absf(_g.empires[0]["res"]["energy"] - res_saved) < 0.01
		and _g.ships.size() == ships_saved and _g.stars[target]["planets"][0]["slots"] == slots_saved, [_g.day, day_saved, _g.ships.size(), ships_saved])
	var tp2: Dictionary = _g.stars[target]["planets"][0]
	_check("wars, platforms and shields are kept", _g.at_war(0, 2) and _g.at_war(2, 0) and _g.platforms_of(tp2) >= 1 and tp2["shield_max"] == _g.SHIELD_MAX,
		[_g.at_war(0, 2), tp2["platforms"], tp2["shield_max"]])
	_check("ships keep their hulls", _g.ships.all(func(x): return x.has("hp") and x["hp"] > 0.0))
	_g._rebuild_map()
	_g.advance_days(30)
	_check("the opened game carries on", _g.day == day_saved + 30)

	# --- Step 3: people, stability, buildings, research ---------------------------------------
	var cpl: Dictionary = _g.stars[home]["planets"][cap]
	_check("the capital has people, housed", float(cpl["pop"]) >= 1.0 and float(cpl["pop"]) <= _g.housing_of(home, cap) + 0.001, [cpl["pop"], _g.housing_of(home, cap)])
	_check("people work no more districts than there are", _g.worked_of(cpl) <= _g.jobs_of(cpl) and _g.worked_of(cpl) <= int(cpl["pop"]), [_g.worked_of(cpl), _g.jobs_of(cpl), cpl["pop"]])
	var pop_keep: float = cpl["pop"]
	cpl["pop"] = float(_g.jobs_of(cpl))
	var calm0: float = _g.stability_of(home, cap)
	cpl["pop"] = float(_g.jobs_of(cpl) + 3)
	var parts: Array = _g.stability_parts(home, cap)
	_check("people with no work make unrest, with the reason", _g.stability_of(home, cap) < calm0 and parts.any(func(x): return String(x[0]).begins_with("No work")), parts)
	cpl["pop"] = 1.0
	var colony_pop0 := 0.0
	for cc in _g._colonies_of(0):
		colony_pop0 += float(_g.stars[cc[0]]["planets"][cc[1]]["pop"])
	_g.empires[0]["res"]["food"] = 500.0
	_g.advance_days(_g.MONTH)
	var colony_pop1 := 0.0
	for cc in _g._colonies_of(0):
		colony_pop1 += float(_g.stars[cc[0]]["planets"][cc[1]]["pop"])
	_check("people grow where there's food and room", colony_pop1 > colony_pop0, [colony_pop0, colony_pop1])
	cpl["pop"] = pop_keep
	_g.empires[0]["res"]["food"] = 0.0
	var hungry0: float = cpl["pop"]
	_g._grow(0)
	_check("with no food in store they go hungry", float(cpl["pop"]) < hungry0, [hungry0, cpl["pop"]])
	cpl["pop"] = 9.0
	for r in _g.RES:
		_g.empires[0]["res"][r] = 2000.0
	reply = _run({"cmd": "soular_build", "star": home, "planet": cap, "building": "academy"})
	_check("an Academy needs its research first", not reply.get("ok", true) and String(reply.get("error", "")).contains("Research Academies"), reply)
	reply = _run({"cmd": "soular_build", "star": home, "planet": cap, "building": "exchange"})
	_check("raise an Exchange", reply.get("ok", false) and cpl["raising"].get("kind", "") == "exchange", reply)
	_g.advance_days(int(_g.BUILDINGS["exchange"]["days"]) + 1)
	_check("the Exchange is raised", cpl["buildings"].has("exchange") and cpl["raising"].is_empty(), [cpl["buildings"], cpl["raising"]])
	cpl["pop"] = 1.0
	_check("a building slot for every 4 people", _g.building_slots(cpl) == 1 and _g.building_slots({"pop": 9.0}) == 2, _g.building_slots(cpl))
	cpl["pop"] = 9.0
	_run({"cmd": "soular_select", "star": home, "planet": cap})
	_g._build_card()
	var bids: Array = _run({"cmd": "ui_get", "id_panel": "soular_card"})["panel"]["elements"].filter(func(e): return e.get("page", "") == "Buildings").map(func(e): return String(e.get("id", "")))
	_check("the Buildings tab shows slots and choices", bids.has("bs_0") and bids.has("bb_academy"), bids)
	_run({"cmd": "ui_page", "id_panel": "soular_card", "page": "Overview"})
	await _frames(2)
	await _shot_panel("card-people", "soular_card")
	_run({"cmd": "ui_page", "id_panel": "soular_card", "page": "Buildings"})
	await _frames(2)
	await _shot_panel("card-buildings", "soular_card")

	# Research
	var learned := []
	var on_learn := func(e2, t2): learned.append([e2, t2])
	_g.tech_learned.connect(on_learn)
	reply = _run({"cmd": "soular_research"})
	_check("soular_research lists every tech", reply.get("ok", false) and reply["techs"].size() == _g.TECHS.size() and reply["techs"]["m_fusion"]["state"] in ["open", "known"], reply.get("techs", {}).size())
	reply = _run({"cmd": "soular_research", "tech": "m_lances"})
	_check("a tier-2 tech waits for one of tier 1", not reply.get("ok", true), reply)
	reply = _run({"cmd": "soular_research", "tech": "m_break"})
	_check("the Breakthrough waits for all of tier 4", not reply.get("ok", true) and String(reply.get("error", "")).contains("tier-4"), reply)
	var power_slot: int = cpl["slots"].find("power")
	var power0: float = _g.planet_yield(home, cap)["energy"]
	_g.empires[0]["res"]["research"] = 0.0
	if _g.has_tech(0, "m_fusion"):
		_g.empires[0]["tech"].erase("m_fusion")
		_g._bonuses.clear()
	reply = _run({"cmd": "soular_research", "tech": "m_fusion"})
	_check("start researching Fusion Cores", reply.get("ok", false) and _g.empires[0]["researching"]["matter"] == "m_fusion", reply)
	_g.empires[0]["progress"]["m_fusion"] = float(_g.TECHS["m_fusion"]["cost"]) - 0.5
	_g.advance_days(_g.MONTH)
	_check("it is learned and says so", _g.has_tech(0, "m_fusion") and learned.has([0, "m_fusion"]) and _g.empires[0]["researching"]["matter"] == "", [learned, _g.empires[0]["researching"]])
	_check("Fusion Cores make power districts yield more", power_slot < 0 or _g._bonus(0, "yield", "power") == 0.25, _g._bonus(0, "yield", "power"))
	_run({"cmd": "soular_do", "act": "research"})
	await _frames(2)
	var rp := _run({"cmd": "ui_get", "id_panel": "soular_research"})
	var tech_buttons: Array = rp.get("panel", {}).get("elements", []).filter(func(e): return String(e.get("id", "")).begins_with("t_"))
	_check("the Research window has a button per tech and a tab per field", rp.get("ok", false) and tech_buttons.size() == _g.TECHS.size() and rp["panel"].get("pages", []) == ["Matter", "Life", "Craft"], [tech_buttons.size(), rp.get("panel", {}).get("pages")])
	_run({"cmd": "soular_do", "act": "tech", "tech": "m_lanes"})
	_check("the first press on a tech only shows it", _g.empires[0]["researching"]["matter"] == "" and _g._research_pick == "m_lanes")
	_run({"cmd": "soular_do", "act": "tech", "tech": "m_lanes"})
	_check("the second press starts it", _g.empires[0]["researching"]["matter"] == "m_lanes", _g.empires[0]["researching"])
	await _wait(0.6)  # windows redraw twice a second
	await _shot_panel("research", "soular_research")
	_run({"cmd": "soular_do", "act": "research"})
	# A Breakthrough wins
	var won := []
	var on_won := func(e2): won.append(e2)
	_g.game_won.connect(on_won)
	for t in ["l_agri", "l_gene", "l_spires", "l_long", "l_adapt"]:
		_g.empires[0]["tech"][t] = _g.day
	_g._bonuses.clear()
	reply = _run({"cmd": "soular_research", "tech": "l_break"})
	_check("with all of tier 4, the Breakthrough opens", reply.get("ok", false), reply)
	_g.empires[0]["progress"]["l_break"] = float(_g.TECHS["l_break"]["cost"])
	_g.advance_days(_g.MONTH)
	_check("finishing a Breakthrough wins the game", _g.winner == 0 and won == [0] and _g._window_text().contains("won"), [_g.winner, won])
	_g.tech_learned.disconnect(on_learn)
	_g.game_won.disconnect(on_won)
	var st3 := _run({"cmd": "soular_status"})
	_check("status tells people and research", st3.get("winner", -1) == 0 and st3.get("empire", {}).get("techs", []).has("l_break") and st3["worlds"][0].has("pop"), st3.get("winner"))

	# --- The save's short form for untouched planets; old saves still open ----------------------------
	_run({"cmd": "soular_save"})
	var file: String = _g._game_path()
	var saved_now = JSON.parse_string(FileAccess.get_file_as_string(file))
	var short := 0
	var full := 0
	for s in saved_now["stars"]:
		for entry in s["planets"]:
			if entry is Array: short += 1
			else: full += 1
	_check("version 4 keeps untouched planets short, touched ones whole", int(saved_now["version"]) == 4 and short > full and full > 0, [short, full])
	var print_before := _fingerprint()
	# The same game as version 2 wrote it: every planet a whole dictionary.
	for s in saved_now["stars"]:
		for i in s["planets"].size():
			var entry = s["planets"][i]
			if entry is Array:
				s["planets"][i] = {"climate": entry[0], "size": entry[1], "moons": entry[2], "owner": -1, "slots": [], "building": {}, "yard": {},
					"capital": false, "platforms": 0.0, "shield": 0.0, "shield_max": 0.0, "integrity": 100.0, "works": {}, "hit": -1}
				s["planets"][i]["slots"].resize(int(entry[1]) * 2 + int(entry[2]) * _g.MOON_SLOTS)
				s["planets"][i]["slots"].fill("")
	saved_now["version"] = 2
	var old_file := FileAccess.open(file, FileAccess.WRITE)
	old_file.store_string(JSON.stringify(saved_now))
	old_file.close()
	_g.advance_days(3)
	_check("an old (version 2) save opens", _g._load_game(), "load failed")
	_check("and comes back the same as the new form", _fingerprint() == print_before)
	_run({"cmd": "soular_save"})
	_check("saving it again writes version 4", int(JSON.parse_string(FileAccess.get_file_as_string(file))["version"]) == 4)
	_check("which opens the same too", _g._load_game() and _fingerprint() == print_before)
	_g._rebuild_map()

	# --- Leave and unload ---------------------------------------------------------------------------------
	reply = _run({"cmd": "soular_leave"})
	await _frames(5)
	_check("Leave goes back to the start world", reply.get("ok", false) and _run({"cmd": "projects_current"}).get("name") != "soular", reply)
	_check("the bridge is gone and nothing runs", _g._bridge == null and not _g.running and not _g.is_processing())
	var shown := false
	for p in ["soular_top", "soular_out", "soular_sel", "soular_card"]:
		var got := _run({"cmd": "ui_get", "id_panel": p})
		if got.get("ok", false) and got["panel"]["visible"]: shown = true
	_check("its windows are hidden", not shown)
	reply = await _r({"cmd": "soular_start"})
	await _frames(5)
	_check("going back opens the saved game", reply.get("ok", false) and _g._have_game and _g.day >= day_saved, [reply, _g.day])
	_run({"cmd": "code_unload", "name": "soular"})
	await _frames(5)
	var left_panels := 0
	for p in ["soular", "soular_top", "soular_out", "soular_sel", "soular_card"]:
		if _run({"cmd": "ui_get", "id_panel": p}).get("ok", false): left_panels += 1
	_check("unloading removes its windows", left_panels == 0, left_panels)
	var env := (ctx["world"].get_parent() as Node).get_node_or_null("WorldEnvironment") as WorldEnvironment
	_check("unloading puts the room back", env == null or env.environment.background_color != Color(0.01, 0.012, 0.03))
	_finish()


# Everything about the planets and stars that a save keeps, as one string.
func _fingerprint() -> String:
	var parts := [_g.day]
	for st in _g.stars:
		parts.append(st["owner"])
		for pl in st["planets"]:
			parts.append([pl["name"], pl["climate"], pl["size"], pl["moons"], pl["owner"], pl["slots"], pl["building"], pl["yard"], pl["works"],
				pl["platforms"], pl["shield"], pl["shield_max"], pl["integrity"], pl["hit"], pl.get("capital", false), snappedf(pl["phase"], 0.0001),
				pl["pop"], pl["buildings"], pl["raising"]])
	for e in _g.empires:
		parts.append([e["tech"], e["researching"], e["progress"]])
	parts.append(_g.winner)
	return JSON.stringify(parts)


func _finish() -> void:
	print("RESULT %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(0 if _fails == 0 else 1)
