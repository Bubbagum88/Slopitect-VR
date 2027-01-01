extends SlopitectModule
# Headless checks for extractor.gd. Run:
#   tests/run.sh controls vrui audio lib tools inspect textures assets extractor zz_extractor
# It makes its own sources (pictures and sounds drawn here, packed into a zip,
# a zip inside it, a tar.gz and a folder): no outside files are needed.
var _fails := 0
var _passes := 0
var _home := ""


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
	for i in n: await get_tree().process_frame


# --- Test files, made here ----------------------------------------------------------------

func _png(color: Color, size := 8) -> PackedByteArray:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image.save_png_to_buffer()


func _wav(samples := 800) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in samples:
		data.encode_s16(i * 2, int(sin(i * 0.3) * 8000))
	var out := PackedByteArray()
	out.append_array("RIFF".to_ascii_buffer())
	var n := PackedByteArray(); n.resize(4); n.encode_u32(0, 36 + data.size()); out.append_array(n)
	out.append_array("WAVEfmt ".to_ascii_buffer())
	var fmt := PackedByteArray(); fmt.resize(20)
	fmt.encode_u32(0, 16); fmt.encode_u16(4, 1); fmt.encode_u16(6, 1); fmt.encode_u32(8, 8000); fmt.encode_u32(12, 16000); fmt.encode_u16(16, 2); fmt.encode_u16(18, 16)
	out.append_array(fmt)
	out.append_array("data".to_ascii_buffer())
	n.encode_u32(0, data.size()); out.append_array(n)
	out.append_array(data)
	return out


func _zip(path: String, files: Dictionary) -> void:
	var zip := ZIPPacker.new()
	zip.open(path)
	for name in files:
		zip.start_file(name)
		zip.write_file(files[name])
		zip.close_file()
	zip.close()


func _tar(files: Dictionary) -> PackedByteArray:
	var out := PackedByteArray()
	for name in files:
		var data: PackedByteArray = files[name]
		var header := PackedByteArray(); header.resize(512)
		var n: PackedByteArray = name.to_utf8_buffer()
		for i in n.size(): header[i] = n[i]
		var size_text := ("%011o" % data.size()).to_ascii_buffer()
		for i in size_text.size(): header[124 + i] = size_text[i]
		header[156] = 0x30
		var magic := "ustar".to_ascii_buffer()
		for i in magic.size(): header[257 + i] = magic[i]
		out.append_array(header)
		out.append_array(data)
		var pad := (512 - data.size() % 512) % 512
		var zeros := PackedByteArray(); zeros.resize(pad); out.append_array(zeros)
	var end := PackedByteArray(); end.resize(1024); out.append_array(end)
	return out


func _write(path: String, data: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()


# A small box as a .glb, and as a .gltf with its .bin beside it.
func _models() -> Dictionary:
	var root := Node3D.new()
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.name = "Box"
	root.add_child(box)
	box.owner = root
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	doc.append_from_scene(root, state)
	var glb := doc.generate_buffer(state)
	var dir := OS.get_user_data_dir() + "/zz_gltf"
	DirAccess.make_dir_recursive_absolute(dir)
	var doc2 := GLTFDocument.new()
	var state2 := GLTFState.new()
	doc2.append_from_scene(root, state2)
	doc2.write_to_filesystem(state2, dir + "/crate.gltf")
	root.free()
	var out := {"glb": glb, "gltf": FileAccess.get_file_as_bytes(dir + "/crate.gltf")}
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".bin"):
			out["bin_name"] = f
			out["bin"] = FileAccess.get_file_as_bytes(dir + "/" + f)
	return out


# A KTX2 file with one level: header, level index, then the level's bytes.
func _ktx2(vk: int, w: int, h: int, level: PackedByteArray, scheme: int, uncompressed := -1) -> PackedByteArray:
	var out := PackedByteArray([0xAB, 0x4B, 0x54, 0x58, 0x20, 0x32, 0x30, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A])
	var head := PackedByteArray(); head.resize(68)
	head.encode_u32(0, vk); head.encode_u32(4, 1); head.encode_u32(8, w); head.encode_u32(12, h)
	head.encode_u32(16, 0); head.encode_u32(20, 0); head.encode_u32(24, 1); head.encode_u32(28, 1); head.encode_u32(32, scheme)
	out.append_array(head.slice(0, 36))
	var zeros := PackedByteArray(); zeros.resize(32); out.append_array(zeros)
	var entry := PackedByteArray(); entry.resize(24)
	entry.encode_u64(0, 104); entry.encode_u64(8, level.size()); entry.encode_u64(16, uncompressed if uncompressed >= 0 else level.size())
	out.append_array(entry)
	out.append_array(level)
	return out


# Big-endian bytes of v, n long (for Unity bundles).
func _be_bytes(v: int, n: int) -> PackedByteArray:
	var out := PackedByteArray()
	for k in n:
		out.insert(0, (v >> (8 * k)) & 0xFF)
	return out


# A UnityFS bundle (format 6) with one file in one block; LZ4 literal-only when lz4.
func _unity_bundle(content: PackedByteArray, lz4: bool) -> PackedByteArray:
	var block := content
	var block_flags := 0
	if lz4:
		block = _lz4_literals(content)
		block_flags = 2
	var info := PackedByteArray(); info.resize(16)
	info.append_array(_be_bytes(1, 4))
	info.append_array(_be_bytes(content.size(), 4)); info.append_array(_be_bytes(block.size(), 4)); info.append_array(_be_bytes(block_flags, 2))
	info.append_array(_be_bytes(1, 4))
	info.append_array(_be_bytes(0, 8)); info.append_array(_be_bytes(content.size(), 8)); info.append_array(_be_bytes(4, 4))
	info.append_array("tile.png".to_utf8_buffer()); info.append(0)
	var head := "UnityFS".to_ascii_buffer() + PackedByteArray([0])
	head.append_array(_be_bytes(6, 4))
	head.append_array("5.6.0".to_ascii_buffer()); head.append(0); head.append_array("rev".to_ascii_buffer()); head.append(0)
	var total := head.size() + 8 + 12 + info.size() + block.size()
	head.append_array(_be_bytes(total, 8))
	head.append_array(_be_bytes(info.size(), 4)); head.append_array(_be_bytes(info.size(), 4)); head.append_array(_be_bytes(0, 4))
	return head + info + block


# LZ4 block of literals only: a token, the length (15 and more in 255s), the bytes.
func _lz4_literals(data: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	var n := data.size()
	if n < 15:
		out.append(n << 4)
	else:
		out.append(0xF0)
		var rest := n - 15
		while rest >= 255:
			out.append(255); rest -= 255
		out.append(rest)
	out.append_array(data)
	return out


func _names() -> Array:
	return ctx["modules"].module("extractor").entries().map(func(e): return e["n"])


func _entry(name_part: String) -> Dictionary:
	for e in ctx["modules"].module("extractor").entries():
		if e["n"].ends_with(name_part):
			return e
	return {}


func _go() -> void:
	await get_tree().create_timer(0.8).timeout
	_home = OS.get_user_data_dir() + "/files_home"
	var ex = ctx["modules"].module("extractor")
	_check("loaded and idle", ex != null and not ex.is_processing() and not ex.is_physics_processing())
	_check("made its folders", DirAccess.dir_exists_absolute(_home + "/extract/in") and DirAccess.dir_exists_absolute(_home + "/extract/out"))
	var info: Dictionary = ex.settings_info()
	var labels_ok := true
	for s in info["settings"]:
		labels_ok = labels_ok and s["label"].length() <= 40
	_check("settings section, labels 40 or less", info["settings"].size() == 2 and labels_ok, info)
	_check("menu tile", ex.menu_info().get("label") == "Extractor")

	# The sources.
	var red := _png(Color.RED, 8)
	var blue := _png(Color.BLUE, 16)
	var wav := _wav()
	var junk := PackedByteArray(); junk.resize(3000); junk.fill(0x11)
	var blob := PackedByteArray()
	blob.append_array(junk); blob.append_array(red); blob.append_array(junk); blob.append_array(wav); blob.append_array(junk)
	var inner_path := _home + "/extract/tmp_inner.zip"
	_zip(inner_path, {"deep/blue.png": blue})
	var inner := FileAccess.get_file_as_bytes(inner_path)
	DirAccess.remove_absolute(inner_path)
	var models := _models()
	_zip(_home + "/extract/in/pack.apk", {
		"models/box.glb": models["glb"], "models/crate/crate.gltf": models["gltf"], "models/crate/" + models.get("bin_name", "none.bin"): models.get("bin", PackedByteArray()),
		"res/tex/red.png": red, "res/snd/beep.wav": wav, "assets/blob.bin": blob,
		"assets/inner.zip": inner, "assets/noname": red, "../evil.png": red, "notes.txt": "hello".to_utf8_buffer(),
	})
	var green := _png(Color.GREEN, 4)
	_write(_home + "/extract/in/bundle.tar.gz", _tar({"x/green.png": green, "x/readme.txt": "hi".to_utf8_buffer()}).compress(FileAccess.COMPRESSION_GZIP))
	_write(_home + "/extract/in/loose/a.png", blue)
	_write(_home + "/extract/in/loose/sub/b.json", "{}".to_utf8_buffer())

	var r := await _r({"cmd": "extract_sources"})
	var source_names: Array = r.get("sources", []).map(func(s): return s["name"])
	_check("lists the sources", source_names == ["bundle.tar.gz", "loose", "pack.apk"], r)
	r = await _r({"cmd": "extract_open", "source": "../files.json"})
	_check("a name outside extract/in is refused", not r.get("ok", true), r)
	r = await _r({"cmd": "extract_open", "source": "nothing.zip"})
	_check("a missing source is refused", not r.get("ok", true), r)

	# An APK (a zip), with a zip inside it.
	r = await _r({"cmd": "extract_open", "source": "pack.apk"})
	_check("opens an apk", r.get("ok", false) and r.get("source") == "pack.apk", r)
	var names := _names()
	_check("lists the apk's files", "pack.apk!/res/tex/red.png" in names and "pack.apk!/res/snd/beep.wav" in names, names)
	_check("opens a zip inside it", "pack.apk!/assets/inner.zip!/deep/blue.png" in names, names)
	_check("kinds", _entry("red.png").get("kind") == "image" and _entry("beep.wav").get("kind") == "sound" and _entry("inner.zip").get("kind") == "archive" and _entry("notes.txt").get("kind") == "text", r.get("kinds"))
	_check("a file with no name to go by is known by its bytes", _entry("assets/noname").get("kind") == "image", _entry("assets/noname"))
	_check("sizes from the zip's directory", _entry("red.png").get("size") == red.size(), _entry("red.png"))
	_check("no carving while it's off", not names.any(func(n): return "#" in n))
	r = await _r({"cmd": "extract_list", "kind": "image"})
	_check("extract_list by kind", r.get("ok", false) and r.get("count") == 4, r)
	r = await _r({"cmd": "extract_list", "match": "BEEP"})
	_check("extract_list by name", r.get("count") == 1, r)
	_check("bytes() reads from the zip", ex.bytes(_entry("red.png")) == red)

	r = await _r({"cmd": "extract_run", "kind": "image"})
	var out := _home + "/extract/out/pack.apk"
	_check("extracts the pictures", r.get("ok", false) and r.get("count") == 4 and r.get("failed") == 0, r)
	_check("keeps folders", FileAccess.get_file_as_bytes(out + "/pack.apk.d/res/tex/red.png") == red)
	_check("a zip's insides go in NAME.d", FileAccess.get_file_as_bytes(out + "/pack.apk.d/assets/inner.zip.d/deep/blue.png") == blue)
	_check("a name with no extension gets one", FileAccess.file_exists(out + "/pack.apk.d/assets/noname.png"))
	_check("../ in a name stays inside the out folder", FileAccess.file_exists(out + "/pack.apk.d/evil.png")
		and not FileAccess.file_exists(_home + "/extract/out/evil.png") and not FileAccess.file_exists(_home + "/extract/evil.png"))
	_check("sounds weren't copied", not FileAccess.file_exists(out + "/pack.apk.d/res/snd/beep.wav"))
	r = await _r({"cmd": "extract_run", "names": ["pack.apk!/res/snd/beep.wav"]})
	_check("extracts one by name", r.get("count") == 1 and FileAccess.get_file_as_bytes(out + "/pack.apk.d/res/snd/beep.wav") == wav, r)

	# Carving: the picture and sound hidden in blob.bin.
	r = await _r({"cmd": "extract_set", "carve": true})
	_check("carve setting", r.get("ok", false) and ex.settings["carve"] and FileAccess.get_file_as_string("user://extractor.json").contains("\"carve\": true"), r)
	r = await _r({"cmd": "extract_set", "carve": "yes"})
	_check("bad setting refused", not r.get("ok", true))
	r = await _r({"cmd": "extract_open", "source": "pack.apk"})
	var png_at := "pack.apk!/assets/blob.bin#%06x.png" % junk.size()
	var wav_at := "pack.apk!/assets/blob.bin#%06x.wav" % (junk.size() * 2 + red.size())
	names = _names()
	_check("carves a png", png_at in names, names)
	_check("carves a wav", wav_at in names, names)
	_check("carved png is whole", ex.bytes(_entry(png_at.get_file())) == red)
	_check("carved wav is whole", ex.bytes(_entry(wav_at.get_file())) == wav)
	await _r({"cmd": "extract_set", "carve": false})

	# A tar.gz and a folder.
	r = await _r({"cmd": "extract_open", "source": "bundle.tar.gz"})
	names = _names()
	_check("opens a tar.gz", "bundle.tar.gz!/bundle.tar!/x/green.png" in names, names)
	_check("reads from the tar", ex.bytes(_entry("x/green.png")) == green)
	r = await _r({"cmd": "extract_run"})
	_check("extracts from the tar", r.get("ok", false) and FileAccess.get_file_as_bytes(_home + "/extract/out/bundle.tar.gz/bundle.tar.gz.d/bundle.tar.d/x/green.png") == green, r)
	r = await _r({"cmd": "extract_open", "source": "loose"})
	names = _names()
	_check("opens a folder", names == ["a.png", "sub/b.json"], names)

	# The window.
	await _r({"cmd": "extract_open", "source": "pack.apk"})
	r = await _r({"cmd": "extract_do", "act": "show"})
	var panel: Dictionary = (await _r({"cmd": "ui_get", "id_panel": "extractor"})).get("panel", {})
	_check("window opens on Files", r.get("ok", false) and panel.get("visible", false) and panel.get("page") == "Files", [r, panel.get("page")])
	r = await _r({"cmd": "extract_do", "act": "kind", "kind": "image"})
	_check("kind button", r.get("ok", false) and ex._kind == "image", r)
	var thumb := "%s/extract/thumbs/%s.png" % [_home, ex._key(_entry("red.png"))]
	for i in 60:
		if FileAccess.file_exists(thumb): break
		await _frames(2)
	_check("thumbnails made off the main thread", FileAccess.file_exists(thumb))
	_check("idle again after the job", ex._task == -1 and not ex.is_processing())
	var index: int = ex.entries().find(_entry("beep.wav"))
	r = await _r({"cmd": "extract_do", "act": "pick", "index": index})
	_check("picking a sound plays it through audio.gd", r.get("ok", false) and r.get("id", -1) != -1, r)
	index = ex.entries().find(_entry("red.png"))
	r = await _r({"cmd": "extract_do", "act": "pick", "index": index})
	_check("pick a picture", r.get("ok", false) and ex._picked == index, r)
	r = await _r({"cmd": "extract_do", "act": "texture"})
	_check("On shape with no shape picked says so", not r.get("ok", true) and "Inspect" in r.get("error", ""), r)
	await _r({"cmd": "spawn", "shape": "box", "name": "zz_box", "position": [0, 1, -2]})
	await _r({"cmd": "inspect_select", "name": "zz_box"})
	r = await _r({"cmd": "extract_do", "act": "texture"})
	var copied := "%s/downloads/extracted/pack.apk/%s.png" % [_home, ex._key(_entry("red.png"))]
	_check("On shape puts the picture on the picked shape", r.get("ok", false) and FileAccess.file_exists(copied), r)
	_check("textures.gd has it", JSON.stringify(await _r({"cmd": "textures_status"})).contains("extracted/pack.apk/"))
	# Placing models through assets.gd.
	index = ex.entries().find(_entry("models/box.glb"))
	await _r({"cmd": "extract_do", "act": "pick", "index": index})
	r = await _r({"cmd": "extract_do", "act": "place"})
	var placed: Array = (await _r({"cmd": "assets_placed"})).get("placed", [])
	_check("Place puts a glb in the world", r.get("ok", false) and placed.size() == 1 and placed[0].get("file") == "pack.apk/pack.apk.d/models/box.glb", [r, placed])
	_check("the placed glb has its mesh", ctx["world"].find_child("Box", true, false) != null)
	index = ex.entries().find(_entry("crate/crate.gltf"))
	await _r({"cmd": "extract_do", "act": "pick", "index": index})
	r = await _r({"cmd": "extract_do", "act": "place"})
	_check("a gltf's .bin is copied with it", models.has("bin_name") and FileAccess.file_exists(out + "/pack.apk.d/models/crate/" + models.get("bin_name", "")), models.get("bin_name"))
	_check("Place puts a gltf in the world", r.get("ok", false) and r.get("placed", {}).get("name") == "crate_1", r)
	var moved := await _r({"cmd": "assets_move", "name": "crate_1", "position": [1, 0, -2]})
	_check("placed models move like any", moved.get("ok", false) and moved["placed"].get("file") == "pack.apk/pack.apk.d/models/crate/crate.gltf", moved)
	r = await _r({"cmd": "assets_place", "file": "../files.json"})
	_check("assets_place file stays in extract/out", not r.get("ok", true), r)
	r = await _r({"cmd": "assets_place", "file": "pack.apk/pack.apk.d/res/tex/red.png"})
	_check("assets_place file must be a model", not r.get("ok", true), r)
	index = ex.entries().find(_entry("res/tex/red.png"))
	await _r({"cmd": "extract_do", "act": "pick", "index": index})
	r = await _r({"cmd": "extract_do", "act": "toggle"})
	_check("toggle closes", not (await _r({"cmd": "ui_get", "id_panel": "extractor"}))["panel"]["visible"])

	# The agent's skill for it names the real commands.
	var repo := OS.get_environment("SLOPITECT_REPO")
	var skill := FileAccess.get_file_as_string(repo + "/live-modules/agent_skills/slopitect-extract/SKILL.md") if not repo.is_empty() else ""
	_check("the agent skill is there", skill.begins_with("---\nname: slopitect-extract\ndescription: "), repo)
	var named := {}
	var words := RegEx.create_from_string("extract_[a-z]+")
	for m in words.search_all(skill):
		named[m.get_string()] = true
	var registered := Array(ctx["server"].commands()).filter(func(c): return c.begins_with("extract_"))
	_check("every command the skill names exists", named.keys().all(func(c): return c in registered), [named.keys(), registered])
	_check("the skill covers every command", registered.all(func(c): return named.has(c)), registered)

	# Cut sprites: a picture and its atlas in a folder source, cut into sprites.
	var pack := "%s/extract/in/atlas_pack" % _home
	DirAccess.make_dir_recursive_absolute(pack)
	var sheet := Image.create(16, 8, false, Image.FORMAT_RGBA8)
	sheet.fill_rect(Rect2i(0, 0, 8, 8), Color.RED)
	sheet.fill_rect(Rect2i(8, 0, 4, 8), Color.BLUE)
	sheet.save_png(pack + "/sheet.png")
	_write(pack + "/sheet.json", '{"frames": {"left.png": {"frame": {"x": 0, "y": 0, "w": 8, "h": 8}, "rotated": false}, "right.png": {"frame": {"x": 8, "y": 0, "w": 4, "h": 8}, "rotated": true}}}'.to_utf8_buffer())
	r = await _r({"cmd": "extract_do", "act": "open", "source": "atlas_pack"})
	for i in 120:
		if ex._job == "" and ex.entries().size() > 0: break
		await _frames(2)
	r = await _r({"cmd": "extract_do", "act": "pick", "index": ex.entries().find(_entry("sheet.png"))})
	_check("a picture with its atlas gets its sprites", ex._cut.get("sprites", []).size() == 2, ex._cut)
	var cut_panel: Dictionary = (await _r({"cmd": "ui_get", "id_panel": "extractor"})).get("panel", {})
	_check("Cut sprites button is in the window", JSON.stringify(cut_panel).contains("f_cut"))
	r = await _r({"cmd": "extract_do", "act": "cut"})
	_check("cut writes the sprites", r.get("ok", false) and r.get("count") == 2 and r.get("failed") == 0, r)
	var out_dir := "%s/extract/out/atlas_pack/sheet_sprites" % _home
	var left := Image.new()
	var right := Image.new()
	_check("plain sprite is 8 by 8", left.load(out_dir + "/left.png") == OK and left.get_size() == Vector2i(8, 8), out_dir)
	_check("rotated sprite is turned upright, 8 by 4", right.load(out_dir + "/right.png") == OK and right.get_size() == Vector2i(8, 4), out_dir)

	# KTX2: uncompressed, zstd, and BC1 (decoded to RGBA), and refusing other bytes.
	var k_red := PackedByteArray([255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255])
	var k_plain := _ktx2(37, 2, 2, k_red, 0)
	var k_zstd := _ktx2(37, 2, 2, k_red.compress(FileAccess.COMPRESSION_ZSTD), 2, k_red.size())
	var k1: Image = ex.call("ktx2_image", k_plain) if ex else null
	var k2: Image = ex.call("ktx2_image", k_zstd) if ex else null
	_check("ktx2 uncompressed reads", k1 != null and k1.get_size() == Vector2i(2, 2) and k1.get_pixel(1, 1).is_equal_approx(Color.RED), k1)
	_check("ktx2 zstd reads", k2 != null and k2.get_size() == Vector2i(2, 2) and k2.get_pixel(0, 1).is_equal_approx(Color.RED), k2)
	var bc1 := PackedByteArray()  # four 4x4 blocks, each pure red in BC1 (RGB565 0xF800, indices 0)
	for b in 4:
		bc1.append_array(PackedByteArray([0x00, 0xF8, 0x00, 0x00, 0, 0, 0, 0]))
	var k3: Image = ex.call("ktx2_image", _ktx2(131, 8, 8, bc1, 0)) if ex else null
	_check("ktx2 BC1 decodes to RGBA", k3 != null and not k3.is_compressed() and k3.get_size() == Vector2i(8, 8) and k3.get_pixel(4, 4).r > 0.9, k3)
	_check("ktx2 refuses other bytes", ex and ex.call("ktx2_image", "not a texture".to_utf8_buffer()) == null and ex.call("ktx2_image", _ktx2(999, 2, 2, k_red, 0)) == null)

	# ASTC, PKM and PVR containers: each wraps a red 8x8 block set, decoded to red.
	var red8 := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	red8.fill(Color.RED)
	var astc_img := red8.duplicate()
	astc_img.compress(Image.COMPRESS_ASTC, Image.COMPRESS_SOURCE_GENERIC, Image.ASTC_FORMAT_4x4)
	var etc_img := red8.duplicate()
	etc_img.compress(Image.COMPRESS_ETC, Image.COMPRESS_SOURCE_GENERIC, Image.ASTC_FORMAT_4x4)
	var astc_file: PackedByteArray = PackedByteArray([0x13, 0xAB, 0xA1, 0x5C, 4, 4, 1, 8, 0, 0, 8, 0, 0, 0, 0, 0]) + astc_img.get_data()
	var pkm_file: PackedByteArray = "PKM 10".to_ascii_buffer() + PackedByteArray([0, 0, 0, 8, 0, 8, 0, 8, 0, 8]) + etc_img.get_data()
	var pvr_head := PackedByteArray(); pvr_head.resize(52)
	pvr_head.encode_u32(0, 0x03525650); pvr_head.encode_u32(8, 6); pvr_head.encode_u32(24, 8); pvr_head.encode_u32(28, 8)
	pvr_head.encode_u32(32, 1); pvr_head.encode_u32(36, 1); pvr_head.encode_u32(40, 1); pvr_head.encode_u32(44, 1)
	var pvr_file: PackedByteArray = pvr_head + etc_img.get_data()
	for pair in [["astc", astc_file], ["pkm", pkm_file], ["pvr", pvr_file]]:
		var got: Image = ex.call("container_image", pair[1]) if ex else null
		_check(pair[0] + " decodes to 8 by 8 red", got != null and got.get_size() == Vector2i(8, 8) and got.get_pixel(4, 4).r > 0.9, got)
	_check("containers refuse other bytes", ex and ex.call("container_image", "PKM 10 short".to_utf8_buffer()) == null and ex.call("container_image", astc_file.slice(0, 20)) == null)

	# A Godot .pck: its picture is listed and reads back.
	var pck_png := _png(Color.GREEN)
	var pck_body := pck_png.duplicate()
	var pck := PackedByteArray(); pck.resize(104)
	pck.encode_u32(0, 0x43504447); pck.encode_u32(4, 2); pck.encode_u32(8, 4); pck.encode_u32(12, 7); pck.encode_u32(16, 0)
	pck.encode_u64(24, 104)
	var pck_dir_at := 104 + pck_body.size()
	pck.encode_u64(32, pck_dir_at)
	pck.append_array(pck_body)
	var pck_name := "res://art/tile.png".to_utf8_buffer()
	var pad := (4 - pck_name.size() % 4) % 4
	var dir := PackedByteArray(); dir.resize(4); dir.encode_u32(0, 1)
	var rec := PackedByteArray(); rec.resize(4); rec.encode_u32(0, pck_name.size())
	dir.append_array(rec); dir.append_array(pck_name); dir.resize(dir.size() + pad)
	var nums := PackedByteArray(); nums.resize(16); nums.encode_u64(0, 0); nums.encode_u64(8, pck_body.size())
	dir.append_array(nums); dir.resize(dir.size() + 16); dir.resize(dir.size() + 4)
	pck.append_array(dir)
	DirAccess.make_dir_recursive_absolute(_home + "/extract/in")
	_write(_home + "/extract/in/game.pck", pck)
	r = await _r({"cmd": "extract_do", "act": "open", "source": "game.pck"})
	for i in 120:
		if ex._job == "" and ex.entries().size() > 0: break
		await _frames(2)
	var tile := _entry("tile.png")
	_check("a Godot pack lists its pictures", not tile.is_empty() and tile["kind"] == "image", ex.entries().map(func(e): return e["n"]))
	_check("a Godot pack's picture reads back", not tile.is_empty() and ex.bytes(tile) == pck_png)

	# Unity AssetBundles: plain and LZ4 blocks, and LZ4's matches.
	var ub_png := _png(Color.BLUE)
	_write(_home + "/extract/in/bundle.unity3d", _unity_bundle(ub_png, false))
	_write(_home + "/extract/in/packed.unity3d", _unity_bundle(ub_png, true))
	var lz4_ok: PackedByteArray = ex.call("lz4_block", PackedByteArray([0x22, 97, 98, 2, 0, 0x10, 122]), 9) if ex else PackedByteArray()
	_check("LZ4 literals and a match", lz4_ok == "abababab".to_utf8_buffer() + "z".to_utf8_buffer(), lz4_ok)
	_check("LZ4 refuses a bad offset", ex and (ex.call("lz4_block", PackedByteArray([0x12, 97, 5, 0]), 6) as PackedByteArray).is_empty())
	for bundle_name in ["bundle.unity3d", "packed.unity3d"]:
		r = await _r({"cmd": "extract_do", "act": "open", "source": bundle_name})
		for i in 120:
			if ex._job == "" and ex.entries().size() > 0: break
			await _frames(2)
		var found := _entry("tile.png")
		_check("a Unity bundle's file reads back (%s)" % bundle_name, not found.is_empty() and ex.bytes(found) == ub_png, [ex.entries().map(func(e): return e["n"]), ex._open_problems])

	# Older formats: a PCX and an ILBM picture, a VAG sound, and the rest recognised.
	var pcx := PackedByteArray([0x0A, 5, 1, 8, 0, 0, 0, 0, 3, 0, 1, 0, 0, 0, 0, 0])
	pcx.resize(128)
	pcx[65] = 1; pcx[66] = 4; pcx[67] = 0
	pcx.append_array(PackedByteArray([0xC3, 1, 2, 0xC4, 3]))
	var pal := PackedByteArray(); pal.resize(769); pal[0] = 0x0C
	pal[4] = 255; pal[8] = 255; pal[12] = 255  # index 1 red, 2 green, 3 blue (after the 0x0C byte)
	pcx.append_array(pal)
	var pcx_img: Image = ex.call("pcx_image", pcx) if ex else null
	_check("PCX decodes with its palette", pcx_img != null and pcx_img.get_size() == Vector2i(4, 2) and pcx_img.get_pixel(0, 0).is_equal_approx(Color.RED) and pcx_img.get_pixel(3, 0).is_equal_approx(Color.GREEN) and pcx_img.get_pixel(0, 1).is_equal_approx(Color.BLUE), pcx_img)
	var ilbm := "FORM".to_ascii_buffer() + _be_bytes(0, 4)
	ilbm[7] = 0; ilbm[6] = 0
	var ilbm_body := "ILBM".to_ascii_buffer()
	ilbm_body.append_array("BMHD".to_ascii_buffer()); ilbm_body.append_array(_be_bytes(20, 4))
	var bmhd := PackedByteArray(); bmhd.resize(20)
	bmhd[0] = 0; bmhd[1] = 8; bmhd[2] = 0; bmhd[3] = 8; bmhd[8] = 1; bmhd[10] = 0
	ilbm_body.append_array(bmhd)
	ilbm_body.append_array("CMAP".to_ascii_buffer()); ilbm_body.append_array(_be_bytes(6, 4))
	ilbm_body.append_array(PackedByteArray([0, 255, 0, 255, 0, 0]))
	ilbm_body.append_array("BODY".to_ascii_buffer()); ilbm_body.append_array(_be_bytes(16, 4))
	for row in 8:
		ilbm_body.append_array(PackedByteArray([0xF0, 0x00]))
	ilbm = "FORM".to_ascii_buffer() + _be_bytes(ilbm_body.size(), 4) + ilbm_body
	var ilbm_img: Image = ex.call("ilbm_image", ilbm) if ex else null
	_check("ILBM decodes its planes with CMAP", ilbm_img != null and ilbm_img.get_size() == Vector2i(8, 8) and ilbm_img.get_pixel(0, 0).is_equal_approx(Color.RED) and ilbm_img.get_pixel(5, 0).is_equal_approx(Color.GREEN), ilbm_img)
	var vag := "VAGp".to_ascii_buffer() + _be_bytes(3, 4) + _be_bytes(0, 4) + _be_bytes(16, 4) + _be_bytes(22050, 4)
	vag.resize(48)
	var vblock := PackedByteArray(); vblock.resize(16)
	vblock[0] = 0; vblock[1] = 7; vblock[2] = 1
	vag.append_array(vblock)
	var vstream = ex.call("vag_stream", vag) if ex else null
	_check("VAG decodes to 16-bit PCM at its rate", vstream != null and vstream.mix_rate == 22050 and vstream.data.decode_s16(0) == 4096 and vstream.data.size() == 56, vstream)
	var sniff_ok: bool = ex != null and ex._sniff("fLaC".to_ascii_buffer() + PackedByteArray([0, 0, 0, 0]), "flac") == ["other", "flac"] and ex._sniff("MSCF".to_ascii_buffer() + PackedByteArray([0, 0, 0, 0]), "cab") == ["other", "cab"] and ex._sniff("IDP3".to_ascii_buffer() + PackedByteArray([0, 0, 0, 0]), "md3") == ["model", "md3"] and ex._sniff(pcx.slice(0, 128), "pcx") == ["image", "pcx"]
	_check("older formats are recognised by their magic", sniff_ok, ex._sniff(pcx.slice(0, 128), "pcx") if ex else null)

	# Godot .tpsheet atlases: the texture named after the picture gives its sprites.
	var tps: Array = ex.call("atlas_sprites", '{"textures": [{"image": "sheet.png", "sprites": [{"filename": "a.png", "region": {"x": 1, "y": 2, "w": 3, "h": 4}, "rotated": true}]}, {"image": "other.png", "sprites": [{"filename": "b.png", "region": {"x": 0, "y": 0, "w": 1, "h": 1}}]}]}', "sheet.png") if ex else []
	_check("tpsheet sprites come from the picture's texture", tps.size() == 1 and tps[0]["name"] == "a.png" and tps[0]["rect"] == Rect2i(1, 2, 3, 4) and tps[0]["rotated"] == true, tps)
	# AIFF: 16-bit big-endian mono at 44100 Hz comes out as little-endian samples.
	var aiff := "FORM".to_ascii_buffer() + _be_bytes(0, 4) + "AIFF".to_ascii_buffer()
	var comm := PackedByteArray()
	comm.append_array(_be_bytes(1, 2)); comm.append_array(_be_bytes(4, 4)); comm.append_array(_be_bytes(16, 2))
	comm.append_array(PackedByteArray([0x40, 0x0E, 0xAC, 0x44, 0, 0, 0, 0, 0, 0]))
	aiff.append_array("COMM".to_ascii_buffer()); aiff.append_array(_be_bytes(comm.size(), 4)); aiff.append_array(comm)
	var ssnd := _be_bytes(0, 4) + _be_bytes(0, 4) + _be_bytes(1000, 2) + _be_bytes(-1000 & 0xFFFF, 2) + _be_bytes(0, 2) + _be_bytes(32767, 2)
	aiff.append_array("SSND".to_ascii_buffer()); aiff.append_array(_be_bytes(ssnd.size(), 4)); aiff.append_array(ssnd)
	var aiff_stream_out = ex.call("aiff_stream", aiff) if ex else null
	_check("AIFF decodes to 16-bit PCM at its rate", aiff_stream_out != null and aiff_stream_out.mix_rate == 44100 and not aiff_stream_out.stereo and aiff_stream_out.data.decode_s16(0) == 1000 and aiff_stream_out.data.decode_s16(2) == -1000 and aiff_stream_out.data.decode_s16(6) == 32767, aiff_stream_out)

	# Unreal .pak (version 8): a plain entry and a zlib entry, from a fixture; and a Quake PAK.
	var upak := "000000000000000010000000000000001000000000000000000000000000000000000000000000000000000000000000000000000068656c6c6f2070616b20776f726c640a450000000000000017000000000000002c0100000000000001000000000000000000000000000000000000000000000001000000490000000000000060000000000000000000000100789cabcac94c522849ad2851a81a65116001009a336f55050000006d6e742f00020000000e000000436f6e74656e742f612e7478740000000000000000001000000000000000100000000000000000000000000000000000000000000000000000000000000000000000000e000000436f6e74656e742f622e74787400450000000000000017000000000000002c0100000000000001000000000000000000000000000000000000000000000001000000490000000000000060000000000000000000000100e1126f5a08000000a500000000000000af0000000000000000000000000000000000000000000000000000005a6c6962000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000".hex_decode()
	_write(_home + "/extract/in/game.pak", upak)
	r = await _r({"cmd": "extract_do", "act": "open", "source": "game.pak"})
	for i in 120:
		if ex._job == "" and ex.entries().size() > 0: break
		await _frames(2)
	var pk_a := _entry("a.txt")
	var pk_b := _entry("b.txt")
	_check("Unreal pak: plain entry reads back", not pk_a.is_empty() and ex.bytes(pk_a) == "hello pak world\n".to_utf8_buffer(), ex._open_problems)
	_check("Unreal pak: zlib entry reads back", not pk_b.is_empty() and ex.bytes(pk_b) == ("zlib text ".repeat(30)).to_utf8_buffer(), ex._open_problems)
	var qpak := PackedByteArray()
	qpak.append_array("PACK".to_ascii_buffer())
	var qhead := PackedByteArray(); qhead.resize(8); qhead.encode_u32(0, 15); qhead.encode_u32(4, 64)
	qpak.append_array(qhead)
	qpak.append_array("abc".to_ascii_buffer())
	var qrec := PackedByteArray(); qrec.resize(64)
	var qname := "maps/x.txt".to_ascii_buffer()
	for k in qname.size(): qrec[k] = qname[k]
	qrec.encode_u32(56, 12); qrec.encode_u32(60, 3)
	qpak.append_array(qrec)
	_write(_home + "/extract/in/quake.pak", qpak)
	r = await _r({"cmd": "extract_do", "act": "open", "source": "quake.pak"})
	for i in 120:
		if ex._job == "" and ex.entries().size() > 0: break
		await _frames(2)
	var qx := _entry("maps/x.txt")
	_check("Quake PAK entry reads back", not qx.is_empty() and ex.bytes(qx) == "abc".to_ascii_buffer(), ex._open_problems)

	# FMOD bank (FSB5): two PCM16 samples with names become WAV; a Vorbis bank is reported.
	_write(_home + "/extract/in/drums.fsb", "46534235010000000200000010000000130000003401000002000000000000000000000000000000000000000000000000000000000000000000000010000000900100004a030000c8000000080000000d0000006b69636b00736e61726500000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c70000000000000000000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f60616263".hex_decode())
	r = await _r({"cmd": "extract_do", "act": "open", "source": "drums.fsb"})
	for i in 120:
		if ex._job == "" and ex.entries().size() > 0: break
		await _frames(2)
	var kick := _entry("kick.wav")
	var snare := _entry("snare.wav")
	var kick_bytes: PackedByteArray = ex.bytes(kick) if not kick.is_empty() else PackedByteArray()
	_check("FSB: named PCM16 sample becomes a WAV", kick_bytes.size() == 244 and kick_bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and kick_bytes.slice(44) == PackedByteArray(range(200)), str(kick_bytes.size()))
	_check("FSB: second sample is found by name too", not snare.is_empty() and ex.bytes(snare).size() == 144, ex._open_problems)
	_write(_home + "/extract/in/voice.fsb", "4653423501000000010000000800000000000000040000000f0000000000000000000000000000000000000000000000000000000000000000000000100000002800000001020304".hex_decode())
	r = await _r({"cmd": "extract_do", "act": "open", "source": "voice.fsb"})
	for i in 120:
		if ex._job == "" and ex.entries().size() > 0: break
		await _frames(2)
	_check("FSB: Vorbis bank is reported, not converted", ex._open_problems.size() > 0 and str(ex._open_problems).contains("VORBIS"), str(ex._open_problems))

	# 7z: LZMA1 and LZMA2 streams, and a 7z archive with two files.
	var sevz_data := "abcabcabc".repeat(30).to_utf8_buffer()
	var lz1 := "5d0000800000309888ad3cc87d1efffffdac1000".hex_decode()
	var lz1_out: PackedByteArray = ex.call("lzma_unpack", lz1.slice(5), sevz_data.size(), lz1.slice(0, 5)) if ex else PackedByteArray()
	_check("LZMA1 unpacks", lz1_out == sevz_data, lz1_out.size())
	var sz_archive := "377abcaf271c00040000000011000000000000003b0000000000000000000000e0010d00095d00309888ad3cc3898000000104060001091100070b010001212101180c810e00080d0209640000050211190061002e00740078007400000062002e0074007800740000000000".hex_decode()
	_write(_home + "/extract/in/archive.7z", sz_archive)
	r = await _r({"cmd": "extract_do", "act": "open", "source": "archive.7z"})
	for i in 120:
		if ex._job == "" and ex.entries().size() > 0: break
		await _frames(2)
	var sz_a := _entry("a.txt")
	var sz_b := _entry("b.txt")
	_check("7z lists both files with their sizes", not sz_a.is_empty() and not sz_b.is_empty() and sz_a["size"] == 100 and sz_b["size"] == 170, ex.entries().map(func(e): return [e["n"], e["size"]]))
	_check("7z files read back (LZMA2)", not sz_a.is_empty() and not sz_b.is_empty() and ex.bytes(sz_a) == sevz_data.slice(0, 100) and ex.bytes(sz_b) == sevz_data.slice(100), ex._open_problems)

	# TexturePacker atlases: hash and array layouts, rotated frames, bad input.
	var atlas = ctx["modules"].module("extractor")
	var hash_text := '{"frames": {"coin.png": {"frame": {"x": 0, "y": 0, "w": 16, "h": 16}, "rotated": false}, "gem.png": {"frame": {"x": 16, "y": 4, "w": 8, "h": 12}, "rotated": true}}, "meta": {}}'
	var hash_sprites: Array = atlas.call("atlas_sprites", hash_text) if atlas else []
	_check("atlas hash layout", hash_sprites.size() == 2 and hash_sprites[0]["name"] == "coin.png" and hash_sprites[0]["rect"] == Rect2i(0, 0, 16, 16), hash_sprites)
	_check("atlas rotated flag", hash_sprites.size() == 2 and hash_sprites[1]["rotated"] == true and hash_sprites[1]["rect"] == Rect2i(16, 4, 8, 12), hash_sprites)
	var array_text := '{"frames": [{"filename": "a.png", "frame": {"x": 2, "y": 3, "w": 4, "h": 5}}, {"filename": "empty.png", "frame": {"x": 0, "y": 0, "w": 0, "h": 5}}]}'
	var array_sprites: Array = atlas.call("atlas_sprites", array_text) if atlas else []
	_check("atlas array layout, empty frame skipped", array_sprites.size() == 1 and array_sprites[0]["rect"] == Rect2i(2, 3, 4, 5), array_sprites)
	_check("atlas rejects non-atlas text", (atlas.call("atlas_sprites", '{"name": "x"}') as Array).is_empty() and (atlas.call("atlas_sprites", "not json {") as Array).is_empty() and (atlas.call("atlas_sprites", "[1, 2]") as Array).is_empty() if atlas else false)

	# Unload leaves nothing behind.
	r = await _r({"cmd": "code_unload", "name": "extractor"})
	await _frames(5)
	_check("unload", r.get("ok", false) and not (await _r({"cmd": "extract_status"})).get("ok", false), r)
	_check("window gone", (await _r({"cmd": "ui_get", "id_panel": "extractor"})).get("panel", {}).is_empty())

	print("RESULT %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(_fails)
