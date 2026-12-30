extends SlopitectModule

# Slopitect live module "vrui": every window in the app, as data. (It was
# ui.gd; the ui_* commands, user://ui.json and ui_config keep their names,
# so saved panels and other modules carry on. Modules find it with
# module("vrui").)
# A panel is a list of elements (text, buttons, input boxes, plain boxes)
# with a place: in front of you when it opens, on the left wrist, or fixed in
# the world. Home (the launcher) and the agent's chat window are
# all panels, and you or the agent can change, add, move and remove any of
# them while the app runs, with the ui_* commands. Everything is saved on the
# headset and loaded at the next start.
#
# In the headset: point with the right controller and pull the trigger to
# press a button or pick an input box; hold the right grip while pointing at
# a panel to move it (it then stays where you let go). A panel can have an
# action that shows and hides it ("toggle"). The buttons come from the
# controls module: "point" presses and picks, "grab_right" moves a panel,
# and any other action can be a panel's toggle (controls_status lists them).
#
# A button's action is any command. In an action, "in_front" as a position
# means 1 m in front of you when pressed, and "{input:ID}" is replaced by
# what's typed in that panel's input box ID.
# A text element can show a live value: its "source" is a read-only command
# (list, modules, or one ending in _status or _list), run twice a second
# while the panel is shown.
#
# The look comes from one theme (theme(), changed from the PC with
# ui_config): a colour can be a theme name ("accent", "danger", ...) as well
# as #rrggbb, and an element with no colour takes its type's theme colour.
# A panel with "chrome" gets a title bar: pull the trigger on it and move
# the controller to carry the panel, and its x closes it. "pages" puts tabs
# under the title; an element with a "page" shows only on that tab.
# Home is the launcher: any module with menu_info() gets a tile on it,
# in its section (see _scan_apps), so a module needs no button of its own.
# Pointing gives feedback: the button lights up, a dot shows where you
# point, and the controller ticks (controls.pulse) on hover and press.
#
# Panels are drawn the way the vrui draft drew its windows (rounded, with
# real 2D panels and text, see Drawing), redrawn only when they change. A
# panel can be held by a hand ("hand" place). A window opens in front of
# you each time (a hand panel on its hand), also after a restart, unless its
# title bar's Pin is on ("keep_place"): then it stays where you put it.
# A hand panel carried back near its hand shows a faint outline there and
# snaps on when let go. Its elements can flow in
# rows, columns and grids (layout column or row) instead of each having an
# "at", so a menu is a list of what's in it. A button with "open" opens
# another panel in its place, with a back arrow: menus inside menus.
# A text element with "scroll" keeps its newest lines in view (a terminal);
# ui_scroll moves it back and forth; with "select" too, pulling the trigger
# on it and moving along picks whole rows to copy. A button with an "image" (a picture
# file in the Slopitect folder) shows it over its label: a tile in a
# browser. Docs: docs/VR-UI.md.
#
# How it feels (see Feel): a button lifts and glows as you point at it,
# pushes in while the trigger is down and runs when you let go on it (slide
# off to cancel); windows grow in and fade out; the laser lights up on
# anything you can press; every touch has a tick on the controller and a
# small sound made here and played through audio.gd's Menus volume (silent
# without audio.gd). A button with a "preview" ({module, id}) shows a small
# 3D picture of what it stands for, drawn once from the node that module's
# preview(id) gives; pointing at it lifts that thing out of the tile as a
# real little model, spinning. Home ("home") is the one launcher: a sidebar
# of sections (each module's menu_info() "group") and the tiles in it.

const SAVE_PATH := "user://ui.json"
const CONFIG_PATH := "user://ui_config.json"  # the theme, from the PC only
const HOME := "home"  # the launcher panel
const OLD_BAR := "bar"  # the Menu bar Home took over from
const UI_LAYER := 1 << 19  # physics layer 20, used only by panels
const LASER_LENGTH := 3.0
const POLL_SECONDS := 0.5
const NOTICE_SECONDS := 5.0
const MAX_PANELS := 30
const MAX_ELEMENTS := 150
const MAX_TEXT := 4000
const MAX_INPUT := 500
const MAX_PAGES := 8
const PLACES := ["front", "wrist", "world", "follow", "hand"]
const LAYOUTS := ["free", "grid", "column", "row"]
const GROUPS := ["World", "Create", "Play", "Agent", "Me", "Other"]  # Home's sections, in order (menu_info "group")
const GROUP_OTHER := "Other"
const SIDEBAR_WIDTH := 0.15  # a sidebar's tabs (pages down the left side)
const HOME_COLUMNS := 4
const HOME_CELL := Vector2(0.15, 0.085)
const SEARCH := "search"  # a launcher's search box: an input element drawn above its tiles
const RECENT_MAX := 4  # tiles in Home's Recent row
const MAX_ORDER := 200  # tile ids a launcher keeps the order of (tiles dragged onto each other)
const LOOK := "window_look"  # the Size and Opacity window for one window (made when asked, never saved)
const ZOOM_RANGE := [50, 200]  # a window's own size, percent (its "zoom", on top of its module's "scale")
const OPACITY_RANGE := [20, 100]  # how solid its background is, percent
# Feel: how far and how fast things move, in pixels of a panel's picture and seconds.
const LIFT_SECONDS := 0.08  # a button lifting to the pointer, or settling back
const PUSH_SECONDS := 0.05  # pushing in and coming back out
const LIFT_PX := 3.0  # how much bigger a lifted button draws
const PUSH_PX := 2.0  # how much smaller a pushed one draws
const SHADOW_PX := 7.0  # the shadow under a lifted button
const OPEN_SECONDS := 0.14  # a window growing in
const CLOSE_SECONDS := 0.1  # and fading out
const OPEN_FROM := 0.86  # the size a window grows from
const HOVER_SOUND_GAP := 0.05  # seconds between hover ticks, so sweeping across a grid isn't a buzz
const SOUND_RATE := 22050
# Previews: a button's 3D picture, and the model that lifts out on hover.
const PREVIEW_PX := 160
const PREVIEW_KEEP := 8  # preview models kept ready for the next hover; more and the oldest go
const POP_OUT := 0.035  # metres the model floats in front of its tile
const POP_SECONDS := 0.16
const POP_SPIN := 1.6  # radians a second
const POP_BOB := 0.004  # metres up and down
const POP_FILL := 0.42  # of the tile's smaller side: the model's radius
const ELEMENT_TYPES := ["text", "button", "input", "box", "toggle", "slider", "row", "column", "grid"]
const CONTAINERS := ["row", "column", "grid"]
const MAX_DEPTH := 6  # rows in columns in grids...
const ALIGNS := {"left": HORIZONTAL_ALIGNMENT_LEFT, "center": HORIZONTAL_ALIGNMENT_CENTER, "right": HORIZONTAL_ALIGNMENT_RIGHT}
const SOURCE_COMMANDS := ["list", "modules"]  # plus any ending in _status or _list
# Colours, sizes and text sizes every panel draws with unless it says
# otherwise. Text sizes are for about 0.6 m away; 24 is the smallest that
# reads comfortably on the Quest 1.
# The colours are the vrui draft's.
const DEFAULT_THEME := {
	"panel": "#0b0d11", "border": "#3a4560", "title_bar": "#151a26", "title": "#9fb4ff",
	"text": "#e8ecf4", "muted": "#8a93a6", "button": "#1f2129", "hover": "#3a4560",
	"press": "#4a6cff", "accent": "#4a6cff", "danger": "#a8322a", "ok": "#2f8f4e",
	"input": "#b3e6ff", "input_bg": "#07080b", "screen": "#08100a", "notice": "#ff7466",
	"laser": "#66b3ff", "cursor": "#ffffff",
	"font_title": 40, "font_body": 36, "font_small": 28,
}
const THEME_FONTS := ["font_title", "font_body", "font_small"]
# The text sizes ui_text_size picks from; "medium" is the default theme's.
const TEXT_SIZES := {
	"small": {"font_title": 34, "font_body": 30, "font_small": 24},
	"medium": {"font_title": 40, "font_body": 36, "font_small": 28},
	"large": {"font_title": 48, "font_body": 44, "font_small": 34},
}
const TYPE_COLORS := {"text": "text", "button": "button", "input": "input", "box": "screen", "toggle": "button", "slider": "accent"}
# The colours ui.gd used to write into every element, before the theme; an
# element saved with one of these follows the theme instead.
const OLD_DEFAULT_COLORS := {"text": "#ffffff", "button": "#1f2129", "input": "#b3e6ff", "box": "#08100a"}
const OLD_PANEL_COLOR := "#0b0d11"
const TITLE_BAR := 0.05  # metres
const TAB_BAR := 0.045
const GAP := 0.01  # between rows and elements
const PADDING := 0.016  # inside a window's edge
const BORDER := 0.0025
const PANEL_RADIUS := 0.022  # the rounded corners
const BUTTON_RADIUS := 0.014
const BUTTON_PADDING := 0.006
const SMALLEST_LABEL := 16  # the text size a button's label shrinks to before it's cut short
const PANEL_ALPHA := 0.94
const PX_PER_M := 1250.0  # a panel's picture: about what the Quest 1 shows at 0.6 m
const APP_COLUMNS := 5
const HAND_POSITION := [0.0, 0.12, -0.02]  # a hand panel's default place on the controller
const HAND_ROTATION := [-35.0, 0.0, 0.0]
const HAND_SCALE := 0.5
const HOME_PLACES := ["front", "world", "follow", "hand"]
const DOCK_DISTANCE := 0.12  # metres from its spot on the hand that a carried hand panel snaps back
const DOCK_ALPHA := 0.25  # the outline of where it will snap
const PRESS_SECONDS := 0.12
const STICK_LINES := 16.0  # lines a second a scrolling text moves with the thumbstick pushed all the way
const STICK_DEAD := 0.2  # thumbstick travel ignored around the middle
const FOLLOW_ANGLE := 35.0  # degrees you turn away before a follow panel catches up
const FOLLOW_DISTANCE := 0.5  # or metres you walk
const FOLLOW_SPEED := 4.0
const APPS_SECONDS := 0.5
const APP_CELL := Vector2(0.15, 0.07)
const TEXT_PIXEL := 0.0006
const IMAGE_TYPES := ["png", "jpg", "jpeg", "webp"]
const IMAGE_PX := 160  # a button's picture is shrunk to this many pixels across, at most
const MAX_IMAGES := 120  # pictures kept loaded; more and the oldest go

# For other modules (connect with lib.follow, never by checking a panel's
# state every frame): a window opened or closed, its tab changed, or it
# was added, changed or removed with the ui_* commands.
signal panel_shown(id_panel: String, on: bool)
signal page_changed(id_panel: String, page: String)
signal panel_changed(id_panel: String)
signal focus_changed  # the focused window or input box (focus(), focused_window()) may have changed
signal pressed(id_panel: String, id_element: String)  # a button, toggle or slider ran its action
signal apps_changed  # Home's tiles changed (a module came, went or changed its menu_info); ui_apps lists them
var _reported := {}  # id_panel -> visible, as panel_shown last told it
var _lib: SlopitectModule
var _apps_due := false  # the Menu's tiles are looked at again at the end of this frame


# The Menu's tiles (every module's menu_info(), lit while their window is
# open) are looked at again when a module comes, goes or calls lib.touch(),
# and when a window opens, closes or changes.
func lib_ready(lib) -> void:
	_lib = lib
	if lib == null:
		return
	for sig in ["module_loaded", "module_unloaded", "info_changed"]:
		lib.follow(self, "lib", sig, _apps_soon)
	for sig in ["panel_shown", "panel_changed"]:
		if not is_connected(sig, _apps_soon):
			connect(sig, _apps_soon)
	_apps_soon()


func _apps_soon(_a = null, _b = null) -> void:
	if _apps_due:
		return
	_apps_due = true
	_apps_now.call_deferred()


func _apps_now() -> void:
	_apps_due = false
	if is_inside_tree():
		_scan_apps()

var panels: Array = []  # [panel dictionaries], see _check_panel
# While a question from the confirm module is up, the pointer only works on
# it, so no panel can sit in front of it or be pressed instead.
var pointer_blocked := false

var theme_values := {}  # DEFAULT_THEME with the PC's changes (ui_config); read it with theme()

var _server: Node
var _camera: XRCamera3D
var _left: XRController3D
var _right: XRController3D
var _holders := {}  # id_panel -> Node3D
var _save_queued := false  # ui.json is written at the end of the frame (_save)
var _save_cache := {}  # id_panel -> [hash, its JSON text], so unchanged windows aren't encoded again
var _save_task := -1  # the worker writing ui.json, or -1
var _inputs := {}  # "panel/element" -> typed text (not saved)
var _live_text := {}  # "panel/element" -> text set with set_text (not saved: it can be anything)
var _focus := ""  # "panel/element" of the input box that typing goes to
var _shift := false
var _ray: RayCast3D
var _laser: MeshInstance3D
var _cursor: MeshInstance3D
var _views := {}  # id_panel -> {viewport, controls: {id: Control}, pointables, notice, quad, px}
var _pointing := ""  # the panel the pointer is on
var _hovered: Control  # the element (or title bar, tab, tile) the pointer is on
var _openers := {}  # id_panel -> the panel whose "open" button opened it (for its back arrow)
var _scroll := {}  # "panel/element" -> lines scrolled back from the newest
var _stick_lines := 0.0  # lines the thumbstick has moved a scrolling text but not yet sent
var _pointed := []  # the panels pointed at most recently, newest first (see last_pointed)
var _focused := []  # focusable windows, the one you last used first (see focused_window)
var _dragging := ""  # id_panel being carried, by the grip or by its title bar
var _drag_offset: Transform3D
var _sliding := ""  # "panel/element" of the slider the trigger is holding
var _slide_value := 0.0
var _selecting := ""  # "panel/element" of the text the trigger is picking rows in
var _selection := {}  # "panel/element" -> [anchor row, other end row], rows of its wrapped text
var _clipboard := ""  # what was copied or cut last (only in the app, not Android's clipboard)
var _since_poll := 0.0
var _apps: Array = []  # launcher tiles from menu_info(), see _scan_apps
var _apps_signature := ""
var _since_apps := APPS_SECONDS
var _following := {}  # id_panel -> the Transform3D a follow panel is easing to
var _home_ghost: MeshInstance3D  # the outline of a hand panel's spot while you carry it near
var _images := {}  # path -> {"time": modified, "texture": ImageTexture or null}, see _image
var _moving := {}  # instance id -> Control: buttons lifting, settling or pushing (see Feel)
var _press := {}  # what the trigger went down on: {panel, element, kind, value}, run when it comes up on it
var _windows_moving := {}  # id_panel -> {"t": seconds, "open": bool}: windows growing in or fading out
var _sounds := {}  # name -> AudioStreamWAV, made once in setup
var _since_hover_sound := 0.0
var _previews := {}  # "module/id" -> ImageTexture, or null if it can't be drawn
var _preview_queue: Array = []  # keys waiting for their picture, drawn one at a time
var _drawing_preview := false
var _preview_models := {}  # "module/id" -> Node3D ready to lift out (not in the tree), newest last
var _pop: Node3D  # the model lifted out of the tile you point at
var _pop_key := ""
var _pop_t := 0.0  # seconds since it came out
var _pop_leaving := false
var _launching := ""  # the tile last launched (see open_app, _launch_now)
var _launch_frame := -10
var _learned := {}  # tile id -> [the windows its command opened]
var _look_target := ""  # the window the Size and Opacity window is for


func setup() -> String:
	_server = ctx["server"]
	_camera = ctx["camera"]
	_left = ctx["left"]
	_right = ctx["right"]
	_load_config()

	register("ui_list", _list, "list the panels: id, title, place, shown or not, toggle button, number of elements")
	register("ui_get", _get_panel, "a panel's full data, including what's typed in its input boxes: id_panel")
	register("ui_add", _add, "add a panel: id_panel, optional title, place (front, wrist, world, follow, hand), hand (left/right), distance, height, position, rotation, scale, size, color, visible, toggle (an action from controls_status, like left_menu), chrome (title bar with close), menu (its tile's label), pages [tab names], page (the tab shown), apps (launcher tiles), layout (free, grid with columns and cell, or column / row to flow), elements")
	register("ui_update", _update, "change any of a panel's fields (elements replaces them all): id_panel, then the fields")
	register("ui_remove", _remove, "remove a panel: id_panel")
	register("ui_show", _show, "show or hide a panel: id_panel, visible (true/false)")
	register("ui_page", _page_command, "show one of a panel's tabs: id_panel, page (its name)")
	register("ui_back", _back_command, "go back from a panel another one's \"open\" button opened: id_panel")
	register("ui_scroll", _scroll_command, "scroll a text element with scroll: id_panel, id_element, lines (more goes back, fewer forward; 0 for the newest)")
	register("ui_element_add", _element_add, "add an element to a panel: id_panel, element ({type: text|button|input|box|toggle|slider|row|column|grid, id, at [x,y] or in a flow, ...}), optional parent (a row, column or grid's id), index")
	register("ui_element_update", _element_update, "change an element's fields: id_panel, id_element, then the fields")
	register("ui_element_remove", _element_remove, "remove an element: id_panel, id_element (or ids: a list of them, the window built once)")
	register("ui_press", _press_command, "press a button or toggle, as if pointed at and clicked: id_panel, id_element")
	register("ui_slide", _slide_command, "set a slider and run its action: id_panel, id_element, value")
	register("ui_type", _type_command, "type text into the selected input box: text, optional id_panel and id_element to pick the box")
	register("ui_key", _key_command, "a key for the selected input box: key (shift, backspace, clear)")
	register("ui_reset", _reset, "put the default panels back: optional id_panel for just that one")
	register("ui_theme_status", _theme_status, "the theme every panel draws with: colours by name and text sizes")
	register("ui_config", _config, "from the PC only: theme {name: #rrggbb or a text size}, or reset true")
	register("ui_apps", _apps_command, "every module's tile on Home: id, label, section, its window and whether it's open")
	register("ui_open", _open_command, "open a module's window (or run its tile's command) by its Home tile: id (ui_apps lists them), optional here true (an open window comes to where you're looking)")
	register("ui_close", _close_command, "close a module's window by its Home tile: id")
	register("ui_toggle", _toggle_command, "open a module's window, or close it if it's open, by its Home tile: id")
	register("ui_window", _window_command, "a window's own size and how see-through its background is (comfort, so it changes in the headset): id_panel, size (%d to %d percent), opacity (%d to %d percent), reset true (both back to 100), or look true (opens its Size and Opacity window)" % [ZOOM_RANGE[0], ZOOM_RANGE[1], OPACITY_RANGE[0], OPACITY_RANGE[1]])
	register("ui_move_tile", _move_tile_command, "move a tile on Home to another tile's place in its section, as dragging one onto the other does: id, to (the other tile's id), optional id_panel (default home)")
	register("ui_text_size", _text_size_command, "make every window's text smaller or bigger (a comfort setting, so it can change in the headset): size (%s)" % ", ".join(TEXT_SIZES.keys()))

	_ray = RayCast3D.new()
	_ray.target_position = Vector3(0, 0, -LASER_LENGTH)
	_ray.collision_mask = UI_LAYER
	_ray.collide_with_areas = false
	_right.add_child(_ray)

	_laser = MeshInstance3D.new()
	var laser_mesh := BoxMesh.new()
	laser_mesh.size = Vector3(0.0015, 0.0015, 1.0)
	_laser.mesh = laser_mesh
	_laser.material_override = _flat_material(_theme_color("laser"))
	_right.add_child(_laser)

	# Where the pointer touches a panel: a small dot just in front of it.
	_cursor = MeshInstance3D.new()
	var dot := SphereMesh.new()
	dot.radius = 0.004
	dot.height = 0.008
	dot.radial_segments = 8
	dot.rings = 4
	_cursor.mesh = dot
	_cursor.material_override = _flat_material(_theme_color("cursor"))
	_cursor.visible = false
	add_child(_cursor)
	_make_sounds()

	_load()
	for panel in panels:
		# Panels that open in front of you start hidden: at start-up the
		# headset's position isn't known yet.
		if panel["place"] in ["front", "follow"]:
			panel["visible"] = false
		_build(panel["id_panel"])
		_reported[panel["id_panel"]] = panel["visible"]
	_focus_first_input()
	return ""


# Tells panel_shown when a window's visible changed since it was last told.
func _tell(id_panel: String) -> void:
	var index := _index_of(id_panel)
	var on: bool = index != -1 and panels[index]["visible"]
	if _reported.get(id_panel, false) != on:
		_reported[id_panel] = on
		var launching := _launch_now()
		if on and not launching.is_empty() and id_panel != HOME and _index_of(id_panel) != -1 and panels[_index_of(id_panel)]["place"] != "hand":
			# A window this tile's command opened (or that stood in for its own).
			var learned: Array = _learned.get(launching, [])
			if not id_panel in learned and not id_panel in app_windows(launching):
				learned.append(id_panel)
				_learned[launching] = learned
		panel_shown.emit(id_panel, on)


# The wrist panel, laser and ray hang off the controllers, not this node, so
# they are removed by hand when the module goes.
func _exit_tree() -> void:
	_save_now()  # a change made this frame isn't lost
	wait_for_save()
	for node in _holders.values() + [_ray, _laser, _home_ghost, _pop] + _preview_models.values():
		if node and is_instance_valid(node):
			node.queue_free()
	_preview_models.clear()


# Whether the Yes/No window is asking. The APK's confirm module sets
# pointer_blocked only on a module called "ui"; this one is "vrui", so it
# asks confirm itself as well.
func _asking() -> bool:
	# Asked every physics tick: lib keeps the module to hand when it's loaded.
	var confirm: SlopitectModule = _lib.module("confirm") if _lib else ctx["modules"].module("confirm")
	return confirm != null and confirm.has_method("asking") and confirm.call("asking")


func _physics_process(_delta: float) -> void:
	if not _dragging.is_empty() and _holders.has(_dragging):
		_holders[_dragging].global_transform = _right.global_transform * _drag_offset
		_show_home_ghost()
	var blocked := pointer_blocked or _asking()
	_ray.enabled = not blocked
	var hit: StaticBody3D = _ray.get_collider() as StaticBody3D if _ray.enabled and _ray.is_colliding() else null
	_pointing = String(hit.get_meta("panel", "")) if hit else ""
	if not _pointing.is_empty() and (_pointed.is_empty() or _pointed[0] != _pointing):
		_pointed.erase(_pointing)
		_pointed.push_front(_pointing)
		_pointed.resize(mini(_pointed.size(), 4))
	var control: Control = null
	if not _pointing.is_empty() and _views.has(_pointing):
		control = _control_at(_pointing, _picture_point(_pointing, _ray.get_collision_point()))
	if control != _hovered:
		_set_hover(_hovered, false)
		_hovered = control
		_set_hover(_hovered, true)
	if blocked:
		_laser.visible = false  # the question draws its own
		_cursor.visible = false
		return
	if not _sliding.is_empty():
		_slide_follow()
	if not _selecting.is_empty():
		_select_follow()
	_stick_scroll(hit)
	var length := LASER_LENGTH
	if hit:
		var point := _ray.get_collision_point()
		length = _right.global_position.distance_to(point)
		_cursor.global_position = point + _ray.get_collision_normal() * 0.002
	_cursor.visible = hit != null
	# Only show the laser while a panel is out that it can point at. On
	# something you can press it's lit and thicker, and the dot grows; while
	# the trigger holds a press the dot shrinks, like a finger pressing in.
	var lit := _hovered != null and _hovered.has_meta("hover")
	_laser.visible = hit != null or _any_open()
	var width := 1.8 if lit else 1.0
	_laser.scale = Vector3(width, width, length)
	_laser.position = Vector3(0, 0, -length / 2.0)
	(_laser.material_override as StandardMaterial3D).albedo_color = _theme_color("accent").lightened(0.2) if lit else _theme_color("laser")
	_cursor.scale = Vector3.ONE * ((0.75 if not _press.is_empty() else 1.5) if lit else 1.0)


func _process(delta: float) -> void:
	_follow(delta)
	_since_hover_sound += delta
	if not _moving.is_empty():
		_move_buttons(delta)
	if not _windows_moving.is_empty():
		_move_windows(delta)
	if _pop != null:
		_move_pop(delta)
	if _lib == null:  # with lib, the Menu's tiles are looked at again on events
		_since_apps += delta
		if _since_apps >= APPS_SECONDS:
			_since_apps = 0.0
			_scan_apps()
	_since_poll += delta
	if _since_poll < POLL_SECONDS:
		return
	_since_poll = 0.0
	for panel in panels:
		if not panel["visible"]:
			continue
		for element in _flat(panel["elements"]):
			if element["type"] == "text" and element.has("source"):
				_set_label_text(panel["id_panel"], element["id"], _read_source(element))


func _any_open() -> bool:
	for panel in panels:
		if panel["visible"] and panel["place"] != "wrist":
			return true
	return false


# A follow panel stays where it is while you look around, and catches up
# (easing, never snapping) once you've turned or walked away from it, so it's
# always near but never stuck to your face.
func _follow(delta: float) -> void:
	for panel in panels:
		if panel["place"] != "follow" or not panel["visible"] or panel["id_panel"] == _dragging:
			continue
		var id_panel: String = panel["id_panel"]
		var holder: Node3D = _holders[id_panel]
		var wanted := _front_transform(panel)
		if not _following.has(id_panel):
			var to_panel := holder.global_position - _camera.global_position
			to_panel.y = 0.0
			var ahead := wanted.origin - _camera.global_position
			ahead.y = 0.0
			var angle := rad_to_deg(to_panel.angle_to(ahead)) if to_panel.length() > 0.01 and ahead.length() > 0.01 else 0.0
			if angle < FOLLOW_ANGLE and holder.global_position.distance_to(wanted.origin) < FOLLOW_DISTANCE:
				continue
		_following[id_panel] = wanted
		var weight := clampf(delta * FOLLOW_SPEED, 0.0, 1.0)
		holder.global_transform = holder.global_transform.interpolate_with(wanted, weight)
		if holder.global_position.distance_to(wanted.origin) < 0.01:
			holder.global_transform = wanted
			_following.erase(id_panel)


# --- Controllers ---------------------------------------------------------------

# Asked first by the controls module: pointing at a panel, the trigger and
# grip are the panel's, not a tool's or a grab's.
func action_order() -> int:
	return 0


func on_action(action: String, down: bool) -> bool:
	match action:
		"point":
			if down and not _pointing.is_empty():
				_on_point_pressed()
				return true
			if not down:
				# This module took the press, so the release is its too.
				if not _sliding.is_empty():
					_end_slide()
				_selecting = ""
				_end_drag()
				_release_press()
				return true
			return false
		"grab_right":
			if down:
				return _start_drag()
			_end_drag()
			return true
	if not down:
		return false
	var toggled := false
	for panel in panels:
		if panel["toggle"] == action:
			_set_visible(panel, not panel["visible"])
			print("Slopitect ui: \"%s\" %s" % [panel["id_panel"], "shown" if panel["visible"] else "hidden"])
			toggled = true
	return toggled


func _end_drag() -> void:
	if _dragging.is_empty():
		return
	var index := _index_of(_dragging)
	_dragging = ""
	if index == -1:
		return
	# Where you let go is where it stays while it's open: it's now a panel
	# in the world (a hand panel too: you took it out of your hand). Unless
	# it's pinned, it opens in front of you next time (see _unpin_place).
	var panel: Dictionary = panels[index]
	var near_dock := _near_dock(panel)
	_hide_home_ghost()
	if near_dock:
		_go_home(panel)
		_pulse(0.5, 0.04)
		_save()
		print("Slopitect ui: \"%s\" back on the %s hand" % [panel["id_panel"], panel["hand"]])
		return
	if panel["home"].is_empty():
		panel["home"] = {"place": panel["place"], "position": panel["position"], "rotation": panel["rotation"]}
	var holder: Node3D = _holders[panel["id_panel"]]
	if holder.get_parent() != self:
		var at := holder.global_transform
		holder.get_parent().remove_child(holder)
		add_child(holder)
		holder.global_transform = at
	var p := holder.global_position
	var r := holder.global_rotation_degrees
	panel["place"] = "world"
	panel["position"] = [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]
	panel["rotation"] = [snappedf(r.x, 0.1), snappedf(r.y, 0.1), snappedf(r.z, 0.1)]
	_following.erase(panel["id_panel"])
	_save()
	print("Slopitect ui: moved \"%s\" to %s" % [panel["id_panel"], panel["position"]])


func _start_drag() -> bool:
	if _pointing.is_empty():
		return false
	var id_panel := _pointing
	var index := _index_of(id_panel)
	if index == -1 or panels[index]["place"] == "wrist":
		return true  # the wrist panel moves with your wrist; the grip is still the panel's
	_dragging = id_panel
	_drag_offset = _right.global_transform.affine_inverse() * _holders[id_panel].global_transform
	_pulse(0.3, 0.03)
	return true


# Puts a carried panel back where it opened (its "home"). A panel still on
# its hand that was carried and let go near it just settles back.
func _go_home(panel: Dictionary) -> void:
	if panel["home"].is_empty() and panel["place"] != "hand":
		return
	if not panel["home"].is_empty():
		panel["place"] = panel["home"]["place"]
		panel["position"] = panel["home"]["position"]
		panel["rotation"] = panel["home"]["rotation"]
		panel["home"] = {}
	if not _holders.has(panel["id_panel"]):
		return  # not drawn yet (loading): it's drawn at home
	var holder: Node3D = _holders[panel["id_panel"]]
	holder.get_parent().remove_child(holder)
	_place_holder(holder, panel, false, Transform3D.IDENTITY)
	if panel["place"] in ["front", "follow"]:
		holder.global_transform = _front_transform(panel)
	_following.erase(panel["id_panel"])


# An unpinned window opens in front of you: a hand panel goes back on its
# hand, anything else that was carried or put in the world opens in front
# (or follows, if that's how it opened).
func _unpin_place(panel: Dictionary) -> void:
	if panel["home"].get("place", panel["place"]) == "hand":
		_go_home(panel)
		return
	if panel["place"] != "world":
		return
	panel["place"] = "follow" if panel["home"].get("place") == "follow" else "front"
	panel["home"] = {}
	_following.erase(panel["id_panel"])
	if _holders.has(panel["id_panel"]) and panel["visible"]:
		_holders[panel["id_panel"]].global_transform = _front_transform(panel)


# Where a hand panel's spot is now, in the world.
func _dock_transform(panel: Dictionary) -> Transform3D:
	var p: Array = panel["home"]["position"] if not panel["home"].is_empty() else panel["position"]
	var r: Array = panel["home"]["rotation"] if not panel["home"].is_empty() else panel["rotation"]
	var local := Transform3D(Basis.from_euler(Vector3(deg_to_rad(r[0]), deg_to_rad(r[1]), deg_to_rad(r[2]))), Vector3(p[0], p[1], p[2]))
	return (_left if panel["hand"] == "left" else _right).global_transform * local


# Whether a carried panel is close enough to its spot on the hand to snap on.
func _near_dock(panel: Dictionary) -> bool:
	if panel["home"].get("place", panel["place"]) != "hand":
		return false
	var holder: Node3D = _holders[panel["id_panel"]]
	return holder.global_position.distance_to(_dock_transform(panel).origin) < DOCK_DISTANCE


# While a hand panel is carried near its spot, a faint outline shows where
# it will go.
func _show_home_ghost() -> void:
	var index := _index_of(_dragging)
	if index == -1 or not _near_dock(panels[index]) or not _views.has(_dragging):
		_hide_home_ghost()
		return
	var panel: Dictionary = panels[index]
	var screen: Node3D = _holders[_dragging].get_node_or_null("Screen")
	if _home_ghost == null:
		_home_ghost = MeshInstance3D.new()
		_home_ghost.name = "DockGhost"
		_home_ghost.mesh = QuadMesh.new()
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_home_ghost.material_override = material
		add_child(_home_ghost)
	if not _home_ghost.visible:
		_pulse(0.2, 0.02)
	(_home_ghost.mesh as QuadMesh).size = _views[_dragging]["quad"]
	(_home_ghost.material_override as StandardMaterial3D).albedo_color = Color(_theme_color("accent"), DOCK_ALPHA)
	_home_ghost.global_transform = _dock_transform(panel) * Transform3D(Basis(), screen.position if screen else Vector3.ZERO)
	_home_ghost.visible = true


func _hide_home_ghost() -> void:
	if _home_ghost:
		_home_ghost.visible = false


# The trigger went down on a panel. Carrying (title bar), picking an input
# box, holding a slider and picking text rows start now; a button, tile,
# tab, close, Pin or back arrow pushes in and runs when the trigger comes up
# while still on it (_release_press), so sliding off cancels a mistake.
func _on_point_pressed() -> void:
	if not _pointing.is_empty():
		_focus_window(_pointing)
	if not _hovered:
		_start_select()  # rows of a "select" text, if the pointer is on one
		return  # otherwise the panel's background: the press is the panel's, and does nothing
	var id_panel: String = _hovered.get_meta("panel")
	var index := _index_of(id_panel)
	if index == -1:
		return
	var kind: String = _hovered.get_meta("kind", "element")
	if kind == "title":
		_start_drag()
		return
	if kind == "element":
		var element := _element(id_panel, _hovered.get_meta("element"))
		if element.is_empty():
			return
		match element["type"]:
			"input":
				_pulse(0.2, 0.02)
				_sound("down")
				_set_focus(id_panel + "/" + element["id"])
				if element["id"] == SEARCH and panels[index]["apps"] and not app_open("keyboard") and _apps.any(func(a): return a["id"] == "keyboard"):
					open_app("keyboard")  # something to type the search with, if there's a keyboard
				return
			"slider":
				_pulse(0.2, 0.02)
				_sound("down")
				_sliding = id_panel + "/" + element["id"]
				_slide_value = float(element["value"])
				_slide_follow()
				return
			"button", "toggle":
				pass
			_:
				return
	_press = _identity(_hovered)
	_push(_hovered, true)
	_pulse(0.25, 0.02)
	_sound("down")


# What a pointable stands for, so a press still finds it if its panel was
# drawn again while the trigger was down.
func _identity(control: Control) -> Dictionary:
	return {"panel": control.get_meta("panel"), "element": control.get_meta("element"),
		"kind": control.get_meta("kind", "element"), "value": control.get_meta("value", "")}


func _find_pointable(identity: Dictionary) -> Control:
	if not _views.has(identity.get("panel", "")):
		return null
	for control in _views[identity["panel"]]["pointables"]:
		if is_instance_valid(control) and _identity(control) == identity:
			return control
	return null


# The trigger came up: run what it went down on if the pointer is still on
# it, otherwise let it go without running.
func _release_press() -> void:
	if _press.is_empty():
		return
	var identity := _press
	_press = {}
	var control := _find_pointable(identity)
	if control:
		_push(control, false)
	if _hovered == null or _identity(_hovered) != identity:
		# Let go on another tile of the same launcher: it takes that one's place.
		if identity["kind"] == "app" and _hovered != null and _hovered.get_meta("kind", "") == "app" and _hovered.get_meta("panel") == identity["panel"]:
			_move_tile(identity["panel"], identity["value"], _hovered.get_meta("value"))
		return  # slid off: cancelled
	_activate(_hovered)


# A button, tile, tab, close, Pin or back arrow is pressed (the trigger let
# go on it).
func _activate(control: Control) -> void:
	var id_panel: String = control.get_meta("panel")
	var index := _index_of(id_panel)
	if index == -1:
		return
	_pulse(0.5, 0.04)
	match control.get_meta("kind", "element"):
		"close":
			_set_visible(panels[index], false)
			return
		"pin":
			_sound("click")
			_set_keep_place(panels[index], not panels[index]["keep_place"])
			return
		"tab":
			_sound("click")
			_set_page(panels[index], control.get_meta("value"))
			return
		"app", "recent":
			_sound("click")
			_open_app(id_panel, control.get_meta("value"))
			return
		"look":
			_sound("click")
			_open_look(id_panel)
			return
		"back":
			_back(id_panel)
			return
	var element := _element(id_panel, control.get_meta("element"))
	if element.is_empty():
		return
	_sound("toggle" if element["type"] == "toggle" else "click")
	press(id_panel, element["id"])


# Pin on: the window stays where you put it, across restarts. Off: it opens
# where it always opens.
func _set_keep_place(panel: Dictionary, on: bool) -> void:
	panel["keep_place"] = on
	_save()
	_build(panel["id_panel"])
	print("Slopitect ui: \"%s\" %s" % [panel["id_panel"], "pinned where it is" if on else "opens at home"])


func _set_visible(panel: Dictionary, on: bool) -> void:
	if on and not panel["keep_place"]:
		_unpin_place(panel)  # opens in front of you (or on its hand), unless pinned
	if on and panel["place"] in ["front", "follow"]:
		_holders[panel["id_panel"]].global_transform = _front_transform(panel)
		_following.erase(panel["id_panel"])
	if not on and _openers.has(panel["id_panel"]):
		_openers.erase(panel["id_panel"])
		if panel["chrome"]:
			_build(panel["id_panel"])  # no back arrow the next time it opens
	var was: bool = panel["visible"]
	panel["visible"] = on
	if not on and was and panel["apps"]:
		_clear_search(panel)
	_set_pointable(_holders[panel["id_panel"]], on)
	if on:
		_holders[panel["id_panel"]].visible = true
	elif not was or not _holders[panel["id_panel"]].is_visible_in_tree():
		_holders[panel["id_panel"]].visible = false
	if on != was:
		# It grows in, or fades out and then hides (_move_windows).
		_start_window_motion(panel["id_panel"], on)
		if not on and _pop != null and is_instance_valid(_pop) and _holders[panel["id_panel"]].is_ancestor_of(_pop):
			_drop_pop()
		if panel["place"] != "hand":
			_sound("open" if on else "close")
	if on:
		_since_poll = POLL_SECONDS
		_focus_window(panel["id_panel"])  # a window you open is the one you're about to use
		if _focus.is_empty() or not _element_visible(_focus):
			_focus_first_input(panel["id_panel"])
	else:
		_show_window_focus()  # the next window you used before it has the focus now
	if not panel["place"] in ["front", "follow"]:
		_save()  # panels that open in front always start hidden, so aren't saved for this
	_tell(panel["id_panel"])


# In front of you, at the panel's distance and height, facing your eyes and
# tipped back towards them when it sits below eye level.
func _front_transform(panel: Dictionary) -> Transform3D:
	var head := _camera.global_transform
	var forward := -head.basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	var at: Vector3 = head.origin + forward * panel["distance"] + Vector3(0, panel["height"], 0)
	return Transform3D(Basis.looking_at(head.origin - at, Vector3.UP, true), at)


# A point 1 m in front of you at chest height, in World coordinates.
func _in_front() -> Array:
	var head := _camera.global_transform
	var forward := -head.basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	var p := head.origin + forward * 1.0 + Vector3(0, -0.3, 0)
	return [p.x, p.y, p.z]


# A button's "open" (after its action works, if it has one): the other
# panel takes this one's place (and this one hides), with a back arrow in
# its title bar that brings this one back.
func _open_menu(from: String, to: String) -> Dictionary:
	var index := _index_of(to)
	if index == -1:
		var error := "no panel \"%s\" to open" % to
		_notice(from, error)
		return {"ok": false, "error": error}
	var target: Dictionary = panels[index]
	_openers[to] = from
	_build(to)
	var holder: Node3D = _holders[to]
	if target["place"] in ["front", "follow"] and _holders.has(from):
		holder.global_transform = _holders[from].global_transform
	target["visible"] = true
	holder.visible = true
	_set_pointable(holder, true)
	_start_window_motion(to, true)
	_sound("open")
	_since_poll = POLL_SECONDS
	var opener: Dictionary = panels[_index_of(from)]
	opener["visible"] = false
	_holders[from].visible = false
	_set_pointable(_holders[from], false)
	_tell(from)
	_tell(to)
	return {"ok": true}


func _back(id_panel: String) -> void:
	var from: String = _openers.get(id_panel, "")
	var index := _index_of(id_panel)
	if index == -1:
		return
	var at: Transform3D = _holders[id_panel].global_transform
	_set_visible(panels[index], false)
	var back := _index_of(from)
	if back == -1:
		return
	_set_visible(panels[back], true)
	if panels[back]["place"] in ["front", "follow"]:
		_holders[from].global_transform = at


func _back_command(request: Dictionary) -> Dictionary:
	var id_panel := str(request.get("id_panel"))
	if not _openers.has(id_panel):
		return {"ok": false, "error": "panel \"%s\" wasn't opened from another one" % id_panel}
	_back(id_panel)
	return {"ok": true}


# A short tick on the right controller, through the controls module (the one
# place that talks to the controllers); nothing if it isn't loaded.
func _pulse(strength: float, seconds: float) -> void:
	var controls: SlopitectModule = ctx["modules"].module("controls")
	if controls and controls.has_method("pulse"):
		controls.call("pulse", "right", strength, seconds)


# --- Pressing and typing ---------------------------------------------------------

# Runs a button's action as if it came through the command server. A failure
# shows under the panel for a few seconds, so you see it in the headset.
# A toggle runs its action with "{on}" as what it's switching to, and
# switches only if that works.
func press(id_panel: String, id_element: String) -> Dictionary:
	var element := _element(id_panel, id_element)
	if element.is_empty() or not element["type"] in ["button", "toggle"]:
		return {"ok": false, "error": "no button or toggle \"%s\" on panel \"%s\" (ui_get shows its elements)" % [id_element, id_panel]}
	var fill := {}
	if element["type"] == "toggle":
		fill["{on}"] = not element["on"]
	if not element.has("action"):
		return _open_menu(id_panel, element["open"])  # a button that only opens a menu
	return _run_element(id_panel, element, fill)


func _run_element(id_panel: String, element: Dictionary, fill: Dictionary) -> Dictionary:
	var action = _fill_action(element["action"].duplicate(true), id_panel, fill)
	print("Slopitect ui: pressed \"%s/%s\"" % [id_panel, element["id"]])
	var reply: Dictionary = _server.run(action)
	if reply.get("wait") is SlopitectPending:
		# It waits for your answer in the headset; this button's follow-up
		# (clearing its input, showing a failure) happens when it's given.
		_notice(id_panel, "%s: waiting for your answer" % element["label"])
		_after_press(id_panel, element, fill, reply["wait"])
		return reply
	_pressed(id_panel, element, fill, reply)
	return reply


func _after_press(id_panel: String, element: Dictionary, fill: Dictionary, pending: SlopitectPending) -> void:
	if not pending.finished:
		await pending.done
	_notice(id_panel, "")
	_pressed(id_panel, element, fill, pending.result)


func _pressed(id_panel: String, element: Dictionary, fill: Dictionary, reply: Dictionary) -> void:
	var id_element: String = element["id"]
	pressed.emit(id_panel, id_element)
	if reply.get("ok", false):
		if element.has("open"):
			_open_menu(id_panel, element["open"])
		if element.has("clear_input"):
			_inputs[id_panel + "/" + element["clear_input"]] = ""
			_show_input(id_panel, element["clear_input"])
			_input_changed(id_panel + "/" + element["clear_input"])
		if element["type"] == "toggle":
			element["on"] = fill["{on}"]
			_save()
			_show_state(id_panel, element)
		elif element["type"] == "slider":
			element["value"] = fill["{value}"]
			_save()
			_show_state(id_panel, element)
	else:
		var error := String(reply.get("error", "?"))
		print("Slopitect ui: \"%s/%s\" failed: %s" % [id_panel, id_element, error])
		_notice(id_panel, "%s: %s" % [element["label"], error])
		if element["type"] == "slider":
			_show_state(id_panel, element)  # back to the value it has


# "in_front" as a position, "{input:ID}" for what's typed in box ID, and the
# placeholders in `fill` ("{on}" for a toggle, "{value}" for a slider).
func _fill_action(value, id_panel: String, fill := {}):
	if value is Dictionary:
		for key in value:
			if key == "position" and value[key] is String and value[key] == "in_front":
				value[key] = _in_front()
			else:
				value[key] = _fill_action(value[key], id_panel, fill)
	elif value is Array:
		for i in value.size():
			value[i] = _fill_action(value[i], id_panel, fill)
	elif value is String and fill.has(value):
		return fill[value]
	elif value is String and value.begins_with("{input:") and value.ends_with("}"):
		return _inputs.get(id_panel + "/" + value.trim_prefix("{input:").trim_suffix("}"), "")
	return value


# The theme, with the PC's changes: {name: Color or text size}.
func theme() -> Dictionary:
	return theme_values.duplicate()


# --- Sliders ------------------------------------------------------------------------

# While the trigger holds a slider, its knob follows where you point along it
# (even a little off it); the action runs once, when you let go.
func _slide_follow() -> void:
	var parts := _sliding.split("/")
	var element := _element(parts[0], parts[1])
	var control := _find_node(parts[0], parts[1]) as Control
	if element.is_empty() or control == null or not _holders.has(parts[0]):
		_sliding = ""
		return
	var screen := _holders[parts[0]].get_node("Screen") as Node3D
	var plane := Plane(screen.global_basis.z.normalized(), screen.global_position)
	var hit = plane.intersects_ray(_right.global_position, -_right.global_basis.z)
	if hit == null:
		return
	var track := (control.get_node("Inside") as Control).get_global_rect()
	var t := clampf((_picture_point(parts[0], hit).x - track.position.x) / maxf(track.size.x, 1.0), 0.0, 1.0)
	var value := _snap_value(element, lerpf(element["min"], element["max"], t))
	if element["step"] > 0.0 and not is_equal_approx(value, _slide_value):
		_pulse(0.12, 0.01)  # a notch for each step it passes
		_sound("step")
	_slide_value = value
	_show_slider(control, element, _slide_value, parts[0])


func _end_slide() -> void:
	var parts := _sliding.split("/")
	_sliding = ""
	var element := _element(parts[0], parts[1])
	if element.is_empty():
		return
	_pulse(0.3, 0.03)
	_run_element(parts[0], element, {"{value}": _slide_value})


func _snap_value(element: Dictionary, value: float) -> float:
	var step: float = element["step"]
	if step > 0.0:
		value = element["min"] + roundf((value - element["min"]) / step) * step
	return clampf(value, element["min"], element["max"])


func _slide_command(request: Dictionary) -> Dictionary:
	var id_panel := str(request.get("id_panel"))
	var element := _element(id_panel, str(request.get("id_element")))
	if element.is_empty() or element["type"] != "slider":
		return {"ok": false, "error": "no slider \"%s\" on panel \"%s\" (ui_get shows its elements)" % [str(request.get("id_element")), id_panel]}
	var value = request.get("value")
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT]:
		return {"ok": false, "error": "ui_slide needs \"value\", a number from %s to %s" % [element["min"], element["max"]]}
	return _run_element(id_panel, element, {"{value}": _snap_value(element, float(value))})


# --- Pages ------------------------------------------------------------------------

func _set_page(panel: Dictionary, page: String) -> void:
	if panel["page"] == page:
		return
	panel["page"] = page
	_save()
	_build(panel["id_panel"])
	page_changed.emit(panel["id_panel"], page)


func _page_command(request: Dictionary) -> Dictionary:
	var index := _index_of(str(request.get("id_panel")))
	if index == -1:
		return {"ok": false, "error": "no panel \"%s\" (ui_list shows them)" % str(request.get("id_panel"))}
	var panel: Dictionary = panels[index]
	if not request.get("page") in panel["pages"]:
		return {"ok": false, "error": "panel \"%s\" has the pages %s" % [panel["id_panel"], panel["pages"]]}
	_set_page(panel, request["page"])
	return {"ok": true, "page": panel["page"]}


# --- The launcher -------------------------------------------------------------------

# Any loaded module with menu_info() gets a tile on every panel with "apps"
# (Home). menu_info() returns {"id", "label", "order" (lower first, 100 by
# default), "group" (Home's section: world, create, play, agent or me;
# anything else goes under Other), and "panel": the id_panel it shows and
# hides, or "action": a command to run}, or a list of those for several
# tiles. Tiles come and go with their modules. A panel with "apps" and
# "sidebar" has a tab for each section that has tiles.
func _scan_apps() -> void:
	var found := []
	for panel in panels:
		if not panel["menu"].is_empty():
			found.append({"id": "panel_" + panel["id_panel"], "label": panel["menu"], "order": 50, "group": _group_of(panel["group"]), "panel": panel["id_panel"], "action": {}})
	for child in ctx["modules"].get_children():
		if child == self or not child.has_method("menu_info"):
			continue
		var infos = child.call("menu_info")
		for info in (infos if typeof(infos) == TYPE_ARRAY else [infos]):
			var problem := _check_app(info)
			if not problem.is_empty():
				push_error("Slopitect ui: %s's menu_info() %s" % [child.name, problem])
				continue
			found.append({"id": info["id"], "label": info["label"], "order": int(info.get("order", 100)), "group": _group_of(info.get("group", "")),
				"panel": info.get("panel", ""), "action": info.get("action", {})})
	# A panel's own "menu" tile goes when a module already has a tile for it.
	found = found.filter(func(app): return not app["id"].begins_with("panel_") or not found.any(func(other): return other["panel"] == app["panel"] and not other["id"].begins_with("panel_")))
	found.sort_custom(func(x, y): return [x["order"], x["label"]] < [y["order"], y["label"]])
	# A tile is lit while its window is open, so that's part of what's drawn.
	var open := []
	for app in found:
		var windows: Array = ([app["panel"]] if not app["panel"].is_empty() else []) + _learned.get(app["id"], [])
		open.append(windows.any(_shown_now))
	var signature := JSON.stringify([found, open])
	if signature == _apps_signature:
		return
	var ids_before := _apps.map(func(a): return a["id"])
	_apps_signature = signature
	_apps = found
	if found.map(func(a): return a["id"]) != ids_before:
		apps_changed.emit()
	var groups := GROUPS.filter(func(g): return found.any(func(app): return app["group"] == g))
	for panel in panels:
		if not panel["apps"]:
			continue
		if panel["sidebar"] and panel["chrome"]:
			# Its tabs are the sections that have tiles, plus any its own
			# elements are on (Home's shapes are on Create).
			var pages: Array = groups.duplicate()
			for element in panel["elements"]:
				if element.has("page") and not element["page"] in pages:
					pages.append(element["page"])
			pages.sort_custom(func(x, y): return GROUPS.find(x) < GROUPS.find(y))
			if pages.is_empty():
				pages = [GROUPS[0]]
			panel["pages"] = pages.slice(0, MAX_PAGES)
			if not panel["page"] in panel["pages"]:
				panel["page"] = panel["pages"][0]
		_build(panel["id_panel"])


func _group_of(group) -> String:
	if typeof(group) == TYPE_STRING:
		for known in GROUPS:
			if known.to_lower() == group.to_lower():
				return known
	return GROUP_OTHER


func _check_app(info) -> String:
	if typeof(info) != TYPE_DICTIONARY or not _good_id(info.get("id")):
		return "needs \"id\", a name of letters, digits and _"
	if typeof(info.get("label")) != TYPE_STRING or info["label"].is_empty() or info["label"].length() > 24:
		return "needs \"label\", text of 1 to 24 characters"
	if info.has("order") and typeof(info["order"]) not in [TYPE_INT, TYPE_FLOAT]:
		return "\"order\" must be a number"
	if info.has("group") and typeof(info["group"]) != TYPE_STRING:
		return "\"group\" must be one of %s" % [GROUPS]
	if not info.has("panel") and not info.has("action"):
		return "needs \"panel\" (an id_panel to show and hide), \"action\" (a command), or both (the command opens that panel)"
	if info.has("panel") and not _good_id(info["panel"]):
		return "\"panel\" must be an id_panel"
	if info.has("action"):
		return _check_action(info["action"], true)
	return ""


# --- Into and out of modules ---------------------------------------------------------
# The one way into and out of any module's UI: its Home tile. open_app(id)
# (also ui_open / ui_close / ui_apps, and the tile and hand buttons) shows
# the tile's window, or runs its command; closing hides that window, just as
# its close x does, so the module hears panel_shown either way. A tile with
# an "action" may also name the "panel" it opens; if it doesn't, the window
# that opens when its command runs is remembered as its own. A tile is lit
# while its window is open.

# Every window a tile has: the one it names, then any its command (or a
# module standing in for its window, like the terminal for the chat) opened.
func app_windows(id_app: String) -> Array:
	var out := []
	for app in _apps:
		if app["id"] == id_app and not app["panel"].is_empty():
			out.append(app["panel"])
	for window in _learned.get(id_app, []):
		if not window in out:
			out.append(window)
	return out


# The tile's window that's open, else its first.
func app_window(id_app: String) -> String:
	var windows := app_windows(id_app)
	for window in windows:
		if _shown_now(window):
			return window
	return windows[0] if not windows.is_empty() else ""


func app_open(id_app: String) -> bool:
	return app_windows(id_app).any(_shown_now)


func _shown_now(id_panel: String) -> bool:
	var index := _index_of(id_panel)
	return index != -1 and panels[index]["visible"]


# act: open, close or toggle. Returns the command's reply, or {"ok": true}.
func open_app(id_app: String, act := "open", here := false) -> Dictionary:
	var found := _apps.filter(func(a): return a["id"] == id_app)
	if found.is_empty():
		return {"ok": false, "error": "no tile \"%s\" on Home (ui_apps lists them)" % id_app}
	var app: Dictionary = found[0]
	var is_open := app_open(id_app)
	if act == "toggle":
		act = "close" if is_open else "open"
	if act == "close":
		for window in app_windows(id_app):
			if _shown_now(window):
				_set_visible(panels[_index_of(window)], false)
		return {"ok": true, "window": app_window(id_app)}
	if is_open:
		var window := app_window(id_app)
		var shown: Dictionary = panels[_index_of(window)]
		if here and shown["place"] in ["front", "follow"]:
			_set_visible(shown, true)  # comes to where you're looking
		else:
			_focus_window(window)
		_used(id_app)
		return {"ok": true, "window": window}
	_launching = id_app
	_launch_frame = Engine.get_process_frames()
	if app["action"].is_empty():
		var index := _index_of(app["panel"])
		if index == -1:
			return {"ok": false, "error": "%s: its window isn't there yet" % app["label"]}
		_set_visible(panels[index], true)
		_used(id_app)
		return {"ok": true, "window": app_window(id_app)}
	var reply: Dictionary = _server.run(_fill_action(app["action"].duplicate(true), HOME))
	if reply.get("ok", false):
		_used(id_app)
		reply = reply.duplicate()
		reply["window"] = app_window(id_app)
	return reply


# The tile being launched, for a window that opens this frame or the next
# (a module that answers at the end of the frame, like the terminal).
func _launch_now() -> String:
	return _launching if Engine.get_process_frames() - _launch_frame <= 1 else ""


func _apps_command(_request: Dictionary) -> Dictionary:
	var out := []
	for app in _apps:
		out.append({"id": app["id"], "label": app["label"], "section": app["group"], "window": app_window(app["id"]), "open": app_open(app["id"])})
	return {"ok": true, "apps": out}


func _open_command(request: Dictionary) -> Dictionary:
	return open_app(str(request.get("id", "")), "open", request.get("here", false) == true)


func _close_command(request: Dictionary) -> Dictionary:
	return open_app(str(request.get("id", "")), "close")


func _toggle_command(request: Dictionary) -> Dictionary:
	return open_app(str(request.get("id", "")), "toggle")


# A tile pressed: toggles its window. Opening something closes the
# launcher, so it isn't left floating in front of what opened.
func _open_app(launcher: String, id_app: String) -> void:
	var opening := not app_open(id_app)
	var reply := open_app(id_app, "toggle")
	if not reply.get("ok", false) and not reply.get("wait") is SlopitectPending:
		_notice(launcher, "%s: %s" % [id_app, reply.get("error", "?")])
		return
	var index := _index_of(launcher)
	if opening and index != -1 and launcher != app_window(id_app) and panels[index]["place"] in ["front", "follow"]:
		_set_visible(panels[index], false)


func _type_command(request: Dictionary) -> Dictionary:
	var text = request.get("text")
	if typeof(text) != TYPE_STRING or text.is_empty():
		return {"ok": false, "error": "ui_type needs \"text\""}
	# A module can name the input box to type into (vtt puts what was heard
	# in the chat line); it becomes the selected one.
	if request.has("id_panel") or request.has("id_element"):
		var id_panel := str(request.get("id_panel", ""))
		var id_element := str(request.get("id_element", ""))
		if _element(id_panel, id_element).get("type", "") != "input":
			return {"ok": false, "error": "\"%s\" has no input box \"%s\"" % [id_panel, id_element]}
		_set_focus(id_panel + "/" + id_element)
	if _focus.is_empty():
		return {"ok": false, "error": "no input box is selected (point at one and pull the trigger)"}
	if _shift:
		text = text.left(1).to_upper() + text.substr(1)
		_shift = false
	var typed: String = _inputs.get(_focus, "") + text
	_inputs[_focus] = typed.left(_max_length(_focus))
	_show_focus()
	_input_changed(_focus)
	return {"ok": true}


func _key_command(request: Dictionary) -> Dictionary:
	if _focus.is_empty():
		return {"ok": false, "error": "no input box is selected (point at one and pull the trigger)"}
	match request.get("key"):
		"shift":
			_shift = not _shift
		"backspace":
			_inputs[_focus] = String(_inputs.get(_focus, "")).left(-1)
		"clear":
			_inputs[_focus] = ""
		_:
			return {"ok": false, "error": "\"key\" must be shift, backspace or clear"}
	_show_focus()
	_input_changed(_focus)
	return {"ok": true}


# Changes a text element's text live, for a module that updates often (the
# terminal's screen, on every key): only the label changes, the panel isn't
# redrawn or saved. The text is kept in memory (never in ui.json, since it
# can be anything a command replied), so a later redraw still shows it.
func set_text(id_panel: String, id_element: String, text: String) -> bool:
	var element := _element(id_panel, id_element)
	if element.get("type") != "text" or element.has("source"):
		return false
	_live_text[id_panel + "/" + id_element] = text.left(MAX_TEXT)
	_set_label_text(id_panel, id_element, _live_text[id_panel + "/" + id_element])
	return true


# A button's picture file changed (a thumbnail finished downloading): every
# button showing it is drawn again, without rebuilding its panel.
func reload_image(path: String) -> void:
	_images.erase(path)
	for id_panel in _views:
		var changed := false
		for control in _views[id_panel]["controls"].values():
			var picture := _picture_of(control)
			if picture and picture.get_meta("image", "") == path:
				picture.texture = _image(path)
				changed = true
		if changed:
			_redraw(id_panel)


func _picture_of(control: Control) -> TextureRect:
	if control.get_child_count() == 0 or not control.get_child(0) is VBoxContainer:
		return null
	return control.get_child(0).get_node_or_null("Image") as TextureRect


func _max_length(key: String) -> int:
	var parts := key.split("/")
	var element := _element(parts[0], parts[1])
	return int(element.get("max_length", MAX_INPUT))


func _set_focus(key: String) -> void:
	var before := _focus
	_focus = key
	focus_changed.emit()
	for k in [before, key]:
		if not k.is_empty():
			var parts: PackedStringArray = k.split("/")
			_show_input(parts[0], parts[1])


func _show_focus() -> void:
	if not _focus.is_empty():
		var parts := _focus.split("/")
		_show_input(parts[0], parts[1])


# Picks the first input box of a panel (or of any shown panel) to type into.
func _focus_first_input(only_panel := "") -> void:
	for panel in panels:
		if (only_panel.is_empty() and not panel["visible"]) or (not only_panel.is_empty() and panel["id_panel"] != only_panel):
			continue
		for element in _flat(panel["elements"]):
			if element["type"] == "input" and not (panel["apps"] and element["id"] == SEARCH):  # searching is picked, not given
				_set_focus(panel["id_panel"] + "/" + element["id"])
				return


func _element_visible(key: String) -> bool:
	var parts := key.split("/")
	var index := _index_of(parts[0])
	return index != -1 and panels[index]["visible"] and not _element(parts[0], parts[1]).is_empty()


# --- Live values -------------------------------------------------------------------

func _read_source(element: Dictionary) -> String:
	var source: Dictionary = element["source"]
	var reply: Dictionary = _server.run({"cmd": source["cmd"]})
	if not reply.get("ok", false):
		return "(%s isn't available: %s)" % [source["cmd"], reply.get("error", "?")]
	var value = reply if not source.has("field") else reply.get(source["field"])
	# A module can lay the value out itself (aimsg formats the chat log);
	# without it, the value shows as it is.
	var formatter: SlopitectModule = ctx["modules"].module(source["format"]) if source.has("format") else null
	if formatter and formatter.has_method("format"):
		var formatted = formatter.call("format", value, source)
		if formatted is String or formatted is Array:
			value = formatted
	var chars := int(source.get("chars", 200))
	var text := ""
	if value is Array:
		var lines := PackedStringArray()
		for item in value.slice(-int(source.get("last", 12))):
			var line: String = (item if item is String else JSON.stringify(item)).replace("\n", " ")
			lines.append(line.left(chars) + ("..." if line.length() > chars else ""))
		text = "\n".join(lines)
	elif value is String:
		text = value
	elif value != null:
		text = JSON.stringify(value)
	if text.is_empty():
		text = source.get("empty", "")
	return text.left(MAX_TEXT)


# --- Commands, registered with the command server ---------------------------------

func _list(_request: Dictionary) -> Dictionary:
	var list := []
	for panel in panels:
		list.append({
			"id_panel": panel["id_panel"], "title": panel["title"], "place": panel["place"],
			"visible": panel["visible"], "toggle": panel["toggle"], "elements": panel["elements"].size(),
		})
	return {"ok": true, "panels": list}


func _get_panel(request: Dictionary) -> Dictionary:
	var index := _index_of(str(request.get("id_panel")))
	if index == -1:
		return {"ok": false, "error": "no panel \"%s\" (ui_list shows them)" % str(request.get("id_panel"))}
	var panel: Dictionary = panels[index].duplicate(true)
	for element in _flat(panel["elements"]):
		if element["type"] == "input":
			element["value"] = _inputs.get(panel["id_panel"] + "/" + element["id"], "")
	return {"ok": true, "panel": panel}


func _add(request: Dictionary) -> Dictionary:
	if panels.size() >= MAX_PANELS:
		return {"ok": false, "error": "there are already %d panels, the most allowed" % MAX_PANELS}
	var data := request.duplicate(true)
	data.erase("cmd")
	data.erase("id")
	var checked := _check_panel(data, true, true)
	if checked.has("error"):
		return {"ok": false, "error": checked["error"]}
	panels.append(checked["panel"])
	return _changed(checked["panel"]["id_panel"], {"ok": true, "panel": checked["panel"]})


func _update(request: Dictionary) -> Dictionary:
	var index := _index_of(str(request.get("id_panel")))
	if index == -1:
		return {"ok": false, "error": "no panel \"%s\" (ui_list shows them)" % str(request.get("id_panel"))}
	var merged: Dictionary = panels[index].duplicate(true)
	for key in request:
		if not key in ["cmd", "id", "id_panel"]:
			merged[key] = request[key]
	var checked := _check_panel(merged, false, true)
	if checked.has("error"):
		return {"ok": false, "error": checked["error"]}
	panels[index] = checked["panel"]
	return _changed(merged["id_panel"], {"ok": true, "panel": checked["panel"]})


func _remove(request: Dictionary) -> Dictionary:
	var index := _index_of(str(request.get("id_panel")))
	if index == -1:
		return {"ok": false, "error": "no panel \"%s\" (ui_list shows them)" % str(request.get("id_panel"))}
	var removed: Dictionary = panels.pop_at(index)
	_drop_holder(removed["id_panel"])
	if _focus.begins_with(removed["id_panel"] + "/"):
		_focus = ""
	for key in _live_text.keys():
		if key.begins_with(removed["id_panel"] + "/"):
			_live_text.erase(key)
	_following.erase(removed["id_panel"])
	_save()
	panel_changed.emit(removed["id_panel"])
	_tell(removed["id_panel"])
	_reported.erase(removed["id_panel"])
	return {"ok": true, "removed": removed["id_panel"]}


func _show(request: Dictionary) -> Dictionary:
	var index := _index_of(str(request.get("id_panel")))
	if index == -1:
		return {"ok": false, "error": "no panel \"%s\" (ui_list shows them)" % str(request.get("id_panel"))}
	var visible = request.get("visible")
	if typeof(visible) != TYPE_BOOL:
		return {"ok": false, "error": "ui_show needs \"visible\": true or false"}
	_set_visible(panels[index], visible)
	return {"ok": true, "visible": visible}


func _element_add(request: Dictionary) -> Dictionary:
	var index := _index_of(str(request.get("id_panel")))
	if index == -1:
		return {"ok": false, "error": "no panel \"%s\" (ui_list shows them)" % str(request.get("id_panel"))}
	if typeof(request.get("element")) != TYPE_DICTIONARY:
		return {"ok": false, "error": "ui_element_add needs \"element\", like {\"type\": \"button\", \"id\": \"go\", \"label\": \"Go\", \"action\": {\"cmd\": \"list\"}}"}
	var merged: Dictionary = panels[index].duplicate(true)
	var into: Array = merged["elements"]
	if request.has("parent"):
		var parent := _find_in(merged["elements"], str(request["parent"]))
		if not parent.get("type") in CONTAINERS:
			return {"ok": false, "error": "\"parent\" must be the id of a row, column or grid on panel \"%s\"" % merged["id_panel"]}
		into = parent["children"]
	var at = request.get("index", into.size())
	if typeof(at) != TYPE_FLOAT and typeof(at) != TYPE_INT or int(at) < 0 or int(at) > into.size():
		return {"ok": false, "error": "\"index\" must be 0 to %d" % into.size()}
	into.insert(int(at), request["element"])
	var checked := _check_panel(merged, false, true)
	if checked.has("error"):
		return {"ok": false, "error": checked["error"]}
	panels[index] = checked["panel"]
	return _changed(merged["id_panel"], {"ok": true, "element": _find_in(checked["panel"]["elements"], str(request["element"].get("id")))})


func _element_update(request: Dictionary) -> Dictionary:
	var index := _index_of(str(request.get("id_panel")))
	if index == -1:
		return {"ok": false, "error": "no panel \"%s\" (ui_list shows them)" % str(request.get("id_panel"))}
	var merged: Dictionary = panels[index].duplicate(true)
	var target := _find_in(merged["elements"], str(request.get("id_element")))
	if target.is_empty():
		return {"ok": false, "error": "no element \"%s\" on panel \"%s\" (ui_get shows them)" % [str(request.get("id_element")), merged["id_panel"]]}
	for key in request:
		if not key in ["cmd", "id", "id_panel", "id_element"]:
			if request[key] == null:
				target.erase(key)  # null takes an optional field off
			else:
				target[key] = request[key]
	var checked := _check_panel(merged, false, true)
	if checked.has("error"):
		return {"ok": false, "error": checked["error"]}
	var id_panel: String = merged["id_panel"]
	var before := _find_in(panels[index]["elements"], target["id"])
	var after := _find_in(checked["panel"]["elements"], target["id"])
	panels[index] = checked["panel"]
	if _only_text_changed(before, after) and _find_node(id_panel, after["id"]) is Label:
		# Only the words of a text changed: its label takes them, and the
		# panel isn't built again (a text's place doesn't hang on its words).
		_save()
		if not _live_text.has(id_panel + "/" + after["id"]):
			_set_label_text(id_panel, after["id"], after["text"])
		panel_changed.emit(id_panel)
		_tell(id_panel)
		return {"ok": true, "element": after}
	return _changed(id_panel, {"ok": true, "element": after})


# Whether an element is a text whose fields are all the same but "text".
func _only_text_changed(before: Dictionary, after: Dictionary) -> bool:
	if before.get("type") != "text" or after.get("type") != "text" or before.has("source") or after.has("source"):
		return false
	var a := before.duplicate()
	var b := after.duplicate()
	a.erase("text")
	b.erase("text")
	return a == b


func _element_remove(request: Dictionary) -> Dictionary:
	var index := _index_of(str(request.get("id_panel")))
	if index == -1:
		return {"ok": false, "error": "no panel \"%s\" (ui_list shows them)" % str(request.get("id_panel"))}
	if request.has("ids"):  # several at once: the window is built (and saved) once, not once per element
		if typeof(request["ids"]) != TYPE_ARRAY:
			return {"ok": false, "error": "\"ids\" must be a list of element ids"}
		var removed := []
		var missing := []
		for id in request["ids"]:
			if _remove_in(panels[index]["elements"], str(id)):
				removed.append(str(id))
			else:
				missing.append(str(id))
		if removed.is_empty():
			return {"ok": false, "error": "none of those elements are on panel \"%s\" (ui_get shows them)" % panels[index]["id_panel"]}
		return _changed(panels[index]["id_panel"], {"ok": true, "removed": removed, "missing": missing})
	if not _remove_in(panels[index]["elements"], str(request.get("id_element"))):
		return {"ok": false, "error": "no element \"%s\" on panel \"%s\" (ui_get shows them)" % [str(request.get("id_element")), panels[index]["id_panel"]]}
	return _changed(panels[index]["id_panel"], {"ok": true, "removed": str(request.get("id_element"))})


func _press_command(request: Dictionary) -> Dictionary:
	return press(str(request.get("id_panel")), str(request.get("id_element")))


func _reset(request: Dictionary) -> Dictionary:
	var defaults := _checked_defaults()
	if not request.has("id_panel"):
		for panel in panels:
			_drop_holder(panel["id_panel"])
		var before := _reported.keys()
		panels = defaults
		_focus = ""
		for panel in panels:
			_build(panel["id_panel"])
		_save()
		for id_panel in before + panels.map(func(p): return p["id_panel"]):
			panel_changed.emit(id_panel)
			_tell(id_panel)
		return {"ok": true, "panels": panels.size()}
	var id_panel := str(request["id_panel"])
	for panel in defaults:
		if panel["id_panel"] == id_panel:
			var index := _index_of(id_panel)
			if index == -1:
				panels.append(panel)
			else:
				panels[index] = panel
			return _changed(id_panel, {"ok": true, "panel": panel})
	return {"ok": false, "error": "\"%s\" isn't one of the default panels (%s)" % [id_panel, ", ".join(defaults.map(func(p): return p["id_panel"]))]}


func _theme_status(_request: Dictionary) -> Dictionary:
	var out := {}
	for key in theme_values:
		out[key] = theme_values[key] if key in THEME_FONTS else "#" + (theme_values[key] as Color).to_html(false)
	return {"ok": true, "theme": out, "names": DEFAULT_THEME.keys()}


# The theme changes from the PC only: every panel is drawn again with it.
func _config(request: Dictionary) -> Dictionary:
	var saved := {}
	if request.get("reset", false) != true:
		saved = _read_config()
		var asked = request.get("theme", {})
		if typeof(asked) != TYPE_DICTIONARY:
			return {"ok": false, "error": "\"theme\" must be {name: #rrggbb, or a text size for %s}" % ", ".join(THEME_FONTS)}
		for key in asked:
			var problem := _check_theme_value(key, asked[key])
			if not problem.is_empty():
				return {"ok": false, "error": problem}
			saved[key] = asked[key]
	var out := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if out == null:
		return {"ok": false, "error": "couldn't save %s (%s)" % [CONFIG_PATH, error_string(FileAccess.get_open_error())]}
	out.store_string(JSON.stringify({"theme": saved}, "\t"))
	out.close()
	_load_config()
	_laser.material_override = _flat_material(_theme_color("laser"))
	_cursor.material_override = _flat_material(_theme_color("cursor"))
	for panel in panels:
		_build(panel["id_panel"])
	return _theme_status({})


# Its section of the Settings window (settings.gd): the text size, the one
# part of the theme that changes in the headset.
func settings_info() -> Dictionary:
	var now := ""
	for size in TEXT_SIZES:
		if int(theme_values.get("font_body", 0)) == TEXT_SIZES[size]["font_body"]:
			now = size
	var options := []
	for size in TEXT_SIZES:
		options.append({"label": size.capitalize(), "value": size})
	return {"title": "Text size", "order": 20, "section": "Look", "settings": [
		{"id": "text_size", "type": "choice", "value": now, "options": options, "set": {"cmd": "ui_text_size", "size": "{value}"}},
	]}


# Text size is a comfort setting, so unlike the rest of the theme it can
# change in the headset (isaac's choice, 2026-10-29); colours stay PC only.
func _text_size_command(request: Dictionary) -> Dictionary:
	var size = request.get("size")
	if not size in TEXT_SIZES:
		return {"ok": false, "error": "\"size\" must be one of %s" % [TEXT_SIZES.keys()]}
	return _config({"theme": TEXT_SIZES[size]})


func _check_theme_value(key, value) -> String:
	if not key in DEFAULT_THEME:
		return "%s isn't a theme name; they are %s" % [JSON.stringify(key), ", ".join(DEFAULT_THEME.keys())]
	if key in THEME_FONTS:
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value < 16 or value > 80:
			return "%s is a text size, 16 to 80" % key
	elif typeof(value) != TYPE_STRING or not Color.html_is_valid(value):
		return "%s must be a colour, #rrggbb" % key
	return ""


func _read_config() -> Dictionary:
	if not FileAccess.file_exists(CONFIG_PATH):
		return {}
	var saved = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(saved) != TYPE_DICTIONARY or typeof(saved.get("theme")) != TYPE_DICTIONARY:
		push_error("Slopitect ui: %s isn't readable; using the default theme" % CONFIG_PATH)
		return {}
	return saved["theme"]


func _load_config() -> void:
	var saved := _read_config()
	theme_values = {}
	for key in DEFAULT_THEME:
		var value = DEFAULT_THEME[key]
		if saved.has(key):
			if _check_theme_value(key, saved[key]).is_empty():
				value = saved[key]
			else:
				push_error("Slopitect ui: %s has a bad %s; using the default" % [CONFIG_PATH, key])
		theme_values[key] = int(value) if key in THEME_FONTS else Color.html(value)


func _changed(id_panel: String, reply: Dictionary) -> Dictionary:
	_save()
	_build(id_panel)
	panel_changed.emit(id_panel)
	_tell(id_panel)
	return reply


# --- Checking -----------------------------------------------------------------------

# Checks a whole panel before anything changes, and fills in the defaults.
# `check_actions` also checks that each button's command exists; it's off
# when loading, since modules that load after this one add their commands
# later.
func _check_panel(data: Dictionary, is_new: bool, check_actions: bool) -> Dictionary:
	var id = data.get("id_panel")
	if not _good_id(id):
		return {"error": "\"id_panel\" must be a name of 1 to 40 letters, digits and _"}
	if is_new and _index_of(id) != -1:
		return {"error": "a panel \"%s\" already exists" % id}
	var panel := {"id_panel": id}
	for key in data:
		if not key in ["id_panel", "title", "place", "distance", "height", "position", "rotation", "size", "color", "visible", "toggle", "layout", "columns", "cell", "elements", "chrome", "pages", "page", "apps", "menu", "hand", "scale", "home", "keep_place", "focusable", "sidebar", "group", "zoom", "opacity", "order", "recent"]:
			return {"error": "panel %s: unknown field \"%s\"" % [id, key]}
	panel["title"] = data.get("title", id)
	if typeof(panel["title"]) != TYPE_STRING or panel["title"].length() > 60:
		return {"error": "panel %s: \"title\" must be text of up to 60 characters" % id}
	panel["place"] = data.get("place", "front")
	if not panel["place"] in PLACES:
		return {"error": "panel %s: \"place\" must be one of %s" % [id, PLACES]}
	for key in [["distance", 0.6, 0.2, 3.0], ["height", -0.25, -1.5, 1.0]]:
		var value = data.get(key[0], key[1])
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value < key[2] or value > key[3]:
			return {"error": "panel %s: \"%s\" must be a number from %s to %s (metres)" % [id, key[0], key[2], key[3]]}
		panel[key[0]] = float(value)
	var in_hand: bool = panel["place"] == "hand"
	panel["hand"] = data.get("hand", "left")
	if not panel["hand"] in ["left", "right"]:
		return {"error": "panel %s: \"hand\" must be left or right" % id}
	panel["scale"] = data.get("scale", HAND_SCALE if in_hand else 1.0)
	if typeof(panel["scale"]) not in [TYPE_INT, TYPE_FLOAT] or panel["scale"] < 0.1 or panel["scale"] > 3.0:
		return {"error": "panel %s: \"scale\" must be 0.1 to 3" % id}
	panel["scale"] = float(panel["scale"])
	# Its own size and see-through background, from its title bar's "..."
	# (ui_window): the module's "scale" stays the module's.
	for key in [["zoom", ZOOM_RANGE], ["opacity", OPACITY_RANGE]]:
		var percent = data.get(key[0], 100)
		if typeof(percent) not in [TYPE_INT, TYPE_FLOAT] or percent < key[1][0] or percent > key[1][1]:
			return {"error": "panel %s: \"%s\" must be %d to %d (percent)" % [id, key[0], key[1][0], key[1][1]]}
		panel[key[0]] = int(roundf(percent))
	# A launcher's tiles in the order you dragged them, and the ones you used last.
	for key in [["order", MAX_ORDER], ["recent", RECENT_MAX]]:
		if data.has(key[0]):
			var ids = data[key[0]]
			if typeof(ids) != TYPE_ARRAY or ids.size() > key[1] or not ids.all(_good_id):
				return {"error": "panel %s: \"%s\" must be a list of up to %d tile ids" % [id, key[0], key[1]]}
			panel[key[0]] = ids.duplicate()
	# Where a panel you carried opens again (unless pinned).
	panel["home"] = data.get("home", {})
	if typeof(panel["home"]) != TYPE_DICTIONARY or not (panel["home"].is_empty() or panel["home"].size() == 3
			and panel["home"].get("place") in HOME_PLACES and _numbers(panel["home"].get("position"), 3, -20.0, 20.0)
			and _numbers(panel["home"].get("rotation"), 3, -360.0, 360.0)):
		return {"error": "panel %s: \"home\" must be {} or {\"place\": one of %s, \"position\": [x, y, z], \"rotation\": [x, y, z]}" % [id, HOME_PLACES]}
	panel["focusable"] = data.get("focusable", true)
	if typeof(panel["focusable"]) != TYPE_BOOL:
		return {"error": "panel %s: \"focusable\" must be true (pointing at it and pulling the trigger makes it the window you type into) or false (a keyboard, a menu)" % id}
	panel["keep_place"] = data.get("keep_place", false)
	if typeof(panel["keep_place"]) != TYPE_BOOL:
		return {"error": "panel %s: \"keep_place\" must be true (stays where you put it) or false (opens at home)" % id}
	# For a hand panel, position and rotation are from the controller.
	for key in [["position", HAND_POSITION if in_hand else [0, 1.4, -1], 20.0], ["rotation", HAND_ROTATION if in_hand else [0, 0, 0], 360.0]]:
		var value = data.get(key[0], key[1])
		if not _numbers(value, 3, -key[2], key[2]):
			return {"error": "panel %s: \"%s\" must be [x, y, z], each from %s to %s" % [id, key[0], -key[2], key[2]]}
		panel[key[0]] = value
	if data.has("size"):
		if not _numbers(data["size"], 2, 0.01, 3.0):
			return {"error": "panel %s: \"size\" (its background) must be [width, height] in metres, 0.01 to 3" % id}
		panel["size"] = data["size"]
	if data.has("color") and data["color"] != OLD_PANEL_COLOR:
		if not _good_color(data["color"]):
			return {"error": "panel %s: \"color\" must be a theme name, a colour name or #rrggbb" % id}
		panel["color"] = data["color"]
	for key in ["chrome", "apps", "sidebar"]:
		panel[key] = data.get(key, false)
		if typeof(panel[key]) != TYPE_BOOL:
			return {"error": "panel %s: \"%s\" must be true or false" % [id, key]}
	panel["group"] = data.get("group", "")
	if typeof(panel["group"]) != TYPE_STRING or panel["group"].length() > 20:
		return {"error": "panel %s: \"group\" (the Home section of its tile) is one of %s (anything else goes under Other), or \"\"" % [id, GROUPS]}
	panel["menu"] = data.get("menu", "")
	if typeof(panel["menu"]) != TYPE_STRING or panel["menu"].length() > 24:
		return {"error": "panel %s: \"menu\" must be the label of its tile on the Menu (up to 24 characters), or \"\" for none" % id}
	panel["pages"] = data.get("pages", [])
	if typeof(panel["pages"]) != TYPE_ARRAY or panel["pages"].size() > MAX_PAGES \
			or panel["pages"].any(func(n): return typeof(n) != TYPE_STRING or n.is_empty() or n.length() > 20):
		return {"error": "panel %s: \"pages\" must be a list of up to %d tab names, each 1 to 20 characters" % [id, MAX_PAGES]}
	if not panel["pages"].is_empty() and not panel["chrome"]:
		return {"error": "panel %s: \"pages\" needs \"chrome\": true (the tabs sit under the title)" % id}
	panel["page"] = data.get("page", panel["pages"][0] if not panel["pages"].is_empty() else "")
	if not panel["pages"].is_empty() and not panel["page"] in panel["pages"]:
		return {"error": "panel %s: \"page\" must be one of its pages %s" % [id, panel["pages"]]}
	panel["visible"] = data.get("visible", false)
	if typeof(panel["visible"]) != TYPE_BOOL:
		return {"error": "panel %s: \"visible\" must be true or false" % id}
	panel["toggle"] = data.get("toggle", "")
	if not (panel["toggle"] == "" or _good_id(panel["toggle"])):
		return {"error": "panel %s: \"toggle\" must be an action's name (controls_status lists them), or \"\" for none" % id}
	panel["layout"] = data.get("layout", "free")
	if not panel["layout"] in LAYOUTS:
		return {"error": "panel %s: \"layout\" must be free (each element at its \"at\"), grid (buttons in rows), or column or row (elements flow, no \"at\" needed)" % id}
	if panel["layout"] == "grid":
		var columns = data.get("columns", 4)
		if typeof(columns) not in [TYPE_INT, TYPE_FLOAT] or columns < 1 or columns > 20:
			return {"error": "panel %s: \"columns\" must be 1 to 20" % id}
		panel["columns"] = int(columns)
		var cell = data.get("cell", [0.14, 0.07])
		if not _numbers(cell, 2, 0.01, 1.0):
			return {"error": "panel %s: \"cell\" must be [width, height] of each button in metres, 0.01 to 1" % id}
		panel["cell"] = cell
	var elements = data.get("elements", [])
	if typeof(elements) != TYPE_ARRAY or elements.size() > MAX_ELEMENTS:
		return {"error": "panel %s: \"elements\" must be a list of up to %d elements" % [id, MAX_ELEMENTS]}
	panel["elements"] = []
	var seen := {}
	for item in elements:
		if typeof(item) != TYPE_DICTIONARY:
			return {"error": "panel %s: an element isn't an object: %s" % [id, JSON.stringify(item)]}
		var checked := _check_element(item, panel, check_actions)
		if checked.has("error"):
			return {"error": "panel %s, element %s: %s" % [id, JSON.stringify(item.get("id")), checked["error"]]}
		if checked["element"].has("page") and not checked["element"]["page"] in panel["pages"]:
			return {"error": "panel %s, element %s: \"page\" must be one of the panel's pages %s" % [id, checked["element"]["id"], panel["pages"]]}
		for element in _flat([checked["element"]]):
			if seen.has(element["id"]):
				return {"error": "panel %s: two elements are called \"%s\"" % [id, element["id"]]}
			seen[element["id"]] = true
		panel["elements"].append(checked["element"])
	if seen.size() > MAX_ELEMENTS:
		return {"error": "panel %s: more than %d elements" % [id, MAX_ELEMENTS]}
	return {"panel": panel}


# What would be wrong with a panel, without adding it ("" if nothing): a
# module that gathers others' parts (settings.gd) checks each part alone,
# so one bad part can't stop the whole window.
func check_panel(data: Dictionary) -> String:
	return _check_panel(data, false, true).get("error", "")


func _check_element(data: Dictionary, panel: Dictionary, check_actions: bool, depth := 0) -> Dictionary:
	var type = data.get("type")
	if not type in ELEMENT_TYPES:
		return {"error": "\"type\" must be one of %s" % [ELEMENT_TYPES]}
	if not _good_id(data.get("id")):
		return {"error": "\"id\" must be a name of 1 to 40 letters, digits and _"}
	var fields := {
		"text": ["type", "id", "at", "width", "text", "font_size", "color", "mono", "align", "source"],
		"button": ["type", "id", "at", "size", "label", "action", "color", "clear_input"],
		"input": ["type", "id", "at", "width", "font_size", "color", "prompt", "max_length"],
		"box": ["type", "id", "at", "size", "color"],
		"toggle": ["type", "id", "at", "size", "label", "action", "color", "on"],
		"slider": ["type", "id", "at", "size", "label", "action", "color", "min", "max", "step", "value"],
		"row": ["type", "id", "children", "gap"],
		"column": ["type", "id", "children", "gap"],
		"grid": ["type", "id", "children", "gap", "columns"],
	}
	fields["text"].append_array(["scroll", "height", "select"])
	fields["button"].append_array(["open", "image", "preview"])
	for key in data:
		if not key in fields[type] and not key in ["page", "grow"]:
			return {"error": "unknown field \"%s\" for a %s (it has %s)" % [key, type, ", ".join(fields[type])]}
	var element := {"type": type, "id": data["id"]}
	if data.has("page"):
		if typeof(data["page"]) != TYPE_STRING:
			return {"error": "\"page\" must be the name of one of the panel's pages"}
		element["page"] = data["page"]
	if data.has("grow"):
		if typeof(data["grow"]) != TYPE_BOOL:
			return {"error": "\"grow\" (take the room left in its row) must be true or false"}
		element["grow"] = data["grow"]
	# In a row, column or grid, elements flow and have no "at".
	var flowing: bool = depth > 0 or panel["layout"] in ["column", "row"]
	if type in CONTAINERS:
		if not flowing:
			return {"error": "a %s goes in a panel with layout column or row, or inside another row, column or grid" % type}
		if depth >= MAX_DEPTH:
			return {"error": "rows, columns and grids go at most %d deep" % MAX_DEPTH}
		var gap = data.get("gap", GAP)
		if typeof(gap) not in [TYPE_INT, TYPE_FLOAT] or gap < 0.0 or gap > 0.2:
			return {"error": "\"gap\" must be 0 to 0.2 metres"}
		element["gap"] = float(gap)
		if type == "grid":
			element["columns"] = data.get("columns", 3)
			if typeof(element["columns"]) not in [TYPE_INT, TYPE_FLOAT] or element["columns"] < 1 or element["columns"] > 20:
				return {"error": "\"columns\" must be 1 to 20"}
			element["columns"] = int(element["columns"])
		var children = data.get("children", [])
		if typeof(children) != TYPE_ARRAY:
			return {"error": "\"children\" must be a list of elements"}
		element["children"] = []
		for child in children:
			if typeof(child) != TYPE_DICTIONARY:
				return {"error": "a child isn't an element: %s" % JSON.stringify(child).left(100)}
			var checked := _check_element(child, panel, check_actions, depth + 1)
			if checked.has("error"):
				return {"error": "in %s: element %s: %s" % [data["id"], JSON.stringify(child.get("id")), checked["error"]]}
			element["children"].append(checked["element"])
		return {"element": element}
	var in_grid: bool = panel["layout"] == "grid" and type == "button"
	if flowing:
		pass
	elif not in_grid or data.has("at"):
		element["at"] = data.get("at", [0, 0])
		if not _numbers(element["at"], 2, -3.0, 3.0):
			return {"error": "\"at\" must be [x, y] in metres from the panel's centre, -3 to 3"}
	if type in ["text", "input"]:
		element["width"] = data.get("width", 0.5)
		if typeof(element["width"]) not in [TYPE_INT, TYPE_FLOAT] or element["width"] < 0.02 or element["width"] > 3.0:
			return {"error": "\"width\" must be 0.02 to 3 metres"}
		element["font_size"] = data.get("font_size", 32)
		if typeof(element["font_size"]) not in [TYPE_INT, TYPE_FLOAT] or element["font_size"] < 8 or element["font_size"] > 200:
			return {"error": "\"font_size\" must be 8 to 200"}
		element["font_size"] = int(element["font_size"])
	if type in ["button", "box", "toggle", "slider"] and not in_grid:
		element["size"] = data.get("size", [0.3, 0.06] if type == "slider" else [0.14, 0.07])
		if not _numbers(element["size"], 2, 0.005, 3.0):
			return {"error": "\"size\" must be [width, height] in metres, 0.005 to 3"}
	# No colour means the theme's colour for the type (and so does the
	# colour every element used to be saved with before there was a theme).
	if data.has("color") and data["color"] != OLD_DEFAULT_COLORS.get(type, ""):
		if not _good_color(data["color"]):
			return {"error": "\"color\" must be a theme name (%s), a colour name or #rrggbb" % ", ".join(_color_names())}
		element["color"] = data["color"]
	match type:
		"text":
			element["text"] = data.get("text", "")
			if typeof(element["text"]) != TYPE_STRING or element["text"].length() > MAX_TEXT:
				return {"error": "\"text\" must be text of up to %d characters" % MAX_TEXT}
			element["mono"] = data.get("mono", false)
			if typeof(element["mono"]) != TYPE_BOOL:
				return {"error": "\"mono\" (monospace font) must be true or false"}
			element["align"] = data.get("align", "left")
			if not element["align"] in ALIGNS:
				return {"error": "\"align\" must be left, center or right"}
			if data.has("source"):
				var problem := _check_source(data["source"])
				if not problem.is_empty():
					return {"error": problem}
				element["source"] = data["source"]
			if data.has("scroll"):
				if typeof(data["scroll"]) != TYPE_BOOL:
					return {"error": "\"scroll\" (keep the newest lines in view) must be true or false"}
				element["scroll"] = data["scroll"]
			if data.has("select"):
				if typeof(data["select"]) != TYPE_BOOL:
					return {"error": "\"select\" (rows can be picked to copy) must be true or false"}
				element["select"] = data["select"]
			if data.has("height"):
				if typeof(data["height"]) not in [TYPE_INT, TYPE_FLOAT] or data["height"] < 0.01 or data["height"] > 3.0:
					return {"error": "\"height\" must be 0.01 to 3 metres"}
				element["height"] = float(data["height"])
		"button", "toggle", "slider":
			element["label"] = data.get("label")
			if typeof(element["label"]) != TYPE_STRING or element["label"].is_empty() or element["label"].length() > 40:
				return {"error": "\"label\" must be text of 1 to 40 characters"}
			if data.has("open"):
				if not _good_id(data["open"]):
					return {"error": "\"open\" must be the id_panel of the menu it opens"}
				element["open"] = data["open"]
			if not (data.has("open") and not data.has("action")):
				var problem := _check_action(data.get("action"), check_actions)
				if not problem.is_empty():
					return {"error": problem}
				element["action"] = data["action"]
			if type == "toggle":
				element["on"] = data.get("on", false)
				if typeof(element["on"]) != TYPE_BOOL:
					return {"error": "\"on\" must be true or false"}
			if type == "slider":
				for key in [["min", 0.0], ["max", 1.0], ["step", 0.0]]:
					element[key[0]] = data.get(key[0], key[1])
					if typeof(element[key[0]]) not in [TYPE_INT, TYPE_FLOAT] or absf(element[key[0]]) > 1e6:
						return {"error": "\"%s\" must be a number" % key[0]}
					element[key[0]] = float(element[key[0]])
				if element["max"] <= element["min"] or element["step"] < 0.0:
					return {"error": "a slider needs min below max, and a step of 0 (none) or more"}
				element["value"] = data.get("value", element["min"])
				if typeof(element["value"]) not in [TYPE_INT, TYPE_FLOAT]:
					return {"error": "\"value\" must be a number"}
				element["value"] = clampf(element["value"], element["min"], element["max"])
			if data.has("image"):
				if type != "button" or not _good_image_path(data["image"]):
					return {"error": "\"image\" must be a .png, .jpg or .webp file in the Slopitect folder (%s/...) or user://" % _slopitect_home()}
				element["image"] = data["image"]
			if data.has("preview"):
				var preview = data["preview"]
				if type != "button" or typeof(preview) != TYPE_DICTIONARY or preview.size() != 2 or not _good_id(preview.get("module")) \
						or typeof(preview.get("id")) != TYPE_STRING or preview["id"].is_empty() or preview["id"].length() > 120 or "/" in preview["module"]:
					return {"error": "\"preview\" must be {\"module\": a module with preview(id), \"id\": text of 1 to 120 characters}"}
				element["preview"] = {"module": preview["module"], "id": preview["id"]}
			if data.has("clear_input"):
				if not _good_id(data["clear_input"]):
					return {"error": "\"clear_input\" must be the id of an input box on this panel"}
				element["clear_input"] = data["clear_input"]
		"input":
			element["prompt"] = data.get("prompt", "")
			if typeof(element["prompt"]) != TYPE_STRING or element["prompt"].length() > 20:
				return {"error": "\"prompt\" must be text of up to 20 characters"}
			element["max_length"] = data.get("max_length", MAX_INPUT)
			if typeof(element["max_length"]) not in [TYPE_INT, TYPE_FLOAT] or element["max_length"] < 1 or element["max_length"] > MAX_INPUT:
				return {"error": "\"max_length\" must be 1 to %d" % MAX_INPUT}
			element["max_length"] = int(element["max_length"])
	return {"element": element}


# A command a button, toggle, slider or launcher tile may run.
func _check_action(action, check_exists: bool) -> String:
	if typeof(action) != TYPE_DICTIONARY or typeof(action.get("cmd")) != TYPE_STRING:
		return "\"action\" must be a command, like {\"cmd\": \"spawn\", \"shape\": \"box\"}"
	if check_exists and not action["cmd"] in _server.commands():
		return "\"action\" uses unknown cmd \"%s\"" % action["cmd"]
	if action["cmd"] in ["ui_press", "ui_slide"]:
		return "a button can't press another button"
	if action["cmd"].ends_with("_config"):
		return "settings (%s) can only be changed from the PC, not by a button" % action["cmd"]
	return ""


func _check_source(source) -> String:
	if typeof(source) != TYPE_DICTIONARY or typeof(source.get("cmd")) != TYPE_STRING:
		return "\"source\" must be {\"cmd\": a read-only command, optional field, last, chars, empty}"
	for key in source:
		if not key in ["cmd", "field", "last", "chars", "empty", "format"]:
			return "unknown \"source\" field \"%s\"" % key
	var cmd: String = source["cmd"]
	if not (cmd in SOURCE_COMMANDS or cmd.ends_with("_status") or cmd.ends_with("_list")):
		return "a \"source\" must be a read-only command (list, modules, or one ending in _status or _list), not \"%s\"" % cmd
	if source.has("field") and typeof(source["field"]) != TYPE_STRING:
		return "\"source\" field must be the name of a field in the command's reply"
	for key in [["last", 1, 50], ["chars", 10, 1000]]:
		if source.has(key[0]) and (typeof(source[key[0]]) not in [TYPE_INT, TYPE_FLOAT] or source[key[0]] < key[1] or source[key[0]] > key[2]):
			return "\"source\" %s must be %d to %d" % key
	if source.has("empty") and (typeof(source["empty"]) != TYPE_STRING or source["empty"].length() > 200):
		return "\"source\" empty must be text of up to 200 characters"
	if source.has("format") and not _good_id(source["format"]):
		return "\"source\" format must be the name of a module with format(value, source)"
	return ""


func _good_id(id) -> bool:
	if typeof(id) != TYPE_STRING or id.is_empty() or id.length() > 40:
		return false
	for ch in id:
		if not (ch == "_" or (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9")):
			return false
	return true


func _good_color(value) -> bool:
	return typeof(value) == TYPE_STRING and (value in _color_names() or Color.html_is_valid(value) \
		or Color.from_string(value, Color(-1, -1, -1)) != Color(-1, -1, -1))


func _color_names() -> Array:
	return DEFAULT_THEME.keys().filter(func(k): return not k in THEME_FONTS)


func _to_color(value: String) -> Color:
	if value in theme_values and not value in THEME_FONTS:
		return theme_values[value]
	return Color.html(value) if Color.html_is_valid(value) else Color.from_string(value, Color.WHITE)


func _theme_color(name: String) -> Color:
	return theme_values.get(name, Color.WHITE)


# An element's colour: its own, or its type's from the theme.
func _color_of(element: Dictionary) -> Color:
	return _to_color(element["color"]) if element.has("color") else _theme_color(TYPE_COLORS[element["type"]])


func _numbers(value, count: int, lo: float, hi: float) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != count:
		return false
	for n in value:
		if typeof(n) not in [TYPE_INT, TYPE_FLOAT] or n < lo or n > hi:
			return false
	return true


func _index_of(id_panel: String) -> int:
	for i in panels.size():
		if panels[i]["id_panel"] == id_panel:
			return i
	return -1


func _element(id_panel: String, id_element: String) -> Dictionary:
	var index := _index_of(id_panel)
	return {} if index == -1 else _find_in(panels[index]["elements"], id_element)


# Every element, including those inside rows, columns and grids.
func _flat(elements: Array) -> Array:
	var all := []
	for element in elements:
		all.append(element)
		if element.has("children"):
			all.append_array(_flat(element["children"]))
	return all


func _find_in(elements: Array, id_element: String) -> Dictionary:
	for element in _flat(elements):
		if element["id"] == id_element:
			return element
	return {}


func _remove_in(elements: Array, id_element: String) -> bool:
	for i in elements.size():
		if elements[i]["id"] == id_element:
			elements.remove_at(i)
			return true
		if elements[i].has("children") and _remove_in(elements[i]["children"], id_element):
			return true
	return false


# --- Drawing -------------------------------------------------------------------------
# Each panel is drawn the way the vrui draft drew its windows: a 2D picture
# made of Godot's own panels and labels, in a SubViewport, shown on a flat
# quad, with one box for the pointer to hit. The picture is drawn again only
# when something on it changes (_redraw), never every frame, so a window that
# isn't changing costs nothing on the Quest 1. The pointer finds the element
# under the dot from where that element sits in the picture (_control_at),
# so nothing in the picture reads the controllers.

func _drop_holder(id_panel: String) -> void:
	if _holders.has(id_panel):
		var holder: Node3D = _holders[id_panel]
		if _pop != null and is_instance_valid(_pop) and holder.is_ancestor_of(_pop):
			_drop_pop()  # the model goes back to be kept, not freed with the window
		_holders.erase(id_panel)
		holder.get_parent().remove_child(holder)
		holder.queue_free()
	_views.erase(id_panel)
	_windows_moving.erase(id_panel)
	if _pointing == id_panel:
		_pointing = ""
		_hovered = null


# Draws a panel from its data, replacing what was there.
# From the top: the title bar (chrome), the tabs (pages), the launcher's
# tiles (apps), the elements, and a line for notices.
func _build(id_panel: String) -> void:
	var panel: Dictionary = panels[_index_of(id_panel)]
	var old_transform := Transform3D.IDENTITY
	var had_holder := _holders.has(id_panel)
	if had_holder:
		old_transform = _holders[id_panel].global_transform
	_drop_holder(id_panel)

	var holder := Node3D.new()
	holder.name = "Panel_" + id_panel
	_place_holder(holder, panel, had_holder, old_transform)
	_holders[id_panel] = holder
	holder.visible = panel["visible"]

	var viewport := SubViewport.new()
	viewport.name = "Picture"
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.gui_disable_input = true  # the pointer is worked out here, not by Godot's mouse
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	holder.add_child(viewport)
	var view := {"viewport": viewport, "controls": {}, "pointables": []}
	_views[id_panel] = view

	# The window: rounded, with an edge, like the vrui draft's.
	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := _to_color(panel["color"]) if panel.has("color") else _theme_color("panel")
	var frame_style := _box(Color(back, PANEL_ALPHA * panel["opacity"] / 100.0), PANEL_RADIUS, _theme_color("border"), BORDER, PADDING)
	frame.add_theme_stylebox_override("panel", frame_style)
	viewport.add_child(frame)
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", _px(GAP))
	frame.add_child(stack)
	var above := 0  # pixels of title, tabs and tiles above the elements
	var aside := 0  # pixels of sidebar left of them
	var sidebar: bool = panel["sidebar"] and not panel["pages"].is_empty()
	var beside: VBoxContainer = stack
	if panel["chrome"]:
		var bar := _title_bar(panel, view)
		stack.add_child(bar)
		above += int(bar.get_combined_minimum_size().y) + _px(GAP)
	if sidebar:
		# The tabs go down the left side, and the rest sits beside them.
		var split := HBoxContainer.new()
		split.mouse_filter = Control.MOUSE_FILTER_IGNORE
		split.add_theme_constant_override("separation", _px(GAP) * 2)
		stack.add_child(split)
		var side := _tabs(panel, view)
		split.add_child(side)
		aside = int(side.get_combined_minimum_size().x) + _px(GAP) * 2
		beside = VBoxContainer.new()
		beside.mouse_filter = Control.MOUSE_FILTER_IGNORE
		beside.add_theme_constant_override("separation", _px(GAP))
		split.add_child(beside)
	elif not panel["pages"].is_empty():
		var tabs := _tabs(panel, view)
		stack.add_child(tabs)
		above += int(tabs.get_combined_minimum_size().y) + _px(GAP)
	var tiles := _app_tiles(panel, view) if panel["apps"] else null
	if tiles != null:
		beside.add_child(tiles)
		above += int(tiles.get_combined_minimum_size().y) + _px(GAP)
	var content := _content(panel, view)
	beside.add_child(content)
	var notice := _label("", theme_values["font_small"], _theme_color("notice"), false, "center")
	notice.custom_minimum_size.y = _font_px(theme_values["font_small"]) * 1.4
	notice.clip_text = true
	stack.add_child(notice)
	view["notice"] = notice
	view["frame_style"] = frame_style
	if focused_window() == id_panel:
		frame_style.border_color = _theme_color("accent")
		frame_style.set_border_width_all(maxi(2, _px(BORDER * 2.0)))

	var px := frame.get_combined_minimum_size().ceil()
	px.x = maxf(px.x, 16.0)
	px.y = maxf(px.y, 16.0)
	frame.size = px
	viewport.size = Vector2i(px)

	# Where the panel's own (0, 0) sits in the picture: the centre of its
	# background for panels laid out by "at", the middle otherwise.
	var origin := px / 2.0
	if view.has("origin"):
		var inner := px.x - 2 * _px(PADDING) - aside
		var content_x := _px(PADDING) + aside + (inner - content.custom_minimum_size.x) / 2.0
		origin = Vector2(content_x, _px(PADDING) + above) + view["origin"]
	var scale := _scale_of(panel)
	var size_m := px / PX_PER_M * scale
	var offset := Vector3((px.x / 2.0 - origin.x) / PX_PER_M * scale, (origin.y - px.y / 2.0) / PX_PER_M * scale, 0)
	view["quad"] = size_m
	view["px"] = px

	var screen := MeshInstance3D.new()
	screen.name = "Screen"
	var quad := QuadMesh.new()
	quad.size = size_m
	screen.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	material.albedo_texture = viewport.get_texture()
	screen.material_override = material
	screen.position = offset
	holder.add_child(screen)

	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = UI_LAYER
	body.collision_mask = 0
	body.set_meta("panel", id_panel)
	body.position = offset
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size_m.x, size_m.y, 0.004)
	shape.shape = box
	body.add_child(shape)
	holder.add_child(body)

	_set_pointable(holder, panel["visible"])
	if panel["visible"]:
		_since_poll = POLL_SECONDS


func _place_holder(holder: Node3D, panel: Dictionary, had_holder: bool, old_transform: Transform3D) -> void:
	match panel["place"]:
		"wrist":
			# On the back of the left wrist, tilted to face you when you look at it.
			holder.position = Vector3(0.0, 0.03, 0.08)
			holder.rotation_degrees = Vector3(-60.0, 0.0, 0.0)
			_left.add_child(holder)
		"hand":
			# Held by a controller, where its position and rotation say
			# (relative to the controller), like the vrui draft's hand window.
			var p: Array = panel["position"]
			var r: Array = panel["rotation"]
			holder.position = Vector3(p[0], p[1], p[2])
			holder.rotation_degrees = Vector3(r[0], r[1], r[2])
			(_left if panel["hand"] == "left" else _right).add_child(holder)
		"world":
			add_child(holder)
			var p: Array = panel["position"]
			var r: Array = panel["rotation"]
			holder.global_position = Vector3(p[0], p[1], p[2])
			holder.global_rotation_degrees = Vector3(r[0], r[1], r[2])
		_:
			add_child(holder)
			if had_holder:
				holder.global_transform = old_transform  # a front panel stays where it opened


# The title bar: a back arrow when another menu opened this one, the title,
# and a close x. Pull the trigger on the bar and move to carry the window.
func _title_bar(panel: Dictionary, view: Dictionary) -> Control:
	var id_panel: String = panel["id_panel"]
	var bar := PanelContainer.new()
	bar.custom_minimum_size.y = _px(TITLE_BAR)
	_pointable(view, bar, id_panel, "", "title", "", _theme_color("title_bar"), BUTTON_RADIUS)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", _px(GAP))
	bar.add_child(row)
	var side := Vector2(_px(TITLE_BAR) * 0.8, _px(TITLE_BAR) * 0.8)
	if _openers.has(id_panel):
		row.add_child(_small_button(view, id_panel, "back", "<", side, _theme_color("button")))
	var title := _label(panel["title"], theme_values["font_title"], _theme_color("title"), false, "left")
	_one_line(title, 0.0)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(title)
	# "...": its Size and Opacity window.
	if id_panel != LOOK:
		row.add_child(_small_button(view, id_panel, "look", "...", Vector2(side.x * 1.2, side.y), _theme_color("button")))
	# Pin: lit when the window stays where you put it.
	var pin := _small_button(view, id_panel, "pin", "Pin", Vector2(side.x * 1.6, side.y), _theme_color("accent") if panel["keep_place"] else _theme_color("button"))
	row.add_child(pin)
	var close := _small_button(view, id_panel, "close", "x", side, _theme_color("button"))
	close.set_meta("hover", _theme_color("danger"))
	row.add_child(close)
	return bar


func _small_button(view: Dictionary, id_panel: String, kind: String, text: String, size: Vector2, color: Color) -> Control:
	var button := PanelContainer.new()
	button.custom_minimum_size = size
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pointable(view, button, id_panel, "", kind, "", color, BUTTON_RADIUS)
	var label := _label(text, theme_values["font_title"], _theme_color("text"), false, "center")
	_one_line(label, size.x - 2 * _px(BUTTON_PADDING))
	button.add_child(label)
	return button


# The tabs: across under the title, or down the left side ("sidebar"),
# where each is a bigger button and the one you're on is lit.
func _tabs(panel: Dictionary, view: Dictionary) -> Control:
	var side: bool = panel["sidebar"]
	var row: BoxContainer = VBoxContainer.new() if side else HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", _px(GAP))
	for page in panel["pages"]:
		var color := _theme_color("accent") if page == panel["page"] else _theme_color("button")
		var tab := PanelContainer.new()
		if side:
			tab.custom_minimum_size = Vector2(_px(SIDEBAR_WIDTH), _px(TAB_BAR * 1.35))
		else:
			tab.custom_minimum_size = Vector2(_px(0.08), _px(TAB_BAR))
			tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_pointable(view, tab, panel["id_panel"], "", "tab", page, color, BUTTON_RADIUS)
		var label := _label(page, theme_values["font_body"] if side else theme_values["font_small"], _theme_color("text"), false, "left" if side else "center")
		_one_line(label, 0.0)
		tab.add_child(label)
		row.add_child(tab)
	return row


# The launcher's tiles, in rows above the panel's own elements. They share
# the panel's width (its "size") between them; a panel without one gets
# tiles APP_CELL wide. With a sidebar (Home) only the section shown has its
# tiles, bigger and four to a row, under its search box and a Recent row;
# while something is typed in the search box, the tiles of every section
# whose name has it in are shown instead. Tiles keep the order you dragged
# them into ("order").
func _app_tiles(panel: Dictionary, view: Dictionary) -> Control:
	var id_panel: String = panel["id_panel"]
	var sidebar: bool = panel["sidebar"] and not panel["pages"].is_empty()
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", _px(GAP))
	var search := _find_in(panel["elements"], SEARCH)
	var query := ""
	if _is_search(panel, search):
		box.add_child(_control_for(id_panel, search, view, Vector2.ZERO))
		query = String(_inputs.get(id_panel + "/" + SEARCH, "")).strip_edges().to_lower()
	var shown := _tiles_shown(panel)
	if not query.is_empty():
		if shown.is_empty():
			var none := _label("Nothing called \"%s\"" % query, theme_values["font_body"], _theme_color("muted"), false, "left")
			box.add_child(none)
			return box
	elif sidebar:
		var ids := _apps.map(func(a): return a["id"])
		var recent: Array = panel.get("recent", []).filter(func(i): return i in ids)
		if not recent.is_empty():
			box.add_child(_label("Recent", theme_values["font_small"], _theme_color("muted"), false, "left"))
			var row := _tile_grid(HOME_COLUMNS, true)
			for id_app in recent:
				row.add_child(_tile(view, id_panel, _apps[ids.find(id_app)], HOME_CELL, "recent"))
			box.add_child(row)
	if shown.is_empty():
		return box if box.get_child_count() > 0 else null
	var grid := _tile_grid(HOME_COLUMNS if sidebar else mini(shown.size(), APP_COLUMNS), sidebar)
	var cell := HOME_CELL if sidebar else APP_CELL
	if panel.has("size") and not sidebar:
		cell.x = (panel["size"][0] - GAP * (grid.columns - 1)) / grid.columns
	for app in shown:
		grid.add_child(_tile(view, id_panel, app, cell, "app"))
	box.add_child(grid)
	view["apps"] = grid
	return box


func _tile_grid(columns: int, sidebar: bool) -> GridContainer:
	var grid := GridContainer.new()
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.columns = columns
	grid.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if sidebar else Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", _px(GAP))
	grid.add_theme_constant_override("v_separation", _px(GAP))
	return grid


# One tile: lit while its window is open. kind "app" (in its section, can
# be dragged) or "recent" (the Recent row).
func _tile(view: Dictionary, id_panel: String, app: Dictionary, cell: Vector2, kind: String) -> Control:
	var tile := PanelContainer.new()
	tile.name = ("App_" if kind == "app" else "Recent_") + app["id"]
	tile.custom_minimum_size = (cell * PX_PER_M).floor()
	_pointable(view, tile, id_panel, "", kind, app["id"], _theme_color("accent") if app_open(app["id"]) else _theme_color("button"), BUTTON_RADIUS)
	var label := _label(app["label"], theme_values["font_body"], _theme_color("text"), false, "center")
	_one_line(label, tile.custom_minimum_size.x - 2 * _px(BUTTON_PADDING))
	tile.add_child(label)
	return tile


# The tiles a launcher shows now, in its order: what the search finds, or
# the section shown (all of them without a sidebar).
func _tiles_shown(panel: Dictionary) -> Array:
	var query := ""
	if _is_search(panel, _find_in(panel["elements"], SEARCH)):
		query = String(_inputs.get(panel["id_panel"] + "/" + SEARCH, "")).strip_edges().to_lower()
	var shown := _apps
	if not query.is_empty():
		shown = _apps.filter(func(app): return query in app["label"].to_lower())
	elif panel["sidebar"] and not panel["pages"].is_empty():
		shown = _apps.filter(func(app): return app["group"] == panel["page"])
	var order: Array = panel.get("order", [])
	if order.is_empty():
		return shown
	var keyed := []
	for i in shown.size():
		var at := order.find(shown[i]["id"])
		keyed.append([at if at != -1 else MAX_ORDER + i, shown[i]])  # tiles not dragged yet go after, as they were
	keyed.sort_custom(func(x, y): return x[0] < y[0])
	return keyed.map(func(k): return k[1])


func _is_search(panel: Dictionary, element: Dictionary) -> bool:
	return panel["apps"] and element.get("id", "") == SEARCH and element.get("type", "") == "input" and not element.has("page")


# What's typed in a launcher's search box changed: its tiles follow.
func _input_changed(key: String) -> void:
	var parts := key.split("/")
	if parts.size() == 2 and parts[1] == SEARCH:
		var index := _index_of(parts[0])
		if index != -1 and panels[index]["apps"]:
			_build(parts[0])


# Closing a launcher empties its search, so it opens on its sections again.
func _clear_search(panel: Dictionary) -> void:
	var key: String = panel["id_panel"] + "/" + SEARCH
	if not String(_inputs.get(key, "")).is_empty():
		_inputs[key] = ""
		_build(panel["id_panel"])
	if _focus == key:
		_focus = ""
		focus_changed.emit()


# A tile was opened (or its command run): first in Home's Recent row.
func _used(id_app: String) -> void:
	var index := _index_of(HOME)
	if index == -1 or not panels[index]["apps"]:
		return
	var recent: Array = panels[index].get("recent", []).filter(func(i): return i != id_app)
	recent.push_front(id_app)
	recent = recent.slice(0, RECENT_MAX)
	if recent == panels[index].get("recent", []):
		return
	panels[index]["recent"] = recent
	_save()
	if panels[index]["visible"]:
		_build(HOME)


# A tile dragged onto another (or ui_move_tile) takes that one's place in
# what the launcher shows; the others move up or down one. Returns "" or
# what's wrong.
func _move_tile(id_panel: String, id_app: String, to: String) -> String:
	var index := _index_of(id_panel)
	if index == -1 or not panels[index]["apps"]:
		return "no launcher \"%s\"" % id_panel
	var panel: Dictionary = panels[index]
	if not String(_inputs.get(id_panel + "/" + SEARCH, "")).strip_edges().is_empty():
		return "clear the search first: tiles move within their section"
	var ids: Array = _tiles_shown(panel).map(func(a): return a["id"])
	if not id_app in ids or not to in ids:
		return "\"%s\" and \"%s\" must both be tiles in the section shown (ui_apps lists them)" % [id_app, to]
	if id_app == to:
		return ""
	var at := ids.find(to)
	ids.erase(id_app)
	ids.insert(at, id_app)
	var old: Array = panel.get("order", [])
	panel["order"] = (ids + old.filter(func(i): return not i in ids)).slice(0, MAX_ORDER)
	_save()
	_build(id_panel)
	_sound("click")
	_pulse(0.4, 0.03)
	return ""


func _move_tile_command(request: Dictionary) -> Dictionary:
	var id_panel := str(request.get("id_panel", HOME))
	var problem := _move_tile(id_panel, str(request.get("id", "")), str(request.get("to", "")))
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	return {"ok": true, "tiles": _tiles_shown(panels[_index_of(id_panel)]).map(func(a): return a["id"])}


# --- A window's own size and opacity ---------------------------------------------------

func _scale_of(panel: Dictionary) -> float:
	return panel["scale"] * panel["zoom"] / 100.0


# The "..." on a window's title bar: a small window with its Size and
# Opacity sliders and Reset, in front of you.
func _open_look(target: String) -> Dictionary:
	var index := _index_of(target)
	if index == -1 or target == LOOK:
		return {"ok": false, "error": "no window \"%s\" (ui_list shows them)" % target}
	var panel: Dictionary = panels[index]
	var width := 0.36
	var data := {"id_panel": LOOK, "title": "Window look", "place": "front", "distance": 0.45, "height": -0.3,
		"chrome": true, "focusable": false, "layout": "column", "elements": [
			{"type": "text", "id": "name", "text": panel["title"].left(40), "width": width, "font_size": 28, "color": "muted"},
			{"type": "slider", "id": "size", "label": "Size", "min": ZOOM_RANGE[0], "max": ZOOM_RANGE[1], "step": 10, "value": panel["zoom"],
				"size": [width, 0.06], "action": {"cmd": "ui_window", "id_panel": target, "size": "{value}"}},
			{"type": "slider", "id": "opacity", "label": "Opacity", "min": OPACITY_RANGE[0], "max": OPACITY_RANGE[1], "step": 5, "value": panel["opacity"],
				"size": [width, 0.06], "action": {"cmd": "ui_window", "id_panel": target, "opacity": "{value}"}},
			{"type": "button", "id": "reset", "label": "Reset", "size": [width, 0.06], "action": {"cmd": "ui_window", "id_panel": target, "reset": true}},
		]}
	var checked := _check_panel(data, false, false)
	if checked.has("error"):
		return {"ok": false, "error": checked["error"]}
	var at := _index_of(LOOK)
	if at == -1:
		if panels.size() >= MAX_PANELS:
			return {"ok": false, "error": "there are already %d panels, the most allowed" % MAX_PANELS}
		panels.append(checked["panel"])
		at = panels.size() - 1
	else:
		checked["panel"]["visible"] = panels[at]["visible"]
		panels[at] = checked["panel"]
	_look_target = target
	_build(LOOK)
	_set_visible(panels[at], true)
	return {"ok": true, "window": LOOK}


func _window_command(request: Dictionary) -> Dictionary:
	var id_panel := str(request.get("id_panel", ""))
	var index := _index_of(id_panel)
	if index == -1 or id_panel == LOOK:
		return {"ok": false, "error": "no window \"%s\" (ui_list shows them)" % id_panel}
	if request.get("look", false) == true:
		return _open_look(id_panel)
	var changed := {}
	if request.get("reset", false) == true:
		changed = {"zoom": 100, "opacity": 100}
	for key in [["size", "zoom", ZOOM_RANGE], ["opacity", "opacity", OPACITY_RANGE]]:
		if request.has(key[0]):
			var percent = request[key[0]]
			if typeof(percent) not in [TYPE_INT, TYPE_FLOAT] or percent < key[2][0] or percent > key[2][1]:
				return {"ok": false, "error": "\"%s\" must be %d to %d (percent)" % [key[0], key[2][0], key[2][1]]}
			changed[key[1]] = int(roundf(percent))
	if changed.is_empty():
		return {"ok": false, "error": "ui_window needs size, opacity, reset or look"}
	var panel: Dictionary = panels[index]
	for key in changed:
		panel[key] = changed[key]
	_save()
	_build(id_panel)
	# Its Size and Opacity window shows the new values.
	var look := _index_of(LOOK)
	if look != -1 and _look_target == id_panel:
		_find_in(panels[look]["elements"], "size")["value"] = panel["zoom"]
		_find_in(panels[look]["elements"], "opacity")["value"] = panel["opacity"]
		if request.get("reset", false) == true:
			_build(LOOK)
	return {"ok": true, "size": panel["zoom"], "opacity": panel["opacity"]}


# The panel's elements: placed by their "at" (layout free or grid, as panels
# always were), or flowing in a column or row (layout column or row), where
# rows, columns and grids of elements can sit inside each other.
func _content(panel: Dictionary, view: Dictionary) -> Control:
	var id_panel: String = panel["id_panel"]
	var shown: Array = panel["elements"].filter(func(e): return (not e.has("page") or e["page"] == panel["page"]) and not _is_search(panel, e))
	if panel["layout"] in ["column", "row"]:
		var flow: BoxContainer = VBoxContainer.new() if panel["layout"] == "column" else HBoxContainer.new()
		flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flow.add_theme_constant_override("separation", _px(GAP))
		if panel.has("size"):
			flow.custom_minimum_size = Vector2(panel["size"][0], panel["size"][1]) * PX_PER_M
		for element in shown:
			flow.add_child(_control_for(id_panel, element, view, Vector2.ZERO))
		return flow

	# Placed by "at": the content is the box round the background and every
	# element, in metres from the panel's centre (y up).
	var placed := []  # [element, at, size]
	var grid_buttons: Array = panel["elements"].filter(func(e): return e["type"] == "button" and not e.has("at"))
	var grid_index := 0
	# Without a "size" the panel is as big as its elements, wherever they
	# sit (not stretched to take in its (0, 0) as well).
	var left := INF
	var right := -INF
	var top := -INF
	var bottom := INF
	if panel.has("size"):
		left = -panel["size"][0] / 2.0
		right = -left
		top = panel["size"][1] / 2.0
		bottom = -top
	# Buttons with no "at" sit in a grid of "columns". In a panel with a
	# "size" the grid fills its width and sits in its middle; otherwise each
	# button is "cell" big and the first row is at the centre.
	var cell_size: Array = panel.get("cell", [0.14, 0.07])
	var cell := Vector2(cell_size[0], cell_size[1])
	var per_row: int = clampi(panel.get("columns", 4), 1, maxi(1, grid_buttons.size()))
	var cell_gap := cell.y * 0.25
	var first_row := 0.0
	if panel.has("size") and not grid_buttons.is_empty():
		cell.x = (panel["size"][0] - cell_gap * (per_row - 1)) / per_row
		var rows := ceili(grid_buttons.size() / float(per_row))
		first_row = (rows * cell.y + (rows - 1) * cell_gap) / 2.0 - cell.y / 2.0
	for element in panel["elements"]:
		var at := Vector2.ZERO
		var size := Vector2.ZERO
		if element.has("at"):
			at = Vector2(element["at"][0], element["at"][1])
		if element["type"] == "button" and not element.has("at"):
			var row := grid_index / per_row
			var in_row := mini(per_row, grid_buttons.size() - row * per_row)
			var col := grid_index % per_row
			at = Vector2((col - (in_row - 1) / 2.0) * (cell.x + cell_gap), first_row - row * (cell.y + cell_gap))
			size = cell
			grid_index += 1
		elif element.has("size"):
			size = Vector2(element["size"][0], element["size"][1])
		elif element["type"] == "input":
			size = Vector2(element["width"], element["font_size"] * TEXT_PIXEL * 1.6)
		var box := Rect2(at.x - size.x / 2.0, at.y - size.y / 2.0, size.x, size.y)
		if element["type"] == "text":
			# "at" is the top-centre of a block of text "width" wide, one line
			# or "height" tall.
			var tall: float = element.get("height", element["font_size"] * TEXT_PIXEL * 1.4)
			box = Rect2(at.x - element["width"] / 2.0, at.y - tall, element["width"], tall)
		left = minf(left, box.position.x)
		right = maxf(right, box.end.x)
		bottom = minf(bottom, box.position.y)
		top = maxf(top, box.end.y)
		if not element.has("page") or element["page"] == panel["page"]:
			placed.append([element, box])
	if left > right:  # no elements
		left = 0.0
		right = 0.0
		top = 0.0
		bottom = 0.0
	var area := Control.new()
	area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	area.clip_contents = true
	area.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	area.custom_minimum_size = Vector2(right - left, top - bottom) * PX_PER_M
	for item in placed:
		var box: Rect2 = item[1]
		var control := _control_for(id_panel, item[0], view, box.size * PX_PER_M)
		control.position = Vector2(box.position.x - left, top - box.end.y) * PX_PER_M
		if item[0]["type"] == "text" and not item[0].has("height"):
			# Text runs on down the panel, as Label3D text did; it's cut off
			# at the bottom of the panel.
			control.size = Vector2(box.size.x * PX_PER_M, (top - bottom) * PX_PER_M - control.position.y)
			control.clip_text = true
		else:
			control.size = box.size * PX_PER_M
		area.add_child(control)
	view["origin"] = Vector2(-left, top) * PX_PER_M
	return area


# One element as a Control. `size` is its size in pixels when it's placed by
# "at"; in a row or column it takes its own "size" (or what it needs).
func _control_for(id_panel: String, element: Dictionary, view: Dictionary, size: Vector2) -> Control:
	var control: Control
	var own := Vector2(element["size"][0], element["size"][1]) * PX_PER_M if element.has("size") else Vector2.ZERO
	if size == Vector2.ZERO:
		size = own
	var color := _color_of(element) if TYPE_COLORS.has(element["type"]) else Color.TRANSPARENT
	match element["type"]:
		"text":
			var label := _label(element["text"] if not element.has("source") else element["source"].get("empty", ""), element["font_size"], color, element["mono"], element["align"])
			label.text = _live_text.get(id_panel + "/" + element["id"], label.text)
			label.custom_minimum_size.x = element["width"] * PX_PER_M
			# Wrapped text measures its height at its width; until the layout
			# runs it has none and would count a line per letter.
			label.size.x = label.custom_minimum_size.x
			if element.has("height"):
				label.custom_minimum_size.y = element["height"] * PX_PER_M
				label.clip_text = true
			if element.get("scroll", false):
				label.clip_text = true
				label.resized.connect(func(): _fit_scroll(id_panel, element["id"]))
			control = label
		"button":
			control = PanelContainer.new()
			_pointable(view, control, id_panel, element["id"], "element", "", color, BUTTON_RADIUS)
			var pictured: bool = element.has("image") or element.has("preview")
			var font := _button_font(size) if not pictured else mini(_button_font(size), theme_values["font_small"])
			var label := _label(element["label"], font, _theme_color("text"), false, "center")
			_one_line(label, size.x - 2 * _px(BUTTON_PADDING) if size.x > 0.0 else 0.0)
			if pictured:
				# The picture fills what the label leaves; until its file is
				# there (a thumbnail still downloading) the space stays empty.
				var stack := VBoxContainer.new()
				stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
				stack.add_theme_constant_override("separation", _px(BUTTON_PADDING) / 2)
				var picture := TextureRect.new()
				picture.name = "Image"
				picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
				picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				picture.size_flags_vertical = Control.SIZE_EXPAND_FILL
				if element.has("image"):
					picture.texture = _image(element["image"])
					picture.set_meta("image", element["image"])
				if element.has("preview"):
					# Its 3D picture once drawn (the image until then), and the
					# model that lifts out when pointed at.
					var key := _preview_key(element["preview"])
					control.set_meta("preview", key)
					if _previews.get(key) != null:
						picture.texture = _previews[key]
					else:
						_queue_preview(key)
				stack.add_child(picture)
				stack.add_child(label)
				control.add_child(stack)
			else:
				control.add_child(label)
		"input":
			control = PanelContainer.new()
			_pointable(view, control, id_panel, element["id"], "element", "", _theme_color("input_bg"), BUTTON_RADIUS * 0.5)
			control.remove_meta("hover")  # an input box doesn't light up; the one being typed into has an edge
			control.set_meta("still", true)
			var text := _label("", element["font_size"], color, false, "left")
			text.name = "Text"
			text.clip_text = true
			control.add_child(text)
			if size == Vector2.ZERO:
				size = Vector2(element["width"], element["font_size"] * TEXT_PIXEL * 1.6) * PX_PER_M
				# In a row or column (no "at" to size it) a clipped label asks for
				# no height of its own, and would be squashed to nothing.
				text.custom_minimum_size.y = ceilf(_font_px(element["font_size"]) * 1.5)
		"box":
			control = Panel.new()
			control.mouse_filter = Control.MOUSE_FILTER_IGNORE
			control.add_theme_stylebox_override("panel", _box(color, BUTTON_RADIUS * 0.5))
		"toggle":
			# The label, and on the right a light that is lit while it's on.
			control = PanelContainer.new()
			_pointable(view, control, id_panel, element["id"], "element", "", color, BUTTON_RADIUS)
			var row := HBoxContainer.new()
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			control.add_child(row)
			var label := _label(element["label"], _button_font(size), _theme_color("text"), false, "left")
			_one_line(label, size.x - 2 * _px(BUTTON_PADDING) - _px(0.05) - _px(GAP) if size.x > 0.0 else 0.0)
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(label)
			var light := PanelContainer.new()
			light.name = "Light"
			light.mouse_filter = Control.MOUSE_FILTER_IGNORE
			light.custom_minimum_size = Vector2(_px(0.05), 0)
			light.add_child(_label("", theme_values["font_small"], _theme_color("text"), false, "center"))
			row.add_child(light)
			_show_toggle(control, element)
		"slider":
			# The label and value on top, the track below with its filled part
			# and a knob; the whole area takes the pointer.
			control = PanelContainer.new()
			_pointable(view, control, id_panel, element["id"], "element", "", _theme_color("button"), BUTTON_RADIUS)
			var inside := Control.new()
			inside.name = "Inside"
			inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
			control.add_child(inside)
			var label := _label("", theme_values["font_small"], _theme_color("text"), false, "left")
			label.name = "Label"
			inside.add_child(label)
			for part in [["Track", _theme_color("input_bg")], ["Fill", color], ["Knob", _theme_color("text")]]:
				var piece := Panel.new()
				piece.name = part[0]
				piece.mouse_filter = Control.MOUSE_FILTER_IGNORE
				piece.add_theme_stylebox_override("panel", _box(part[1], 0.003))
				inside.add_child(piece)
			inside.resized.connect(func(): _show_slider(control, _element(id_panel, element["id"]), element["value"], id_panel))
		"row", "column", "grid":
			var box: Container
			match element["type"]:
				"row":
					box = HBoxContainer.new()
				"column":
					box = VBoxContainer.new()
				_:
					box = GridContainer.new()
					box.columns = element["columns"]
			var gap := _px(element.get("gap", GAP))
			if box is BoxContainer:
				box.add_theme_constant_override("separation", gap)
			else:
				box.add_theme_constant_override("h_separation", gap)
				box.add_theme_constant_override("v_separation", gap)
			box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			for child in element["children"]:
				box.add_child(_control_for(id_panel, child, view, Vector2.ZERO))
			control = box
	control.name = "E_" + element["id"]
	control.custom_minimum_size = control.custom_minimum_size.max(size)
	if element.get("grow", false):
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view["controls"][element["id"]] = control
	if element["type"] == "input":
		_show_input_control(id_panel, element, control)
	return control


# Makes a Control something the pointer can hover and press.
func _pointable(view: Dictionary, control: Control, id_panel: String, id_element: String, kind: String, value: String, color: Color, radius: float) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := _box(color, radius, Color.TRANSPARENT, 0.0, BUTTON_PADDING)
	control.add_theme_stylebox_override("panel", style)
	control.set_meta("panel", id_panel)
	control.set_meta("element", id_element)
	control.set_meta("kind", kind)
	control.set_meta("value", value)
	control.set_meta("color", color)
	control.set_meta("hover", color.lightened(0.25))
	control.set_meta("style", style)
	view["pointables"].append(control)


# The element under a point in a panel's picture, or null.
func _control_at(id_panel: String, point: Vector2) -> Control:
	if not _views.has(id_panel):
		return null
	var list: Array = _views[id_panel]["pointables"]
	for i in range(list.size() - 1, -1, -1):
		var control: Control = list[i]
		if is_instance_valid(control) and control.is_visible_in_tree() and control.get_global_rect().has_point(point):
			return control
	return null


# Where a point in the world falls in a panel's picture, in pixels.
func _picture_point(id_panel: String, world: Vector3) -> Vector2:
	var view: Dictionary = _views[id_panel]
	var screen := _holders[id_panel].get_node("Screen") as Node3D
	var local := screen.global_transform.affine_inverse() * world
	var quad: Vector2 = view["quad"]
	var px: Vector2 = view["px"]
	return Vector2((local.x / quad.x + 0.5) * px.x, (0.5 - local.y / quad.y) * px.y)


# Draws a panel's picture once more, on the next frame.
func _redraw(id_panel: String) -> void:
	if _views.has(id_panel):
		(_views[id_panel]["viewport"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE


func _set_label_text(id_panel: String, id_element: String, text: String) -> void:
	var label := _find_node(id_panel, id_element) as Label
	if label and label.text != text:
		label.text = text
		_selection.erase(id_panel + "/" + id_element)  # its rows are other words now
		_fit_scroll(id_panel, id_element)
		_redraw(id_panel)


# A text with "scroll" shows its newest lines (or as far back as it's been
# scrolled), whatever its wrapped lines come to at its real width.
func _fit_scroll(id_panel: String, id_element: String) -> void:
	var label := _find_node(id_panel, id_element) as Label
	var element := _element(id_panel, id_element)
	if label == null or not element.get("scroll", false):
		return
	label.lines_skipped = 0
	# A row is the font's height plus the theme's line spacing.
	var spacing := label.get_theme_constant("line_spacing")
	var shown := maxi(1, int((label.size.y + spacing) / maxf(label.get_line_height() + spacing, 1.0)))
	var lines := label.get_line_count()
	var back := clampi(_scroll.get(id_panel + "/" + id_element, 0), 0, maxi(0, lines - shown))
	_scroll[id_panel + "/" + id_element] = back
	label.lines_skipped = maxi(0, lines - shown - back)
	label.max_lines_visible = shown
	_show_selection(id_panel, id_element)


# Scrolls a text element with "scroll": `lines` more goes back (older), less
# goes forward, 0 returns to the newest. Returns how far back it now is.
# Pointing at a window, the "turn" thumbstick's up and down scroll its text
# (up goes back to older lines): the text with "scroll" under the pointer,
# or the window's only one. Its left and right still turn you.
func _stick_scroll(hit: StaticBody3D) -> void:
	# Only while pointing at a scrolling text: the controls module isn't looked
	# for every physics tick (lib keeps it to hand when it's loaded).
	var target := _scroll_target(hit)
	var controls: SlopitectModule = null
	if not target.is_empty():
		controls = _lib.module("controls") if _lib else ctx["modules"].module("controls")
	var y: float = controls.call("stick", "turn").y if controls and controls.has_method("stick") else 0.0
	if absf(y) < STICK_DEAD:
		_stick_lines = 0.0
		return
	_stick_lines += (absf(y) - STICK_DEAD) / (1.0 - STICK_DEAD) * signf(y) * get_physics_process_delta_time() * STICK_LINES
	var lines := int(_stick_lines)  # whole lines; the rest waits for the next frame
	if lines == 0:
		return
	_stick_lines -= lines
	scroll_text(_pointing, target, lines)


# The scrolling text the pointer is on, or the window's only one, or "".
func _scroll_target(hit: StaticBody3D) -> String:
	if hit == null or not _views.has(_pointing) or _index_of(_pointing) == -1:
		return ""
	var panel: Dictionary = panels[_index_of(_pointing)]
	var point := _picture_point(_pointing, _ray.get_collision_point())
	var found := []
	for element in _flat(panel["elements"]):
		if element["type"] != "text" or not element.get("scroll", false):
			continue
		var node := _find_node(_pointing, element["id"]) as Control
		if node == null or not node.is_visible_in_tree():
			continue  # on another tab
		if node.get_global_rect().has_point(point):
			return element["id"]
		found.append(element["id"])
	return found[0] if found.size() == 1 else ""


# The window you last pointed at and pulled the trigger on, or opened (the
# one typing is for): its edge is lit. Panels with "focusable" false (a
# keyboard) never take it. When it closes, the one before it has it again.
func _focus_window(id_panel: String) -> void:
	var index := _index_of(id_panel)
	if index == -1 or not panels[index]["focusable"]:
		return
	if not _focused.is_empty() and _focused[0] == id_panel:
		return
	_focused.erase(id_panel)
	_focused.push_front(id_panel)
	_focused.resize(mini(_focused.size(), 8))
	if not _focus.begins_with(id_panel + "/"):
		_focus_first_input(id_panel)  # its input box, if it has one
	_show_window_focus()


func focused_window() -> String:
	for id_panel in _focused:
		var index := _index_of(id_panel)
		if index != -1 and panels[index]["visible"]:
			return id_panel
	return ""


# Lights the focused window's edge, and puts the others' back.
func _show_window_focus() -> void:
	focus_changed.emit()
	var focused := focused_window()
	for id_panel in _views:
		var style: StyleBoxFlat = _views[id_panel].get("frame_style")
		if style == null:
			continue
		var lit: bool = id_panel == focused
		var color: Color = _theme_color("accent") if lit else _theme_color("border")
		if style.border_color == color:
			continue
		style.border_color = color
		style.set_border_width_all(maxi(2, _px(BORDER * 2.0)) if lit else maxi(1, _px(BORDER)))
		_redraw(id_panel)


# For a keyboard module: the input box typing goes to ("panel/element", or
# ""), and the panel pointed at most recently other than `except`.
func focus() -> String:
	return _focus


# The panel the pointer is on right now ("" for none): for a module that
# goes before this one for the trigger (a game) and leaves presses on
# windows to it.
func pointing() -> String:
	return _pointing


func last_pointed(except := "") -> String:
	for id_panel in _pointed:
		if id_panel != except:
			return id_panel
	return ""


func scroll_text(id_panel: String, id_element: String, lines: int) -> int:
	var key := id_panel + "/" + id_element
	_scroll[key] = 0 if lines == 0 else maxi(0, _scroll.get(key, 0) + lines)
	_fit_scroll(id_panel, id_element)
	_redraw(id_panel)
	return _scroll[key]


func _scroll_command(request: Dictionary) -> Dictionary:
	var id_panel := str(request.get("id_panel"))
	var element := _element(id_panel, str(request.get("id_element")))
	if not element.get("scroll", false):
		return {"ok": false, "error": "no text with \"scroll\" called \"%s\" on panel \"%s\"" % [str(request.get("id_element")), id_panel]}
	var lines = request.get("lines")
	if typeof(lines) not in [TYPE_INT, TYPE_FLOAT]:
		return {"ok": false, "error": "ui_scroll needs \"lines\": more to go back, fewer to go forward, 0 for the newest"}
	return {"ok": true, "back": scroll_text(id_panel, element["id"], int(lines))}


# --- Picking rows of text, and the clipboard ------------------------------------

# A text with "select" (the terminal's screen): pull the trigger on a row
# and move along while holding it to pick more rows; the picked rows are lit.
# Pulling it again on the one row picked lets it go. Text that changes (a new
# line printed) drops what was picked, since its rows are other words then.
# A keyboard module copies the picked rows (selected_text) to the app's own
# clipboard (copy_text, clipboard), never Android's.
func _start_select() -> void:
	if not _views.has(_pointing) or _index_of(_pointing) == -1:
		return
	var point := _picture_point(_pointing, _ray.get_collision_point())
	for element in _flat(panels[_index_of(_pointing)]["elements"]):
		if element["type"] != "text" or not element.get("select", false):
			continue
		var label := _find_node(_pointing, element["id"]) as Label
		if label == null or not label.is_visible_in_tree() or not label.get_global_rect().has_point(point):
			continue
		if label.text.is_empty():
			return
		var key: String = _pointing + "/" + element["id"]
		var row := _row_at(label, point)
		if _selection.get(key, []) == [row, row]:
			_selection.erase(key)
		else:
			_selection[key] = [row, row]
			_selecting = key
		_pulse(0.2, 0.02)
		_show_selection(_pointing, element["id"])
		return


# While the trigger is held, the other end of the picked rows follows the
# pointer (even a little off the text).
func _select_follow() -> void:
	var parts := _selecting.split("/")
	var label := _find_node(parts[0], parts[1]) as Label
	if not _selection.has(_selecting) or label == null or not _holders.has(parts[0]):
		_selecting = ""
		return
	var screen := _holders[parts[0]].get_node("Screen") as Node3D
	var plane := Plane(screen.global_basis.z.normalized(), screen.global_position)
	var hit = plane.intersects_ray(_right.global_position, -_right.global_basis.z)
	if hit == null:
		return
	var row := _row_at(label, _picture_point(parts[0], hit))
	if row != _selection[_selecting][1]:
		_selection[_selecting][1] = row
		_show_selection(parts[0], parts[1])


# The row of a label's wrapped text at a point in its panel's picture (one of
# the rows showing, counted from the top of the whole text).
func _row_at(label: Label, point: Vector2) -> int:
	var shown := label.max_lines_visible if label.max_lines_visible > 0 else label.get_line_count()
	var row := clampi(int((point.y - label.get_global_rect().position.y) / _row_height(label)), 0, maxi(0, shown - 1))
	return clampi(row + label.lines_skipped, 0, maxi(0, label.get_line_count() - 1))


func _row_height(label: Label) -> float:
	return maxf(label.get_line_height() + label.get_theme_constant("line_spacing"), 1.0)


# The label's text broken into rows the way the label breaks it, to find
# which characters a row holds.
func _rows(label: Label) -> TextParagraph:
	var rows := TextParagraph.new()
	rows.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE \
		| TextServer.BREAK_TRIM_START_EDGE_SPACES | TextServer.BREAK_TRIM_END_EDGE_SPACES
	rows.width = label.size.x
	rows.add_string(label.text, label.get_theme_font("font"), label.get_theme_font_size("font_size"))
	return rows


# Lights the picked rows that are showing (behind the text).
func _show_selection(id_panel: String, id_element: String) -> void:
	var label := _find_node(id_panel, id_element) as Label
	if label == null:
		return
	var mark := label.get_node_or_null("Selection") as ColorRect
	var picked: Array = _selection.get(id_panel + "/" + id_element, [])
	if picked.is_empty():
		if mark and mark.visible:
			mark.visible = false
			_redraw(id_panel)
		return
	if mark == null:
		mark = ColorRect.new()
		mark.name = "Selection"
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.show_behind_parent = true
		label.add_child(mark)
	var shown := label.max_lines_visible if label.max_lines_visible > 0 else label.get_line_count()
	var first := clampi(mini(picked[0], picked[1]) - label.lines_skipped, 0, shown)
	var last := clampi(maxi(picked[0], picked[1]) - label.lines_skipped, -1, shown - 1)
	mark.color = Color(_theme_color("accent"), 0.35)
	mark.visible = last >= first
	mark.position = Vector2(0, first * _row_height(label))
	mark.size = Vector2(label.size.x, (last - first + 1) * _row_height(label))
	_redraw(id_panel)


# The rows picked in a panel's "select" text (or in the one named), or "".
func selected_text(id_panel: String, id_element := "") -> String:
	for key in _selection:
		var parts: PackedStringArray = key.split("/")
		if parts[0] != id_panel or (not id_element.is_empty() and parts[1] != id_element):
			continue
		var label := _find_node(parts[0], parts[1]) as Label
		if label == null:
			continue
		var rows := _rows(label)
		var last_row := rows.get_line_count() - 1
		var picked: Array = _selection[key]
		var from := rows.get_line_range(clampi(mini(picked[0], picked[1]), 0, last_row)).x
		var to := rows.get_line_range(clampi(maxi(picked[0], picked[1]), 0, last_row)).y
		return label.text.substr(from, to - from).strip_edges()
	return ""


func copy_text(text: String) -> void:
	_clipboard = text.left(MAX_TEXT)


func clipboard() -> String:
	return _clipboard


# What's typed in an input box ("panel/element"), for a keyboard module.
func input_text(key: String) -> String:
	return _inputs.get(key, "")


func _show_toggle(control: Control, element: Dictionary) -> void:
	var light := control.find_child("Light", true, false) as PanelContainer
	light.add_theme_stylebox_override("panel", _box(_theme_color("ok") if element["on"] else _theme_color("input_bg"), BUTTON_RADIUS * 0.5))
	var word := light.get_child(0) as Label
	word.text = "ON" if element["on"] else "OFF"
	word.add_theme_color_override("font_color", _theme_color("text") if element["on"] else _theme_color("muted"))


func _show_slider(control: Control, element: Dictionary, value: float, id_panel: String) -> void:
	if element.is_empty() or not is_instance_valid(control):
		return
	var inside := control.get_node("Inside") as Control
	var area := inside.size
	var t: float = (value - element["min"]) / (element["max"] - element["min"])
	var label := inside.get_node("Label") as Label
	label.text = "%s  %s" % [element["label"], _value_text(element, value)]
	label.position = Vector2.ZERO
	label.size = Vector2(area.x, area.y * 0.5)
	var track := Vector2(area.x, maxf(area.y * 0.18, 4.0))
	var y := area.y * 0.72 - track.y / 2.0
	(inside.get_node("Track") as Control).position = Vector2(0, y)
	(inside.get_node("Track") as Control).size = track
	(inside.get_node("Fill") as Control).position = Vector2(0, y)
	(inside.get_node("Fill") as Control).size = Vector2(maxf(track.x * t, 1.0), track.y)
	var knob := Vector2(track.y * 1.4, track.y * 2.4)
	(inside.get_node("Knob") as Control).position = Vector2(track.x * t - knob.x / 2.0, y + track.y / 2.0 - knob.y / 2.0)
	(inside.get_node("Knob") as Control).size = knob
	_redraw(id_panel)


func _value_text(element: Dictionary, value: float) -> String:
	if element["step"] >= 1.0 and is_equal_approx(element["step"], roundf(element["step"])):
		return str(int(roundf(value)))
	return String.num(value, 2)


# Shows a toggle's or slider's state after it changed, in place.
func _show_state(id_panel: String, element: Dictionary) -> void:
	var control := _find_node(id_panel, element["id"]) as Control
	if control == null:
		return
	if element["type"] == "toggle":
		_show_toggle(control, element)
		_redraw(id_panel)
	else:
		_show_slider(control, element, element["value"], id_panel)


# A hidden panel is still in the physics world; without this the pointer
# would find (and press) it where the panel was.
func _set_pointable(holder: Node3D, on: bool) -> void:
	var body := holder.get_node_or_null("Body") as StaticBody3D
	if body:
		body.collision_layer = UI_LAYER if on else 0


func _label(text: String, font_size: int, color: Color, mono: bool, align: String) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", _font_px(font_size))
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = ALIGNS[align]
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER if align == "center" else VERTICAL_ALIGNMENT_TOP
	if mono:
		var font := SystemFont.new()
		font.font_names = PackedStringArray(["monospace"])
		label.add_theme_font_override("font", font)
	return label


# A label that stays on one line: a button's, tile's, tab's or title's.
# Its text shrinks to fit `width` pixels (down to SMALLEST_LABEL) rather
# than breaking a word, and is cut short with "..." if it still doesn't fit.
# A width of 0 is unknown (it's set by the layout): it is only cut short.
func _one_line(label: Label, width: float) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.clip_text = true
	if width <= 0.0:
		return
	var font := label.get_theme_font("font")
	var font_size := label.get_theme_font_size("font_size")
	var smallest := mini(font_size, _font_px(SMALLEST_LABEL))
	while font_size > smallest and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
		font_size -= 1
	label.add_theme_font_size_override("font_size", font_size)


# Rounded corners and an optional edge, sizes in metres.
func _box(color: Color, radius: float, edge := Color.TRANSPARENT, edge_width := 0.0, padding := 0.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(_px(radius))
	style.anti_aliasing = true
	if edge_width > 0.0:
		style.border_color = edge
		style.set_border_width_all(maxi(1, _px(edge_width)))
	style.set_content_margin_all(_px(padding))
	return style


func _px(metres: float) -> int:
	return int(roundf(metres * PX_PER_M))


# A text size as panels have always given it (Label3D's, at TEXT_PIXEL metres
# a pixel) in this picture's pixels, so text stays the same size in the world.
func _font_px(font_size: int) -> int:
	return maxi(8, int(roundf(font_size * TEXT_PIXEL * PX_PER_M)))


func _button_font(size: Vector2) -> int:
	var fit: int = int(size.y / (TEXT_PIXEL * PX_PER_M) * 0.5) if size.y > 0.0 else theme_values["font_body"]
	return clampi(fit, 16, theme_values["font_body"])


# The Slopitect folder, where every module keeps its files.
func _slopitect_home() -> String:
	return "/sdcard/Slopitect" if OS.get_name() == "Android" else OS.get_user_data_dir() + "/files_home"


func _good_image_path(path) -> bool:
	if typeof(path) != TYPE_STRING or path.length() > 300 or ".." in path or not path.get_extension().to_lower() in IMAGE_TYPES:
		return false
	return path.begins_with("user://") or path.begins_with(_slopitect_home() + "/")


# A picture file as a small texture, or null while it isn't there or isn't
# a picture. Kept until the file changes, and shrunk to IMAGE_PX so a page
# of thumbnails stays light on the Quest 1. The file's first bytes say what
# it is, whatever its name.
func _image(path: String) -> ImageTexture:
	var time := FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0
	if _images.has(path) and _images[path]["time"] == time:
		return _images[path]["texture"]
	var texture: ImageTexture = null
	if time != 0:
		var bytes := FileAccess.get_file_as_bytes(path)
		var image := Image.new()
		var loaded := ERR_FILE_UNRECOGNIZED
		if bytes.size() > 8 and bytes[0] == 0x89 and bytes[1] == 0x50:
			loaded = image.load_png_from_buffer(bytes)
		elif bytes.size() > 3 and bytes[0] == 0xFF and bytes[1] == 0xD8:
			loaded = image.load_jpg_from_buffer(bytes)
		elif bytes.size() > 12 and bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
			loaded = image.load_webp_from_buffer(bytes)
		if loaded == OK and not image.is_empty():
			var longest := maxi(image.get_width(), image.get_height())
			if longest > IMAGE_PX:
				image.resize(maxi(1, image.get_width() * IMAGE_PX / longest), maxi(1, image.get_height() * IMAGE_PX / longest), Image.INTERPOLATE_BILINEAR)
			texture = ImageTexture.create_from_image(image)
		else:
			push_error("Slopitect ui: %s isn't a picture it can read" % path)
	if _images.size() >= MAX_IMAGES and not _images.has(path):
		_images.erase(_images.keys()[0])
	_images[path] = {"time": time, "texture": texture}
	return texture


func _flat_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material


func _find_node(id_panel: String, id_element: String) -> Node:
	if not _views.has(id_panel):
		return null
	return _views[id_panel]["controls"].get(id_element)


func _show_input(id_panel: String, id_element: String) -> void:
	var node := _find_node(id_panel, id_element) as Control
	var element := _element(id_panel, id_element)
	if node and not element.is_empty():
		_show_input_control(id_panel, element, node)


func _show_input_control(id_panel: String, element: Dictionary, control: Control) -> void:
	var key: String = id_panel + "/" + element["id"]
	var text: String = element["prompt"] + _inputs.get(key, "")
	if key == _focus:
		text += "_" + (" (SHIFT)" if _shift else "")
	(control.get_node("Text") as Label).text = text
	# The box being typed into has a lit edge.
	var style := control.get_meta("style") as StyleBoxFlat
	style.border_color = _theme_color("accent")
	style.set_border_width_all(maxi(2, _px(0.002)) if key == _focus else 0)
	_redraw(id_panel)


func _notice(id_panel: String, text: String) -> void:
	if not _views.has(id_panel):
		return
	var notice := _views[id_panel]["notice"] as Label
	notice.text = text.left(200)
	_redraw(id_panel)
	get_tree().create_timer(NOTICE_SECONDS).timeout.connect(func():
		if is_instance_valid(notice) and notice.text == text.left(200):
			notice.text = ""
			_redraw(id_panel))


# Pointing at something you can press lights it up, with a light tick;
# plain text and backgrounds don't react.
func _set_hover(control: Control, on: bool) -> void:
	if control == null or not is_instance_valid(control) or not control.has_meta("hover"):
		if not on:
			_end_pop()
		return
	control.set_meta("lift_to", 1.0 if on else 0.0)
	_moving[control.get_instance_id()] = control
	if on:
		_pulse(0.1, 0.01)
		if _since_hover_sound >= HOVER_SOUND_GAP:
			_since_hover_sound = 0.0
			_sound("hover")
		if control.has_meta("preview"):
			_start_pop(control)
	elif control.has_meta("preview") and _pop_key == control.get_meta("preview"):
		_end_pop()


# --- Feel -------------------------------------------------------------------------------
# A button eases between resting, lifted (pointed at: lighter, a little
# bigger, a shadow under it) and pushed (trigger down: smaller, the press
# colour, no shadow). Only buttons on the move are touched, and their panel
# is drawn again only on those frames, so a still window costs nothing.

func _push(control: Control, on: bool) -> void:
	if control == null or not is_instance_valid(control) or not control.has_meta("style"):
		return
	control.set_meta("push_to", 1.0 if on else 0.0)
	_moving[control.get_instance_id()] = control


func _move_buttons(delta: float) -> void:
	var touched := {}
	for id in _moving.keys():
		var held = _moving[id]
		if not is_instance_valid(held):
			_moving.erase(id)  # its window was drawn again
			continue
		var control: Control = held
		var lift := move_toward(float(control.get_meta("lift", 0.0)), float(control.get_meta("lift_to", 0.0)), delta / LIFT_SECONDS)
		var push := move_toward(float(control.get_meta("push", 0.0)), float(control.get_meta("push_to", 0.0)), delta / PUSH_SECONDS)
		control.set_meta("lift", lift)
		control.set_meta("push", push)
		_show_feel(control, lift, push)
		touched[control.get_meta("panel")] = true
		if is_equal_approx(lift, float(control.get_meta("lift_to", 0.0))) and is_equal_approx(push, float(control.get_meta("push_to", 0.0))):
			_moving.erase(id)
	for id_panel in touched:
		_redraw(id_panel)


func _show_feel(control: Control, lift: float, push: float) -> void:
	var style := control.get_meta("style") as StyleBoxFlat
	var rest: Color = control.get_meta("color")
	var lifted: Color = control.get_meta("hover", rest)
	var eased := ease(lift, 0.5)  # quick out, soft landing
	style.bg_color = rest.lerp(lifted, eased).lerp(_theme_color("press"), push * 0.7)
	style.set_expand_margin_all(LIFT_PX * eased - PUSH_PX * push)
	style.shadow_size = int(round(SHADOW_PX * eased * (1.0 - push)))
	style.shadow_offset = Vector2(0, style.shadow_size * 0.5)
	style.shadow_color = Color(0, 0, 0, 0.4)


# Windows grow in from a little smaller and fade out, so opening and closing
# is seen and not a jump. The window's data changes at once; only its look
# catches up.
func _start_window_motion(id_panel: String, opening: bool) -> void:
	if not _holders.has(id_panel):
		return
	_windows_moving[id_panel] = {"t": 0.0, "open": opening}
	_show_window_motion(id_panel, 0.0, opening)


func _move_windows(delta: float) -> void:
	for id_panel in _windows_moving.keys():
		var motion: Dictionary = _windows_moving[id_panel]
		motion["t"] += delta
		var seconds := OPEN_SECONDS if motion["open"] else CLOSE_SECONDS
		var t := clampf(motion["t"] / seconds, 0.0, 1.0)
		_show_window_motion(id_panel, t, motion["open"])
		if t >= 1.0:
			_windows_moving.erase(id_panel)
			if not motion["open"] and _holders.has(id_panel):
				var index := _index_of(id_panel)
				_holders[id_panel].visible = index != -1 and panels[index]["visible"]


func _show_window_motion(id_panel: String, t: float, opening: bool) -> void:
	if not _holders.has(id_panel):
		return
	var holder: Node3D = _holders[id_panel]
	var screen := holder.get_node_or_null("Screen") as MeshInstance3D
	var amount := ease(t, 0.4) if opening else 1.0 - t  # how open it looks, 0 to 1
	var size := lerpf(OPEN_FROM if opening else 0.94, 1.0, amount)
	holder.scale = Vector3.ONE * size
	if screen and screen.material_override:
		(screen.material_override as StandardMaterial3D).albedo_color = Color(1, 1, 1, amount)


# --- Sounds -----------------------------------------------------------------------------
# Small sounds made here once (no files): a soft tick on hover, a low thock
# going down, a click coming up, a rising and falling sweep for windows, a
# tiny tick for each slider step. They play through audio.gd on its UI bus
# (the Menus volume in Settings), at the dot when there is one.

func _make_sounds() -> void:
	_sounds = {
		"hover": _tone(0.012, 3200.0, 3000.0, 0.35, 0.10, 0.22),
		"down": _tone(0.030, 520.0, 360.0, 0.25, 0.25, 0.45),
		"click": _tone(0.035, 1500.0, 1100.0, 0.22, 0.35, 0.55),
		"toggle": _tone(0.050, 900.0, 1400.0, 0.30, 0.15, 0.45),
		"open": _tone(0.090, 380.0, 760.0, 0.55, 0.05, 0.32),
		"close": _tone(0.080, 700.0, 340.0, 0.50, 0.05, 0.28),
		"step": _tone(0.008, 2400.0, 2400.0, 0.40, 0.05, 0.22),
	}


# A short sweep from f0 to f1 Hz that dies away (decay: the part of its
# length it takes to fall to a third), with a little noise for grit.
func _tone(seconds: float, f0: float, f1: float, decay: float, noise: float, volume: float) -> AudioStreamWAV:
	var count := int(seconds * SOUND_RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(f0 * 7.0 + f1)
	for i in count:
		var t := float(i) / count
		phase += TAU * lerpf(f0, f1, t) / SOUND_RATE
		var attack := minf(1.0, i / (0.002 * SOUND_RATE))
		var envelope := attack * exp(-t / maxf(decay, 0.01))
		var sample := (sin(phase) * (1.0 - noise) + rng.randf_range(-1.0, 1.0) * noise) * envelope * volume
		data.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SOUND_RATE
	wav.data = data
	return wav


func sound_names() -> Array:
	return _sounds.keys()


func _sound(sound_name: String) -> void:
	var audio: SlopitectModule = _lib.module("audio") if _lib else ctx["modules"].module("audio")
	if audio == null or not _sounds.has(sound_name):
		return
	if _cursor and _cursor.visible:
		audio.call("play_at", _sounds[sound_name], _cursor.global_position, {"bus": "ui", "unit_size": 1.0})
	else:
		audio.call("play_2d", _sounds[sound_name], "ui")


# --- Previews ---------------------------------------------------------------------------
# A button with "preview": {"module", "id"} shows a 3D picture of what it
# stands for. The module draws nothing: its preview(id) returns a Node3D
# (a model, a prefab, a ball with a texture on it), and that node is shown
# here once in a small view of its own to make the picture, kept for the
# session, then kept ready to lift out when you point at the tile (one
# model at a time, and only while pointed at). A node with the meta "still"
# false is only lifted out: its tile keeps its "image".

func _preview_key(preview: Dictionary) -> String:
	return "%s/%s" % [preview["module"], preview["id"]]


# The node a module gives for a preview, or null.
func _preview_node(key: String) -> Node3D:
	if _preview_models.has(key):
		var kept = _preview_models[key]
		_preview_models.erase(key)
		if is_instance_valid(kept):
			return kept as Node3D
	var module_name := key.get_slice("/", 0)
	var owner_module: SlopitectModule = _lib.module(module_name) if _lib else ctx["modules"].module(module_name)
	if owner_module == null or not owner_module.has_method("preview"):
		return null
	var node = owner_module.call("preview", key.substr(module_name.length() + 1))
	return node as Node3D if node is Node3D else null


func _keep_preview_model(key: String, node: Node3D) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.get_parent():
		node.get_parent().remove_child(node)
	node.transform = Transform3D.IDENTITY
	_preview_models.erase(key)
	_preview_models[key] = node
	while _preview_models.size() > PREVIEW_KEEP:
		var oldest: String = _preview_models.keys()[0]
		_preview_models[oldest].queue_free()
		_preview_models.erase(oldest)


func _queue_preview(key: String) -> void:
	if _previews.has(key) or key in _preview_queue:
		return
	_preview_queue.append(key)
	if not _drawing_preview:
		_draw_previews.call_deferred()


func _draw_previews() -> void:
	if _drawing_preview:
		return
	_drawing_preview = true
	while not _preview_queue.is_empty() and is_inside_tree():
		var key: String = _preview_queue.pop_front()
		_previews[key] = await _draw_preview(key)
		if _previews[key] != null:
			_show_preview(key)
	_drawing_preview = false


# The model's box: every mesh under it, in its own space.
func _model_box(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var meshes: Array = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		meshes.push_front(root)
	for mesh: MeshInstance3D in meshes:
		var at := Transform3D.IDENTITY
		var node: Node = mesh if mesh != root else null
		while node != null and node != root:
			if node is Node3D:
				at = (node as Node3D).transform * at
			node = node.get_parent()
		var part := at * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


func _draw_preview(key: String) -> ImageTexture:
	var node := _preview_node(key)
	if node == null:
		return null
	if not node.get_meta("still", true):
		_keep_preview_model(key, node)
		return null
	var view := SubViewport.new()
	view.size = Vector2i(PREVIEW_PX, PREVIEW_PX)
	view.own_world_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)
	view.add_child(node)
	var box := _model_box(node)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -35, 0)
	view.add_child(light)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.6, 0.63, 0.7)
	view.add_child(environment)
	var camera := Camera3D.new()
	camera.fov = 35.0
	var centre := box.get_center()
	var radius := maxf(box.size.length() / 2.0, 0.02)
	var distance := radius / sin(deg_to_rad(camera.fov / 2.0)) * 1.05
	view.add_child(camera)
	camera.look_at_from_position(centre + Vector3(0.55, 0.5, 1.0).normalized() * distance, centre)
	camera.current = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image() if is_instance_valid(view) else null
	_keep_preview_model(key, node)
	if is_instance_valid(view):
		view.queue_free()
	if image == null or image.is_empty() or image.is_invisible():
		return null  # no renderer (headless), or nothing came out
	return ImageTexture.create_from_image(image)


# A preview's picture is ready: every button showing it gets it, without
# building their windows again.
func _show_preview(key: String) -> void:
	for id_panel in _views:
		var changed := false
		for control in _views[id_panel]["pointables"]:
			if is_instance_valid(control) and control.get_meta("preview", "") == key:
				var picture := _picture_of(control)
				if picture:
					picture.texture = _previews[key]
					changed = true
		if changed:
			_redraw(id_panel)


func preview_ready(module_name: String, id: String) -> bool:
	return _previews.get("%s/%s" % [module_name, id]) != null


# A preview changed (a prefab saved again, a model downloaded): its picture
# and model are made again the next time it's shown.
func reload_preview(module_name: String, id: String) -> void:
	var key := "%s/%s" % [module_name, id]
	_previews.erase(key)
	if _preview_models.has(key):
		_preview_models[key].queue_free()
		_preview_models.erase(key)
	for id_panel in _views:
		for control in _views[id_panel]["pointables"]:
			if is_instance_valid(control) and control.get_meta("preview", "") == key:
				_queue_preview(key)
				return


# Pointing at a preview tile lifts its model out: it grows from the tile to
# float in front of it, spinning slowly with a little bob, and sinks back
# when you point away.
func _start_pop(control: Control) -> void:
	var key: String = control.get_meta("preview")
	if _pop_key == key and _pop != null and not _pop_leaving:
		return
	_drop_pop()
	var id_panel: String = control.get_meta("panel")
	if not _holders.has(id_panel) or not _views.has(id_panel):
		return
	var model := _preview_node(key)
	if model == null:
		return
	var screen := _holders[id_panel].get_node_or_null("Screen") as Node3D
	if screen == null:
		return
	var view: Dictionary = _views[id_panel]
	var scale := _scale_of(panels[_index_of(id_panel)])
	var rect := control.get_global_rect()
	var px: Vector2 = view["px"]
	var centre := rect.get_center()
	_pop = Node3D.new()
	_pop.name = "Preview"
	screen.add_child(_pop)
	_pop.position = Vector3((centre.x - px.x / 2.0) / PX_PER_M * scale, (px.y / 2.0 - centre.y) / PX_PER_M * scale, POP_OUT * scale)
	var spinner := Node3D.new()
	spinner.name = "Spin"
	_pop.add_child(spinner)
	spinner.add_child(model)
	var box := _model_box(model)
	var radius := maxf(box.size.length() / 2.0, 0.001)
	var wanted := minf(rect.size.x, rect.size.y) / PX_PER_M * scale * POP_FILL
	var fit := wanted / radius
	model.scale = Vector3.ONE * fit
	model.position = -box.get_center() * fit
	for mesh: GeometryInstance3D in model.find_children("*", "GeometryInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pop.scale = Vector3.ONE * 0.01
	_pop_key = key
	_pop_t = 0.0
	_pop_leaving = false


func _end_pop() -> void:
	if _pop != null and not _pop_leaving:
		_pop_leaving = true
		_pop_t = minf(_pop_t, POP_SECONDS)


# Puts the lifted model back (kept for the next hover) at once.
func _drop_pop() -> void:
	if _pop == null:
		return
	if is_instance_valid(_pop):
		var spinner := _pop.get_node_or_null("Spin")
		if spinner and spinner.get_child_count() > 0:
			var model := spinner.get_child(0) as Node3D
			model.scale = Vector3.ONE
			_keep_preview_model(_pop_key, model)
		_pop.queue_free()
	_pop = null
	_pop_key = ""
	_pop_leaving = false


func _move_pop(delta: float) -> void:
	if not is_instance_valid(_pop):
		_pop = null
		_pop_key = ""
		return
	if _pop_leaving:
		_pop_t -= delta
		if _pop_t <= 0.0:
			_drop_pop()
			return
	else:
		_pop_t += delta
	var grow := clampf(_pop_t / POP_SECONDS, 0.0, 1.0)
	# Out with a small overshoot, as if it sprang from the tile.
	var size := grow if _pop_leaving else grow * (1.0 + 0.12 * sin(grow * PI))
	_pop.scale = Vector3.ONE * maxf(0.01, size)
	var spinner := _pop.get_node_or_null("Spin") as Node3D
	if spinner:
		spinner.rotate_y(POP_SPIN * delta)
		spinner.position.y = sin(Time.get_ticks_msec() / 1000.0 * 2.5) * POP_BOB


func popped() -> String:
	return _pop_key if _pop != null and not _pop_leaving else ""


# --- Defaults and saving -----------------------------------------------------------------

func _defaults() -> Array:
	var shapes := []
	for shape in ["box", "sphere", "cylinder", "capsule"]:
		shapes.append({
			"type": "button", "id": "spawn_" + shape, "label": shape.capitalize(), "size": [HOME_CELL.x, 0.06],
			"action": {"cmd": "spawn", "shape": shape, "position": "in_front", "scale": [0.3, 0.3, 0.3]},
		})
	return [_home_panel(shapes), _chat_panel()]


# Home: the one launcher. A sidebar of sections (World, Create, Play,
# Agent, Me, Other: whichever have tiles) and the tiles of the one you're
# on; Create also has the plain shapes to add. The left home button opens
# it (pause.gd opens it on World, where saving and loading are).
func _search_box() -> Dictionary:
	return {"type": "input", "id": SEARCH, "prompt": "Search: ", "width": HOME_COLUMNS * HOME_CELL.x + (HOME_COLUMNS - 1) * GAP, "font_size": 30, "max_length": 24}


func _home_panel(shapes: Array) -> Dictionary:
	return {
		"id_panel": HOME, "title": "Home", "place": "front", "distance": 0.6, "height": -0.2,
		"toggle": "left_menu", "chrome": true, "apps": true, "sidebar": true, "pages": GROUPS.duplicate(), "page": GROUPS[0],
		"layout": "column", "elements": [
			_search_box(),
			{"type": "text", "id": "shapes_title", "page": "Create", "text": "Add a shape", "width": HOME_COLUMNS * HOME_CELL.x, "font_size": 26, "color": "muted"},
			{"type": "row", "id": "shapes", "page": "Create", "children": shapes},
		],
	}


# The agent's chat window: what it's doing at the top, the line you're typing
# with STOP beside it, and a keyboard with Send. Everything in it is ordinary
# elements; the ids stay the same so other modules (aimsg) can find them.
func _chat_panel() -> Dictionary:
	var key := 0.05
	var gap := 0.008
	var unit := key + gap
	var width := 10 * unit
	var elements := [
		{"type": "box", "id": "screen", "at": [0, 0.18], "size": [width + 0.02, 0.21], "color": "screen"},
		{"type": "text", "id": "log", "at": [0, 0.275], "width": width, "font_size": 26, "color": "#8cff99", "mono": true,
			"source": {"cmd": "agent_status", "field": "events", "last": 10, "chars": 160, "empty": "agent ready. type below and press Send.", "format": "aimsg"}},
		{"type": "text", "id": "state", "at": [0, 0.1], "width": width, "font_size": 24, "color": "#5f9f6a", "mono": true,
			"source": {"cmd": "agent_status", "field": "status_line"}},
		{"type": "input", "id": "line", "at": [-0.06, 0.04], "width": width - 0.12, "font_size": 34, "prompt": "> "},
		{"type": "button", "id": "stop", "label": "STOP", "at": [width / 2.0 - 0.05, 0.04], "size": [0.1, 0.045], "color": "danger",
			"action": {"cmd": "agent_stop"}},
	]
	var rows := ["1234567890", "qwertyuiop", "asdfghjkl'", "zxcvbnm,.?"]
	var first := -0.025
	for r in rows.size():
		for c in rows[r].length():
			var ch: String = rows[r][c]
			elements.append({"type": "button", "id": "key_%d_%d" % [r, c], "label": ch, "at": [(c - 4.5) * unit, first - r * unit], "size": [key, key],
				"action": {"cmd": "ui_type", "text": ch}})
	var bottom := first - rows.size() * unit
	elements.append_array([
		{"type": "button", "id": "shift", "label": "Shift", "at": [-3.75 * unit, bottom], "size": [key * 2 + gap, key], "action": {"cmd": "ui_key", "key": "shift"}},
		{"type": "button", "id": "space", "label": "Space", "at": [-0.75 * unit, bottom], "size": [key * 4 + gap * 3, key], "action": {"cmd": "ui_type", "text": " "}},
		{"type": "button", "id": "del", "label": "Del", "at": [1.75 * unit, bottom], "size": [key, key], "action": {"cmd": "ui_key", "key": "backspace"}},
		{"type": "button", "id": "clear", "label": "Clear", "at": [2.75 * unit, bottom], "size": [key, key], "action": {"cmd": "ui_key", "key": "clear"}},
		{"type": "button", "id": "send", "label": "Send", "at": [4.0 * unit, bottom], "size": [key * 2 + gap, key], "color": "accent",
			"action": {"cmd": "agent_ask", "prompt": "{input:line}"}, "clear_input": "line"},
	])
	return {"id_panel": "chat", "title": "Agent", "place": "front", "distance": 0.55, "height": -0.35,
		"toggle": "left_y", "chrome": true, "menu": "Chat", "group": "agent", "size": [width + 0.06, 0.6], "elements": elements}


func _checked_defaults() -> Array:
	var checked := []
	for panel in _defaults():
		checked.append(_check_panel(panel, false, false)["panel"])
	return checked


func _load() -> void:
	var checked_defaults := _checked_defaults()
	if not FileAccess.file_exists(SAVE_PATH):
		panels = checked_defaults
		print("Slopitect ui: no saved panels, using the default %d" % panels.size())
		return
	var json := JSON.new()
	var problem := ""
	if json.parse(FileAccess.get_file_as_string(SAVE_PATH)) != OK:
		problem = "not valid JSON: " + json.get_error_message()
	elif typeof(json.data) != TYPE_ARRAY or json.data.size() > MAX_PANELS:
		problem = "expected a list of up to %d panels" % MAX_PANELS
	else:
		var loaded := []
		for item in json.data:
			if typeof(item) != TYPE_DICTIONARY:
				problem = "an entry isn't a panel: " + JSON.stringify(item).left(100)
				break
			var checked := _check_panel(item, false, false)
			if checked.has("error"):
				problem = checked["error"]
				break
			if loaded.any(func(p): return p["id_panel"] == checked["panel"]["id_panel"]):
				problem = "two panels are called \"%s\"" % checked["panel"]["id_panel"]
				break
			loaded.append(checked["panel"])
		if problem.is_empty():
			panels = loaded
			_bring_in_home(checked_defaults)
			for panel in panels:
				if not panel["keep_place"]:
					_unpin_place(panel)  # only pinned windows stay where you put them
			print("Slopitect ui: loaded %d panels from %s" % [panels.size(), SAVE_PATH])
			return
	# Keep the broken file for inspection instead of overwriting it.
	var kept := SAVE_PATH + ".bad"
	DirAccess.rename_absolute(SAVE_PATH, kept)
	push_error("Slopitect ui: %s is broken (%s); kept it as %s and used the defaults" % [SAVE_PATH, problem, kept])
	panels = checked_defaults


# Windows saved before Home: Home is added, and the old Menu bar stays (with
# anything you put on it) as a plain window with a tile under Other, no
# longer the launcher or on the left home button. The old wrist panel was
# already hidden by the hand menu; it's left as it is.
func _bring_in_home(checked_defaults: Array) -> void:
	if _index_of(HOME) == -1 and panels.size() < MAX_PANELS:
		for panel in checked_defaults:
			if panel["id_panel"] == HOME:
				panels.append(panel)
	# Home saved before it had a search box gets one.
	var home := _index_of(HOME)
	if home != -1 and panels[home]["apps"] and _find_in(panels[home]["elements"], SEARCH).is_empty() and _flat(panels[home]["elements"]).size() < MAX_ELEMENTS:
		var checked := _check_element(_search_box(), panels[home], false)
		if checked.has("element"):
			panels[home]["elements"].push_front(checked["element"])
			_save()
	var bar := _index_of(OLD_BAR)
	if bar != -1 and panels[bar]["apps"]:
		panels[bar]["apps"] = false
		panels[bar]["toggle"] = ""
		if panels[bar]["menu"].is_empty():
			panels[bar]["menu"] = "Old menu"
		_save()


func _save() -> void:
	if _save_queued:
		return
	_save_queued = true
	_save_now.call_deferred()


func _save_now() -> void:
	if not _save_queued:
		return
	_save_queued = false
	# Each window is turned into text only when it changed since the last
	# save (most saves change one window of a dozen); the file is written
	# on a worker so the frame doesn't wait for the disk.
	var parts := PackedStringArray()
	var seen := {}
	for panel in panels:
		var id_panel := String(panel["id_panel"])
		if id_panel == LOOK:
			continue  # made again each time it's asked for
		var h: int = panel.hash()
		var cached: Array = _save_cache.get(id_panel, [])
		if cached.is_empty() or cached[0] != h:
			cached = [h, JSON.stringify(panel, "  ")]
			_save_cache[id_panel] = cached
		parts.append(cached[1])
		seen[id_panel] = true
	for id_panel in _save_cache.keys():
		if not seen.has(id_panel):
			_save_cache.erase(id_panel)
	wait_for_save()  # one write at a time, in order
	_save_task = WorkerThreadPool.add_task(_write_save.bind(parts), false, "vrui ui.json")


# Runs on a worker: writes ui.json from each window's text.
func _write_save(parts: PackedStringArray) -> void:
	var text := "[\n" + ",\n".join(parts) + "\n]"
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Slopitect ui: could not save %s (%s)" % [SAVE_PATH, error_string(FileAccess.get_open_error())])
		return
	file.store_string(text)
	file.close()


# Waits until ui.json is on disk (for closing, and for tests that read it).
func wait_for_save() -> void:
	if _save_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_save_task)
		_save_task = -1
