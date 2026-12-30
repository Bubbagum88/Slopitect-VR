extends SlopitectModule

# Slopitect live module: vtt (speech to text, "voice to text").
# Hold the "talk" button (the left trigger, with the controls module's
# default bindings) and talk; let go and the recording is turned into text,
# and the words land in the chat window's input box (or go straight to the
# agent, if you turn that on). The microphone records only while the button
# is held. A line on the hand menu (hand_status()) shows it: REC while it
# listens, then while the words are worked out, then what it heard. No
# command turns it on, not the agent's, not a panel button's; only the
# controls module does.
#
# The words are worked out by sherpa-onnx on the headset itself (its
# library is built into the APK), with a streaming model folder in the
# Slopitect folder (vtt_sherpa_model). It works on your words while you
# talk, so they are ready about as soon as you let go, and nothing you say
# leaves the headset. (Until 2026-12-30 it could also use whisper.cpp or a
# web service; sherpa is faster and as accurate, so those went, as the old
# speech-out engines did from tts.gd. Their settings are dropped when the
# file is read.)
# Where the words go (send_to_agent) and min_hold are comfort settings: they
# change in the headset's Settings window too. The model changes only from
# the PC (vtt_config).

const SETTINGS_PATH := "user://vtt.json"
const MIC_PERMISSION := "android.permission.RECORD_AUDIO"
const MIC_BUS := "SlopitectMic"
const MAX_SECONDS := 30.0
const SHERPA_PACKAGE := "com.k2fsa.sherpa.onnx."  # the sherpa-onnx library's Java classes, built into the APK
const SHERPA_THREADS := 2  # of the Quest 1's four fast cores; the game keeps the rest
const SHERPA_TAIL_SECONDS := 0.5  # quiet added after the last word, so it is worked out too
const CHAT_INPUT := ["chat", "line"]  # the chat window's input box, where your words go

const DEFAULTS := {
	"vtt_sherpa_model": "models/sherpa-onnx-streaming-zipformer-en-20M-2023-02-17",  # a streaming model's folder, in the Slopitect folder
	"send_to_agent": false,  # false: words go in the chat's input box for you to check and Send
	"min_hold": 0.6,  # seconds: a shorter press is taken as an accident and not turned into text
}
const COMFORT := ["send_to_agent", "min_hold"]  # settings vtt_set may change in the headset
const RETIRED := ["vtt_engine", "vtt_local_model", "vtt_url", "vtt_key", "vtt_model", "vtt_language"]  # the whisper and web engines' settings, dropped when the file is read

var settings := DEFAULTS.duplicate()

var _recording := false
var _started_at := 0.0
var _capture: AudioEffectCapture  # the microphone's sound as frames, handed to sherpa each frame
var _made_bus := false  # the microphone bus is this module's (and goes when it's unloaded)
var _sherpa  # sherpa-onnx's OnlineRecognizer (a Java object), made on first use
var _sherpa_model := ""  # the model folder _sherpa has loaded
var _sherpa_thread: Thread  # hears one recording, from the press to the words
var _sherpa_wake := Semaphore.new()  # posted when there is sound for it, or the press ended
var _sherpa_lock := Mutex.new()  # guards the three below
var _sherpa_sound := PackedFloat32Array()  # heard since the thread last took it
var _sherpa_ending := false  # the button was let go
var _sherpa_dropped := false  # and the press was too short: the words aren't wanted
var _sherpa_in_build := -1  # whether the APK has sherpa-onnx: -1 not checked yet, 0 no, 1 yes
var _lone_i := RegEx.create_from_string("\\bi\\b")  # "i", "i'm": back to capitals after lower-casing
var _mic_player: AudioStreamPlayer
var _busy := false  # a recording is being turned into text
var _last := ""  # what happened last, for vtt_status
var _lib: SlopitectModule
var _filling := false  # changing the hand menu's line ourselves
var _status_shown := []  # [text, colour] last put on the hand menu
var _status_retry_at := 0.0  # when to try again while there's no hand menu


func setup() -> String:
	set_process(false)  # on while you talk and while the hand menu's line catches up
	_load_settings()

	# A muted bus with a capture on it: the microphone plays into it, so it
	# can be heard by sherpa without you hearing yourself. (A bus left by an
	# older vtt.gd, with a recorder before the capture, is used as it is.)
	var bus := AudioServer.get_bus_index(MIC_BUS)
	if bus == -1:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, MIC_BUS)
		var capture := AudioEffectCapture.new()
		capture.buffer_length = 2.0  # emptied every frame while listening
		AudioServer.add_bus_effect(bus, capture)
		AudioServer.set_bus_mute(bus, true)
		_made_bus = true
	for i in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, i) is AudioEffectCapture:
			_capture = AudioServer.get_bus_effect(bus, i)
	if _capture == null:
		return "the microphone bus %s has no capture effect" % MIC_BUS
	_mic_player = AudioStreamPlayer.new()
	_mic_player.bus = MIC_BUS
	add_child(_mic_player)

	register("vtt_status", _status, "whether hold-to-talk works, the model, and what it heard or what went wrong last")
	register("vtt_set", _set_command, "a comfort setting, so it changes in the headset too: send_to_agent (true: your words go straight to the agent)")
	register("vtt_config", _config, "from the PC only: show or change any of: %s" % ", ".join(DEFAULTS.keys()))
	var problem := _vtt_problem()
	print("Slopitect vtt: hold-to-talk %s" % ["on" if problem.is_empty() else "off: " + problem])
	return ""


# The hand menu (pause.gd's) may be built after this, or again: its status
# line is filled then.
func lib_ready(lib) -> void:
	_lib = lib
	if lib:
		lib.follow(self, "vrui", "panel_changed", _on_panel)


func _on_panel(id_panel: String) -> void:
	if id_panel == "hand_menu" and not _filling:
		_status_shown = []
		_status_retry_at = 0.0
		set_process(true)


func _exit_tree() -> void:
	if _recording:
		_mic_player.stop()
	if _sherpa_thread and _sherpa_thread.is_started():
		_sherpa_end(true)
		_sherpa_thread.wait_to_finish()
	if _sherpa:
		_sherpa.release()
	var bus := AudioServer.get_bus_index(MIC_BUS)
	if _made_bus and bus > 0:
		AudioServer.remove_bus(bus)


func settings_info() -> Dictionary:
	return {"title": "Speech to text", "order": 41, "section": "Speech", "settings": [
		{"id": "send_to_agent", "type": "toggle", "label": "Send my words straight to the agent", "value": settings["send_to_agent"],
			"set": {"cmd": "vtt_set", "send_to_agent": "{value}"}},
		{"id": "min_hold", "type": "slider", "label": "Ignore presses shorter than (s)", "value": settings["min_hold"], "min": 0.2, "max": 3.0, "step": 0.1,
			"set": {"cmd": "vtt_set", "min_hold": "{value}"}},
	]}


# The hand menu's line for hold-to-talk (pause.gd puts it under the buttons).
func hand_status() -> Dictionary:
	var status := _status_now()
	return {"id": "vtt", "text": status[0], "color": status[1]}


# What hold-to-talk is doing, as [text, colour name from the window theme].
func _status_now() -> Array:
	if _recording:
		return ["REC  Listening... let go when you're done", "notice"]
	if _busy:
		return ["Turning your words into text...", "accent"]
	if _last.is_empty():
		return ["Hold the left trigger to talk", "muted"]
	return [_last.left(70) + ("..." if _last.length() > 70 else ""), "muted"]


# Changes the hand menu's line only when the status changed (each change
# redraws the menu).
func _show_status() -> void:
	var status := _status_now()
	var now := Time.get_ticks_msec() / 1000.0
	if status == _status_shown or now < _status_retry_at:
		return
	_filling = true
	var reply: Dictionary = ctx["server"].run({"cmd": "ui_element_update", "id_panel": "hand_menu", "id_element": "st_vtt", "text": status[0], "color": status[1]})
	_filling = false
	if reply.get("ok", false):
		_status_shown = status
		_status_retry_at = 0.0
	else:
		_status_retry_at = now + 1.0  # no hand menu (yet): pause.gd builds it, with this line


# Something changed what the hand menu's line says: _process follows it
# until the menu shows it, then turns itself off again.
func _follow_status() -> void:
	set_process(true)


# On while you talk, while words are being turned into text, and until the
# hand menu shows the latest line; off the rest of the time.
func _process(_delta: float) -> void:
	_show_status()
	if not _recording:
		if not _busy and (_status_shown == _status_now() or _status_retry_at > 0.0):
			set_process(false)  # a hand menu that comes later is filled then (lib_ready)
		return
	if Time.get_ticks_msec() / 1000.0 - _started_at >= MAX_SECONDS:
		_note("stopped listening after %d seconds" % MAX_SECONDS)
		_stop_listening()
		return
	if _capture.get_frames_available() > 0:
		_sherpa_hear(_capture.get_buffer(_capture.get_frames_available()))


# Why hold-to-talk can't work now, or "" when it can.
func _vtt_problem() -> String:
	if not _sherpa_built_in():
		return "this build has no sherpa-onnx (its library isn't in the APK, or this isn't the headset)"
	return _sherpa_files(_model_path()).get("error", "")


func _model_path() -> String:
	return _home_path(settings["vtt_sherpa_model"])


# A path inside the Slopitect folder.
# lib.home(); before lib is there, the APK's files module knows it too.
func _home_path(path: String) -> String:
	var home: String = _lib.home() if _lib else String(ctx["modules"].module("files").get("_home"))
	return home.path_join(path)


# The controls module's "talk" action: held, it records.
func on_action(action: String, down: bool) -> bool:
	if action != "talk":
		return false
	if down:
		_start_listening()
	else:
		_stop_listening()
	return true


func _start_listening() -> void:
	if _recording or _busy:
		return
	var problem := _vtt_problem()
	if not problem.is_empty():
		_note("hold-to-talk is off: " + problem)
		return
	if OS.get_name() == "Android" and not MIC_PERMISSION in OS.get_granted_permissions():
		OS.request_permission(MIC_PERMISSION)
		_note("Slopitect needs the microphone: Android is asking in the headset; choose Allow, then hold the trigger again")
		return
	if not ProjectSettings.get_setting("audio/driver/enable_input", false):
		_note("this build has the microphone switched off (audio/driver/enable_input)")
		return
	_mic_player.stream = AudioStreamMicrophone.new()
	_capture.clear_buffer()
	_sherpa_start()
	_mic_player.play()
	_recording = true
	_follow_status()
	_started_at = Time.get_ticks_msec() / 1000.0
	print("Slopitect vtt: listening")


func _stop_listening() -> void:
	if not _recording:
		return
	_recording = false
	_mic_player.stop()
	var seconds := Time.get_ticks_msec() / 1000.0 - _started_at
	if _capture.get_frames_available() > 0:
		_sherpa_hear(_capture.get_buffer(_capture.get_frames_available()))
	_busy = true  # until its thread has stopped
	_follow_status()
	if seconds < float(settings["min_hold"]):
		# Nothing is turned into text: the press was too short to be talking.
		_sherpa_end(true)
		_note("ignored a %.1f s press (shorter than min_hold, %.1f s); hold the trigger while you talk" % [seconds, float(settings["min_hold"])])
		return
	_sherpa_end(false)


# --- sherpa-onnx ------------------------------------------------------------------
# One thread per recording: it loads the model if it isn't loaded yet, then
# works on the sound as it comes in while the button is held, so when it's
# let go only the last moment is left. The model stays loaded. Everything
# about the attempt is logged in one line when it's done.

func _sherpa_built_in() -> bool:
	if _sherpa_in_build == -1:
		_sherpa_in_build = 0
		if OS.get_name() == "Android" and Engine.has_singleton("JavaClassWrapper"):
			var found = Engine.get_singleton("JavaClassWrapper").wrap(SHERPA_PACKAGE + "OnlineRecognizer")
			_sherpa_in_build = 1 if found != null else 0
	return _sherpa_in_build == 1


# The model's files in its folder: tokens.txt, and a transducer's encoder,
# decoder and joiner (*.onnx). Where a part comes both ways, the int8
# encoder and joiner and the full decoder are used, as in sherpa-onnx's own
# Android app. {"error": why} when the folder doesn't have them.
func _sherpa_files(folder: String) -> Dictionary:
	if not DirAccess.dir_exists_absolute(folder):
		return {"error": "no model folder at %s: put a sherpa-onnx streaming model there (like sherpa-onnx-streaming-zipformer-en-20M-2023-02-17), or set vtt_sherpa_model" % folder}
	var names := DirAccess.get_files_at(folder)
	if not "tokens.txt" in names:
		return {"error": "the model folder %s has no tokens.txt" % folder}
	var found := {"tokens": folder.path_join("tokens.txt")}
	for part in ["encoder", "decoder", "joiner"]:
		var full := []
		var int8 := []
		for name in names:
			if name.begins_with(part) and name.ends_with(".onnx"):
				(int8 if name.ends_with(".int8.onnx") else full).append(name)
		full.sort()
		int8.sort()
		var choice: Array = full if part == "decoder" else int8
		if choice.is_empty():
			choice = int8 if part == "decoder" else full
		if choice.is_empty():
			return {"error": "the model folder %s has no %s*.onnx (only streaming transducer models, with an encoder, decoder and joiner, work for now)" % [folder, part]}
		found[part] = folder.path_join(choice[0])
	return found


# The press began: a thread starts hearing it.
func _sherpa_start() -> void:
	_sherpa_lock.lock()
	_sherpa_sound = PackedFloat32Array()
	_sherpa_ending = false
	_sherpa_dropped = false
	_sherpa_lock.unlock()
	_sherpa_thread = Thread.new()
	_sherpa_thread.start(_sherpa_work.bind(_model_path(), int(AudioServer.get_mix_rate())))


# Hands the microphone's new sound to the thread, as one channel.
func _sherpa_hear(frames: PackedVector2Array) -> void:
	var sound := PackedFloat32Array()
	sound.resize(frames.size())
	for i in frames.size():
		sound[i] = (frames[i].x + frames[i].y) * 0.5
	_sherpa_lock.lock()
	_sherpa_sound.append_array(sound)
	_sherpa_lock.unlock()
	_sherpa_wake.post()


# The press ended; dropped: its words aren't wanted.
func _sherpa_end(dropped: bool) -> void:
	_sherpa_lock.lock()
	_sherpa_ending = true
	_sherpa_dropped = dropped
	_sherpa_lock.unlock()
	_sherpa_wake.post()


# Runs on the thread: touches only _sherpa, _sherpa_model and the guarded
# values, and calls only what reaches no Java class by name.
func _sherpa_work(folder: String, rate: int) -> void:
	var report := {"engine": "sherpa", "model": folder, "mix_rate": rate, "threads": SHERPA_THREADS}
	if folder != _sherpa_model:
		var started := Time.get_ticks_msec()
		var problem := _sherpa_load(folder, report)
		report["load_ms"] = Time.get_ticks_msec() - started
		if not problem.is_empty():
			report["error"] = problem
			_sherpa_wait_end()
			call_deferred("_sherpa_done", report, null)
			return
	var stream = _sherpa.createStream("")
	var heard := 0
	var peak := 0.0
	var decode_ms := 0
	var ended_at := 0
	var dropped := false
	while true:
		_sherpa_wake.wait()
		_sherpa_lock.lock()
		var sound := _sherpa_sound
		_sherpa_sound = PackedFloat32Array()
		var ending := _sherpa_ending
		dropped = _sherpa_dropped
		_sherpa_lock.unlock()
		if dropped:
			break
		if ending and ended_at == 0:
			ended_at = Time.get_ticks_msec()
		if not sound.is_empty():
			for sample in sound:
				peak = maxf(peak, absf(sample))
			heard += sound.size()
			stream.acceptWaveform(sound, rate)
		if ending:
			var tail := PackedFloat32Array()
			tail.resize(int(SHERPA_TAIL_SECONDS * rate))
			# At the same rate as the rest: a stream that is given another
			# rate stops the whole app (sherpa-onnx calls exit()).
			stream.acceptWaveform(tail, rate)
			stream.inputFinished()
		var started := Time.get_ticks_msec()
		while _sherpa.isReady(stream):
			_sherpa.decode(stream)
		decode_ms += Time.get_ticks_msec() - started
		if ending:
			break
	report["heard_s"] = snappedf(heard / float(maxi(rate, 1)), 0.01)
	report["peak"] = snappedf(peak, 0.001)  # how loud it got (0 to 1): near 0 means the microphone gave silence
	report["decode_ms"] = decode_ms
	if heard > 0:
		report["x_realtime"] = snappedf(decode_ms / (heard * 1000.0 / rate), 0.01)  # under 1 keeps up with you
	if ended_at > 0:
		report["after_letting_go_ms"] = Time.get_ticks_msec() - ended_at  # how long the words took once you let go
	report["dropped"] = dropped
	# The words are read on the main thread: sherpa-onnx makes its result
	# object with JNI's FindClass, which on a thread Java didn't start
	# can't see the app's classes, and the app crashes.
	call_deferred("_sherpa_done", report, stream)


# Runs on the thread: makes the recognizer for the model in folder; "" when
# it worked, or why not.
func _sherpa_load(folder: String, report: Dictionary) -> String:
	var files := _sherpa_files(folder)
	if files.has("error"):
		return files["error"]
	report["files"] = files.values().map(func(path: String) -> String: return path.get_file())
	var wrapper = Engine.get_singleton("JavaClassWrapper")
	var config = wrapper.wrap(SHERPA_PACKAGE + "OnlineRecognizerConfig").OnlineRecognizerConfig()
	if config == null:
		return "couldn't make an OnlineRecognizerConfig (%s)" % _java_error(wrapper)
	var model = config.getModelConfig()
	var transducer = model.getTransducer()
	transducer.setEncoder(files["encoder"])
	transducer.setDecoder(files["decoder"])
	transducer.setJoiner(files["joiner"])
	model.setTokens(files["tokens"])
	model.setNumThreads(SHERPA_THREADS)
	# The press marks where talking ends, not a pause.
	config.setEnableEndpoint(false)
	if _sherpa:
		_sherpa.release()
		_sherpa = null
		_sherpa_model = ""
	_sherpa = wrapper.wrap(SHERPA_PACKAGE + "OnlineRecognizer").OnlineRecognizer(null, config)
	if _sherpa == null:
		return "couldn't load the model (%s)" % _java_error(wrapper)
	_sherpa_model = folder
	return ""


# Runs on the thread: when the model didn't load, waits out the press.
func _sherpa_wait_end() -> void:
	while true:
		_sherpa_wake.wait()
		_sherpa_lock.lock()
		var ending := _sherpa_ending
		_sherpa_sound = PackedFloat32Array()
		_sherpa_lock.unlock()
		if ending:
			return


func _java_error(wrapper) -> String:
	var e = wrapper.get_exception()
	return "no Java exception" if e == null else String(e.toString())


func _sherpa_done(report: Dictionary, stream) -> void:
	_sherpa_thread.wait_to_finish()
	_sherpa_thread = null
	_busy = false
	var words := ""
	if stream != null:
		if not report["dropped"]:
			words = String(_sherpa.getResult(stream).getText())
		stream.release()
	print("Slopitect vtt: on-headset speech-to-text: ", JSON.stringify(report))
	if report.has("error"):
		_note("on-headset speech-to-text (sherpa) failed: " + String(report["error"]))
		return
	if report["dropped"]:
		return
	words = words.strip_edges()
	if words.is_empty():
		_note("on-headset speech-to-text heard nothing")
		return
	# Its English models write in capitals.
	if words == words.to_upper():
		words = _lone_i.sub(words.to_lower(), "I", true)
		words = words.left(1).to_upper() + words.substr(1)
	_note("heard: " + words)
	_deliver(words)


# Puts the words in the chat window's input box (showing the window if it's
# hidden), for you to check and Send, or sends them to the agent when
# send_to_agent is on.
func _deliver(words: String) -> void:
	var server: Node = ctx["server"]
	if settings["send_to_agent"]:
		var reply: Dictionary = server.run({"cmd": "agent_ask", "prompt": words})
		if not reply.get("ok", false):
			_note("couldn't send it to the agent: " + String(reply.get("error", "?")))
		return
	# The terminal's Chat mode is the one chat window while it's loaded.
	var terminal: SlopitectModule = ctx["modules"].module("terminal")
	if terminal != null and terminal.has_method("hear"):
		terminal.call("hear", words + " ")
		return
	var typed: Dictionary = server.run({"cmd": "ui_type", "text": words + " ", "id_panel": CHAT_INPUT[0], "id_element": CHAT_INPUT[1]})
	if not typed.get("ok", false):
		_note("heard \"%s\" but couldn't put it in the chat window: %s" % [words, String(typed.get("error", "?"))])
		return
	# Shown only when hidden: showing it again would move it in front of you.
	var shown: Dictionary = server.run({"cmd": "ui_list"})
	for panel in shown.get("panels", []):
		if panel["id_panel"] == CHAT_INPUT[0] and not panel["visible"]:
			server.run({"cmd": "ui_show", "id_panel": CHAT_INPUT[0], "visible": true})


func _note(text: String) -> void:
	_last = text
	_follow_status()
	print("Slopitect vtt: ", text)


# --- Status and settings ------------------------------------------------------------

func _status(_request: Dictionary) -> Dictionary:
	var problem := _vtt_problem()
	return {
		"ok": true,
		"hold_to_talk": "on (hold the left trigger)" if problem.is_empty() else "off: " + problem,
		"vtt_engine": "sherpa",  # the only one now (kept for anything that read it)
		"send_to_agent": settings["send_to_agent"],
		"microphone_in_build": ProjectSettings.get_setting("audio/driver/enable_input", false),
		"microphone_permission": OS.get_name() != "Android" or MIC_PERMISSION in OS.get_granted_permissions(),
		"sherpa_in_build": _sherpa_built_in(),
		"sherpa_model": _model_path(),
		"sherpa_model_problem": _sherpa_files(_model_path()).get("error", ""),
		"sherpa_model_loaded": not _sherpa_model.is_empty(),
		"listening": _recording,
		"transcribing": _busy,
		"last": _last,
	}


func _set_command(request: Dictionary) -> Dictionary:
	for key in request:
		if key in ["cmd", "id"]:
			continue
		if not key in COMFORT:
			return {"ok": false, "error": "vtt_set changes only %s; \"%s\" changes from the PC with vtt_config" % [", ".join(COMFORT), key]}
	return _change(request)


func _config(request: Dictionary) -> Dictionary:
	return _change(request)


func _change(request: Dictionary) -> Dictionary:
	var changes := {}
	for key in request:
		if key in ["cmd", "id"]:
			continue
		if not DEFAULTS.has(key):
			return {"ok": false, "error": "unknown setting \"%s\" (one of: %s)" % [key, ", ".join(DEFAULTS.keys())]}
		var problem := _check_setting(key, request[key])
		if not problem.is_empty():
			return {"ok": false, "error": problem}
		changes[key] = request[key]
	for key in changes:
		settings[key] = changes[key]
	if not changes.is_empty():
		_save_settings()
		if _lib:
			_lib.touch(self)  # the Settings window shows the new values
	return {"ok": true, "settings": settings}


func _check_setting(key: String, value) -> String:
	match key:
		"send_to_agent":
			if typeof(value) != TYPE_BOOL:
				return "\"send_to_agent\" must be true or false"
		"min_hold":
			if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value < 0.2 or value > 3.0:
				return "\"min_hold\" must be 0.2 to 3 seconds"
		"vtt_sherpa_model":
			if typeof(value) != TYPE_STRING or value.is_empty() or value.begins_with("/") or ".." in value or "\\" in value or "://" in value:
				return "\"vtt_sherpa_model\" must be a model's folder inside the Slopitect folder, like \"models/sherpa-onnx-streaming-zipformer-en-20M-2023-02-17\""
	return ""


# Its own file; the retired engines' settings are dropped (and the file
# saved without them). A broken file is kept aside and the defaults used.
func _load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(SETTINGS_PATH)) != OK or typeof(json.data) != TYPE_DICTIONARY:
		_set_aside("not a JSON object")
		return
	for key in json.data:
		if key in RETIRED:
			continue
		if not DEFAULTS.has(key):
			_set_aside("unknown setting \"%s\"" % key)
			return
		var problem := _check_setting(key, json.data[key])
		if not problem.is_empty():
			_set_aside(problem)
			return
		settings[key] = json.data[key]
	if RETIRED.any(func(key): return json.data.has(key)):
		_save_settings()


func _set_aside(problem: String) -> void:
	settings = DEFAULTS.duplicate()
	DirAccess.rename_absolute(SETTINGS_PATH, SETTINGS_PATH + ".bad")
	push_error("Slopitect vtt: %s is broken (%s); kept it as %s and used the defaults" % [SETTINGS_PATH, problem, SETTINGS_PATH + ".bad"])


func _save_settings() -> void:
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Slopitect vtt: could not save %s (%s)" % [SETTINGS_PATH, error_string(FileAccess.get_open_error())])
		return
	file.store_string(JSON.stringify(settings, "  "))
	file.close()
