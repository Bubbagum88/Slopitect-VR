extends SlopitectModule

# Slopitect live module: soular, the "SOUL-ar System" space strategy game.
# A galaxy of stars joined by hyperlanes floats over a round holo table on
# a dark bridge. You and rival empires start at home stars, send surveyors
# out to chart systems, build outposts to claim them, settle worlds with
# colony ships and fill each world's hex slots with districts. Time runs
# in real time (a day a second at speed 1) and pauses whenever you like.
# Our own game in the space 4X genre: every name, number and picture here
# is made for it.
#
# Step 1 of 4 (design doc "Space 4X game design"): the galaxy, exploring,
# outposts, colonies, districts, a small monthly economy and rivals that
# expand.
# Step 2 (trade and orbit): freighters run trade routes between your
# systems and earn Energy at each end; corvettes guard, raid and bombard;
# worlds build orbiting defence platforms and a planetary shield; empires
# can go to war and make peace (the rivals do too). Ships at war that share
# a system trade fire each day, so freighters passing a hostile system get
# raided. A bombarded world loses its platforms, then its shield, then its
# integrity: districts fall to ruin and it makes less.
# Step 3 (people and research): worlds hold people, who grow where there's
# food and housing and work the districts (one each; housing districts
# need nobody). Each world has a stability (its reasons on the card) that
# makes it produce more or less, and a building slot for every 4 people
# (Academy, Civic Hall, Gene Clinic, Smelter, Exchange). Research runs one
# tech per field (Matter, Life, Craft) at a time through a tree of five
# tiers in the Research window; a tier-5 Breakthrough wins the game.
# Fleets with designs and invasion, diplomacy and events come next.
#
# Controls (through controls.gd's actions, only while a game runs):
#   right trigger ("point")   pick the star, planet you point at (a window
#                             you point at gets the trigger instead).
#                             With one of your ships picked, pointing at a
#                             star sends it there; in a system, pointing at
#                             a planet parks it in orbit (or bombards an
#                             enemy world, for a corvette). Picking the
#                             picked star again opens its system.
#   either grip               hold and move to pan the map; both grips:
#                             pull apart / together to zoom, twist to turn
#   A ("right_a")             pause / play
#   B ("right_b")             back (system to galaxy, then clear the pick)
#   Y ("left_y")              show / hide the Outliner and Selection windows
# Walk round the table with the stick as always.
#
# Windows (all vrui): the game window (new game, play, leave), the top bar
# (date, speed, resources), the Outliner (worlds and ships), Selection (what
# you picked and what you can do with it) and the planet card (Overview,
# Build: the hex slots, Shipyard, Fleets).
#
# Its own world: like Stackwild and Holdout, "soular" (a project) is made
# the first time; the Menu's tile or soular_start goes there, Leave goes
# back. The game is kept in that world's folder (soular.json,
# lib.world_file): saved on Leave, Save, unload and every game year.
#
# Quest 1: stars, lanes, territory and ships are a few MultiMeshes and one
# line mesh in an additive, unlit holo material clipped to the table's
# edge; the economy thinks once a game month; nothing runs outside the
# world or while no game is being played.
#
# Signals: started(), stopped(), month_passed(day), system_claimed(star,
# empire), colony_founded(star, planet, empire), ship_arrived(ship, star),
# war_changed(a, b, at_war), ship_lost(ship, star, by), traded(ship, energy),
# tech_learned(empire, tech), game_won(empire).

signal started()
signal stopped()
signal month_passed(day: int)
signal system_claimed(star: int, empire: int)
signal colony_founded(star: int, planet: int, empire: int)
signal ship_arrived(ship: int, star: int)
signal war_changed(a: int, b: int, at_war: bool)
signal ship_lost(ship: int, star: int, by: int)
signal traded(ship: int, energy: float)
signal tech_learned(empire: int, tech: String)
signal game_won(empire: int)

const TITLE := "SOUL-ar System"
const PANEL := "soular"
const TOP := "soular_top"
const OUT := "soular_out"
const SEL := "soular_sel"
const CARD := "soular_card"
const RESEARCH := "soular_research"
const PANELS := [PANEL, TOP, OUT, SEL, CARD, RESEARCH]
const RESEARCH_SIZE := Vector2(1.0, 0.72)
const PANEL_SIZE := Vector2(0.82, 0.66)
const CARD_SIZE := Vector2(0.92, 0.66)
const SIDE_SIZE := Vector2(0.56, 0.7)
const TOP_SIZE := Vector2(1.1, 0.16)
const WORLD := "soular"
const SETTINGS_PATH := "user://soular.json"
const SAVE_FILE := "soular.json"
const SAVE_VERSION := 4           # 1 (step 1), 2 (full planets) and 3 (no people yet) still open
const DEFAULTS := {"size": "small", "shape": "spiral", "climate": "temperate", "color": 0, "sounds": true}

# --- The galaxy ---
const SIZES := {
	"small": {"stars": 60, "empires": 4, "gap": 0.13},
	"medium": {"stars": 120, "empires": 6, "gap": 0.09},
	"large": {"stars": 200, "empires": 8, "gap": 0.07},
}
const SIZE_ORDER := ["small", "medium", "large"]
const SIZE_LABELS := {"small": "Small", "medium": "Medium", "large": "Large"}
const SHAPES := ["spiral", "disc", "ring", "cluster"]
const SHAPE_LABELS := {"spiral": "Spiral", "disc": "Disc", "ring": "Ring", "cluster": "Cluster"}
const MAX_LANE := 0.42          # galaxy units (the galaxy is 1 across from the middle)
const STAR_KINDS := {
	# weight, colour, size on the table, planets [min, max]
	"yellow": {"w": 30, "color": Color(1.0, 0.86, 0.45), "r": 1.0, "planets": [2, 6], "name": "Yellow star"},
	"red": {"w": 28, "color": Color(1.0, 0.45, 0.32), "r": 0.8, "planets": [1, 5], "name": "Red dwarf"},
	"white": {"w": 12, "color": Color(0.85, 0.92, 1.0), "r": 0.9, "planets": [1, 5], "name": "White star"},
	"blue": {"w": 8, "color": Color(0.45, 0.65, 1.0), "r": 1.3, "planets": [1, 4], "name": "Blue giant"},
	"binary": {"w": 8, "color": Color(1.0, 0.75, 0.55), "r": 1.15, "planets": [1, 4], "name": "Binary pair"},
	"dwarf": {"w": 6, "color": Color(0.75, 0.8, 0.95), "r": 0.6, "planets": [0, 3], "name": "Faint dwarf"},
	"neutron": {"w": 4, "color": Color(0.65, 0.95, 1.0), "r": 0.55, "planets": [0, 2], "name": "Neutron star"},
	"hole": {"w": 4, "color": Color(0.55, 0.3, 0.8), "r": 0.9, "planets": [0, 2], "name": "Black hole"},
}
const HABITABLE := ["temperate", "ocean", "jungle", "arid", "frozen"]
const CLIMATE_LABELS := {"temperate": "Temperate", "ocean": "Ocean", "jungle": "Jungle", "arid": "Arid", "frozen": "Frozen",
	"barren": "Barren", "molten": "Molten", "gas": "Gas giant"}
const CLIMATE_COLORS := {"temperate": Color(0.35, 0.75, 0.4), "ocean": Color(0.25, 0.5, 1.0), "jungle": Color(0.2, 0.6, 0.25),
	"arid": Color(0.85, 0.65, 0.35), "frozen": Color(0.8, 0.92, 1.0), "barren": Color(0.55, 0.5, 0.48),
	"molten": Color(1.0, 0.4, 0.15), "gas": Color(0.85, 0.7, 0.55)}
# How well a species from one climate lives on another (both ways).
const KIN := {"temperate": ["ocean", "jungle", "arid", "frozen"], "ocean": ["temperate", "jungle"], "jungle": ["temperate", "ocean"],
	"arid": ["temperate"], "frozen": ["temperate"]}
const SETTLE_MIN := 0.3         # the least habitability a colony ship settles
# What each kind of world is good and bad at: yield multipliers by district.
const CLIMATE_YIELDS := {"temperate": {"farm": 1.25}, "ocean": {"farm": 1.5, "mine": 0.75}, "jungle": {"farm": 1.25, "lab": 1.25},
	"arid": {"mine": 1.25, "farm": 0.75}, "frozen": {"lab": 1.5, "farm": 0.5}, "barren": {"mine": 1.5}, "molten": {"mine": 1.5, "power": 1.25}, "gas": {"power": 1.5}}
const SYLLABLES := ["ka", "ro", "vel", "an", "dus", "mir", "tor", "se", "li", "qua", "zen", "or", "bel", "thi", "ra", "nox",
	"ul", "ce", "ar", "ix", "pho", "lum", "eth", "sa", "ko", "vi", "ter", "on", "gal", "ny", "ves", "du", "hal", "io", "mar", "ek"]
const EMPIRE_WORDS := ["Union", "Concord", "Dominion", "Collective", "Assembly", "League", "Directorate", "Commonwealth", "Accord", "Hegemony"]
const COLORS := [Color("#4a9cff"), Color("#3fd17a"), Color("#ffb340"), Color("#c46bff"), Color("#ff5c5c"), Color("#3fe0d0"), Color("#ff7ad9"), Color("#e8e86a")]
const COLOR_LABELS := ["Blue", "Green", "Amber", "Violet", "Red", "Teal", "Pink", "Yellow"]
const ROMAN := ["I", "II", "III", "IV", "V", "VI", "VII", "VIII"]

# --- Time and the economy ---
const SPEEDS := [0, 1, 2, 4]    # days a second
const MONTH := 30
const YEAR := 360
const RES := ["energy", "ore", "food", "alloy", "research", "sway"]
const RES_LABELS := {"energy": "Energy", "ore": "Ore", "food": "Food", "alloy": "Alloy", "research": "Research", "sway": "Sway"}
const START_RES := {"energy": 100, "ore": 120, "food": 80, "alloy": 100, "research": 0, "sway": 50}
const CAPITAL_YIELD := {"energy": 8, "ore": 6, "food": 6, "alloy": 4, "research": 3, "sway": 2}
const COLONY_YIELD := {"energy": 1, "food": 1, "sway": 0.5}
const OUTPOST_YIELD := {"energy": 1, "ore": 1}
const SHIP_UPKEEP := {"energy": 1}
const DISTRICTS := {
	"power": {"name": "Power", "makes": {"energy": 4}},
	"mine": {"name": "Mine", "makes": {"ore": 4}},
	"farm": {"name": "Farm", "makes": {"food": 4}},
	"lab": {"name": "Lab", "makes": {"research": 3}},
	"foundry": {"name": "Foundry", "makes": {"alloy": 3, "ore": -2}},
	"housing": {"name": "Housing", "makes": {}},
}
const DISTRICT_ORDER := ["power", "mine", "farm", "lab", "foundry", "housing"]
const DISTRICT_COST := {"ore": 40}
const DISTRICT_DAYS := 20
const MOON_SLOTS := 2
const SHIPS := {
	"surveyor": {"name": "Surveyor", "cost": {"alloy": 30}, "days": 20, "speed": 0.12, "hp": 15},
	"constructor": {"name": "Constructor", "cost": {"alloy": 40}, "days": 30, "speed": 0.09, "hp": 20},
	"colony": {"name": "Colony ship", "cost": {"alloy": 60, "food": 40}, "days": 45, "speed": 0.08, "hp": 25},
	"freighter": {"name": "Freighter", "cost": {"alloy": 40}, "days": 20, "speed": 0.1, "hp": 20},
	"corvette": {"name": "Corvette", "cost": {"alloy": 50}, "days": 30, "speed": 0.14, "hp": 40, "attack": 6},
}
const SHIP_ORDER := ["surveyor", "constructor", "colony", "freighter", "corvette"]
const SHIP_ACTS := ["move", "survey", "outpost", "settle", "trade", "orbit", "bombard", "stop"]
# Trade: a freighter shuttles between two of your systems (one with a world)
# and earns Energy at each end: base + per lane hop, more if both are worlds.
const TRADE_DOCK := 8            # days loading at each end
const TRADE_BASE := 1.0
const TRADE_PER_HOP := 0.5
const TRADE_BOTH_WORLDS := 1.5
# Orbit defence and bombardment
const DEFENCES := {
	"platform": {"name": "Defence platform", "short": "Platform", "cost": {"alloy": 40}, "days": 20},
	"shield": {"name": "Planetary shield", "short": "Shield", "cost": {"alloy": 60, "energy": 40}, "days": 30},
}
const PLATFORM_HP := 30.0
const PLATFORM_ATTACK := 4.0
const MAX_PLATFORMS := 4
const SHIELD_MAX := 60.0
const SHIELD_REGEN := 4.0        # a day, when not under fire
const INTEGRITY_HIT := 0.5       # of the damage that gets through
const INTEGRITY_REGEN := 1.0
const RUIN_MARKS := [75.0, 50.0, 25.0]   # a district falls each time integrity drops past one
const SHIP_REPAIR := 2.0         # hp a day in your own system with no enemies there
const ALERT_DAYS := 5            # a "!" stays on a system this long after a fight
const PEACE_AFTER := 180         # days before a rival takes peace

# --- People (step 3) ---
const CAPITAL_POP := 8.0
const COLONY_POP := 1.0
const HOUSING_PER_SIZE := 2.0
const CAPITAL_HOUSING := 4.0
const HOUSING_DISTRICT := 3.0
const FOOD_PER_POP := 0.5        # a month
const RESEARCH_PER_POP := 0.2    # people think, whatever their work
const GROWTH_BASE := 0.3         # people a month, times habitability...
const GROWTH_SHARE := 0.04       # ...plus this share of who's there
const STARVE := 0.5              # people lost a month with no food in store
const STABILITY_BASE := 55.0
const IDLE_UNREST := 2.0         # stability lost per person with no district to work
const POP_PER_BUILDING := 4.0
const MAX_BUILDINGS := 5
const BUILDINGS := {
	"academy": {"name": "Academy", "makes": {"research": 4}, "cost": {"ore": 60, "alloy": 20}, "days": 30, "tech": "c_academy", "text": "+4 research"},
	"civic": {"name": "Civic Hall", "makes": {"sway": 1}, "stability": 15.0, "cost": {"ore": 50}, "days": 25, "tech": "l_civic", "text": "+15 stability, +1 sway"},
	"clinic": {"name": "Gene Clinic", "makes": {}, "growth": 0.5, "cost": {"ore": 50, "food": 30}, "days": 25, "tech": "l_gene", "text": "people grow 50% faster"},
	"smelter": {"name": "Smelter", "makes": {"alloy": 3, "energy": -1}, "cost": {"ore": 70}, "days": 30, "tech": "c_found", "text": "+3 alloy, -1 energy"},
	"exchange": {"name": "Exchange", "makes": {"energy": 3, "sway": 0.5}, "cost": {"ore": 50, "alloy": 10}, "days": 25, "tech": "", "text": "+3 energy, +0.5 sway"},
}
const BUILDING_ORDER := ["exchange", "civic", "academy", "smelter", "clinic"]

# --- Research (step 3): three fields, five tiers; a tier-5 Breakthrough wins ---
const FIELDS := ["matter", "life", "craft"]
const FIELD_LABELS := {"matter": "Matter", "life": "Life", "craft": "Craft"}
# fx keys: yield {district: +share}, housing, growth, stability, hab (non-kin
# worlds), speed, attack, shield, trade, yard (build time -share), upkeep
# (-share), platforms (+most), outpost (energy each)
const TECHS := {
	"m_fusion": {"name": "Fusion Cores", "field": "matter", "tier": 1, "cost": 50, "fx": {"yield": {"power": 0.25}}, "text": "Power districts make 25% more."},
	"m_lanes": {"name": "Lane Charting", "field": "matter", "tier": 1, "cost": 50, "fx": {"speed": 0.2}, "text": "Ships fly 20% faster."},
	"m_lances": {"name": "Lance Batteries", "field": "matter", "tier": 2, "cost": 100, "fx": {"attack": 0.25}, "text": "Corvettes and platforms hit 25% harder."},
	"m_deflect": {"name": "Deflector Grids", "field": "matter", "tier": 2, "cost": 100, "fx": {"shield": 0.5}, "text": "Planetary shields hold 50% more and mend faster."},
	"m_grid": {"name": "Stellar Grid", "field": "matter", "tier": 3, "cost": 180, "fx": {"yield": {"power": 0.25}, "outpost": 1}, "text": "Power +25% more; each outpost +1 energy."},
	"m_jump": {"name": "Jump Drives", "field": "matter", "tier": 3, "cost": 180, "fx": {"speed": 0.25}, "text": "Ships fly 25% faster again."},
	"m_tap": {"name": "Singularity Taps", "field": "matter", "tier": 4, "cost": 300, "fx": {"yield": {"power": 0.5}}, "text": "Power districts make 50% more."},
	"m_aegis": {"name": "Aegis Shells", "field": "matter", "tier": 4, "cost": 300, "fx": {"shield": 0.5, "attack": 0.25}, "text": "Shields +50%, guns +25%."},
	"m_break": {"name": "Matter Breakthrough", "field": "matter", "tier": 5, "cost": 1200, "fx": {}, "wins": true, "text": "Tame the stars' own fire. Finishing it wins the game."},
	"l_agri": {"name": "Hydroponic Tiers", "field": "life", "tier": 1, "cost": 50, "fx": {"yield": {"farm": 0.25}}, "text": "Farm districts make 25% more."},
	"l_civic": {"name": "Civic Halls", "field": "life", "tier": 1, "cost": 50, "fx": {"stability": 5}, "text": "+5 stability; worlds can raise a Civic Hall."},
	"l_gene": {"name": "Gene Tailoring", "field": "life", "tier": 2, "cost": 100, "fx": {"growth": 0.5}, "text": "People grow 50% faster; worlds can raise a Gene Clinic."},
	"l_shape": {"name": "Climate Shaping", "field": "life", "tier": 2, "cost": 100, "fx": {"hab": 0.2}, "text": "Worlds unlike your home are 20% more habitable."},
	"l_spires": {"name": "Arcology Spires", "field": "life", "tier": 3, "cost": 180, "fx": {"housing": 3}, "text": "Every world houses 3 more people."},
	"l_purpose": {"name": "Shared Purpose", "field": "life", "tier": 3, "cost": 180, "fx": {"stability": 10}, "text": "+10 stability on every world."},
	"l_long": {"name": "Long Life", "field": "life", "tier": 4, "cost": 300, "fx": {"growth": 0.5, "stability": 5}, "text": "People grow 50% faster; +5 stability."},
	"l_adapt": {"name": "Adaptive Biology", "field": "life", "tier": 4, "cost": 300, "fx": {"hab": 0.2, "housing": 2}, "text": "Strange worlds +20% habitable; +2 housing."},
	"l_break": {"name": "Life Breakthrough", "field": "life", "tier": 5, "cost": 1200, "fx": {}, "wins": true, "text": "Life that thrives anywhere. Finishing it wins the game."},
	"c_bores": {"name": "Deep Bores", "field": "craft", "tier": 1, "cost": 50, "fx": {"yield": {"mine": 0.25}}, "text": "Mine districts make 25% more."},
	"c_found": {"name": "Orbital Foundries", "field": "craft", "tier": 1, "cost": 50, "fx": {"yield": {"foundry": 0.25}}, "text": "Foundries +25%; worlds can raise a Smelter."},
	"c_academy": {"name": "Research Academies", "field": "craft", "tier": 2, "cost": 100, "fx": {"yield": {"lab": 0.25}}, "text": "Labs +25%; worlds can raise an Academy."},
	"c_compacts": {"name": "Trade Compacts", "field": "craft", "tier": 2, "cost": 100, "fx": {"trade": 0.25}, "text": "Trade routes earn 25% more."},
	"c_yards": {"name": "Automated Yards", "field": "craft", "tier": 3, "cost": 180, "fx": {"yard": 0.25}, "text": "Ships are built 25% faster."},
	"c_bastion": {"name": "Bastion Works", "field": "craft", "tier": 3, "cost": 180, "fx": {"platforms": 2}, "text": "Worlds hold 2 more defence platforms."},
	"c_forge": {"name": "Nanoforges", "field": "craft", "tier": 4, "cost": 300, "fx": {"yield": {"foundry": 0.5, "mine": 0.25}}, "text": "Foundries +50%, mines +25%."},
	"c_logistics": {"name": "Fleet Logistics", "field": "craft", "tier": 4, "cost": 300, "fx": {"upkeep": 0.5}, "text": "Ships cost half as much energy to keep."},
	"c_break": {"name": "Craft Breakthrough", "field": "craft", "tier": 5, "cost": 1200, "fx": {}, "wins": true, "text": "Build anything, anywhere. Finishing it wins the game."},
}
const SURVEY_DAYS := 8
const OUTPOST_COST := {"alloy": 40}
const OUTPOST_DAYS := 20
const SETTLE_DAYS := 15
const MAX_LOG := 30

# --- The bridge and the table (metres) ---
const TABLE_R := 1.0
const TABLE_H := 0.85
const HOLO_Y := 0.14            # the galaxy's plane above the table top
const HOLO_R := 0.85            # the galaxy's edge on the table at zoom 1
const CLIP_R := 0.96
const STAR_SIZE := 0.016
const TABLE_AHEAD := 1.1        # the table's middle, in front of you when the world opens
const ZOOM := [0.6, 6.0]
const PICK_MIN := 0.022         # how near the ray must pass a star to pick it
const ORBIT_R := [0.12, 0.8]    # the system view's innermost and outermost orbits

const HOLO_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec3 center;
uniform float radius;
uniform float glow = 1.0;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	if (distance(wp.xz, center.xz) > radius) { discard; }
	ALBEDO = COLOR.rgb * glow;
	ALPHA = COLOR.a;
}
"""

var running := false
var settings := DEFAULTS.duplicate(true)

# The game: everything here is saved (stars and planets are made again from the seed).
var game_seed := 0
var size_name := "small"
var shape := "spiral"
var day := 0
var speed := 1
var stars: Array = []           # {name, pos (Vector2), kind, lanes [ids], owner, anomaly, planets [...]}
var empires: Array = []         # {name, color, climate, home, res {}, ai, known PackedByteArray (0 unseen, 1 seen, 2 surveyed)}
var ships: Array = []           # {id, kind, empire, name, at, path [], prog, task, left, star, planet}
var log_lines: Array = []       # newest last
var selected := {}              # {"star": i} | {"star": i, "planet": p} | {"ship": id}
var view := "galaxy"            # galaxy | system
var view_star := -1
var _next_ship := 1
var _day_t := 0.0
var _have_game := false
var winner := -1               # the empire that made a Breakthrough (-1: none yet)

var _lib: SlopitectModule
var _controls: SlopitectModule
var _audio: SlopitectModule
var _bridge: Node3D             # the room and the table, its middle at the table's foot
var _holo: Node3D               # the map: panned, zoomed and turned by the grips
var _galaxy_node: Node3D
var _system_node: Node3D
var _star_mm: MultiMeshInstance3D
var _hex_mm: MultiMeshInstance3D
var _ship_mm: MultiMeshInstance3D
var _lanes_mesh: MeshInstance3D
var _hover_ring: MeshInstance3D
var _pick_ring: MeshInstance3D
var _hover_label: Label3D
var _holo_mat: ShaderMaterial
var _planet_nodes: Array = []   # system view: {node, moons [], label, orbit_r, phase, speed}
var _sys_ships: Array = []      # system view: {node, ship id, phase}
var _swapped := {}
var _save_path := ""
var _return_to := ""
var _confirm_new := false
var _held := false              # the game window is open during a game: buttons go to it
var _hover := {}                # what the ray points at: {"star": i} or {"planet": p}
var _grips := {}                # hand -> the controller's place when that grip went down
var _grip_start := {}           # {"pos", "zoom", "turn", "mid", "span", "angle"}
var _zoom := 1.0
var _turn := 0.0
var _pan := Vector2.ZERO        # metres on the table
var _ui_due := {}               # panel -> true: redraw at the next chance
var _ui_t := 0.0
var _pick_slot := -1            # Build tab: the empty slot being filled
var _sounds := {}
var _drone := -1
var last_sound := ""
var _alerts := {}               # star -> the last day there was a fight there
var _shots: Array = []          # today's fire: {star, from {ship|planet}, to {ship|planet}}
var _beams: MeshInstance3D      # system view: today's fire as lines
var _route_mesh: MeshInstance3D # galaxy view: your trade routes, dotted
var _alert_mm: MultiMeshInstance3D  # galaxy view: red rings on systems with a fight


func setup() -> String:
	register("soular_start", _start, "play SOUL-ar System (goes to its world first; starts a new game if there's none)")
	register("soular_stop", _stop, "stop playing (you stay in the SOUL-ar world)")
	register("soular_status", _status, "the game: day, speed, your empire's resources and income, your worlds and ships, what's picked, the view, the latest news")
	register("soular_set", _set_command, "the game's settings (usable in the headset): size (small, medium, large), shape (spiral, disc, ring, cluster), climate (temperate, ocean, jungle, arid, frozen), color (0 to 7) for new games; sounds (true/false)")
	register("soular_do", _do, "the windows: act = toggle (goes to the SOUL-ar world first), show, hide, start, leave, new, panels (Outliner and Selection), card (the planet card)")
	register("soular_leave", _leave, "save, stop and go back from the SOUL-ar world to the world you came from")
	register("soular_new", _new_command, "start a new game: optional seed, size, shape, climate, color; replace true is needed when a game exists (it's lost)")
	register("soular_save", _save_command, "save the game now")
	register("soular_speed", _speed_command, "game speed: speed 0 (pause), 1, 2 or 4 days a second")
	register("soular_select", _select_command, "pick something: star (number), optional planet (number in that system), or ship (id); nothing clears the pick")
	register("soular_view", _view_command, "the map: view galaxy, or view system with star (number)")
	register("soular_order", _order_command, "order one of your ships: ship (id), act = move (star), survey (star), outpost (star), settle (star, planet), trade (star: a freighter shuttles between where it is and there), orbit (star, planet), bombard (star, planet: a corvette, at war), stop")
	register("soular_build", _build_command, "build at one of your worlds: star, planet, then ship (surveyor, constructor, colony, freighter, corvette), slot (number) with district (power, mine, farm, lab, foundry), defence (platform, shield), or building (exchange, civic, academy, smelter, clinic)")
	register("soular_war", _war_command, "war and peace with a rival: empire (number, 1 up; soular_status lists them), act = declare or peace")
	register("soular_research", _research_command, "research: tech (an id from the list) starts it in its field; nothing lists every tech with its state, cost and progress")
	register("soular_star", _star_command, "what you know of a star: star (number): name, kind, owner, lanes, planets (if surveyed)")
	set_process(false)
	return ""


func lib_ready(lib) -> void:
	_lib = lib
	if lib == null:
		_controls = null
		_audio = null
		return
	_load_settings()
	lib.watch(self, "controls", _controls_here, _controls_gone)
	lib.watch(self, "audio", _audio_here, _audio_gone)
	lib.follow(self, "projects", "project_changed", _on_world_changed)
	for ui_name in ["vrui", "ui"]:
		lib.follow(self, ui_name, "panel_shown", _panel_shown)
	if _projects() != null and in_world():
		_stage_on()
	lib.touch(self)


func _controls_here(controls: SlopitectModule) -> void:
	_controls = controls


func _controls_gone(_old: SlopitectModule) -> void:
	_controls = null


func _audio_here(audio: SlopitectModule) -> void:
	_audio = audio
	if _bridge != null:
		_start_drone()


func _audio_gone(_old: SlopitectModule) -> void:
	_audio = null
	_drone = -1


func _exit_tree() -> void:
	_stop_game()
	_save_game()
	_wait_for_save()
	_stage_off()
	for p in PANELS:
		ctx["server"].run({"cmd": "ui_remove", "id_panel": p})


# --- Menu, Settings, windows ------------------------------------------------------

func menu_info() -> Dictionary:
	return {"id": "soular", "label": "SOUL-ar", "order": 63, "group": "play", "action": {"cmd": "soular_do", "act": "toggle"}}


func hand_info() -> Dictionary:
	return {"id": "soular", "label": "SOUL-ar", "order": 63, "action": {"cmd": "soular_do", "act": "toggle"}}


func settings_info() -> Dictionary:
	var sizes := []
	for s in SIZE_ORDER:
		sizes.append({"label": SIZE_LABELS[s], "value": s})
	var shapes := []
	for s in SHAPES:
		shapes.append({"label": SHAPE_LABELS[s], "value": s})
	return {"title": TITLE, "order": 48, "section": "Games", "settings": [
		{"id": "size", "type": "choice", "label": "Galaxy size for new games", "value": settings["size"], "options": sizes, "columns": 3,
			"set": {"cmd": "soular_set", "size": "{value}"}},
		{"id": "shape", "type": "choice", "label": "Galaxy shape for new games", "value": settings["shape"], "options": shapes, "columns": 4,
			"set": {"cmd": "soular_set", "shape": "{value}"}},
		{"id": "sounds", "type": "toggle", "label": "Game sounds", "value": settings["sounds"],
			"set": {"cmd": "soular_set", "sounds": "{value}"}},
		{"id": "start", "type": "button", "label": "Play", "set": {"cmd": "soular_start"}},
		{"id": "save", "type": "button", "label": "Save the game now", "set": {"cmd": "soular_save"}},
		{"id": "leave", "type": "button", "label": "Leave the SOUL-ar world", "set": {"cmd": "soular_leave"}},
	]}


# Before vrui.gd (0), whose window toggles are on A, B and Y too, and grab.gd
# (on the grips); after pause (-10). Only while a game runs.
func action_order() -> int:
	return -6


func on_action(action: String, down: bool) -> bool:
	if not running or _held:
		return false
	match action:
		"point":
			if down and _pointing_at_window():
				return false
			if down:
				_tap()
			return true
		"grab_left", "grab_right":
			var hand := "left" if action == "grab_left" else "right"
			if down and hand == "right" and _pointing_at_window():
				return false
			_grip(hand, down)
			return true
		"right_a":
			if down:
				_speed_command({"speed": 0 if speed > 0 else _last_speed})
			return true
		"right_b":
			if down:
				_back()
			return true
		"left_y":
			if down:
				_toggle_side_panels()
			return true
	return false


var _last_speed := 1


func _pointing_at_window() -> bool:
	var ui: SlopitectModule = _lib.module("vrui") if _lib else null
	return ui != null and ui.has_method("pointing") and not String(ui.call("pointing")).is_empty()


func _run(request: Dictionary) -> Dictionary:
	return ctx["server"].run(request)


func _has_ui() -> bool:
	return ctx["modules"].module("vrui") != null or ctx["modules"].module("ui") != null


func _panel_exists(id_panel: String) -> bool:
	return _has_ui() and _run({"cmd": "ui_get", "id_panel": id_panel}).get("ok", false)


func _shown(id_panel: String) -> bool:
	var got := _run({"cmd": "ui_get", "id_panel": id_panel}) if _has_ui() else {}
	return got.get("ok", false) and got.get("panel", {}).get("visible", false)


func _hide(id_panel: String) -> void:
	if _panel_exists(id_panel):
		_run({"cmd": "ui_show", "id_panel": id_panel, "visible": false})


func _do(request: Dictionary) -> Dictionary:
	match request.get("act"):
		"toggle":
			if in_world() and _shown(PANEL):
				_hide(PANEL)
				return {"ok": true, "shown": false}
			var problem := _enter()
			if not problem.is_empty():
				return {"ok": false, "error": problem}
			return _show_window()
		"show":
			return _show_window()
		"hide":
			_hide(PANEL)
			return {"ok": true, "shown": false}
		"start":
			return _start({})
		"leave":
			return _leave({})
		"new":
			if _have_game and not _confirm_new:
				_confirm_new = true
				_build_window()
				return {"ok": true, "asking": true}
			_confirm_new = false
			var made := _new_command({"replace": true})
			if made.get("ok", false):
				_start({})
			return made
		"panels":
			return _toggle_side_panels()
		"card":
			if not selected.has("planet"):
				return {"ok": false, "error": "pick a planet first"}
			_show_card()
			return {"ok": true}
		"noop":
			return {"ok": true}
		"research":
			return _show_research()
		"tech":
			return _press_tech(String(request.get("tech", "")))
		"close_card":
			_hide(CARD)
			return {"ok": true}
		"pick_slot":
			_pick_slot = int(request.get("slot", -1))
			_due(CARD)
			return {"ok": true}
		"pick_color", "pick_climate", "pick_size", "pick_shape":
			var key: String = {"pick_color": "color", "pick_climate": "climate", "pick_size": "size", "pick_shape": "shape"}[request["act"]]
			return _set_command({key: request.get("value")})
	return {"ok": false, "error": "\"act\" must be toggle, show, hide, start, leave, new, panels or card"}


func _show_window() -> Dictionary:
	if not is_inside_tree():
		return {"ok": false, "error": "SOUL-ar is unloading"}
	if not _has_ui():
		return {"ok": false, "error": "the SOUL-ar window needs the vrui module"}
	var problem := _build_window()
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	_run({"cmd": "ui_show", "id_panel": PANEL, "visible": true})
	return {"ok": true, "shown": true}


func _panel_shown(id_panel: String, on: bool) -> void:
	if id_panel == PANEL:
		_held = on and running
		_grips.clear()
		_show_hover(false)


func _show_if_idle() -> void:
	if not running and is_inside_tree():
		_show_window()


# A panel to redraw soon (the next frame the game runs, at most twice a second).
func _due(id_panel: String) -> void:
	_ui_due[id_panel] = true
	if _bridge != null:
		set_process(true)


# What each panel was last drawn with: drawing the same again is skipped
# (vrui rebuilds every element of a panel it's sent).
var _drawn := {}


func _put_panel(id_panel: String, title: String, size: Vector2, els: Array, extra := {}) -> String:
	var request := {"id_panel": id_panel, "elements": els}
	var key := [els, extra.get("pages"), extra.get("title")]
	if _panel_exists(id_panel):
		if _drawn.get(id_panel) == key:
			return ""
		request["cmd"] = "ui_update"
		for k in extra:
			if k in ["pages", "title"]:
				request[k] = extra[k]
	else:
		request.merge({"cmd": "ui_add", "title": title, "size": [size.x, size.y], "chrome": true, "visible": false})
		request.merge(extra)
	var reply := _run(request)
	if not reply.get("ok", false):
		_drawn.erase(id_panel)
		return "%s: %s" % [id_panel, reply.get("error", "couldn't be drawn")]
	_drawn[id_panel] = key.duplicate(true)
	return ""


func _build_window() -> String:
	if not _has_ui():
		return "the SOUL-ar window needs the vrui module"
	var els := []
	var w := PANEL_SIZE.x - 0.08
	var y := PANEL_SIZE.y / 2.0 - 0.08
	var third := [w / 3.0 - 0.02, 0.06]
	els.append({"type": "text", "id": "status", "text": _window_text(), "at": [0.0, y - 0.02], "width": w})
	y -= 0.15
	if _have_game and not _confirm_new:
		els.append({"type": "button", "id": "play", "label": "Resume" if running else "Play", "at": [-w / 3.0, y], "size": third, "color": "ok",
			"action": {"cmd": "soular_start"}})
		els.append({"type": "button", "id": "save", "label": "Save", "at": [0.0, y], "size": third, "color": "button",
			"action": {"cmd": "soular_save"}})
		els.append({"type": "button", "id": "leave", "label": "Leave", "at": [w / 3.0, y], "size": third, "color": "button",
			"action": {"cmd": "soular_leave"}})
		y -= 0.1
	els.append({"type": "text", "id": "size_head", "text": "New game: galaxy size and shape", "color": "muted", "at": [0.0, y + 0.06], "width": w})
	for i in SIZE_ORDER.size():
		var s: String = SIZE_ORDER[i]
		els.append({"type": "button", "id": "size_" + s, "label": SIZE_LABELS[s], "at": [(i - 1) * w / 3.0, y], "size": [w / 3.0 - 0.02, 0.05],
			"color": "accent" if settings["size"] == s else "button", "action": {"cmd": "soular_do", "act": "pick_size", "value": s}})
	y -= 0.065
	for i in SHAPES.size():
		var s: String = SHAPES[i]
		els.append({"type": "button", "id": "shape_" + s, "label": SHAPE_LABELS[s], "at": [(i - 1.5) * w / 4.0, y], "size": [w / 4.0 - 0.02, 0.05],
			"color": "accent" if settings["shape"] == s else "button", "action": {"cmd": "soular_do", "act": "pick_shape", "value": s}})
	y -= 0.09
	els.append({"type": "text", "id": "kin_head", "text": "Your people's home climate and colour", "color": "muted", "at": [0.0, y + 0.06], "width": w})
	for i in HABITABLE.size():
		var c: String = HABITABLE[i]
		els.append({"type": "button", "id": "climate_" + c, "label": CLIMATE_LABELS[c], "at": [(i - 2) * w / 5.0, y], "size": [w / 5.0 - 0.015, 0.05],
			"color": "accent" if settings["climate"] == c else "button", "action": {"cmd": "soular_do", "act": "pick_climate", "value": c}})
	y -= 0.065
	for i in COLORS.size():
		var col: Color = COLORS[i]
		els.append({"type": "button", "id": "color_%d" % i, "label": ("[%s]" if int(settings["color"]) == i else "%s") % COLOR_LABELS[i],
			"at": [(i - 3.5) * w / 8.0, y], "size": [w / 8.0 - 0.01, 0.05], "color": "#" + col.darkened(0.35).to_html(false),
			"action": {"cmd": "soular_do", "act": "pick_color", "value": i}})
	y -= 0.085
	els.append({"type": "button", "id": "new", "label": "Sure? Press again" if _confirm_new else "New game", "at": [-w / 4.0, y], "size": [w / 2.0 - 0.02, 0.06],
		"color": "notice" if _confirm_new else ("button" if _have_game else "ok"), "action": {"cmd": "soular_do", "act": "new"}})
	els.append({"type": "button", "id": "leave2" if _have_game else "leave", "label": "Leave", "at": [w / 4.0, y], "size": [w / 2.0 - 0.02, 0.06], "color": "button",
		"action": {"cmd": "soular_leave"}})
	y -= 0.08
	els.append({"type": "text", "id": "help", "color": "muted", "at": [0.0, y], "width": w,
		"text": "Trigger: pick / send   Grips: pan, zoom, turn\nA: pause   B: back   Y: side windows"})
	return _put_panel(PANEL, TITLE, PANEL_SIZE, els)


func _window_text() -> String:
	if not _have_game:
		return "Chart a galaxy, claim its stars and settle new worlds.\nPick a galaxy and your people, then New game."
	var you: Dictionary = empires[0]
	var mine := _owned_stars(0).size()
	var won := ""
	if winner >= 0:
		won = "\n%s won with a Breakthrough. Play on, or start a new game." % ("You" if winner == 0 else empires[winner]["name"])
	return "%s, %s.\n%d systems, %d worlds, %d ships. %s.%s" % [you["name"], _date(), mine, _colonies_of(0).size(), _ships_of(0).size(),
		"Playing" if running else "Paused" if speed == 0 else "Ready", won]


func _toggle_side_panels() -> Dictionary:
	if not _has_ui() or _bridge == null:
		return {"ok": false, "error": "the side windows need the vrui module and the SOUL-ar world"}
	var on := not _shown(OUT)
	if on:
		_build_side()
	for p in [OUT, SEL]:
		if _panel_exists(p):
			_run({"cmd": "ui_show", "id_panel": p, "visible": on})
	return {"ok": true, "shown": on}


# --- The world panels: top bar, Outliner, Selection ----------------------------------

# Where a world panel goes: around the table, facing where you stood when it opened.
func _panel_place(side: float, ahead: float, height: float) -> Dictionary:
	var b := _bridge.global_transform
	var at := b * Vector3(side, height, ahead)
	var you := b * Vector3(0, height, TABLE_AHEAD)
	var to := you - at
	var yaw := rad_to_deg(atan2(to.x, to.z))
	return {"place": "world", "position": [at.x, at.y, at.z], "rotation": [0.0, yaw, 0.0], "keep_place": true}


func _build_top() -> void:
	if not _has_ui() or _bridge == null or not _have_game:
		return
	var els := []
	var w := TOP_SIZE.x - 0.04
	els.append({"type": "text", "id": "date", "text": _date(), "at": [-w / 2.0 + 0.12, 0.035], "width": 0.24})
	for i in SPEEDS.size():
		var s: int = SPEEDS[i]
		els.append({"type": "button", "id": "speed_%d" % s, "label": "Pause" if s == 0 else "%dx" % s, "at": [-w / 2.0 + 0.3 + i * 0.1, 0.035], "size": [0.09, 0.045],
			"color": "accent" if speed == s else "button", "action": {"cmd": "soular_speed", "speed": s}})
	els.append({"type": "button", "id": "research", "label": "Research", "at": [w / 2.0 - 0.19, 0.035], "size": [0.14, 0.045], "color": "button",
		"action": {"cmd": "soular_do", "act": "research"}})
	els.append({"type": "button", "id": "menu", "label": "Game", "at": [w / 2.0 - 0.06, 0.035], "size": [0.1, 0.045], "color": "button",
		"action": {"cmd": "soular_do", "act": "show"}})
	els.append({"type": "text", "id": "res", "text": _res_line(0), "at": [0.0, -0.035], "width": w})
	var place := _panel_place(0.0, -0.75, 1.62)
	# The date and resources are left out of the comparison: they change
	# every day and go through _update_top_line, not a rebuilt panel.
	var key := els.duplicate(true)
	key[0]["text"] = ""
	key[-1]["text"] = ""
	if _panel_exists(TOP):
		if _drawn.get(TOP) == [key]:
			_update_top_line()
			return
		_run({"cmd": "ui_update", "id_panel": TOP, "elements": els})
		_drawn[TOP] = [key]
	else:
		var request := {"cmd": "ui_add", "id_panel": TOP, "title": TITLE, "size": [TOP_SIZE.x, TOP_SIZE.y], "chrome": false, "visible": true, "scale": 1.3,
			"elements": els}
		request.merge(place)
		if _run(request).get("ok", false):
			_drawn[TOP] = [key]
		else:
			_drawn.erase(TOP)
	_top_texts.clear()
	_update_top_line()  # the live date and resources over what was just drawn


# The date and resources change many times a minute: they go through vrui's
# set_text (the label alone, not saved, the panel not built again), and only
# when they read differently from what's shown.
var _top_texts := {}


func _update_top_line() -> void:
	if not _panel_exists(TOP):
		return
	var ui: SlopitectModule = _lib.module("vrui") if _lib else null
	for id_element in ["date", "res"]:
		var text := _date() if id_element == "date" else _res_line(0)
		if _top_texts.get(id_element) == text:
			continue
		_top_texts[id_element] = text
		if ui and ui.has_method("set_text") and ui.call("set_text", TOP, id_element, text):
			continue
		_run({"cmd": "ui_element_update", "id_panel": TOP, "id_element": id_element, "text": text})


func _res_line(e: int) -> String:
	var income := income_of(e)
	var parts := []
	for r in RES:
		var v := float(empires[e]["res"][r])
		var d := float(income[r])
		parts.append("%s %d (%s%s)" % [RES_LABELS[r], int(v), "+" if d >= 0.0 else "", _num(d)])
	return "   ".join(parts)


# vrui labels hold at most 40 characters (a longer one breaks the window).
func _fit(label: String) -> String:
	return label if label.length() <= 40 else label.left(39) + "…"


func _num(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v


func _build_side() -> void:
	if not _has_ui() or _bridge == null or not _have_game:
		return
	for problem in [_build_outliner(), _build_selection()]:
		if not problem.is_empty():
			push_warning("SOUL-ar: " + problem)


func _build_outliner() -> String:
	var els := []
	var w := SIDE_SIZE.x - 0.05
	var y := SIDE_SIZE.y / 2.0 - 0.07
	els.append({"type": "text", "id": "worlds_head", "text": "Worlds", "color": "muted", "at": [0.0, y], "width": w})
	y -= 0.055
	var shown := 0
	for c in _colonies_of(0):
		if shown >= 6:
			break
		var s: int = c[0]
		var p: int = c[1]
		var planet: Dictionary = stars[s]["planets"][p]
		els.append({"type": "button", "id": "w_%d_%d" % [s, p], "label": planet["name"], "at": [0.0, y], "size": [w, 0.045],
			"color": "accent" if selected.get("star", -1) == s and selected.get("planet", -1) == p else "button",
			"action": {"cmd": "soular_select", "star": s, "planet": p}})
		y -= 0.052
		shown += 1
	y -= 0.01
	els.append({"type": "text", "id": "ships_head", "text": "Ships", "color": "muted", "at": [0.0, y], "width": w})
	y -= 0.055
	shown = 0
	for ship in _ships_of(0):
		if shown >= 6:
			break
		els.append({"type": "button", "id": "s_%d" % ship["id"], "label": _fit("%s: %s" % [ship["name"], _ship_doing(ship)]), "at": [0.0, y], "size": [w, 0.045],
			"color": "accent" if selected.get("ship", -1) == ship["id"] else "button",
			"action": {"cmd": "soular_select", "ship": ship["id"]}})
		y -= 0.052
		shown += 1
	y -= 0.01
	var state := []
	var foes := []
	for o in empires[0]["war"]:
		foes.append(empires[o]["name"])
	if not foes.is_empty():
		state.append("At war with " + ", ".join(foes))
	if float(empires[0].get("trade_last", 0.0)) > 0.0 or float(empires[0].get("trade", 0.0)) > 0.0:
		state.append("Trade: +%s energy last month" % _num(float(empires[0].get("trade_last", 0.0))))
	if not state.is_empty():
		els.append({"type": "text", "id": "state", "text": "\n".join(state), "color": "notice" if not foes.is_empty() else "muted", "at": [0.0, y - 0.02], "width": w})
		y -= 0.05 * state.size()
	var news := log_lines.slice(maxi(0, log_lines.size() - 3))
	news.reverse()
	els.append({"type": "text", "id": "news", "text": "\n".join(news), "color": "muted", "at": [0.0, maxf(y - 0.06, -SIDE_SIZE.y / 2.0 + 0.08)], "width": w})
	var extra := _panel_place(-1.4, 0.15, 1.35)
	extra["scale"] = 1.2
	return _put_panel(OUT, "Outliner", SIDE_SIZE, els, extra)


func _build_selection() -> String:
	var els := []
	var w := SIDE_SIZE.x - 0.05
	var y := SIDE_SIZE.y / 2.0 - 0.07
	var text := "Nothing picked.\nPoint at a star and pull the trigger."
	var buttons := []   # [id, label, action, colour]
	if selected.has("ship"):
		var ship := ship_by_id(int(selected["ship"]))
		if not ship.is_empty():
			text = "%s (%s, hull %d/%d)\n%s\nAt %s." % [ship["name"], SHIPS[ship["kind"]]["name"], int(ceil(ship["hp"])), SHIPS[ship["kind"]]["hp"],
				_ship_doing(ship), stars[ship["at"]]["name"]]
			if ship["empire"] != 0:
				text += "\nOf %s%s." % [empires[ship["empire"]]["name"], " (at war)" if at_war(0, ship["empire"]) else ""]
			if ship["empire"] == 0:
				text += "\nPoint at a star to send it there."
				var here: int = ship["at"]
				if ship["kind"] == "freighter" and ship["path"].is_empty() and ship["task"] != "trade":
					var ends := []
					for o in _owned_stars(0):
						if _can_trade(ship, o).is_empty():
							ends.append([find_path(here, o).size(), o])
					ends.sort()
					for end in ends.slice(0, 3):
						var o: int = end[1]
						buttons.append(["trade_%d" % o, "Trade with %s (+%s energy a trip)" % [stars[o]["name"], _num(trade_value(0, [here, o]))],
							{"cmd": "soular_order", "ship": ship["id"], "act": "trade", "star": o}, "ok"])
				if SHIPS[ship["kind"]].has("attack") and ship["path"].is_empty():
					for p in stars[here]["planets"].size():
						if _can_bombard(ship, here, p).is_empty() and not (ship["task"] == "bombard" and ship["planet"] == p):
							buttons.append(["bombard_%d" % p, "Bombard %s" % stars[here]["planets"][p]["name"],
								{"cmd": "soular_order", "ship": ship["id"], "act": "bombard", "star": here, "planet": p}, "notice"])
				if ship["kind"] == "constructor" and ship["path"].is_empty() and _can_outpost(0, here).is_empty():
					buttons.append(["outpost", "Build outpost here (40 alloy)", {"cmd": "soular_order", "ship": ship["id"], "act": "outpost", "star": here}, "ok"])
				if ship["kind"] == "colony" and ship["path"].is_empty():
					for p in stars[here]["planets"].size():
						if _can_settle(0, here, p).is_empty():
							var pl: Dictionary = stars[here]["planets"][p]
							buttons.append(["settle_%d" % p, "Settle %s (%d%%)" % [pl["name"], int(habitability(0, pl) * 100)],
								{"cmd": "soular_order", "ship": ship["id"], "act": "settle", "star": here, "planet": p}, "ok"])
				if not ship["path"].is_empty() or ship["task"] != "":
					buttons.append(["stop", "Stop", {"cmd": "soular_order", "ship": ship["id"], "act": "stop"}, "button"])
	elif selected.has("star"):
		var s := int(selected["star"])
		text = _star_text(s, 0)
		if selected.has("planet"):
			var p := int(selected["planet"])
			var pl: Dictionary = stars[s]["planets"][p]
			text = "%s\n%s, size %d%s\nHabitability for you: %d%%" % [pl["name"], CLIMATE_LABELS[pl["climate"]], pl["size"],
				", %d moon%s" % [pl["moons"], "" if pl["moons"] == 1 else "s"] if pl["moons"] > 0 else "", int(habitability(0, pl) * 100)]
			if pl["owner"] >= 0:
				text += "\nWorld of %s" % empires[pl["owner"]]["name"]
				text += "\n%s" % _defence_line(pl)
			buttons.append(["card", "Planet card", {"cmd": "soular_do", "act": "card"}, "accent"])
			if pl["owner"] > 0 and at_war(0, pl["owner"]):
				var cv := _idle_warship(0, s)
				if not cv.is_empty():
					buttons.append(["bombard", "Send %s to bombard" % cv["name"], {"cmd": "soular_order", "ship": cv["id"], "act": "bombard", "star": s, "planet": p}, "notice"])
			elif pl["owner"] == 0:
				var cv := _idle_warship(0, s)
				if not cv.is_empty():
					buttons.append(["guard", "Send %s to guard it" % cv["name"], {"cmd": "soular_order", "ship": cv["id"], "act": "orbit", "star": s, "planet": p}, "button"])
			if pl["owner"] > 0:
				_war_button(buttons, pl["owner"])
		else:
			if view != "system" or view_star != s:
				buttons.append(["open", "Open system", {"cmd": "soular_view", "view": "system", "star": s}, "accent"])
			if stars[s]["owner"] > 0 and _known(0, s) > 0:
				_war_button(buttons, stars[s]["owner"])
			var known := _known(0, s)
			if known < 2:
				var sv := _idle_ship(0, "surveyor", s)
				if not sv.is_empty():
					buttons.append(["survey", "Send %s to survey" % sv["name"], {"cmd": "soular_order", "ship": sv["id"], "act": "survey", "star": s}, "ok"])
			if _can_outpost(0, s).is_empty() or _can_outpost(0, s) == "no constructor there":
				var cn := _idle_ship(0, "constructor", s)
				if not cn.is_empty() and stars[s]["owner"] < 0:
					buttons.append(["outpost", "Send %s: outpost" % cn["name"], {"cmd": "soular_order", "ship": cn["id"], "act": "outpost", "star": s}, "ok"])
			if known == 2 and stars[s]["owner"] == 0:
				var co := _idle_ship(0, "colony", s)
				if not co.is_empty():
					for p in stars[s]["planets"].size():
						var pl: Dictionary = stars[s]["planets"][p]
						if pl["owner"] < 0 and habitability(0, pl) >= SETTLE_MIN:
							buttons.append(["settle_%d" % p, "Settle %s (%d%%)" % [pl["name"], int(habitability(0, pl) * 100)],
								{"cmd": "soular_order", "ship": co["id"], "act": "settle", "star": s, "planet": p}, "ok"])
	els.append({"type": "text", "id": "info", "text": text, "at": [0.0, y - 0.1], "width": w})
	y = -0.02
	for b in buttons.slice(0, 5):
		els.append({"type": "button", "id": b[0], "label": _fit(b[1]), "at": [0.0, y], "size": [w, 0.05], "color": b[3], "action": b[2]})
		y -= 0.058
	var extra := _panel_place(1.4, 0.15, 1.35)
	extra["scale"] = 1.2
	return _put_panel(SEL, "Selection", SIDE_SIZE, els, extra)


func _war_button(buttons: Array, them: int) -> void:
	if at_war(0, them):
		buttons.append(["peace", "Ask %s for peace" % empires[them]["name"], {"cmd": "soular_war", "empire": them, "act": "peace"}, "button"])
	else:
		buttons.append(["war", "Declare war on %s" % empires[them]["name"], {"cmd": "soular_war", "empire": them, "act": "declare"}, "notice"])


# A warship of e's with nothing to do (parked, not bombarding), nearest s.
func _idle_warship(e: int, s: int) -> Dictionary:
	var best := {}
	var best_d := INF
	for ship in ships:
		if ship["empire"] == e and SHIPS[ship["kind"]].has("attack") and ship["path"].is_empty() and ship["task"] in ["", "orbit"]:
			var d: float = stars[ship["at"]]["pos"].distance_to(stars[s]["pos"])
			if d < best_d:
				best_d = d
				best = ship
	return best


func _defence_line(pl: Dictionary) -> String:
	var parts := ["Integrity %d%%" % int(round(float(pl.get("integrity", 100.0))))]
	if float(pl.get("shield_max", 0.0)) > 0.0:
		parts.append("shield %d/%d" % [int(pl["shield"]), int(pl["shield_max"])])
	parts.append("%d platform%s" % [platforms_of(pl), "" if platforms_of(pl) == 1 else "s"])
	return ", ".join(parts)


func _star_text(s: int, e: int) -> String:
	var star: Dictionary = stars[s]
	var known := _known(e, s)
	if known == 0:
		return "Uncharted star.\nSend a ship to see it."
	var t: String = "%s\n%s" % [star["name"], STAR_KINDS[star["kind"]]["name"]]
	if star["owner"] >= 0:
		t += ", held by %s" % empires[star["owner"]]["name"]
	else:
		t += ", unclaimed"
	if known < 2:
		return t + "\nNot surveyed yet."
	var ps: Array = star["planets"]
	if ps.is_empty():
		t += "\nNo planets."
	else:
		var names := []
		for pl in ps:
			names.append("%s %s%s" % [pl["name"].get_slice(" ", pl["name"].get_slice_count(" ") - 1), CLIMATE_LABELS[pl["climate"]],
				" (%d%%)" % int(habitability(e, pl) * 100) if habitability(e, pl) > 0.0 else ""])
		t += "\n" + ", ".join(names)
	if star["anomaly"]:
		t += "\nSomething odd shows on the scans."
	return t


# --- The planet card ---------------------------------------------------------------

func _show_card() -> void:
	if not _has_ui():
		return
	_pick_slot = -1
	_build_card()
	_hide(RESEARCH)  # the card and the Research window share the spot in front of you
	_run({"cmd": "ui_show", "id_panel": CARD, "visible": true})


func _build_card() -> String:
	if not selected.has("planet"):
		return "no planet picked"
	var s := int(selected["star"])
	var p := int(selected["planet"])
	var pl: Dictionary = stars[s]["planets"][p]
	var mine: bool = pl["owner"] == 0
	var w := CARD_SIZE.x - 0.06
	var top := CARD_SIZE.y / 2.0 - 0.12
	var els := []
	# Overview
	var yields := planet_yield(s, p)
	var lines := ["%s, %s world, size %d" % [pl["name"], CLIMATE_LABELS[pl["climate"]], pl["size"]],
		"Owner: %s" % (empires[pl["owner"]]["name"] if pl["owner"] >= 0 else "nobody"),
		"Habitability for you: %d%%" % int(habitability(0, pl) * 100)]
	var mods := []
	for k in CLIMATE_YIELDS.get(pl["climate"], {}):
		mods.append("%s %d%%" % [DISTRICTS[k]["name"], int(CLIMATE_YIELDS[pl["climate"]][k] * 100)])
	if not mods.is_empty():
		lines.append("This world: " + ", ".join(mods))
	if pl["owner"] >= 0:
		var ys := []
		for r in RES:
			if not is_zero_approx(float(yields.get(r, 0.0))):
				ys.append("%s %s%s" % [RES_LABELS[r], "+" if yields[r] > 0 else "", _num(yields[r])])
		lines.append("Each month: " + (", ".join(ys) if not ys.is_empty() else "nothing yet"))
		lines.append("People: %s of %s housed; %d of %d districts worked" % [_num(snappedf(float(pl["pop"]), 0.1)), _num(housing_of(s, p)), worked_of(pl), jobs_of(pl)])
		var why := []
		for part in stability_parts(s, p):
			if part[0] != "Base":
				why.append("%s %s%d" % [part[0], "+" if part[1] >= 0 else "", int(part[1])])
		lines.append("Stability %d%s" % [int(stability_of(s, p)), (" (" + ", ".join(why) + ")") if not why.is_empty() else ""])
		lines.append("Slots: %d used of %d" % [_used_slots(pl), pl["slots"].size()])
	els.append({"type": "text", "id": "overview", "page": "Overview", "text": "\n".join(lines), "at": [0.0, top - 0.12], "width": w})
	# Build: the hex slots, the planet's then each moon's
	var dx := 0.098
	var dy := 0.082
	var planet_slots: int = int(pl["size"]) * 2
	var per_row := 4
	for i in pl["slots"].size():
		var x: float
		var y: float
		if i < planet_slots:
			var row: int = i / per_row
			var col: int = i % per_row
			x = -w / 2.0 + 0.07 + col * dx + (dx / 2.0 if row % 2 == 1 else 0.0)
			y = top - 0.02 - row * dy
		else:
			var m: int = (i - planet_slots) / MOON_SLOTS
			var k: int = (i - planet_slots) % MOON_SLOTS
			x = w / 2.0 - 0.22 + k * dx + (dx / 2.0 if m % 2 == 1 else 0.0)
			y = top - 0.06 - m * (dy + 0.05)
			if k == 0:
				els.append({"type": "text", "id": "moon_%d" % m, "page": "Build", "text": "Moon %s" % ROMAN[m], "color": "muted", "at": [x + dx / 2.0, y + 0.05], "width": 0.2})
		var slot: String = pl["slots"][i]
		var label := "+"
		var color := "button"
		var action := {}
		if slot != "":
			label = DISTRICTS[slot]["name"]
			color = "ok"
		elif pl.get("building", {}).get("slot", -1) == i:
			label = "%s %dd" % [DISTRICTS[pl["building"]["kind"]]["name"], int(ceil(pl["building"]["left"]))]
			color = "accent"
		elif mine:
			action = {"cmd": "soular_do", "act": "pick_slot", "slot": i}
			if _pick_slot == i:
				color = "hover"
		else:
			label = "-"
		els.append({"type": "button", "id": "slot_%d" % i, "page": "Build", "label": label, "at": [x, y], "size": [dx - 0.01, dy - 0.012], "color": color,
			"action": action if not action.is_empty() else {"cmd": "soular_do", "act": "noop"}})
	var by := -CARD_SIZE.y / 2.0 + 0.1
	if mine and _pick_slot >= 0 and _pick_slot < pl["slots"].size() and pl["slots"][_pick_slot] == "":
		els.append({"type": "text", "id": "pick_head", "page": "Build", "text": "Build in this slot (40 ore, 20 days):", "color": "muted", "at": [0.0, by + 0.06], "width": w})
		for i in DISTRICT_ORDER.size():
			var k: String = DISTRICT_ORDER[i]
			els.append({"type": "button", "id": "d_" + k, "page": "Build", "label": DISTRICTS[k]["name"], "at": [(i - 2.5) * w / 6.0, by], "size": [w / 6.0 - 0.015, 0.05],
				"color": "accent", "action": {"cmd": "soular_build", "star": s, "planet": p, "slot": _pick_slot, "district": k}})
	elif mine:
		els.append({"type": "text", "id": "build_help", "page": "Build", "color": "muted", "at": [0.0, by], "width": w,
			"text": "Press a + slot to build a district there." if pl.get("building", {}).is_empty() else "Building... one district at a time."})
	else:
		els.append({"type": "text", "id": "build_help", "page": "Build", "color": "muted", "at": [0.0, by], "width": w, "text": "Only your own worlds can build."})
	# Buildings: a slot for every 4 people
	var slots_b := building_slots(pl)
	var have_b: Array = pl.get("buildings", [])
	var raising: Dictionary = pl.get("raising", {})
	els.append({"type": "text", "id": "b_head", "page": "Buildings", "at": [0.0, top - 0.0], "width": w,
		"text": "Building slots: %d (one for every %d people, up to %d)" % [slots_b, int(POP_PER_BUILDING), MAX_BUILDINGS] if pl["owner"] >= 0 else "Nobody lives here."})
	for i in MAX_BUILDINGS:
		var label := "-"
		var color := "#2a2e38"
		if i < have_b.size():
			label = BUILDINGS[have_b[i]]["name"]
			color = "ok"
		elif i == have_b.size() and not raising.is_empty():
			label = "%s %dd" % [BUILDINGS[raising["kind"]]["name"], int(ceil(raising["left"]))]
			color = "accent"
		elif i < slots_b:
			label = "free"
			color = "button"
		els.append({"type": "button", "id": "bs_%d" % i, "page": "Buildings", "label": label, "at": [(i - 2) * w / 5.0, top - 0.08], "size": [w / 5.0 - 0.015, 0.07],
			"color": color, "action": {"cmd": "soular_do", "act": "noop"}})
	if mine:
		var by2 := top - 0.2
		var open := buildings_open(0)
		for i in BUILDING_ORDER.size():
			var k: String = BUILDING_ORDER[i]
			var why := ""
			if not k in open:
				why = "needs " + TECHS[BUILDINGS[k]["tech"]]["name"]
			elif k in have_b:
				why = "built"
			var text := "%s (%s): %s" % [BUILDINGS[k]["name"], _cost_text(BUILDINGS[k]["cost"]), BUILDINGS[k]["text"]] if why.is_empty() else "%s: %s" % [BUILDINGS[k]["name"], why]
			els.append({"type": "button", "id": "bb_" + k, "page": "Buildings", "label": _fit(text), "at": [0.0, by2 - i * 0.062], "size": [w * 0.9, 0.052],
				"color": "accent" if why.is_empty() and raising.is_empty() and have_b.size() < slots_b else "button",
				"action": {"cmd": "soular_build", "star": s, "planet": p, "building": k}})
	# Shipyard
	var yy := top - 0.02
	if mine:
		var yard: Dictionary = pl.get("yard", {})
		els.append({"type": "text", "id": "yard_state", "page": "Shipyard", "at": [0.0, yy], "width": w,
			"text": "Building %s: %d days left" % [SHIPS[yard["kind"]]["name"], int(ceil(yard["left"]))] if not yard.is_empty() else "The shipyard is free."})
		yy -= 0.08
		for k in SHIP_ORDER:
			els.append({"type": "button", "id": "ship_" + k, "page": "Shipyard", "label": _fit("%s (%s, %d days)" % [SHIPS[k]["name"], _cost_text(SHIPS[k]["cost"]), SHIPS[k]["days"]]),
				"at": [0.0, yy], "size": [w * 0.8, 0.05], "color": "button" if not yard.is_empty() else "accent",
				"action": {"cmd": "soular_build", "star": s, "planet": p, "ship": k}})
			yy -= 0.06
	else:
		els.append({"type": "text", "id": "yard_state", "page": "Shipyard", "at": [0.0, yy], "width": w, "text": "Only your own worlds have a shipyard."})
	# Fleets: ships in this system
	var here := []
	for ship in ships:
		if ship["at"] == s and ship["path"].is_empty():
			here.append("%s (%s, %s, hull %d)" % [ship["name"], SHIPS[ship["kind"]]["name"], empires[ship["empire"]]["name"], int(ceil(ship["hp"]))])
	els.append({"type": "text", "id": "fleet", "page": "Fleets", "at": [0.0, top - 0.1], "width": w,
		"text": "Ships in orbit here:\n" + "\n".join(here) if not here.is_empty() else "No ships here."})
	# Defence: platforms, the shield, integrity
	var dl := [_defence_line(pl) if pl["owner"] >= 0 else "Nobody lives here."]
	var foes := []
	for ship in ships:
		if ship["task"] == "bombard" and ship["star"] == s and ship["planet"] == p and ship["path"].is_empty():
			foes.append("%s (%s)" % [ship["name"], empires[ship["empire"]]["name"]])
	if not foes.is_empty():
		dl.append("Under bombardment by " + ", ".join(foes))
	var works: Dictionary = pl.get("works", {})
	if not works.is_empty():
		dl.append("Orbital works: %s, %d days left" % [DEFENCES[works["kind"]]["name"], int(ceil(works["left"]))])
	if float(pl.get("integrity", 100.0)) < 100.0:
		dl.append("A battered world makes less; ruins build nothing.")
	els.append({"type": "text", "id": "defence", "page": "Defence", "at": [0.0, top - 0.06], "width": w, "text": "\n".join(dl)})
	if mine:
		var dy2 := -0.06
		for k in ["platform", "shield"]:
			var why := _defence_block(pl, k)
			els.append({"type": "button", "id": "def_" + k, "page": "Defence", "at": [0.0, dy2], "size": [w * 0.8, 0.055],
				"label": _fit("%s (%s, %d days)" % [DEFENCES[k]["short"], _cost_text(DEFENCES[k]["cost"]), DEFENCES[k]["days"]] if why.is_empty() else "%s: %s" % [DEFENCES[k]["name"], why]),
				"color": "accent" if why.is_empty() else "button", "action": {"cmd": "soular_build", "star": s, "planet": p, "defence": k}})
			dy2 -= 0.07
	var problem := _put_panel(CARD, pl["name"], CARD_SIZE, els, {"pages": ["Overview", "Build", "Buildings", "Shipyard", "Fleets", "Defence"], "title": pl["name"]})
	if not problem.is_empty():
		push_warning("SOUL-ar: " + problem)
	return problem


# Why a defence can't be started now ("" if it can), for the button.
func _defence_block(pl: Dictionary, kind: String) -> String:
	if not pl.get("works", {}).is_empty():
		return "works busy"
	if kind == "platform" and float(pl.get("platforms", 0.0)) > PLATFORM_HP * (max_platforms(pl["owner"]) - 1):
		return "%d is the most" % max_platforms(pl["owner"])
	if kind == "shield" and float(pl.get("shield_max", 0.0)) > 0.0:
		return "raised"
	return ""


func _cost_text(cost: Dictionary) -> String:
	var parts := []
	for r in cost:
		parts.append("%d %s" % [cost[r], r])
	return ", ".join(parts)


# --- Settings ----------------------------------------------------------------------

func _set_command(request: Dictionary) -> Dictionary:
	var changed := []
	if request.has("size"):
		if not request["size"] in SIZES:
			return {"ok": false, "error": "\"size\" must be small, medium or large"}
		settings["size"] = request["size"]
		changed.append("size")
	if request.has("shape"):
		if not request["shape"] in SHAPES:
			return {"ok": false, "error": "\"shape\" must be spiral, disc, ring or cluster"}
		settings["shape"] = request["shape"]
		changed.append("shape")
	if request.has("climate"):
		if not request["climate"] in HABITABLE:
			return {"ok": false, "error": "\"climate\" must be one of %s" % ", ".join(HABITABLE)}
		settings["climate"] = request["climate"]
		changed.append("climate")
	if request.has("color"):
		var c = request["color"]
		if typeof(c) == TYPE_STRING and c.is_valid_int():
			c = int(c)
		if typeof(c) not in [TYPE_INT, TYPE_FLOAT] or int(c) < 0 or int(c) >= COLORS.size():
			return {"ok": false, "error": "\"color\" must be 0 to %d" % (COLORS.size() - 1)}
		settings["color"] = int(c)
		changed.append("color")
	if request.has("sounds"):
		var on = request["sounds"]
		if typeof(on) == TYPE_STRING:
			on = on == "true"
		if typeof(on) != TYPE_BOOL:
			return {"ok": false, "error": "\"sounds\" must be true or false"}
		settings["sounds"] = on
		if not on and _drone >= 0 and _audio:
			_audio.call("stop", _drone, 0.5)
			_drone = -1
		elif on and _bridge != null:
			_start_drone()
		changed.append("sounds")
	if changed.is_empty():
		return {"ok": false, "error": "give size, shape, climate, color or sounds"}
	_save_settings()
	if _lib:
		_lib.touch(self)
	if _panel_exists(PANEL):
		_build_window()
	return {"ok": true, "settings": settings.duplicate(), "changed": changed}


func _load_settings() -> void:
	if _lib == null:
		return
	var got = _lib.read_json(SETTINGS_PATH)
	if typeof(got) != TYPE_DICTIONARY:
		return
	var saved = got.get("settings", {})
	if typeof(saved) == TYPE_DICTIONARY:
		if saved.get("size") in SIZES:
			settings["size"] = saved["size"]
		if saved.get("shape") in SHAPES:
			settings["shape"] = saved["shape"]
		if saved.get("climate") in HABITABLE:
			settings["climate"] = saved["climate"]
		if typeof(saved.get("color")) in [TYPE_INT, TYPE_FLOAT]:
			settings["color"] = clampi(int(saved["color"]), 0, COLORS.size() - 1)
		if typeof(saved.get("sounds")) == TYPE_BOOL:
			settings["sounds"] = saved["sounds"]
	if typeof(got.get("return_to")) == TYPE_STRING:
		_return_to = got["return_to"]


func _save_settings() -> void:
	if _lib:
		_lib.write_json(SETTINGS_PATH, {"settings": settings, "return_to": _return_to})


# --- Its own world -----------------------------------------------------------------

func _projects() -> SlopitectModule:
	return _lib.module("projects") if _lib else null


func in_world() -> bool:
	return _projects() == null or _run({"cmd": "projects_current"}).get("name") == WORLD


func _enter() -> String:
	if _projects() == null:
		_stage_on()
		return ""
	var here = _run({"cmd": "projects_current"}).get("name", "")
	if here == WORLD:
		_stage_on()
		return ""
	var exists: bool = _run({"cmd": "projects_list"}).get("projects", []).any(func(p): return p.get("name") == WORLD)
	var before := _return_to
	_return_to = here
	var reply: Dictionary
	if exists:
		reply = _run({"cmd": "projects_open", "name": WORLD})
	else:
		reply = _run({"cmd": "projects_new", "name": WORLD, "modules": ["soular"], "open": true})
	if not reply.get("ok", false):
		_return_to = before
		return "couldn't open the SOUL-ar world: %s" % reply.get("error", "?")
	_save_settings()
	_stage_on()
	return ""


# The game stopped and kept, its windows put away (leaving its world).
func _put_away() -> void:
	_stop_game()
	_save_game()
	for p in PANELS:
		_hide(p)


func _leave(_request: Dictionary) -> Dictionary:
	_put_away()
	if _projects() == null:
		_stage_off()
		return {"ok": true}
	if not in_world():
		return {"ok": true}
	var back := _return_to if not _return_to.is_empty() and _return_to != WORLD else "start"
	var reply := _run({"cmd": "projects_open", "name": back})
	if not reply.get("ok", false) and back != "start":
		back = "start"
		reply = _run({"cmd": "projects_open", "name": back})
	if not reply.get("ok", false):
		return {"ok": false, "error": "couldn't go back to %s: %s" % [back, reply.get("error", "?")]}
	_return_to = ""
	_save_settings()
	return {"ok": true, "back_in": back}


func _on_world_changed(project: String, _folder: String) -> void:
	if project == WORLD:
		_stage_on()
		_show_if_idle.call_deferred()
	else:
		_put_away()
		_stage_off()


# --- Playing -----------------------------------------------------------------------

func _start(_request: Dictionary) -> Dictionary:
	var problem := _enter()
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	if not _have_game:
		var made := _new_command({})
		if not made.get("ok", false):
			return made
	running = true
	_held = false
	_grips.clear()
	_hide(PANEL)
	_build_top()
	_build_side()
	for p in [TOP, OUT, SEL]:
		if _panel_exists(p):
			_run({"cmd": "ui_show", "id_panel": p, "visible": true})
	set_process(true)
	started.emit()
	return {"ok": true, "day": day, "empire": empires[0]["name"]}


func _stop(_request: Dictionary) -> Dictionary:
	var was := running
	_stop_game()
	if was and in_world() and _bridge != null:
		_show_window()
	return {"ok": true, "was_running": was}


func _stop_game() -> void:
	var was := running
	running = false
	_held = false
	_grips.clear()
	_show_hover(false)
	if was:
		set_process(false)
		stopped.emit()


func _status(_request: Dictionary) -> Dictionary:
	if not _have_game:
		return {"ok": true, "game": false, "in_world": _bridge != null, "running": running, "settings": settings.duplicate()}
	var you: Dictionary = empires[0]
	var worlds := []
	for c in _colonies_of(0):
		var pl: Dictionary = stars[c[0]]["planets"][c[1]]
		worlds.append({"star": c[0], "planet": c[1], "name": pl["name"], "climate": pl["climate"], "slots": pl["slots"], "building": pl.get("building", {}), "yard": pl.get("yard", {}),
			"platforms": platforms_of(pl), "shield": pl.get("shield", 0.0), "shield_max": pl.get("shield_max", 0.0), "integrity": pl.get("integrity", 100.0), "works": pl.get("works", {}),
			"pop": snappedf(float(pl["pop"]), 0.01), "housing": housing_of(c[0], c[1]), "worked": worked_of(pl), "jobs": jobs_of(pl), "stability": stability_of(c[0], c[1]),
			"buildings": pl["buildings"], "raising": pl["raising"]})
	var my_ships := []
	for ship in _ships_of(0):
		my_ships.append({"id": ship["id"], "kind": ship["kind"], "name": ship["name"], "at": ship["at"], "at_name": stars[ship["at"]]["name"], "path": ship["path"], "doing": _ship_doing(ship),
			"hp": ship["hp"], "route": ship.get("route", [])})
	var rivals := []
	for e in range(1, empires.size()):
		rivals.append({"empire": e, "name": empires[e]["name"], "systems": _owned_stars(e).size(), "worlds": _colonies_of(e).size(), "met": _known(0, empires[e]["home"]) > 0,
			"at_war": at_war(0, e), "war_days": day - int(empires[0]["war"][e]) if at_war(0, e) else 0})
	return {"ok": true, "game": true, "running": running, "in_world": _bridge != null, "day": day, "date": _date(), "speed": speed, "seed": game_seed,
		"size": size_name, "shape": shape, "stars": stars.size(), "empire": {"name": you["name"], "climate": you["climate"], "home": you["home"],
		"resources": you["res"].duplicate(), "income": income_of(0), "systems": _owned_stars(0).duplicate(), "surveyed": _surveyed_count(0),
		"trade_last_month": you.get("trade_last", 0.0), "trade_this_month": you.get("trade", 0.0),
		"techs": you["tech"].keys(), "researching": you["researching"].duplicate()}, "winner": winner,
		"worlds": worlds, "ships": my_ships, "rivals": rivals, "selected": selected.duplicate(), "view": view, "view_star": view_star,
		"news": log_lines.slice(maxi(0, log_lines.size() - 8)), "file": _save_path}


func _speed_command(request: Dictionary) -> Dictionary:
	var s = request.get("speed")
	if typeof(s) == TYPE_STRING and s.is_valid_int():
		s = int(s)
	if typeof(s) not in [TYPE_INT, TYPE_FLOAT] or not int(s) in SPEEDS:
		return {"ok": false, "error": "\"speed\" must be 0, 1, 2 or 4"}
	if int(s) > 0:
		_last_speed = int(s)
	speed = int(s)
	_sound("tick", 0.5)
	_due(TOP)
	return {"ok": true, "speed": speed}


func _date() -> String:
	var y := 2400 + day / YEAR
	var m := (day % YEAR) / MONTH + 1
	var d := day % MONTH + 1
	return "%d.%02d.%02d" % [y, m, d]


func _news(text: String, alert := false) -> void:
	log_lines.append("%s  %s" % [_date(), text])
	if log_lines.size() > MAX_LOG:
		log_lines.pop_front()
	if alert:
		_sound("chime", 0.6)
	_due(OUT)


# --- A new galaxy -------------------------------------------------------------------

func _new_command(request: Dictionary) -> Dictionary:
	if _have_game and not request.get("replace", false):
		return {"ok": false, "error": "a game exists: give replace true to start over (it's lost)"}
	var s = request.get("seed", randi() % 1000000)
	if typeof(s) == TYPE_STRING and s.is_valid_int():
		s = int(s)
	if typeof(s) not in [TYPE_INT, TYPE_FLOAT]:
		return {"ok": false, "error": "\"seed\" must be a number"}
	for key in ["size", "shape", "climate", "color"]:
		if request.has(key):
			var r := _set_command({key: request[key]})
			if not r.get("ok", false):
				return r
	new_game(int(s), settings["size"], settings["shape"], settings["climate"], int(settings["color"]))
	if _bridge != null:
		_save_path = _game_path()
		_save_game(true)
		_rebuild_map()
		_build_top()
		_build_side()
	if _panel_exists(PANEL):
		_build_window()
	return {"ok": true, "seed": game_seed, "stars": stars.size(), "empires": empires.size(), "home": empires[0]["home"]}


# Makes the galaxy, the empires and their starting ships. The same seed and
# choices always make the same galaxy.
func new_game(new_seed: int, size_key: String, shape_key: String, climate: String, color: int) -> void:
	game_seed = new_seed
	size_name = size_key
	shape = shape_key
	day = 0
	_day_t = 0.0
	speed = 1
	ships.clear()
	log_lines.clear()
	selected = {}
	view = "galaxy"
	view_star = -1
	_next_ship = 1
	_alerts.clear()
	winner = -1
	_bonuses.clear()
	_research_pick = ""
	_shots.clear()
	stars = make_galaxy(new_seed, size_key, shape_key)
	_owners_changed()
	_star_at = PackedVector3Array()
	empires.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = new_seed * 31 + 7
	var homes := _pick_homes(rng, int(SIZES[size_key]["empires"]))
	var colors := range(COLORS.size())
	colors.erase(color)
	var used_names := {}
	for e in homes.size():
		var c := color if e == 0 else int(colors[(e - 1 + rng.randi() % 3) % colors.size()])
		colors.erase(c)
		var kin: String = climate if e == 0 else HABITABLE[rng.randi() % HABITABLE.size()]
		var name_now := ""
		while name_now == "" or used_names.has(name_now):
			name_now = "%s %s" % [_word(rng, 2), EMPIRE_WORDS[rng.randi() % EMPIRE_WORDS.size()]]
		used_names[name_now] = true
		var known := PackedByteArray()
		known.resize(stars.size())
		empires.append({"name": name_now, "color": COLORS[c], "climate": kin, "home": homes[e], "res": START_RES.duplicate(), "ai": e > 0, "known": known,
			"war": {}, "trade": 0.0, "trade_last": 0.0, "tech": {}, "researching": {}, "progress": {}})
		_make_home(e, homes[e], rng)
	for e in empires.size():
		_add_ship(e, "surveyor", empires[e]["home"])
		_add_ship(e, "constructor", empires[e]["home"])
	_have_game = true
	_news("%s takes its first steps among the stars." % empires[0]["name"])


func _word(rng: RandomNumberGenerator, parts: int) -> String:
	var w := ""
	for i in parts:
		w += SYLLABLES[rng.randi() % SYLLABLES.size()]
	return w.capitalize().replace(" ", "")


func make_galaxy(new_seed: int, size_key: String, shape_key: String) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = new_seed
	var want: int = SIZES[size_key]["stars"]
	var gap: float = SIZES[size_key]["gap"]
	var pts: Array = []
	var centers := []
	for i in 4 + rng.randi() % 2:
		centers.append(Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.25, 0.7))
	var tries := 0
	while pts.size() < want:
		tries += 1
		if tries % 4000 == 0:
			gap *= 0.92  # crowded: let them sit a little closer
		var p := _shape_point(rng, shape_key, centers)
		if p.length() > 1.0:
			continue
		var ok := true
		for q in pts:
			if p.distance_squared_to(q) < gap * gap:
				ok = false
				break
		if ok:
			pts.append(p)
	var out := []
	var names := {}
	var total := 0
	for k in STAR_KINDS:
		total += int(STAR_KINDS[k]["w"])
	for i in pts.size():
		var roll := rng.randi() % total
		var kind := "yellow"
		for k in STAR_KINDS:
			roll -= int(STAR_KINDS[k]["w"])
			if roll < 0:
				kind = k
				break
		var star_name := ""
		while star_name == "" or names.has(star_name):
			star_name = _word(rng, 2 + (1 if rng.randf() < 0.3 else 0))
		names[star_name] = true
		out.append({"name": star_name, "pos": pts[i], "kind": kind, "lanes": [], "owner": -1, "anomaly": rng.randf() < 0.125, "planets": []})
		out[i]["planets"] = _make_planets(rng, out[i])
	_make_lanes(out, rng)
	return out


func _shape_point(rng: RandomNumberGenerator, shape_key: String, centers: Array) -> Vector2:
	match shape_key:
		"spiral":
			var arm := rng.randi() % 2
			var r := sqrt(rng.randf()) * 0.95 + 0.05
			var a := arm * PI + r * 3.6 + rng.randf_range(-0.35, 0.35) * (1.2 - r)
			return Vector2.from_angle(a) * r + Vector2(rng.randf_range(-0.05, 0.05), rng.randf_range(-0.05, 0.05))
		"ring":
			return Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.55, 1.0)
		"cluster":
			var c: Vector2 = centers[rng.randi() % centers.size()]
			return c + Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * 0.38
	return Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf())


func _make_planets(rng: RandomNumberGenerator, star: Dictionary) -> Array:
	var info: Dictionary = STAR_KINDS[star["kind"]]
	var count := rng.randi_range(info["planets"][0], info["planets"][1])
	var out := []
	var harsh: bool = star["kind"] in ["neutron", "hole"]
	for i in count:
		var band := float(i) / maxf(1.0, count - 1.0) if count > 1 else 0.5
		var climate: String
		if harsh:
			climate = "barren"
		elif band < 0.25:
			climate = ["molten", "barren", "arid"][rng.randi() % 3]
		elif band < 0.7:
			climate = ["temperate", "ocean", "jungle", "arid", "barren", "ocean"][rng.randi() % 6]
		else:
			climate = ["frozen", "gas", "gas", "barren", "frozen"][rng.randi() % 5]
		var size := rng.randi_range(4, 5) if climate == "gas" else rng.randi_range(1, 4)
		var moons := rng.randi_range(0, 3) if climate == "gas" else (1 if rng.randf() < 0.3 else 0)
		out.append(_planet("%s %s" % [star["name"], ROMAN[i]], climate, size, moons, rng.randf() * TAU))
	return out


# Nobody has touched it: unowned, nothing built or on order, no defences or
# damage. Saved as just [climate, size, moons]; the rest is _planet's own.
func _untouched(pl: Dictionary) -> bool:
	return pl["owner"] == -1 and pl["hit"] == -1 and pl["building"].is_empty() and pl["yard"].is_empty() and pl["works"].is_empty() \
		and pl["platforms"] == 0.0 and pl["shield"] == 0.0 and pl["shield_max"] == 0.0 and pl["integrity"] == 100.0 \
		and not pl.get("capital", false) and pl["slots"].count("") == pl["slots"].size() \
		and pl["pop"] == 0.0 and pl["buildings"].is_empty() and pl["raising"].is_empty()


func _planet(planet_name: String, climate: String, size: int, moons: int, phase: float) -> Dictionary:
	var slots := []
	slots.resize(size * 2 + moons * MOON_SLOTS)
	slots.fill("")
	return {"name": planet_name, "climate": climate, "size": size, "moons": moons, "phase": phase, "owner": -1, "slots": slots, "building": {}, "yard": {},
		"platforms": 0.0, "shield": 0.0, "shield_max": 0.0, "integrity": 100.0, "works": {}, "hit": -1, "pop": 0.0, "buildings": [], "raising": {}}


# Each star to its nearest few (no two lanes crossing), then the pieces joined.
func _make_lanes(out: Array, rng: RandomNumberGenerator) -> void:
	var n := out.size()
	var edges := []
	for i in n:
		var near := []
		for j in n:
			if j != i:
				near.append([out[i]["pos"].distance_to(out[j]["pos"]), j])
		near.sort_custom(func(a, b): return a[0] < b[0])
		var k := 2 + (1 if rng.randf() < 0.45 else 0)
		for m in mini(k, near.size()):
			if near[m][0] > MAX_LANE and m > 0:
				break
			_try_lane(out, edges, i, near[m][1], false)
	# Join the pieces: the shortest lane between two pieces, again and again.
	while true:
		var part := _pieces(out)
		var count := 0
		for v in part:
			count = maxi(count, v + 1)
		if count <= 1:
			break
		var best := [INF, -1, -1]
		for i in n:
			for j in n:
				if part[i] != part[j] and part[i] == 0:
					var d: float = out[i]["pos"].distance_to(out[j]["pos"])
					if d < best[0]:
						best = [d, i, j]
		_try_lane(out, edges, best[1], best[2], true)


func _try_lane(out: Array, edges: Array, a: int, b: int, force: bool) -> void:
	if a == b or out[a]["lanes"].has(b):
		return
	var pa: Vector2 = out[a]["pos"]
	var pb: Vector2 = out[b]["pos"]
	if not force:
		for e in edges:
			if e[0] in [a, b] or e[1] in [a, b]:
				continue
			if Geometry2D.segment_intersects_segment(pa, pb, out[e[0]]["pos"], out[e[1]]["pos"]) != null:
				return
	out[a]["lanes"].append(b)
	out[b]["lanes"].append(a)
	edges.append([a, b])


func _pieces(out: Array) -> PackedInt32Array:
	var part := PackedInt32Array()
	part.resize(out.size())
	part.fill(-1)
	var next := 0
	for s in out.size():
		if part[s] >= 0:
			continue
		var todo := [s]
		part[s] = next
		while not todo.is_empty():
			var at: int = todo.pop_back()
			for o in out[at]["lanes"]:
				if part[o] < 0:
					part[o] = next
					todo.append(o)
		next += 1
	return part


# Home stars as far from each other as the galaxy allows.
func _pick_homes(rng: RandomNumberGenerator, count: int) -> Array:
	var homes := []
	var good := []
	for i in stars.size():
		if not stars[i]["kind"] in ["neutron", "hole"]:
			good.append(i)
	homes.append(good[rng.randi() % good.size()])
	while homes.size() < count:
		var best := -1
		var best_d := -1.0
		for i in good:
			if i in homes:
				continue
			var d := INF
			for h in homes:
				d = minf(d, stars[i]["pos"].distance_to(stars[h]["pos"]))
			d *= rng.randf_range(0.9, 1.0)
			if d > best_d:
				best_d = d
				best = i
		homes.append(best)
	return homes


func _make_home(e: int, s: int, rng: RandomNumberGenerator) -> void:
	var star: Dictionary = stars[s]
	star["anomaly"] = false
	var ps: Array = star["planets"]
	while ps.size() < 3:
		ps.append(_planet("", "barren", 2, 0, rng.randf() * TAU))
	var home := 1 if ps.size() > 1 else 0
	ps[home] = _planet("", empires[e]["climate"], 4, 1, rng.randf() * TAU)
	for i in ps.size():
		ps[i]["name"] = "%s %s" % [star["name"], ROMAN[i]]
	var pl: Dictionary = ps[home]
	pl["owner"] = e
	pl["capital"] = true
	pl["platforms"] = PLATFORM_HP  # one platform guards each capital
	pl["pop"] = CAPITAL_POP
	for i in 4:
		pl["slots"][i] = ["power", "mine", "farm", "foundry"][i]
	star["owner"] = e
	_owners_changed()
	_see(e, s, 2)
	for o in star["lanes"]:
		_see(e, o, 1)


# --- What each empire knows ---------------------------------------------------------

func _known(e: int, s: int) -> int:
	return int(empires[e]["known"][s])


func _see(e: int, s: int, level: int) -> void:
	var known: PackedByteArray = empires[e]["known"]
	if known[s] < level:
		known[s] = level
		empires[e]["known"] = known
		if e == 0:
			_map_due = true


func _surveyed_count(e: int) -> int:
	return empires[e]["known"].count(2)


var _map_due := false            # what you know or who holds what changed: redraw the map
var _ships_due := false          # only ships moved (or a day passed): place the ships again


# --- Questions about the game ---------------------------------------------------------

func habitability(e: int, planet: Dictionary) -> float:
	var c: String = planet["climate"]
	if not c in HABITABLE:
		return 0.0
	var kin: String = empires[e]["climate"]
	if c == kin:
		return 1.0
	var shaped := _bonus(e, "hab")
	if KIN.get(kin, []).has(c):
		return minf(1.0, 0.6 + shaped)
	return minf(1.0, 0.2 + shaped)


# Who holds what, worked out in one pass over the galaxy and kept until an
# owner changes (_owners_changed): the days, the months and the rivals ask
# this many times each. Don't change the arrays these return.
var _owners := {}               # "stars" -> {empire: [star...]}, "colonies" -> {empire: [[star, planet]...]}
const _NONE := []


func _owners_changed() -> void:
	_owners = {}


func _index_owners() -> void:
	var by_star := {}
	var by_colony := {}
	for i in stars.size():
		var o: int = stars[i]["owner"]
		if o >= 0:
			if not by_star.has(o):
				by_star[o] = []
			by_star[o].append(i)
		var ps: Array = stars[i]["planets"]
		for p in ps.size():
			var po: int = ps[p]["owner"]
			if po >= 0:
				if not by_colony.has(po):
					by_colony[po] = []
				by_colony[po].append([i, p])
	_owners = {"stars": by_star, "colonies": by_colony}


func _owned_stars(e: int) -> Array:
	if _owners.is_empty():
		_index_owners()
	return _owners["stars"].get(e, _NONE)


func _colonies_of(e: int) -> Array:
	if _owners.is_empty():
		_index_owners()
	return _owners["colonies"].get(e, _NONE)


func _ships_of(e: int) -> Array:
	return ships.filter(func(s): return s["empire"] == e)


func ship_by_id(id: int) -> Dictionary:
	for s in ships:
		if s["id"] == id:
			return s
	return {}


func _used_slots(pl: Dictionary) -> int:
	return pl["slots"].filter(func(x): return x != "").size()


func _idle_ship(e: int, kind: String, near: int) -> Dictionary:
	var best := {}
	var best_d := INF
	for s in ships:
		if s["empire"] == e and s["kind"] == kind and s["path"].is_empty() and s["task"] == "":
			var d: float = stars[s["at"]]["pos"].distance_to(stars[near]["pos"])
			if d < best_d:
				best_d = d
				best = s
	return best


func _ship_doing(ship: Dictionary) -> String:
	var goal: int = ship["path"][-1] if not ship["path"].is_empty() else ship["at"]
	var t: String = ship["task"]
	match t:
		"survey":
			return "surveying %s" % stars[ship["star"]]["name"] if ship["path"].is_empty() else "to survey %s" % stars[goal]["name"]
		"outpost":
			return "building an outpost (%dd)" % int(ceil(ship["left"])) if ship["path"].is_empty() else "to build an outpost at %s" % stars[goal]["name"]
		"settle":
			var pname: String = stars[ship["star"]]["planets"][ship["planet"]]["name"]
			return "settling %s (%dd)" % [pname, int(ceil(ship["left"]))] if ship["path"].is_empty() else "to settle %s" % pname
		"trade":
			var route: Array = ship["route"]
			var names := "%s - %s" % [stars[route[0]]["name"], stars[route[1]]["name"]]
			return "trading %s (loading %dd)" % [names, int(ceil(ship["left"]))] if ship["path"].is_empty() else "trading %s" % names
		"orbit", "bombard":
			var pname: String = stars[ship["star"]]["planets"][ship["planet"]]["name"]
			if not ship["path"].is_empty():
				return "to %s %s" % ["bombard" if t == "bombard" else "orbit", pname]
			return "bombarding %s" % pname if t == "bombard" else "in orbit of %s" % pname
	if not ship["path"].is_empty():
		return "flying to %s" % stars[goal]["name"]
	return "idle"


func _can_outpost(e: int, s: int) -> String:
	if stars[s]["owner"] >= 0:
		return "that system is already claimed"
	if _known(e, s) < 2:
		return "survey it first"
	var next_to := false
	for o in stars[s]["lanes"]:
		if stars[o]["owner"] == e:
			next_to = true
	if not next_to:
		return "it must be next to one of your systems"
	return ""


func _can_settle(e: int, s: int, p: int) -> String:
	if p < 0 or p >= stars[s]["planets"].size():
		return "no such planet"
	var pl: Dictionary = stars[s]["planets"][p]
	if stars[s]["owner"] != e:
		return "the system must be yours (build an outpost first)"
	if pl["owner"] >= 0:
		return "someone lives there already"
	if habitability(e, pl) < SETTLE_MIN:
		return "your people can't live on a %s world" % CLIMATE_LABELS[pl["climate"]].to_lower()
	return ""


func _afford(e: int, cost: Dictionary) -> bool:
	for r in cost:
		if float(empires[e]["res"][r]) < float(cost[r]):
			return false
	return true


func _pay(e: int, cost: Dictionary) -> void:
	for r in cost:
		empires[e]["res"][r] = float(empires[e]["res"][r]) - float(cost[r])


func planet_yield(s: int, p: int) -> Dictionary:
	var pl: Dictionary = stars[s]["planets"][p]
	var out := {}
	for r in RES:
		out[r] = 0.0
	if pl["owner"] < 0:
		return out
	var base: Dictionary = CAPITAL_YIELD if pl.get("capital", false) else COLONY_YIELD
	for r in base:
		out[r] += float(base[r])
	var mods: Dictionary = CLIMATE_YIELDS.get(pl["climate"], {})
	var e: int = pl["owner"]
	var workers := worked_of(pl)
	for slot in pl["slots"]:
		if slot == "" or slot == "housing":
			continue
		if workers <= 0:
			break  # nobody to work the rest
		workers -= 1
		var makes: Dictionary = DISTRICTS[slot]["makes"]
		for r in makes:
			var v := float(makes[r])
			out[r] += v * float(mods.get(slot, 1.0)) * (1.0 + _bonus(e, "yield", slot)) if v > 0.0 else v
	for b in pl.get("buildings", []):
		var made: Dictionary = BUILDINGS[b]["makes"]
		for r in made:
			out[r] += float(made[r])
	out["research"] += float(pl.get("pop", 0.0)) * RESEARCH_PER_POP
	var calm := stability_factor(stability_of(s, p))
	for r in out:
		if out[r] > 0.0:
			out[r] *= calm
	out["food"] -= float(pl.get("pop", 0.0)) * FOOD_PER_POP
	var hurt := float(pl.get("integrity", 100.0))
	if hurt < 100.0:
		var f := 0.25 + 0.75 * hurt / 100.0  # a battered world makes less
		for r in out:
			if out[r] > 0.0:
				out[r] *= f
	return out


func income_of(e: int) -> Dictionary:
	var out := {}
	for r in RES:
		out[r] = 0.0
	for c in _colonies_of(e):
		var y := planet_yield(c[0], c[1])
		for r in y:
			out[r] += y[r]
	for s in _owned_stars(e):
		for r in OUTPOST_YIELD:
			out[r] += float(OUTPOST_YIELD[r])
		out["energy"] += _bonus(e, "outpost")
	var n := _ships_of(e).size()
	for r in SHIP_UPKEEP:
		out[r] -= float(SHIP_UPKEEP[r]) * n * (1.0 - _bonus(e, "upkeep"))
	return out


# --- People: population, jobs, housing, stability, buildings ------------------------------

# Room for people on a world: its size, the capital's extra, housing
# districts and research.
func housing_of(s: int, p: int) -> float:
	var pl: Dictionary = stars[s]["planets"][p]
	if pl["owner"] < 0:
		return 0.0
	var h := float(pl["size"]) * HOUSING_PER_SIZE + (CAPITAL_HOUSING if pl.get("capital", false) else 0.0)
	h += float(pl["slots"].count("housing")) * HOUSING_DISTRICT
	h += _bonus(pl["owner"], "housing")
	return h


# The districts people work (housing needs nobody), in slot order: the
# first ones built are worked first.
func jobs_of(pl: Dictionary) -> int:
	var n := 0
	for slot in pl["slots"]:
		if slot != "" and slot != "housing":
			n += 1
	return n


func worked_of(pl: Dictionary) -> int:
	return mini(jobs_of(pl), int(floor(float(pl.get("pop", 0.0)) + 0.001)))


# How settled a world is, 0 to 100: shown with its reasons on the card.
func stability_parts(s: int, p: int) -> Array:
	var pl: Dictionary = stars[s]["planets"][p]
	var e: int = pl["owner"]
	var parts := [["Base", STABILITY_BASE]]
	if e < 0:
		return parts
	if pl.get("capital", false):
		parts.append(["Capital", 10.0])
	var idle := maxi(0, int(floor(float(pl.get("pop", 0.0)) + 0.001)) - jobs_of(pl))
	if idle > 0:
		parts.append(["No work for %d" % idle, -IDLE_UNREST * idle])
	var hab := habitability(e, pl)
	if hab < 0.6:
		parts.append(["Hard world", -10.0])
	if not empires[e]["war"].is_empty():
		parts.append(["At war", -10.0])
	var hurt := float(pl.get("integrity", 100.0))
	if hurt < 100.0:
		parts.append(["Battered", -(100.0 - hurt) * 0.3])
	for b in pl.get("buildings", []):
		if BUILDINGS[b].has("stability"):
			parts.append([BUILDINGS[b]["name"], float(BUILDINGS[b]["stability"])])
	var t := _bonus(e, "stability")
	if t > 0.0:
		parts.append(["Research", t])
	return parts


func stability_of(s: int, p: int) -> float:
	var total := 0.0
	for part in stability_parts(s, p):
		total += float(part[1])
	return clampf(total, 0.0, 100.0)


# What stability does to a world's output: unrest makes less, content more.
func stability_factor(st: float) -> float:
	if st < 40.0:
		return 0.6 + st / 100.0
	if st >= 70.0:
		return 1.1
	return 1.0


func building_slots(pl: Dictionary) -> int:
	return clampi(int(floor(float(pl.get("pop", 0.0)) / POP_PER_BUILDING)), 1 if pl.get("capital", false) else 0, MAX_BUILDINGS)


# The buildings an empire may raise (research unlocks most).
func buildings_open(e: int) -> Array:
	var out := []
	for k in BUILDING_ORDER:
		var need: String = BUILDINGS[k].get("tech", "")
		if need == "" or has_tech(e, need):
			out.append(k)
	return out


func build_building(e: int, s: int, p: int, kind: String) -> String:
	var pl: Dictionary = stars[s]["planets"][p]
	if pl["owner"] != e:
		return "that world isn't yours"
	if not BUILDINGS.has(kind):
		return "\"building\" must be one of %s" % ", ".join(BUILDING_ORDER)
	if not kind in buildings_open(e):
		return "research %s first" % TECHS[BUILDINGS[kind]["tech"]]["name"]
	if kind in pl["buildings"]:
		return "this world has one already"
	if float(pl.get("integrity", 100.0)) <= 0.0:
		return "this world is in ruins and can't build"
	if not pl.get("raising", {}).is_empty():
		return "this world is already raising a building"
	if pl["buildings"].size() >= building_slots(pl):
		return "no free building slot: %d people per slot" % int(POP_PER_BUILDING)
	if not _afford(e, BUILDINGS[kind]["cost"]):
		return "not enough: a %s costs %s" % [BUILDINGS[kind]["name"], _cost_text(BUILDINGS[kind]["cost"])]
	_pay(e, BUILDINGS[kind]["cost"])
	pl["raising"] = {"kind": kind, "left": float(BUILDINGS[kind]["days"])}
	return ""


# Once a month: people are born where there's food and room, and go
# hungry where there's none.
func _grow(e: int) -> void:
	var hungry := float(empires[e]["res"]["food"]) <= 0.0
	for c in _colonies_of(e):
		var pl: Dictionary = stars[c[0]]["planets"][c[1]]
		var pop := float(pl.get("pop", 0.0))
		if hungry:
			pl["pop"] = maxf(1.0, pop - STARVE)
			continue
		var room := housing_of(c[0], c[1])
		if pop >= room:
			pl["pop"] = room if pop > room else pop  # housing lost: people leave
			continue
		var g := (GROWTH_BASE + GROWTH_SHARE * pop) * maxf(habitability(e, pl), 0.3) * (1.0 + _bonus(e, "growth"))
		for b in pl["buildings"]:
			g *= 1.0 + float(BUILDINGS[b].get("growth", 0.0))
		pl["pop"] = minf(room, pop + g)
		if e == 0 and int(floor(pop)) != int(floor(pl["pop"])) and int(floor(pl["pop"])) % 4 == 0:
			_news("%s has grown to %d people." % [pl["name"], int(floor(pl["pop"]))])


# --- Research -------------------------------------------------------------------------------

func has_tech(e: int, t: String) -> bool:
	return empires[e]["tech"].has(t)


# A tech can be started when its field's tier below has one done (tier 5,
# the Breakthrough: both of tier 4).
func tech_open(e: int, t: String) -> String:
	if not TECHS.has(t):
		return "no such tech"
	if has_tech(e, t):
		return "already known"
	var info: Dictionary = TECHS[t]
	var below := []
	for k in TECHS:
		if TECHS[k]["field"] == info["field"] and int(TECHS[k]["tier"]) == int(info["tier"]) - 1:
			below.append(k)
	if below.is_empty():
		return ""
	var done := below.filter(func(k): return has_tech(e, k)).size()
	if int(info["tier"]) == 5 and done < below.size():
		return "needs every tier-4 %s tech" % FIELD_LABELS[info["field"]]
	if done == 0:
		return "needs a tier-%d %s tech first" % [int(info["tier"]) - 1, FIELD_LABELS[info["field"]]]
	return ""


func start_research(e: int, t: String) -> String:
	var why := tech_open(e, t)
	if not why.is_empty():
		return why
	var field: String = TECHS[t]["field"]
	empires[e]["researching"][field] = t
	if not empires[e]["progress"].has(t):
		empires[e]["progress"][t] = 0.0
	# Research banked while no field was busy goes into it.
	var bank := float(empires[e]["res"]["research"])
	if bank > 0.0:
		empires[e]["progress"][t] = float(empires[e]["progress"][t]) + bank
		empires[e]["res"]["research"] = 0.0
		_check_done(e, field)
	return ""


# A month's research split between the busy fields (none busy: banked).
func _research(e: int, points: float) -> void:
	if points <= 0.0:
		return
	var busy := []
	for f in FIELDS:
		if empires[e]["researching"].get(f, "") != "":
			busy.append(f)
	if busy.is_empty():
		empires[e]["res"]["research"] = float(empires[e]["res"]["research"]) + points
		return
	for f in busy:
		var t: String = empires[e]["researching"][f]
		empires[e]["progress"][t] = float(empires[e]["progress"].get(t, 0.0)) + points / busy.size()
		_check_done(e, f)


func _check_done(e: int, field: String) -> void:
	var t: String = empires[e]["researching"].get(field, "")
	if t == "" or float(empires[e]["progress"].get(t, 0.0)) < float(TECHS[t]["cost"]):
		return
	var spare := float(empires[e]["progress"][t]) - float(TECHS[t]["cost"])
	empires[e]["progress"].erase(t)
	empires[e]["tech"][t] = day
	empires[e]["researching"][field] = ""
	empires[e]["res"]["research"] = float(empires[e]["res"]["research"]) + spare
	_bonuses.erase(e)
	tech_learned.emit(e, t)
	if e == 0:
		_news("Research done: %s." % TECHS[t]["name"], true)
		_due(RESEARCH)
		_due(TOP)
	if TECHS[t].get("wins", false) and winner < 0:
		winner = e
		_news("%s made the %s and wins the game!" % [empires[e]["name"], TECHS[t]["name"]], true)
		game_won.emit(e)
		if _panel_exists(PANEL):
			_build_window()


# What an empire's research adds up to, for one effect: kept until it learns more.
var _bonuses := {}


func _bonus(e: int, key: String, sub := "") -> float:
	if e < 0 or e >= empires.size():
		return 0.0
	if not _bonuses.has(e):
		var sum := {}
		for t in empires[e]["tech"]:
			var fx: Dictionary = TECHS[t].get("fx", {})
			for k in fx:
				if fx[k] is Dictionary:
					for d in fx[k]:
						sum[k + ":" + d] = float(sum.get(k + ":" + d, 0.0)) + float(fx[k][d])
				else:
					sum[k] = float(sum.get(k, 0.0)) + float(fx[k])
		_bonuses[e] = sum
	return float(_bonuses[e].get(key if sub == "" else key + ":" + sub, 0.0))


# The rivals pick the cheapest tech they can in each idle field.
# What a rival builds next on a world: farms when food runs short, work
# for idle people, housing when they're near the roof, else in turn.
func _ai_district(e: int, s: int, p: int) -> String:
	var pl: Dictionary = stars[s]["planets"][p]
	var idle := int(floor(float(pl["pop"]))) - jobs_of(pl)
	if float(income_of(e)["food"]) < 1.0:
		return "farm"
	if idle <= 0 and float(pl["pop"]) >= housing_of(s, p) - 1.0:
		return "housing"
	return DISTRICT_ORDER[(day / MONTH + s) % 5]


func _ai_research(e: int) -> void:
	for f in FIELDS:
		if empires[e]["researching"].get(f, "") != "":
			continue
		var best := ""
		for t in TECHS:
			if TECHS[t]["field"] == f and tech_open(e, t).is_empty() and (best == "" or float(TECHS[t]["cost"]) < float(TECHS[best]["cost"])):
				best = t
		if best != "":
			start_research(e, best)


func _research_command(request: Dictionary) -> Dictionary:
	if not _have_game:
		return {"ok": false, "error": "there's no game"}
	if request.has("tech"):
		var t := String(request["tech"])
		var why := start_research(0, t)
		if not why.is_empty():
			_sound("deny", 0.5)
			return {"ok": false, "error": why}
		_research_pick = t
		_sound("order", 0.5)
		_due(RESEARCH)
		return {"ok": true, "researching": empires[0]["researching"].duplicate()}
	var out := {}
	for t in TECHS:
		out[t] = {"name": TECHS[t]["name"], "field": TECHS[t]["field"], "tier": TECHS[t]["tier"], "cost": TECHS[t]["cost"],
			"state": "known" if has_tech(0, t) else "researching" if empires[0]["researching"].get(TECHS[t]["field"], "") == t else "open" if tech_open(0, t).is_empty() else "locked",
			"progress": empires[0]["progress"].get(t, 0.0), "does": TECHS[t]["text"]}
	return {"ok": true, "researching": empires[0]["researching"].duplicate(), "banked": empires[0]["res"]["research"], "techs": out}


var _research_pick := ""        # the tech whose text the Research window shows


func _show_research() -> Dictionary:
	if not _has_ui() or not _have_game:
		return {"ok": false, "error": "the Research window needs vrui and a game"}
	if _shown(RESEARCH):
		_hide(RESEARCH)
		return {"ok": true, "shown": false}
	_build_research()
	_hide(CARD)
	_run({"cmd": "ui_show", "id_panel": RESEARCH, "visible": true})
	return {"ok": true, "shown": true}


# The tree: one tab per field, five columns of tiers, a tech per button.
func _build_research() -> String:
	if not _have_game:
		return ""
	var els := []
	var w := RESEARCH_SIZE.x - 0.06
	var top := RESEARCH_SIZE.y / 2.0 - 0.14
	var col_w := w / 5.0
	var income := float(income_of(0)["research"])
	for f in FIELDS:
		var page: String = FIELD_LABELS[f]
		var t_now: String = empires[0]["researching"].get(f, "")
		var head := "Researching %s: %d / %d (about %s a month)" % [TECHS[t_now]["name"], int(empires[0]["progress"].get(t_now, 0.0)), int(TECHS[t_now]["cost"]),
			_num(income / maxf(1.0, _busy_fields(0)))] if t_now != "" else "Nothing researched in %s: pick a lit tech." % page
		els.append({"type": "text", "id": "head_" + f, "page": page, "text": head, "at": [0.0, top + 0.055], "width": w})
		for tier in range(1, 6):
			els.append({"type": "text", "id": "tier_%s_%d" % [f, tier], "page": page, "text": "Tier %d" % tier, "color": "muted",
				"at": [-w / 2.0 + col_w * (tier - 0.5), top], "width": col_w})
			var row := 0
			for t in TECHS:
				if TECHS[t]["field"] != f or int(TECHS[t]["tier"]) != tier:
					continue
				var color := "#2a2e38"
				if has_tech(0, t):
					color = "ok"
				elif t_now == t:
					color = "accent"
				elif tech_open(0, t).is_empty():
					color = "button"
				els.append({"type": "button", "id": "t_" + t, "page": page, "label": _fit(TECHS[t]["name"]),
					"at": [-w / 2.0 + col_w * (tier - 0.5), top - 0.07 - row * 0.075], "size": [col_w - 0.012, 0.062], "color": color,
					"action": {"cmd": "soular_do", "act": "tech", "tech": t}})
				row += 1
		var pick := _research_pick if TECHS.has(_research_pick) and TECHS[_research_pick]["field"] == f else ""
		var about := "Press a tech to read about it; press a lit one again to research it.\nGreen: known. Blue: being researched. Grey: needs the tier before."
		if pick != "":
			var state := "Known." if has_tech(0, pick) else "Being researched." if t_now == pick else tech_open(0, pick).capitalize() if not tech_open(0, pick).is_empty() else "Press again to research it."
			about = "%s (tier %d, %d research)\n%s\n%s" % [TECHS[pick]["name"], TECHS[pick]["tier"], TECHS[pick]["cost"], TECHS[pick]["text"], state]
		els.append({"type": "text", "id": "about_" + f, "page": page, "text": about, "at": [0.0, -RESEARCH_SIZE.y / 2.0 + 0.1], "width": w})
	var problem := _put_panel(RESEARCH, "Research", RESEARCH_SIZE, els, {"pages": FIELDS.map(func(f): return FIELD_LABELS[f])})
	if not problem.is_empty():
		push_warning("SOUL-ar: " + problem)
	return problem


func _busy_fields(e: int) -> int:
	var n := 0
	for f in FIELDS:
		if empires[e]["researching"].get(f, "") != "":
			n += 1
	return n


# A tech button: the first press shows what it does, the next one starts it.
func _press_tech(t: String) -> Dictionary:
	if not TECHS.has(t):
		return {"ok": false, "error": "no such tech"}
	if _research_pick == t and tech_open(0, t).is_empty():
		return _research_command({"tech": t})
	_research_pick = t
	_sound("tick", 0.4)
	_due(RESEARCH)
	return {"ok": true, "showing": t}


# --- Orders -----------------------------------------------------------------------------

func _order_command(request: Dictionary) -> Dictionary:
	var ship := ship_by_id(int(request.get("ship", -1)))
	if ship.is_empty():
		return {"ok": false, "error": "no ship with that id"}
	if ship["empire"] != 0:
		return {"ok": false, "error": "that ship isn't yours"}
	var act: String = request.get("act", "move")
	var problem := order(ship, act, int(request.get("star", -1)), int(request.get("planet", -1)))
	if not problem.is_empty():
		_sound("deny", 0.5)
		return {"ok": false, "error": problem}
	_sound("order", 0.5)
	_due(SEL)
	_due(OUT)
	return {"ok": true, "ship": ship["id"], "doing": _ship_doing(ship), "path": ship["path"]}


# Gives a ship an order: "" or why it can't.
func order(ship: Dictionary, act: String, s: int, p := -1) -> String:
	var e: int = ship["empire"]
	if act == "stop":
		ship["path"] = []
		ship["task"] = ""
		ship["prog"] = 0.0
		return ""
	if s < 0 or s >= stars.size():
		return "\"star\" must be a star number (0 to %d)" % (stars.size() - 1)
	match act:
		"move":
			pass
		"survey":
			if ship["kind"] != "surveyor":
				return "only surveyors survey"
			if _known(e, s) == 2:
				return "already surveyed"
		"outpost":
			if ship["kind"] != "constructor":
				return "only constructors build outposts"
			var why := _can_outpost(e, s)
			if not why.is_empty():
				return why
		"settle":
			if ship["kind"] != "colony":
				return "only colony ships settle"
			var why := _can_settle(e, s, p)
			if not why.is_empty():
				return why
		"trade":
			var why := _can_trade(ship, s)
			if not why.is_empty():
				return why
		"orbit":
			if p < 0 or p >= stars[s]["planets"].size():
				return "give the planet to orbit"
		"bombard":
			var why := _can_bombard(ship, s, p)
			if not why.is_empty():
				return why
		_:
			return "\"act\" must be one of %s" % ", ".join(SHIP_ACTS)
	var path := find_path(ship["at"], s)
	if path.is_empty() and ship["at"] != s:
		return "no lanes lead there"
	ship["path"] = path
	ship["prog"] = 0.0
	ship["task"] = "" if act == "move" else act
	ship["star"] = s
	ship["planet"] = p if act in ["settle", "orbit", "bombard"] else -1
	ship["left"] = 0.0
	ship["route"] = [ship["at"], s] if act == "trade" else []
	if ship["kind"] == "surveyor" and act == "move" and _known(e, s) < 2:
		ship["task"] = "survey"  # a surveyor sent somewhere new surveys it
	if path.is_empty():
		_arrive(ship)
	return ""


# The stars to fly through (not counting where it is), shortest by distance.
func find_path(from: int, to: int) -> Array:
	if from == to:
		return []
	var dist := {from: 0.0}
	var prev := {}
	var open := [from]
	while not open.is_empty():
		var best := 0
		for i in open.size():
			if dist[open[i]] < dist[open[best]]:
				best = i
		var at: int = open[best]
		open.remove_at(best)
		if at == to:
			break
		for o in stars[at]["lanes"]:
			var d: float = dist[at] + stars[at]["pos"].distance_to(stars[o]["pos"])
			if d < dist.get(o, INF):
				dist[o] = d
				prev[o] = at
				if not o in open:
					open.append(o)
	if not prev.has(to):
		return []
	var path := [to]
	while prev[path[0]] != from:
		path.push_front(prev[path[0]])
	return path


func _add_ship(e: int, kind: String, s: int) -> Dictionary:
	var count := ships.filter(func(x): return x["empire"] == e and x["kind"] == kind).size()
	var ship := {"id": _next_ship, "kind": kind, "empire": e, "name": "%s %d" % [SHIPS[kind]["name"].get_slice(" ", 0), count + 1], "at": s, "path": [], "prog": 0.0,
		"task": "", "left": 0.0, "star": s, "planet": -1, "hp": float(SHIPS[kind]["hp"]), "route": []}
	_next_ship += 1
	ships.append(ship)
	_see(e, s, 1)
	_ships_due = true
	return ship


func _build_command(request: Dictionary) -> Dictionary:
	var s := int(request.get("star", -1))
	var p := int(request.get("planet", -1))
	if s < 0 or s >= stars.size() or p < 0 or p >= stars[s]["planets"].size():
		return {"ok": false, "error": "give star and planet of one of your worlds"}
	var problem: String
	if request.has("ship"):
		problem = build_ship(0, s, p, String(request["ship"]))
	elif request.has("slot"):
		problem = build_district(0, s, p, int(request["slot"]), String(request.get("district", "")))
	elif request.has("defence"):
		problem = build_defence(0, s, p, String(request["defence"]))
	elif request.has("building"):
		problem = build_building(0, s, p, String(request["building"]))
	else:
		problem = "give ship (%s), slot with district, or defence (platform, shield)" % ", ".join(SHIP_ORDER)
	if not problem.is_empty():
		_sound("deny", 0.5)
		return {"ok": false, "error": problem}
	_pick_slot = -1
	_sound("order", 0.5)
	_due(CARD)
	_due(TOP)
	return {"ok": true, "planet": stars[s]["planets"][p]["name"]}


func build_ship(e: int, s: int, p: int, kind: String) -> String:
	var pl: Dictionary = stars[s]["planets"][p]
	if pl["owner"] != e:
		return "that world isn't yours"
	if not SHIPS.has(kind):
		return "\"ship\" must be one of %s" % ", ".join(SHIP_ORDER)
	if float(pl.get("integrity", 100.0)) <= 0.0:
		return "this world is in ruins and can't build"
	if not pl.get("yard", {}).is_empty():
		return "the shipyard is busy"
	if not _afford(e, SHIPS[kind]["cost"]):
		return "not enough: a %s costs %s" % [SHIPS[kind]["name"], _cost_text(SHIPS[kind]["cost"])]
	_pay(e, SHIPS[kind]["cost"])
	pl["yard"] = {"kind": kind, "left": ceilf(float(SHIPS[kind]["days"]) * (1.0 - _bonus(e, "yard")))}
	return ""


func build_district(e: int, s: int, p: int, slot: int, kind: String) -> String:
	var pl: Dictionary = stars[s]["planets"][p]
	if pl["owner"] != e:
		return "that world isn't yours"
	if not DISTRICTS.has(kind):
		return "\"district\" must be one of %s" % ", ".join(DISTRICT_ORDER)
	if slot < 0 or slot >= pl["slots"].size() or pl["slots"][slot] != "":
		return "that slot isn't free"
	if float(pl.get("integrity", 100.0)) <= 0.0:
		return "this world is in ruins and can't build"
	if not pl.get("building", {}).is_empty():
		return "this world is already building"
	if not _afford(e, DISTRICT_COST):
		return "not enough: a district costs %s" % _cost_text(DISTRICT_COST)
	_pay(e, DISTRICT_COST)
	pl["building"] = {"slot": slot, "kind": kind, "left": float(DISTRICT_DAYS)}
	return ""


func _select_command(request: Dictionary) -> Dictionary:
	if request.has("ship"):
		var ship := ship_by_id(int(request["ship"]))
		if ship.is_empty():
			return {"ok": false, "error": "no ship with that id"}
		select({"ship": ship["id"]})
	elif request.has("star"):
		var s := int(request["star"])
		if s < 0 or s >= stars.size():
			return {"ok": false, "error": "\"star\" must be 0 to %d" % (stars.size() - 1)}
		if request.has("planet"):
			var p := int(request["planet"])
			if _known(0, s) < 2 or p < 0 or p >= stars[s]["planets"].size():
				return {"ok": false, "error": "no such planet known there"}
			if view != "system" or view_star != s:
				set_view("system", s)
			select({"star": s, "planet": p})
		else:
			select({"star": s})
	else:
		select({})
	return {"ok": true, "selected": selected.duplicate()}


func select(what: Dictionary) -> void:
	selected = what
	_sound("tick", 0.4)
	_due(SEL)
	_due(OUT)
	if what.has("planet"):
		_show_card()
	_place_pick_ring()


func _view_command(request: Dictionary) -> Dictionary:
	var v: String = request.get("view", "galaxy")
	if v == "system":
		var s := int(request.get("star", selected.get("star", -1)))
		if s < 0 or s >= stars.size():
			return {"ok": false, "error": "give the star to open"}
		if _known(0, s) == 0:
			return {"ok": false, "error": "that star is uncharted"}
		set_view("system", s)
	elif v == "galaxy":
		set_view("galaxy", -1)
	else:
		return {"ok": false, "error": "\"view\" must be galaxy or system"}
	return {"ok": true, "view": view, "star": view_star}


func set_view(v: String, s: int) -> void:
	view = v
	view_star = s
	_zoom = 1.0
	_turn = 0.0
	_pan = Vector2.ZERO
	if v == "galaxy" and s < 0 and selected.has("planet"):
		selected = {"star": selected["star"]}
		_hide(CARD)
	_sound("tick", 0.4)
	_rebuild_map()
	_due(SEL)


func _star_command(request: Dictionary) -> Dictionary:
	var s := int(request.get("star", -1))
	if s < 0 or s >= stars.size():
		return {"ok": false, "error": "\"star\" must be 0 to %d" % (stars.size() - 1)}
	var star: Dictionary = stars[s]
	var known := _known(0, s)
	var out := {"ok": true, "star": s, "known": ["uncharted", "seen", "surveyed"][known], "lanes": star["lanes"]}
	if known > 0:
		out.merge({"name": star["name"], "kind": star["kind"], "owner": empires[star["owner"]]["name"] if star["owner"] >= 0 else ""})
	if known == 2:
		var ps := []
		for pl in star["planets"]:
			ps.append({"name": pl["name"], "climate": pl["climate"], "size": pl["size"], "moons": pl["moons"], "habitability": habitability(0, pl),
				"owner": empires[pl["owner"]]["name"] if pl["owner"] >= 0 else ""})
		out["planets"] = ps
		out["anomaly"] = star["anomaly"]
	return out


# --- Time ---------------------------------------------------------------------------------

# Runs the game n days on (the clock, tests and the agent).
func advance_days(n: int) -> void:
	for i in n:
		_day()


func _day() -> void:
	day += 1
	_shots.clear()
	for ship in ships.duplicate():
		_fly(ship)
	_combat()
	for e in empires.size():
		for c in _colonies_of(e):
			_work_planet(e, c[0], c[1])
	if day % MONTH == 0:
		_month()
	# Each rival plans once a month too, but on its own day (rival 1 on the
	# month's first day, rival 2 on the second...), so the month's end isn't
	# one long frame of every rival thinking at once.
	var thinker := day % MONTH
	if day > MONTH and thinker > 0 and thinker < empires.size() and empires[thinker]["ai"]:
		_think(thinker)
	if day % YEAR == 0:
		_save_game(false, true)


func _fly(ship: Dictionary) -> void:
	if not ship["path"].is_empty():
		var from: Vector2 = stars[ship["at"]]["pos"]
		var to: Vector2 = stars[ship["path"][0]]["pos"]
		ship["prog"] += ship_speed(ship)
		if ship["prog"] >= from.distance_to(to):
			ship["prog"] = 0.0
			ship["at"] = ship["path"].pop_front()
			var e: int = ship["empire"]
			_see(e, ship["at"], 1)
			for o in stars[ship["at"]]["lanes"]:
				_see(e, o, 1)
			if ship["path"].is_empty():
				_arrive(ship)
		_ships_due = true  # only the ships move: the stars and lanes stay as they are
		return
	if ship["task"] in ["", "orbit", "bombard"]:
		return
	ship["left"] -= 1.0
	if ship["left"] > 0.0:
		return
	var e: int = ship["empire"]
	var s: int = ship["at"]
	match ship["task"]:
		"trade":
			_deliver(ship)
			return
		"survey":
			_see(e, s, 2)
			ship["task"] = ""
			if e == 0:
				_news("%s surveyed %s." % [ship["name"], stars[s]["name"]])
				if stars[s]["anomaly"]:
					_news("Odd readings at %s, worth a closer look one day." % stars[s]["name"], true)
		"outpost":
			ship["task"] = ""
			if not _can_outpost(e, s).is_empty():
				if e == 0:
					_news("The outpost at %s couldn't be finished." % stars[s]["name"])
				return
			stars[s]["owner"] = e
			_owners_changed()
			_see(e, s, 2)
			for o in stars[s]["lanes"]:
				_see(e, o, 1)
			ships.erase(ship)
			_map_due = true
			system_claimed.emit(s, e)
			if e == 0:
				_news("Outpost raised: %s is ours." % stars[s]["name"], true)
		"settle":
			var p: int = ship["planet"]
			ship["task"] = ""
			if not _can_settle(e, s, p).is_empty():
				if e == 0:
					_news("%s couldn't settle there." % ship["name"])
				return
			var pl: Dictionary = stars[s]["planets"][p]
			pl["owner"] = e
			pl["pop"] = COLONY_POP
			_owners_changed()
			ships.erase(ship)
			_map_due = true
			colony_founded.emit(s, p, e)
			if e == 0:
				_news("A colony is founded on %s." % pl["name"], true)
	if selected.get("ship", -1) == ship["id"] and not ship in ships:
		selected = {"star": s}
	_due(SEL)
	_due(OUT)


func _arrive(ship: Dictionary) -> void:
	var s: int = ship["at"]
	match ship["task"]:
		"survey":
			if _known(ship["empire"], s) == 2:
				ship["task"] = ""
			else:
				ship["left"] = float(SURVEY_DAYS)
		"outpost":
			var why := _can_outpost(ship["empire"], s)
			if not why.is_empty() or not _afford(ship["empire"], OUTPOST_COST):
				if ship["empire"] == 0:
					_news("%s can't build at %s: %s." % [ship["name"], stars[s]["name"], why if not why.is_empty() else "not enough alloy (40)"])
				ship["task"] = ""
			else:
				_pay(ship["empire"], OUTPOST_COST)
				ship["left"] = float(OUTPOST_DAYS)
		"settle":
			ship["left"] = float(SETTLE_DAYS)
		"trade":
			ship["left"] = float(TRADE_DOCK)
		"bombard":
			if _can_bombard(ship, s, ship["planet"]) != "":
				ship["task"] = "orbit"  # peace came on the way: just park there
	ship_arrived.emit(ship["id"], s)
	if ship["empire"] == 0:
		_sound("arrive", 0.4)
	_due(SEL)
	_due(OUT)


func _work_planet(e: int, s: int, p: int) -> void:
	var pl: Dictionary = stars[s]["planets"][p]
	var b: Dictionary = pl.get("building", {})
	if not b.is_empty():
		b["left"] -= 1.0
		if b["left"] <= 0.0:
			pl["slots"][b["slot"]] = b["kind"]
			pl["building"] = {}
			if e == 0:
				_news("%s district finished on %s." % [DISTRICTS[b["kind"]]["name"], pl["name"]])
				_due(TOP)
		if e == 0 and selected.get("planet", -1) == p and selected.get("star", -1) == s:
			_due(CARD)
	var y: Dictionary = pl.get("yard", {})
	if not y.is_empty():
		y["left"] -= 1.0
		if y["left"] <= 0.0:
			pl["yard"] = {}
			var ship := _add_ship(e, y["kind"], s)
			if e == 0:
				_news("%s launched at %s." % [ship["name"], pl["name"]], true)
		if e == 0 and selected.get("planet", -1) == p and selected.get("star", -1) == s:
			_due(CARD)
	var r: Dictionary = pl.get("raising", {})
	if not r.is_empty():
		r["left"] -= 1.0
		if r["left"] <= 0.0:
			pl["raising"] = {}
			if pl["buildings"].size() < MAX_BUILDINGS and not r["kind"] in pl["buildings"]:
				pl["buildings"].append(r["kind"])
			if e == 0:
				_news("%s raised on %s." % [BUILDINGS[r["kind"]]["name"], pl["name"]])
				_due(TOP)
		if e == 0 and selected.get("planet", -1) == p and selected.get("star", -1) == s:
			_due(CARD)
	var w: Dictionary = pl.get("works", {})
	if not w.is_empty():
		w["left"] -= 1.0
		if w["left"] <= 0.0:
			pl["works"] = {}
			if w["kind"] == "platform":
				pl["platforms"] = float(pl.get("platforms", 0.0)) + PLATFORM_HP
			else:
				pl["shield_max"] = SHIELD_MAX * (1.0 + _bonus(e, "shield"))
				pl["shield"] = pl["shield_max"]
			_map_due = true
			if e == 0:
				_news("%s finished over %s." % [DEFENCES[w["kind"]]["name"], pl["name"]])
		if e == 0 and selected.get("planet", -1) == p and selected.get("star", -1) == s:
			_due(CARD)
	# Mending when nobody fired on it today
	if int(pl.get("hit", -1)) != day:
		if float(pl.get("shield", 0.0)) < float(pl.get("shield_max", 0.0)):
			pl["shield"] = minf(float(pl["shield_max"]), float(pl["shield"]) + SHIELD_REGEN * (1.0 + _bonus(e, "shield")))
		if float(pl.get("integrity", 100.0)) < 100.0:
			pl["integrity"] = minf(100.0, float(pl["integrity"]) + INTEGRITY_REGEN)


func _month() -> void:
	for e in empires.size():
		var inc := income_of(e)
		for r in RES:
			if r == "research":
				continue  # into the fields being researched (or the bank)
			empires[e]["res"][r] = maxf(0.0, float(empires[e]["res"][r]) + float(inc[r]))
		_research(e, float(inc["research"]))
		_grow(e)
		empires[e]["trade_last"] = float(empires[e].get("trade", 0.0))
		empires[e]["trade"] = 0.0
	_due(TOP)
	month_passed.emit(day)


# The rivals, for now: build what they need and spread out.
func _think(e: int) -> void:
	var home: int = empires[e]["home"]
	var cap := -1
	for p in stars[home]["planets"].size():
		if stars[home]["planets"][p]["owner"] == e:
			cap = p
	var mine := _ships_of(e)
	var have := {}
	for ship in mine:
		have[ship["kind"]] = have.get(ship["kind"], 0) + 1
	# Constructors claim the nearest free system next to theirs.
	for ship in mine:
		if ship["path"].is_empty() and ship["task"] == "":
			if ship["kind"] == "constructor":
				var target := _ai_claim_target(e, ship["at"])
				if target >= 0:
					_see(e, target, 2)  # they chart as they go
					order(ship, "outpost", target)
			elif ship["kind"] == "colony":
				var best := _ai_settle_target(e)
				if not best.is_empty():
					order(ship, "settle", best[0], best[1])
			elif ship["kind"] == "surveyor":
				var far := _ai_survey_target(e, ship["at"])
				if far >= 0:
					order(ship, "survey", far)
			elif ship["kind"] == "freighter":
				var other := _ai_trade_target(e, ship["at"])
				if other >= 0:
					order(ship, "trade", other)
				elif stars[ship["at"]]["owner"] != e:
					order(ship, "move", home)
	_ai_war(e, home, cap)
	if cap >= 0:
		var pl: Dictionary = stars[home]["planets"][cap]
		var owned := _owned_stars(e).size()
		var warships: int = have.get("corvette", 0)
		var want_war := mini(6, 1 + _colonies_of(e).size()) + (2 if not empires[e]["war"].is_empty() else 0)
		if pl.get("yard", {}).is_empty():
			var wants := []
			if have.get("constructor", 0) == 0 and owned < 14:
				wants.append("constructor")
			if have.get("colony", 0) == 0 and not _ai_settle_target(e).is_empty():
				wants.append("colony")
			if owned >= 3 and have.get("freighter", 0) < mini(3, owned / 3):
				wants.append("freighter")
			if day >= YEAR and warships < want_war and float(empires[e]["res"]["alloy"]) >= 70.0:
				wants.insert(0 if not empires[e]["war"].is_empty() else wants.size(), "corvette")
			if not wants.is_empty():
				# Not the same kind twice running while something else is wanted.
				var pick: String = wants[1] if wants.size() > 1 and wants[0] == empires[e].get("last_built", "") else wants[0]
				if build_ship(e, home, cap, pick).is_empty():
					empires[e]["last_built"] = pick
		if pl.get("works", {}).is_empty() and day >= YEAR and float(empires[e]["res"]["alloy"]) >= 120.0:
			if float(pl.get("shield_max", 0.0)) <= 0.0:
				build_defence(e, home, cap, "shield")
			elif float(pl.get("platforms", 0.0)) < PLATFORM_HP * 2.0:
				build_defence(e, home, cap, "platform")
	_ai_research(e)
	for c in _colonies_of(e):
		var pl: Dictionary = stars[c[0]]["planets"][c[1]]
		if pl.get("building", {}).is_empty() and float(empires[e]["res"]["ore"]) >= 80.0:
			var free: int = pl["slots"].find("")
			if free >= 0:
				var kind := _ai_district(e, c[0], c[1])
				build_district(e, c[0], c[1], free, kind)
		if pl.get("raising", {}).is_empty() and pl["buildings"].size() < building_slots(pl):
			for k in buildings_open(e):
				if not k in pl["buildings"] and build_building(e, c[0], c[1], k).is_empty():
					break


func _ai_claim_target(e: int, near: int) -> int:
	var best := -1
	var best_d := INF
	for s in _owned_stars(e):
		for o in stars[s]["lanes"]:
			if stars[o]["owner"] < 0 and not _claimed_soon(o):
				var d: float = stars[o]["pos"].distance_to(stars[near]["pos"])
				if d < best_d:
					best_d = d
					best = o
	return best


func _claimed_soon(s: int) -> bool:
	for ship in ships:
		if ship["task"] == "outpost" and ship["star"] == s:
			return true
	return false


func _ai_settle_target(e: int) -> Array:
	var best := []
	var best_h := 0.0
	for s in _owned_stars(e):
		for p in stars[s]["planets"].size():
			var pl: Dictionary = stars[s]["planets"][p]
			if pl["owner"] < 0 and habitability(e, pl) >= 0.6 and habitability(e, pl) > best_h:
				var taken := false
				for ship in ships:
					if ship["task"] == "settle" and ship["star"] == s and ship["planet"] == p:
						taken = true
				if not taken:
					best_h = habitability(e, pl)
					best = [s, p]
	return best


func _ai_survey_target(e: int, near: int) -> int:
	var best := -1
	var best_d := INF
	for s in stars.size():
		if _known(e, s) == 1:
			var d: float = stars[s]["pos"].distance_to(stars[near]["pos"])
			if d < best_d:
				best_d = d
				best = s
	return best


# --- Trade -----------------------------------------------------------------------------

# A system where a freighter can trade: one you hold. "" or why not.
func _can_trade(ship: Dictionary, s: int) -> String:
	var e: int = ship["empire"]
	if ship["kind"] != "freighter":
		return "only freighters trade"
	if stars[s]["owner"] != e or stars[ship["at"]]["owner"] != e:
		return "a trade route runs between two of your systems (start it from one)"
	if s == ship["at"]:
		return "pick another of your systems for the far end"
	if not (_has_world(e, s) or _has_world(e, ship["at"])):
		return "one end of a route needs one of your worlds"
	if find_path(ship["at"], s).is_empty():
		return "no lanes lead there"
	return ""


func _has_world(e: int, s: int) -> bool:
	for pl in stars[s]["planets"]:
		if pl["owner"] == e:
			return true
	return false


# What a delivery at either end of a route earns.
func trade_value(e: int, route: Array) -> float:
	if route.size() != 2:
		return 0.0
	var hops := find_path(route[0], route[1]).size()
	var v := TRADE_BASE + TRADE_PER_HOP * hops
	if _has_world(e, route[0]) and _has_world(e, route[1]):
		v *= TRADE_BOTH_WORLDS
	return v * (1.0 + _bonus(e, "trade"))


# Loaded: pay for the goods and set off for the other end.
func _deliver(ship: Dictionary) -> void:
	var e: int = ship["empire"]
	var route: Array = ship["route"]
	if route.size() != 2 or stars[route[0]]["owner"] != e or stars[route[1]]["owner"] != e:
		ship["task"] = ""
		ship["route"] = []
		if e == 0:
			_news("%s's trade route is lost: an end is no longer ours." % ship["name"])
			_due(SEL)
			_due(OUT)
		return
	var v := trade_value(e, route)
	empires[e]["res"]["energy"] = float(empires[e]["res"]["energy"]) + v
	empires[e]["trade"] = float(empires[e].get("trade", 0.0)) + v
	traded.emit(ship["id"], v)
	var to: int = route[1] if ship["at"] == route[0] else route[0]
	ship["path"] = find_path(ship["at"], to)
	ship["prog"] = 0.0
	ship["star"] = to
	if e == 0:
		_due(TOP)
		_due(SEL)


# --- War and peace -----------------------------------------------------------------------

func at_war(a: int, b: int) -> bool:
	return a != b and a >= 0 and b >= 0 and empires[a]["war"].has(b)


func declare_war(a: int, b: int) -> String:
	if a == b or b < 0 or b >= empires.size():
		return "no such empire"
	if at_war(a, b):
		return "already at war"
	empires[a]["war"][b] = day
	empires[b]["war"][a] = day
	war_changed.emit(a, b, true)
	if a == 0 or b == 0:
		var them := b if a == 0 else a
		_news("War with %s!" % empires[them]["name"] if a == 0 else "%s declares war on us!" % empires[them]["name"], true)
	_map_due = true
	_due(OUT)
	_due(SEL)
	return ""


# a asks b for peace. Rivals take it once the war is PEACE_AFTER days old.
func make_peace(a: int, b: int) -> String:
	if not at_war(a, b):
		return "not at war"
	var age: int = day - int(empires[a]["war"][b])
	if empires[b]["ai"] and age < PEACE_AFTER:
		return "%s won't talk yet (the war is %d days old; they listen after %d)" % [empires[b]["name"], age, PEACE_AFTER]
	empires[a]["war"].erase(b)
	empires[b]["war"].erase(a)
	for ship in ships:
		if ship["task"] == "bombard" and ship["empire"] in [a, b] and stars[ship["star"]]["planets"][ship["planet"]]["owner"] in [a, b]:
			ship["task"] = "orbit"
	war_changed.emit(a, b, false)
	if a == 0 or b == 0:
		_news("Peace with %s." % empires[b if a == 0 else a]["name"], true)
	_map_due = true
	_due(OUT)
	_due(SEL)
	return ""


func _war_command(request: Dictionary) -> Dictionary:
	if not _have_game:
		return {"ok": false, "error": "there's no game"}
	var them := int(request.get("empire", -1))
	if them <= 0 or them >= empires.size():
		return {"ok": false, "error": "\"empire\" must be 1 to %d" % (empires.size() - 1)}
	var act: String = request.get("act", "")
	var problem: String
	match act:
		"declare": problem = declare_war(0, them)
		"peace": problem = make_peace(0, them)
		_: problem = "\"act\" must be declare or peace"
	if not problem.is_empty():
		_sound("deny", 0.5)
		return {"ok": false, "error": problem}
	return {"ok": true, "empire": empires[them]["name"], "at_war": at_war(0, them)}


# --- Orbit defence and bombardment ---------------------------------------------------------

func _can_bombard(ship: Dictionary, s: int, p: int) -> String:
	if not SHIPS[ship["kind"]].has("attack"):
		return "only warships bombard"
	if p < 0 or p >= stars[s]["planets"].size():
		return "give the planet to bombard"
	var owner: int = stars[s]["planets"][p]["owner"]
	if owner < 0:
		return "nobody lives there"
	if not at_war(ship["empire"], owner):
		return "you're not at war with %s" % ("yourself" if owner == ship["empire"] else empires[owner]["name"])
	return ""


func build_defence(e: int, s: int, p: int, kind: String) -> String:
	var pl: Dictionary = stars[s]["planets"][p]
	if pl["owner"] != e:
		return "that world isn't yours"
	if not DEFENCES.has(kind):
		return "\"defence\" must be platform or shield"
	if float(pl.get("integrity", 100.0)) <= 0.0:
		return "this world is in ruins and can't build"
	if not pl.get("works", {}).is_empty():
		return "the orbital works are busy"
	if kind == "platform" and float(pl.get("platforms", 0.0)) > PLATFORM_HP * (max_platforms(e) - 1):
		return "%d platforms is the most a world can hold" % max_platforms(e)
	if kind == "shield" and float(pl.get("shield_max", 0.0)) > 0.0:
		return "this world has its shield"
	if not _afford(e, DEFENCES[kind]["cost"]):
		return "not enough: a %s costs %s" % [DEFENCES[kind]["name"].to_lower(), _cost_text(DEFENCES[kind]["cost"])]
	_pay(e, DEFENCES[kind]["cost"])
	pl["works"] = {"kind": kind, "left": float(DEFENCES[kind]["days"])}
	return ""


func ship_speed(ship: Dictionary) -> float:
	return float(SHIPS[ship["kind"]]["speed"]) * (1.0 + _bonus(ship["empire"], "speed"))


func max_platforms(e: int) -> int:
	return MAX_PLATFORMS + int(_bonus(e, "platforms"))


func platforms_of(pl: Dictionary) -> int:
	return int(ceil(float(pl.get("platforms", 0.0)) / PLATFORM_HP - 0.001))


# Is the ship in this system today (parked there, or passing through)?
func _in_system(ship: Dictionary) -> bool:
	return ship["path"].is_empty() or float(ship["prog"]) < ship_speed(ship)


# A day of fire: in each system where enemies meet, every warship and every
# world's platforms shoot the weakest enemy ship there (warships first); a
# bombarding warship with no ship to fight hits its world.
func _combat() -> void:
	var by_star := {}
	for ship in ships:
		if _in_system(ship):
			if not by_star.has(ship["at"]):
				by_star[ship["at"]] = []
			by_star[ship["at"]].append(ship)
	var heard := false
	for s in by_star.keys():
		var here: Array = by_star[s]
		var fire := []   # [shooter {ship|planet}, empire, damage]
		for ship in here:
			if SHIPS[ship["kind"]].has("attack"):
				fire.append([{"ship": ship["id"]}, ship["empire"], float(SHIPS[ship["kind"]]["attack"]) * (1.0 + _bonus(ship["empire"], "attack")), ship])
		var ps: Array = stars[s]["planets"]
		for p in ps.size():
			var n := platforms_of(ps[p])
			if n > 0 and ps[p]["owner"] >= 0:
				fire.append([{"planet": p}, ps[p]["owner"], PLATFORM_ATTACK * n * (1.0 + _bonus(ps[p]["owner"], "attack")), null])
		var fought := false
		var hit_ships := {}
		for f in fire:
			var e: int = f[1]
			var target := _weakest_enemy(here, e)
			if not target.is_empty():
				target["hp"] = float(target["hp"]) - float(f[2])
				_shots.append({"star": s, "from": f[0], "to": {"ship": target["id"]}})
				hit_ships[target["id"]] = e
				fought = true
				if float(target["hp"]) <= 0.0:
					here.erase(target)
					_lose_ship(target, e)
			elif f[3] != null and f[3]["task"] == "bombard" and f[3]["path"].is_empty() and _can_bombard(f[3], s, f[3]["planet"]).is_empty():
				_bombard(f[3], float(f[2]))
				fought = true
		if fought:
			_alerts[s] = day
			_map_due = true
			if not heard and (s == view_star or here.any(func(x): return x["empire"] == 0) or _has_world(0, s)):
				heard = true
				_sound("zap", 0.35 if s == view_star else 0.2)
		# Mending: a ship nobody shot at, in its own system, with no enemy there.
		for ship in here:
			if not hit_ships.has(ship["id"]) and stars[s]["owner"] == ship["empire"] and float(ship["hp"]) < float(SHIPS[ship["kind"]]["hp"]) \
					and _weakest_enemy(here, ship["empire"]).is_empty():
				ship["hp"] = minf(float(SHIPS[ship["kind"]]["hp"]), float(ship["hp"]) + SHIP_REPAIR)


# Of the ships here at war with e: the warship with least hull, else any ship.
func _weakest_enemy(here: Array, e: int) -> Dictionary:
	var best := {}
	var best_key := INF
	for ship in here:
		if not at_war(e, ship["empire"]):
			continue
		var key := float(ship["hp"]) + (0.0 if SHIPS[ship["kind"]].has("attack") else 1000.0)
		if key < best_key:
			best_key = key
			best = ship
	return best


func _lose_ship(ship: Dictionary, by: int) -> void:
	ships.erase(ship)
	ship_lost.emit(ship["id"], ship["at"], by)
	_map_due = true
	if selected.get("ship", -1) == ship["id"]:
		selected = {"star": ship["at"]}
	if ship["empire"] == 0:
		_news("%s was destroyed at %s by %s." % [ship["name"], stars[ship["at"]]["name"], empires[by]["name"]], true)
		_sound("boom", 0.5)
	elif by == 0:
		_news("We destroyed %s's %s at %s." % [empires[ship["empire"]]["name"], SHIPS[ship["kind"]]["name"].to_lower(), stars[ship["at"]]["name"]])
		_sound("boom", 0.4)
	_due(SEL)
	_due(OUT)


# Fire from orbit: platforms first, then the shield, then the world itself.
func _bombard(ship: Dictionary, dmg: float) -> void:
	var s: int = ship["at"]
	var p: int = ship["planet"]
	var pl: Dictionary = stars[s]["planets"][p]
	var owner: int = pl["owner"]
	var first := int(pl.get("hit", -1)) < day - 1
	pl["hit"] = day
	_shots.append({"star": s, "from": {"ship": ship["id"]}, "to": {"planet": p}})
	var plat := float(pl.get("platforms", 0.0))
	if plat > 0.0:
		var used := minf(plat, dmg)
		pl["platforms"] = plat - used
		dmg -= used
		if platforms_of(pl) < int(ceil(plat / PLATFORM_HP - 0.001)) and (owner == 0 or ship["empire"] == 0):
			_news("A defence platform over %s is destroyed." % pl["name"])
	var sh := float(pl.get("shield", 0.0))
	if dmg > 0.0 and sh > 0.0:
		var used := minf(sh, dmg)
		pl["shield"] = sh - used
		dmg -= used
		if pl["shield"] <= 0.0 and (owner == 0 or ship["empire"] == 0):
			_news("The shield over %s is down." % pl["name"], owner == 0)
	if dmg > 0.0:
		var before := float(pl.get("integrity", 100.0))
		var after := maxf(0.0, before - dmg * INTEGRITY_HIT)
		pl["integrity"] = after
		for mark in RUIN_MARKS:
			if before > mark and after <= mark:
				_ruin_district(pl, owner)
		if before > 0.0 and after <= 0.0:
			pl["building"] = {}
			pl["yard"] = {}
			pl["works"] = {}
			if owner == 0 or ship["empire"] == 0:
				_news("%s lies in ruins." % pl["name"], true)
	if first and owner == 0:
		_news("%s is under bombardment by %s!" % [pl["name"], empires[ship["empire"]]["name"]], true)
	if selected.get("planet", -1) == p and selected.get("star", -1) == s:
		_due(CARD)


func _ruin_district(pl: Dictionary, owner: int) -> void:
	for i in range(pl["slots"].size() - 1, -1, -1):
		if pl["slots"][i] != "":
			if owner == 0:
				_news("Bombs wreck the %s district on %s." % [DISTRICTS[pl["slots"][i]]["name"], pl["name"]])
			pl["slots"][i] = ""
			return


# --- The rivals at war --------------------------------------------------------------------------

# Once a year each rival looks for a weaker neighbour to fight, and every
# month sends its warships: at war, to bombard the nearest enemy world (or
# to defend its own); at peace, to orbit its capital.
func _ai_war(e: int, home: int, cap: int) -> void:
	var mine: Array = _ships_of(e).filter(func(x): return SHIPS[x["kind"]].has("attack"))
	for o in empires[e]["war"].keys():
		var age: int = day - int(empires[e]["war"][o])
		if age >= 2 * YEAR or (mine.is_empty() and age >= PEACE_AFTER):
			make_peace(e, o)
	if empires[e]["war"].is_empty() and day >= 2 * YEAR and (day / MONTH + e) % 12 == 0 and mine.size() >= 3:
		var best := -1
		var best_n := 1 << 30
		for o in _neighbours(e):
			var n := _ships_of(o).filter(func(x): return SHIPS[x["kind"]].has("attack")).size()
			if mine.size() >= n + 2 and n < best_n:
				best = o
				best_n = n
		if best >= 0:
			declare_war(e, best)
	for ship in mine:
		if not ship["path"].is_empty():
			continue
		var goal := []
		if not empires[e]["war"].is_empty():
			goal = _ai_defend_target(e)
			if goal.is_empty():
				goal = _ai_bombard_target(e, ship["at"])
			if not goal.is_empty() and stars[goal[0]]["planets"][goal[1]]["owner"] != e:
				if ship["task"] != "bombard" or ship["star"] != goal[0] or ship["planet"] != goal[1]:
					order(ship, "bombard", goal[0], goal[1])
				continue
		elif cap >= 0:
			goal = [home, cap]
		if not goal.is_empty() and (ship["task"] != "orbit" or ship["star"] != goal[0] or ship["planet"] != goal[1]):
			order(ship, "orbit", goal[0], goal[1])


# Empires whose systems touch e's.
func _neighbours(e: int) -> Array:
	var out := []
	for s in _owned_stars(e):
		for o in stars[s]["lanes"]:
			var them: int = stars[o]["owner"]
			if them >= 0 and them != e and not out.has(them):
				out.append(them)
	return out


# One of e's worlds that an enemy is bombarding now, as [star, planet].
func _ai_defend_target(e: int) -> Array:
	for ship in ships:
		if ship["task"] == "bombard" and at_war(e, ship["empire"]) and stars[ship["star"]]["planets"][ship["planet"]]["owner"] == e:
			return [ship["star"], ship["planet"]]
	return []


func _ai_bombard_target(e: int, near: int) -> Array:
	var best := []
	var best_d := INF
	for o in empires[e]["war"].keys():
		for c in _colonies_of(o):
			if float(stars[c[0]]["planets"][c[1]].get("integrity", 100.0)) <= 0.0:
				continue
			var d: float = stars[c[0]]["pos"].distance_to(stars[near]["pos"])
			if d < best_d:
				best_d = d
				best = c
	return best


func _ai_trade_target(e: int, at: int) -> int:
	if stars[at]["owner"] != e:
		return -1
	var best := -1
	var best_n := -1
	for s in _owned_stars(e):
		if s == at:
			continue
		var n := find_path(at, s).size()
		var taken := ships.any(func(x): return x["empire"] == e and x["task"] == "trade" and x["route"].has(s) and x["route"].has(at))
		if not taken and n > best_n and n <= 4 and (_has_world(e, s) or _has_world(e, at)):
			best_n = n
			best = s
	return best


# --- The bridge and the holo table ----------------------------------------------------------

func _stage_on() -> void:
	if _bridge != null:
		return
	var scene := ctx["world"].get_parent() as Node if ctx.get("world") else null
	if scene:
		var env := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
		if env:
			_swapped["environment"] = [env, env.environment]
			var dark := Environment.new()
			dark.background_mode = Environment.BG_COLOR
			dark.background_color = Color(0.01, 0.012, 0.03)
			dark.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			dark.ambient_light_color = Color(0.35, 0.4, 0.55)
			env.environment = dark
		var ground := scene.get_node_or_null("Floor") as Node3D
		if ground:
			_swapped["floor"] = [ground, ground.visible]
			ground.visible = false
	_bridge = Node3D.new()
	_bridge.name = "soular_bridge"
	add_child(_bridge)
	_place_bridge()
	_make_room()
	_make_sounds()
	_start_drone()
	# The game kept in this world's folder; a game made before coming here moves in.
	var path := _game_path()
	if not path.is_empty() and FileAccess.file_exists(path):
		_load_game()
	elif _have_game:
		_save_path = path
		_save_game()
	_rebuild_map()
	if _have_game:
		_build_top()
		_run({"cmd": "ui_show", "id_panel": TOP, "visible": true})


func _stage_off() -> void:
	if _swapped.has("environment") and is_instance_valid(_swapped["environment"][0]):
		_swapped["environment"][0].environment = _swapped["environment"][1]
	if _swapped.has("floor") and is_instance_valid(_swapped["floor"][0]):
		_swapped["floor"][0].visible = _swapped["floor"][1]
	_swapped.clear()
	if _drone >= 0 and _audio and is_instance_valid(_audio):
		_audio.call("stop", _drone, 0.3)
	_drone = -1
	if _bridge != null and is_instance_valid(_bridge):
		_bridge.get_parent().remove_child(_bridge)
		_bridge.queue_free()
	_bridge = null
	_holo = null
	_forget_map_nodes()
	_hover_ring = null
	_pick_ring = null
	_hover_label = null
	set_process(false)


# Lets go of the map's pieces (freed with the table or the hologram).
func _forget_map_nodes() -> void:
	_galaxy_node = null
	_system_node = null
	_star_mm = null
	_hex_mm = null
	_ship_mm = null
	_lanes_mesh = null
	_route_mesh = null
	_alert_mm = null
	_beams = null
	_planet_nodes.clear()
	_sys_ships.clear()
	_hover = {}


# The table goes in front of you, its foot on the floor.
func _place_bridge() -> void:
	var cam := ctx.get("camera") as Node3D
	var head := Vector3.ZERO
	var floor_y := 0.0
	var fwd := Vector3.FORWARD
	if cam != null and is_instance_valid(cam) and cam.is_inside_tree():
		head = cam.global_position
		var origin := cam.get_parent() as Node3D
		if origin:
			floor_y = origin.global_position.y
		fwd = -cam.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var at := Vector3(head.x, floor_y, head.z) + fwd * TABLE_AHEAD
	# The bridge's +Z points back at you, so (0, h, TABLE_AHEAD) is where you stand.
	_bridge.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), at)


func _mat(color: Color, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emit
	return m


func _make_room() -> void:
	# The floor: a dark disc with faint rings.
	var floor_disc := MeshInstance3D.new()
	var fd := CylinderMesh.new()
	fd.top_radius = 7.0
	fd.bottom_radius = 7.0
	fd.height = 0.02
	fd.radial_segments = 48
	floor_disc.mesh = fd
	floor_disc.position = Vector3(0, -0.01, 0)
	floor_disc.material_override = _mat(Color(0.03, 0.035, 0.06))
	_bridge.add_child(floor_disc)
	for r in [2.2, 4.0, 6.0]:
		var ring := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = r - 0.015
		t.outer_radius = r
		t.rings = 64
		t.ring_segments = 4
		ring.mesh = t
		ring.position = Vector3(0, 0.002, 0)
		ring.scale = Vector3(1, 0.05, 1)
		var rm := StandardMaterial3D.new()
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rm.albedo_color = Color(0.12, 0.22, 0.4)
		ring.material_override = rm
		_bridge.add_child(ring)
	# The table: a dark drum with a glowing rim.
	var table := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = TABLE_R
	tm.bottom_radius = TABLE_R * 0.7
	tm.height = TABLE_H
	tm.radial_segments = 40
	table.mesh = tm
	table.position = Vector3(0, TABLE_H / 2.0, 0)
	table.material_override = _mat(Color(0.08, 0.09, 0.12))
	_bridge.add_child(table)
	var rim := MeshInstance3D.new()
	var rmesh := TorusMesh.new()
	rmesh.inner_radius = TABLE_R - 0.02
	rmesh.outer_radius = TABLE_R + 0.01
	rmesh.rings = 64
	rmesh.ring_segments = 6
	rim.mesh = rmesh
	rim.position = Vector3(0, TABLE_H, 0)
	var rim_mat := StandardMaterial3D.new()
	rim_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rim_mat.albedo_color = Color(0.3, 0.75, 1.0)
	rim.material_override = rim_mat
	_bridge.add_child(rim)
	var glass := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = TABLE_R - 0.02
	gm.bottom_radius = TABLE_R - 0.02
	gm.height = 0.004
	gm.radial_segments = 40
	glass.mesh = gm
	glass.position = Vector3(0, TABLE_H + 0.003, 0)
	var glm := StandardMaterial3D.new()
	glm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glm.albedo_color = Color(0.04, 0.1, 0.18)
	glass.material_override = glm
	_bridge.add_child(glass)
	# Far stars all round the room.
	var sky := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var dot := SphereMesh.new()
	dot.radius = 0.06
	dot.height = 0.12
	dot.radial_segments = 6
	dot.rings = 3
	mm.mesh = dot
	mm.instance_count = 400
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in 400:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 1), rng.randf_range(-1, 1)).normalized()
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(0.4, 1.4)), d * 40.0))
	sky.multimesh = mm
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_color = Color(0.75, 0.8, 1.0)
	sky.material_override = sm
	_bridge.add_child(sky)
	# The map's holder over the table.
	_holo = Node3D.new()
	_holo.name = "holo"
	_holo.position = Vector3(0, TABLE_H + HOLO_Y, 0)
	_bridge.add_child(_holo)
	_holo_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = HOLO_SHADER
	_holo_mat.shader = sh


func _holo_material(glow := 1.0) -> ShaderMaterial:
	var m := _holo_mat.duplicate() as ShaderMaterial
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("radius", CLIP_R)
	m.set_shader_parameter("center", _bridge.global_position)
	return m


func _star_local(s: int) -> Vector3:
	var p: Vector2 = stars[s]["pos"]
	return Vector3(p.x * HOLO_R, 0.0, p.y * HOLO_R)


func _rebuild_map() -> void:
	if _bridge == null or _holo == null:
		return
	for c in _holo.get_children():
		_holo.remove_child(c)
		c.queue_free()
	_forget_map_nodes()
	_hover_ring = _ring_node(Color(1, 1, 1, 0.9), 0.022)
	_pick_ring = _ring_node(Color(1.0, 0.85, 0.3, 1.0), 0.028)
	_hover_label = Label3D.new()
	_hover_label.pixel_size = 0.0008
	_hover_label.font_size = 32
	_hover_label.outline_size = 8
	_hover_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hover_label.no_depth_test = true
	_hover_label.visible = false
	_holo.add_child(_hover_label)
	if not _have_game:
		return
	if view == "system" and view_star >= 0:
		_make_system()
	else:
		_make_galaxy()
	_apply_view_transform()
	_place_pick_ring()
	_map_due = false


func _ring_node(color: Color, r: float) -> MeshInstance3D:
	var ring := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = r * 0.82
	t.outer_radius = r
	t.rings = 24
	t.ring_segments = 4
	ring.mesh = t
	ring.scale = Vector3(1, 0.1, 1)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.no_depth_test = true
	ring.material_override = m
	ring.visible = false
	_holo.add_child(ring)
	return ring


func _make_galaxy() -> void:
	_galaxy_node = Node3D.new()
	_galaxy_node.name = "galaxy"
	_holo.add_child(_galaxy_node)
	# Stars
	_star_mm = MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 10
	ball.rings = 5
	mm.mesh = ball
	mm.instance_count = stars.size()
	_star_mm.multimesh = mm
	_star_mm.material_override = _holo_material(1.4)
	_galaxy_node.add_child(_star_mm)
	# Territory: a hex under each claimed star
	_hex_mm = MultiMeshInstance3D.new()
	var hm := MultiMesh.new()
	hm.transform_format = MultiMesh.TRANSFORM_3D
	hm.use_colors = true
	var hex := CylinderMesh.new()
	hex.top_radius = 1.0
	hex.bottom_radius = 1.0
	hex.height = 0.02
	hex.radial_segments = 6
	hex.rings = 1
	hm.mesh = hex
	hm.instance_count = stars.size()
	_hex_mm.multimesh = hm
	_hex_mm.material_override = _holo_material(0.5)
	_galaxy_node.add_child(_hex_mm)
	# Lanes
	_lanes_mesh = MeshInstance3D.new()
	_lanes_mesh.material_override = _holo_material(1.0)
	_galaxy_node.add_child(_lanes_mesh)
	# Ships
	_ship_mm = MultiMeshInstance3D.new()
	var sm := MultiMesh.new()
	sm.transform_format = MultiMesh.TRANSFORM_3D
	sm.use_colors = true
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.006
	cone.height = 0.018
	cone.radial_segments = 6
	cone.rings = 1
	sm.mesh = cone
	sm.instance_count = 0
	_ship_mm.multimesh = sm
	_ship_mm.material_override = _holo_material(1.3)
	_galaxy_node.add_child(_ship_mm)
	# Trade routes (dotted) and the threat rings
	_route_mesh = MeshInstance3D.new()
	_route_mesh.material_override = _holo_material(1.2)
	_galaxy_node.add_child(_route_mesh)
	_alert_mm = MultiMeshInstance3D.new()
	var am := MultiMesh.new()
	am.transform_format = MultiMesh.TRANSFORM_3D
	am.use_colors = true
	var ring := TorusMesh.new()
	ring.inner_radius = 0.8
	ring.outer_radius = 1.0
	ring.rings = 20
	ring.ring_segments = 4
	am.mesh = ring
	am.instance_count = 0
	_alert_mm.multimesh = am
	_alert_mm.material_override = _holo_material(1.6)
	_galaxy_node.add_child(_alert_mm)
	_refresh_galaxy()


# Colours, territory and lanes from what you know now.
func _refresh_galaxy() -> void:
	if _star_mm == null:
		return
	# Every star and owner hex written into two buffers and handed over at
	# once (one call each, not two per star). A row-major 3x4 transform,
	# then the colour, per instance.
	var known: PackedByteArray = empires[0]["known"]
	var n := stars.size()
	var sbuf := PackedFloat32Array()
	sbuf.resize(n * 16)
	var hbuf := PackedFloat32Array()
	hbuf.resize(n * 16)  # zeros: a hex shrunk to nothing
	for s in n:
		var k := int(known[s])
		var star: Dictionary = stars[s]
		var info: Dictionary = STAR_KINDS[star["kind"]]
		var col: Color = info["color"]
		var size: float = STAR_SIZE * float(info["r"])
		if k == 0:
			col = Color(0.12, 0.14, 0.2)
			size *= 0.75
		elif k == 1:
			col = col.darkened(0.35)
		var p: Vector2 = star["pos"]
		var x := p.x * HOLO_R
		var z := p.y * HOLO_R
		var o := s * 16
		sbuf[o] = size
		sbuf[o + 3] = x
		sbuf[o + 5] = size
		sbuf[o + 10] = size
		sbuf[o + 11] = z
		sbuf[o + 12] = col.r
		sbuf[o + 13] = col.g
		sbuf[o + 14] = col.b
		sbuf[o + 15] = col.a
		var owner: int = star["owner"]
		if owner >= 0 and k > 0:
			var hc: Color = empires[owner]["color"]
			hc.a = 1.0
			hc *= 0.6
			hbuf[o] = 0.055
			hbuf[o + 3] = x
			hbuf[o + 5] = 1.0
			hbuf[o + 7] = -0.015
			hbuf[o + 10] = 0.055
			hbuf[o + 11] = z
			hbuf[o + 12] = hc.r
			hbuf[o + 13] = hc.g
			hbuf[o + 14] = hc.b
			hbuf[o + 15] = hc.a
	_star_mm.multimesh.buffer = sbuf
	_hex_mm.multimesh.buffer = hbuf
	var pts := PackedVector3Array()
	var cols := PackedColorArray()
	for a in stars.size():
		for b in stars[a]["lanes"]:
			if b < a:
				continue
			var ka := int(known[a])
			var kb := int(known[b])
			if ka == 0 and kb == 0:
				continue
			var c := Color(0.3, 0.7, 1.0) * (0.9 if ka > 0 and kb > 0 else 0.4)
			var oa: int = stars[a]["owner"]
			if oa >= 0 and oa == stars[b]["owner"] and ka > 0 and kb > 0:
				c = empires[oa]["color"]
			pts.append(_star_local(a))
			pts.append(_star_local(b))
			cols.append(c)
			cols.append(c)
	_lanes_mesh.mesh = _lines_mesh(pts, cols)
	_refresh_routes()
	_refresh_alerts()
	_refresh_ships()


# Your freighters' routes as dotted gold lines; rivals' you can see, dimmer.
func _refresh_routes() -> void:
	if _route_mesh == null:
		return
	var pts := PackedVector3Array()
	var cols := PackedColorArray()
	var drawn := {}
	for ship in ships:
		var route: Array = ship.get("route", [])
		if ship["task"] != "trade" or route.size() != 2:
			continue
		var e: int = ship["empire"]
		if e != 0 and (_known(0, route[0]) == 0 or _known(0, route[1]) == 0):
			continue
		var key := "%d:%d:%d" % [e, mini(route[0], route[1]), maxi(route[0], route[1])]
		if drawn.has(key):
			continue
		drawn[key] = true
		var c: Color = Color(1.0, 0.8, 0.3) if e == 0 else empires[e]["color"] * 0.5
		var at: int = route[0]
		for nxt in find_path(route[0], route[1]):
			var a := _star_local(at) + Vector3(0, 0.004, 0)
			var b := _star_local(nxt) + Vector3(0, 0.004, 0)
			var dashes := maxi(2, int(a.distance_to(b) / 0.02))
			for i in dashes:
				pts.append(a.lerp(b, (i + 0.15) / dashes))
				pts.append(a.lerp(b, (i + 0.6) / dashes))
				cols.append(c)
				cols.append(c)
			at = nxt
	_route_mesh.mesh = _lines_mesh(pts, cols)


# Coloured lines (pairs of points), one draw; empty when there are none.
func _lines_mesh(pts: PackedVector3Array, cols: PackedColorArray) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if not pts.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pts
		arrays[Mesh.ARRAY_COLOR] = cols
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	return mesh


# A red ring on each system you can see where there was a fight lately.
func _refresh_alerts() -> void:
	if _alert_mm == null:
		return
	var hot := []
	for s in _alerts.keys():
		if day - int(_alerts[s]) > ALERT_DAYS:
			_alerts.erase(s)
		elif _known(0, s) > 0:
			hot.append(s)
	var mm := _alert_mm.multimesh
	mm.instance_count = hot.size()
	for i in hot.size():
		var fade := 1.0 - float(day - int(_alerts[hot[i]])) / float(ALERT_DAYS + 1)
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(0.04, 0.004, 0.04)), _star_local(hot[i]) + Vector3(0, 0.002, 0)))
		mm.set_instance_color(i, Color(1.0, 0.25, 0.2) * (0.4 + 0.6 * fade))


func _ship_spot(ship: Dictionary) -> Array:
	var a := _star_local(ship["at"])
	if ship["path"].is_empty():
		var phase := float(ship["id"]) * 1.7 + float(day) * 0.05
		return [a + Vector3(cos(phase), 0.0, sin(phase)) * 0.022, Vector3(-sin(phase), 0, cos(phase))]
	var b := _star_local(ship["path"][0])
	var length := a.distance_to(b)
	var lane := (stars[ship["at"]]["pos"] as Vector2).distance_to(stars[ship["path"][0]]["pos"])
	var t := clampf(float(ship["prog"]) / maxf(lane, 0.0001), 0.0, 1.0)
	return [a.lerp(b, t) + Vector3(0, 0.008, 0), (b - a) / maxf(length, 0.0001)]


func _refresh_ships() -> void:
	if _ship_mm == null:
		return
	var seen := ships.filter(func(s): return s["empire"] == 0 or _known(0, s["at"]) > 0)
	var mm := _ship_mm.multimesh
	mm.instance_count = seen.size()
	for i in seen.size():
		var spot := _ship_spot(seen[i])
		var dir: Vector3 = spot[1]
		var basis := Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.RIGHT, -PI / 2.0)
		if SHIPS[seen[i]["kind"]].has("attack"):
			basis = basis.scaled(Vector3.ONE * 1.5)  # warships stand out
		mm.set_instance_transform(i, Transform3D(basis, spot[0]))
		mm.set_instance_color(i, empires[seen[i]["empire"]]["color"])


func _orbit_r(i: int, count: int) -> float:
	if count <= 1:
		return (ORBIT_R[0] + ORBIT_R[1]) * 0.4
	return lerpf(ORBIT_R[0], ORBIT_R[1], float(i) / float(count - 1))


func _make_system() -> void:
	_system_node = Node3D.new()
	_system_node.name = "system"
	_holo.add_child(_system_node)
	var star: Dictionary = stars[view_star]
	var info: Dictionary = STAR_KINDS[star["kind"]]
	var sun := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.06 * float(info["r"])
	sm.height = sm.radius * 2.0
	sm.radial_segments = 20
	sm.rings = 10
	sun.mesh = sm
	var sun_mat := StandardMaterial3D.new()
	sun_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sun_mat.albedo_color = info["color"]
	sun.material_override = sun_mat
	_system_node.add_child(sun)
	var title := Label3D.new()
	title.text = star["name"]
	title.pixel_size = 0.001
	title.font_size = 40
	title.outline_size = 10
	title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	title.position = Vector3(0, 0.12, 0)
	_system_node.add_child(title)
	var known := _known(0, view_star)
	var ps: Array = star["planets"] if known == 2 else []
	if known < 2:
		title.text += "\n(not surveyed)"
	for i in ps.size():
		var pl: Dictionary = ps[i]
		var r := _orbit_r(i, ps.size())
		_system_node.add_child(_orbit_line(r, Color(0.2, 0.6, 0.9) * 0.5))
		var node := Node3D.new()
		_system_node.add_child(node)
		var ball := MeshInstance3D.new()
		var bm := SphereMesh.new()
		bm.radius = 0.016 + 0.007 * pl["size"]
		bm.height = bm.radius * 2.0
		bm.radial_segments = 14
		bm.rings = 7
		ball.mesh = bm
		ball.material_override = _mat(CLIMATE_COLORS[pl["climate"]], 0.35)
		node.add_child(ball)
		var moons := []
		for m in pl["moons"]:
			var moon := MeshInstance3D.new()
			var mmesh := SphereMesh.new()
			mmesh.radius = 0.006
			mmesh.height = 0.012
			mmesh.radial_segments = 8
			mmesh.rings = 4
			moon.mesh = mmesh
			moon.material_override = _mat(Color(0.7, 0.7, 0.72), 0.2)
			node.add_child(moon)
			moons.append(moon)
		var label := Label3D.new()
		label.text = pl["name"].get_slice(" ", pl["name"].get_slice_count(" ") - 1)
		label.pixel_size = 0.0007
		label.font_size = 32
		label.outline_size = 8
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position = Vector3(0, bm.radius + 0.025, 0)
		node.add_child(label)
		if pl["owner"] >= 0:
			var badge := MeshInstance3D.new()
			var hex := CylinderMesh.new()
			hex.top_radius = bm.radius + 0.012
			hex.bottom_radius = bm.radius + 0.012
			hex.height = 0.003
			hex.radial_segments = 6
			hex.rings = 1
			badge.mesh = hex
			var bmat := StandardMaterial3D.new()
			bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			bmat.albedo_color = empires[pl["owner"]]["color"]
			bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			bmat.albedo_color.a = 0.55
			badge.material_override = bmat
			badge.position = Vector3(0, -bm.radius - 0.006, 0)
			node.add_child(badge)
		var shield := MeshInstance3D.new()
		var sh := SphereMesh.new()
		sh.radius = bm.radius + 0.01
		sh.height = sh.radius * 2.0
		sh.radial_segments = 16
		sh.rings = 8
		shield.mesh = sh
		var shm := StandardMaterial3D.new()
		shm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		shm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		shm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		shm.albedo_color = Color(0.3, 0.7, 1.0, 0.0)
		shield.material_override = shm
		shield.visible = false
		node.add_child(shield)
		_planet_nodes.append({"node": node, "moons": moons, "orbit_r": r, "phase": float(pl["phase"]), "speed": 0.02 / maxf(r, 0.05), "radius": bm.radius,
			"shield": shield})
	if star["owner"] >= 0:
		var claim := _orbit_line(0.075, empires[star["owner"]]["color"])
		_system_node.add_child(claim)
	_beams = MeshInstance3D.new()
	_beams.mesh = ImmediateMesh.new()
	_beams.material_override = _holo_material(1.8)
	_system_node.add_child(_beams)
	_refresh_system_ships()
	_place_planets()


func _orbit_line(r: float, color: Color) -> MeshInstance3D:
	var pts := PackedVector3Array()
	var n := 64
	for i in n:
		var a := TAU * i / n
		var b := TAU * (i + 1) / n
		pts.append(Vector3(cos(a), 0, sin(a)) * r)
		pts.append(Vector3(cos(b), 0, sin(b)) * r)
	var cols := PackedColorArray()
	cols.resize(pts.size())
	cols.fill(color)
	var line := MeshInstance3D.new()
	line.mesh = _lines_mesh(pts, cols)
	line.material_override = _holo_material(1.0)
	return line


func _refresh_system_ships() -> void:
	if _system_node == null:
		return
	var here := []
	for ship in ships:
		if ship["at"] == view_star and ship["path"].is_empty():
			here.append(ship["id"])
	var now := []
	for entry in _sys_ships:
		if is_instance_valid(entry["node"]):
			now.append(entry["ship"])
	if here == now:
		_place_planets()  # the same ships: no new nodes
		return
	for entry in _sys_ships:
		if is_instance_valid(entry["node"]):
			entry["node"].queue_free()
	_sys_ships.clear()
	for ship in ships:
		if ship["at"] != view_star or not ship["path"].is_empty():
			continue
		var node := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.008
		cone.height = 0.026
		cone.radial_segments = 6
		cone.rings = 1
		node.mesh = cone
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = empires[ship["empire"]]["color"]
		node.material_override = m
		_system_node.add_child(node)
		_sys_ships.append({"node": node, "ship": ship["id"], "phase": float(ship["id"]) * 2.1})
	# Defence platforms: small blocks circling their world
	if _known(0, view_star) == 2:
		var ps: Array = stars[view_star]["planets"]
		for p in mini(ps.size(), _planet_nodes.size()):
			var n := platforms_of(ps[p])
			for k in n:
				var block := MeshInstance3D.new()
				var bx := BoxMesh.new()
				bx.size = Vector3(0.008, 0.004, 0.008)
				block.mesh = bx
				block.material_override = _mat(empires[ps[p]["owner"]]["color"] if ps[p]["owner"] >= 0 else Color.GRAY, 0.6)
				_system_node.add_child(block)
				_sys_ships.append({"node": block, "platform": p, "k": k, "n": n})
	_place_planets()


# Planets on their orbits, moons round them, ships circling where they work.
func _place_planets() -> void:
	var t := float(day) + _day_t
	for i in _planet_nodes.size():
		var e: Dictionary = _planet_nodes[i]
		var a: float = e["phase"] + t * e["speed"]
		e["node"].position = Vector3(cos(a), 0, sin(a)) * e["orbit_r"]
		var moons: Array = e["moons"]
		for m in moons.size():
			var ma := t * 0.15 + m * TAU / maxf(1, moons.size())
			moons[m].position = Vector3(cos(ma), 0.0, sin(ma)) * (e["radius"] + 0.018)
	var spots := {}
	for entry in _sys_ships:
		if entry.has("platform"):
			var pe: Dictionary = _planet_nodes[entry["platform"]]
			var pa: float = t * 0.3 + TAU * entry["k"] / float(entry["n"])
			entry["node"].position = pe["node"].position + Vector3(cos(pa), 0.004, sin(pa)) * (pe["radius"] + 0.02)
			continue
		var ship := ship_by_id(entry["ship"])
		if ship.is_empty():
			continue
		var center := Vector3.ZERO
		var r := 0.085
		if ship["planet"] >= 0 and ship["planet"] < _planet_nodes.size() and ship["star"] == view_star:
			center = _planet_nodes[ship["planet"]]["node"].position
			r = _planet_nodes[ship["planet"]]["radius"] + 0.03
		var a: float = entry["phase"] + t * 0.12
		var pos := center + Vector3(cos(a), 0.01, sin(a)) * r
		var dir := Vector3(-sin(a), 0, cos(a))
		entry["node"].transform = Transform3D(Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.RIGHT, -PI / 2.0), pos)
		spots[ship["id"]] = pos
	if view_star < 0 or view_star >= stars.size():
		return
	var ps: Array = stars[view_star]["planets"] if _known(0, view_star) == 2 else []
	for p in mini(ps.size(), _planet_nodes.size()):
		var shield: MeshInstance3D = _planet_nodes[p]["shield"]
		var left := float(ps[p].get("shield", 0.0))
		shield.visible = left > 0.0
		if left > 0.0:
			(shield.material_override as StandardMaterial3D).albedo_color.a = 0.12 + 0.25 * left / maxf(1.0, float(ps[p]["shield_max"]))
	_draw_beams(spots, t)


# Today's fire in this system, as flickering lines (red from attackers at
# a world, the shooter's colour between ships).
func _draw_beams(spots: Dictionary, t: float) -> void:
	if _beams == null:
		return
	var im := _beams.mesh as ImmediateMesh
	im.clear_surfaces()
	if fmod(t * 5.0, 1.0) > 0.6:
		return
	var lines := []
	for shot in _shots:
		if shot["star"] != view_star:
			continue
		var a = _shot_spot(shot["from"], spots)
		var b = _shot_spot(shot["to"], spots)
		if a == null or b == null:
			continue
		var c := Color(1.0, 0.3, 0.2)
		if shot["from"].has("ship"):
			var ship := ship_by_id(shot["from"]["ship"])
			if not ship.is_empty() and not shot["to"].has("planet"):
				c = empires[ship["empire"]]["color"]
		elif shot["from"].has("planet"):
			var owner: int = stars[view_star]["planets"][shot["from"]["planet"]]["owner"]
			c = empires[owner]["color"] if owner >= 0 else c
		lines.append([a, b, c])
	if lines.is_empty():
		return
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for l in lines:
		im.surface_set_color(l[2])
		im.surface_add_vertex(l[0])
		im.surface_set_color(l[2])
		im.surface_add_vertex(l[1])
	im.surface_end()


func _shot_spot(what: Dictionary, spots: Dictionary):
	if what.has("ship"):
		return spots.get(what["ship"])
	var p := int(what.get("planet", -1))
	if p >= 0 and p < _planet_nodes.size():
		return _planet_nodes[p]["node"].position
	return null


func _apply_view_transform() -> void:
	var node: Node3D = _galaxy_node if _galaxy_node != null else _system_node
	if node == null:
		return
	node.transform = Transform3D(Basis(Vector3.UP, _turn).scaled(Vector3.ONE * _zoom), Vector3(_pan.x, 0, _pan.y))


func _map_node() -> Node3D:
	return _galaxy_node if _galaxy_node != null else _system_node


func _place_pick_ring() -> void:
	if _pick_ring == null:
		return
	_pick_ring.visible = false
	var node := _map_node()
	if node == null:
		return
	if view == "galaxy" and selected.has("star") and not selected.has("planet"):
		_pick_ring.global_position = node.to_global(_star_local(int(selected["star"])))
		_pick_ring.visible = true
	elif view == "galaxy" and selected.has("ship"):
		var ship := ship_by_id(int(selected["ship"]))
		if not ship.is_empty():
			_pick_ring.global_position = node.to_global(_ship_spot(ship)[0])
			_pick_ring.visible = true
	elif view == "system" and selected.has("planet") and int(selected["planet"]) < _planet_nodes.size():
		_pick_ring.global_position = _planet_nodes[int(selected["planet"])]["node"].global_position
		_pick_ring.visible = true


# --- Pointing and the grips -------------------------------------------------------------

func _ray() -> Array:
	var hand := ctx.get("right") as Node3D
	if hand == null:
		return []
	return [hand.global_position, -hand.global_transform.basis.z]


var _star_at := PackedVector3Array()  # each star's place on the table (it never moves)


# What the right hand points at: the nearest star (galaxy) or planet / star (system).
func pointed() -> Dictionary:
	var ray := _ray()
	var node := _map_node()
	if ray.is_empty() or node == null:
		return {}
	var from: Vector3 = ray[0]
	var dir: Vector3 = ray[1]
	var best := {}
	var best_score := INF
	var center := _bridge.global_position
	if view == "galaxy":
		if _star_at.size() != stars.size():
			_star_at.resize(stars.size())
			for s in stars.size():
				_star_at[s] = _star_local(s)
		var xf := node.global_transform
		for s in stars.size():
			var at := xf * _star_at[s]
			if Vector2(at.x - center.x, at.z - center.z).length() > CLIP_R:
				continue
			var t := (at - from).dot(dir)
			if t <= 0.0:
				continue
			var miss := (from + dir * t).distance_to(at)
			var room := maxf(PICK_MIN, STAR_SIZE * _zoom * 2.0)
			if miss < room and miss / room + t * 0.05 < best_score:
				best_score = miss / room + t * 0.05
				best = {"star": s}
	else:
		var sun := node.global_position
		for p in _planet_nodes.size():
			var at: Vector3 = _planet_nodes[p]["node"].global_position
			var t := (at - from).dot(dir)
			if t <= 0.0:
				continue
			var miss := (from + dir * t).distance_to(at)
			var room := maxf(PICK_MIN, (_planet_nodes[p]["radius"] + 0.012) * _zoom)
			if miss < room and miss / room < best_score:
				best_score = miss / room
				best = {"star": view_star, "planet": p}
		if best.is_empty():
			var t := (sun - from).dot(dir)
			if t > 0.0 and (from + dir * t).distance_to(sun) < 0.06 * _zoom:
				best = {"star": view_star}
	return best


func _tap() -> void:
	var hit := pointed()
	if hit.is_empty():
		return
	if _controls:
		_controls.call("pulse", "right", 0.3, 0.04)
	# One of your ships picked and a star pointed at: send it.
	if view == "galaxy" and selected.has("ship") and not hit.has("planet"):
		var ship := ship_by_id(int(selected["ship"]))
		if not ship.is_empty() and ship["empire"] == 0 and hit["star"] != ship["at"]:
			_order_command({"ship": ship["id"], "act": "move", "star": hit["star"]})
			return
	# In a system, one of your ships picked and a planet pointed at: park it in
	# orbit there, or bombard it if it's an enemy world and the ship is armed.
	if view == "system" and selected.has("ship") and hit.has("planet"):
		var ship := ship_by_id(int(selected["ship"]))
		if not ship.is_empty() and ship["empire"] == 0:
			var act := "bombard" if _can_bombard(ship, hit["star"], hit["planet"]).is_empty() else "orbit"
			_order_command({"ship": ship["id"], "act": act, "star": hit["star"], "planet": hit["planet"]})
			return
	if view == "galaxy" and selected.get("star", -1) == hit["star"] and not selected.has("planet") and _known(0, hit["star"]) > 0:
		set_view("system", hit["star"])
		return
	select(hit)


func _back() -> void:
	if _shown(CARD):
		_hide(CARD)
		if selected.has("planet"):
			select({"star": selected["star"]})
		return
	if view == "system":
		var s := view_star
		set_view("galaxy", -1)
		select({"star": s})
		return
	if not selected.is_empty():
		select({})


func _grip(hand: String, down: bool) -> void:
	var c := ctx.get(hand) as Node3D
	if c == null:
		return
	if down:
		_grips[hand] = c.global_position
	else:
		_grips.erase(hand)
	_grip_begin()


# Remembers the map's pan, zoom and turn as the grips stand now.
func _grip_begin() -> void:
	_grip_start = {"zoom": _zoom, "turn": _turn, "pan": _pan}
	if _grips.size() == 2:
		var l := (ctx["left"] as Node3D).global_position
		var r := (ctx["right"] as Node3D).global_position
		_grip_start["span"] = maxf(0.05, Vector2(l.x - r.x, l.z - r.z).length())
		_grip_start["angle"] = atan2(r.z - l.z, r.x - l.x)
		_grip_start["mid"] = _to_table((l + r) / 2.0)
	elif _grips.size() == 1:
		var hand: String = _grips.keys()[0]
		_grip_start["hand"] = _to_table((ctx[hand] as Node3D).global_position)


func _to_table(p: Vector3) -> Vector2:
	var local := _bridge.to_local(p)
	return Vector2(local.x, local.z)


func _grip_move() -> void:
	if _grips.is_empty() or _grip_start.is_empty():
		return
	var max_zoom: float = ZOOM[1] if view == "galaxy" else 3.0
	if _grips.size() == 2 and _grip_start.has("span"):
		var l := (ctx["left"] as Node3D).global_position
		var r := (ctx["right"] as Node3D).global_position
		var span := maxf(0.05, Vector2(l.x - r.x, l.z - r.z).length())
		var angle := atan2(r.z - l.z, r.x - l.x)
		var z := clampf(_grip_start["zoom"] * span / _grip_start["span"], ZOOM[0], max_zoom)
		var turn_by: float = -(angle - _grip_start["angle"])
		var mid := _to_table((l + r) / 2.0)
		var pivot: Vector2 = _grip_start["mid"]
		# Zoom and turn round the point between the hands, which follows them.
		var rel: Vector2 = (_grip_start["pan"] - pivot).rotated(-turn_by) * (z / _grip_start["zoom"])
		_zoom = z
		_turn = _grip_start["turn"] + turn_by
		_pan = mid + rel
	elif _grips.size() == 1 and _grip_start.has("hand"):
		var hand: String = _grips.keys()[0]
		var now := _to_table((ctx[hand] as Node3D).global_position)
		_pan = _grip_start["pan"] + (now - _grip_start["hand"])
	var limit := HOLO_R * _zoom
	if _pan.length() > limit:
		_pan = _pan.normalized() * limit
	_apply_view_transform()
	_place_pick_ring()


func _show_hover(on: bool) -> void:
	if _hover_ring != null and is_instance_valid(_hover_ring):
		_hover_ring.visible = on
	if _hover_label != null and is_instance_valid(_hover_label):
		_hover_label.visible = on


func _update_hover() -> void:
	var hit := pointed() if not _pointing_at_window() else {}
	if hit == _hover:
		return
	_hover = hit
	if hit.is_empty():
		_show_hover(false)
		return
	var node := _map_node()
	var at: Vector3
	var label: String
	if hit.has("planet"):
		at = _planet_nodes[hit["planet"]]["node"].global_position
		label = stars[hit["star"]]["planets"][hit["planet"]]["name"]
	elif view == "galaxy":
		at = node.to_global(_star_local(hit["star"]))
		label = stars[hit["star"]]["name"] if _known(0, hit["star"]) > 0 else "Uncharted"
	else:
		at = node.global_position
		label = stars[hit["star"]]["name"]
	_hover_ring.global_position = at
	_hover_label.global_position = at + Vector3(0, 0.035, 0)
	_hover_label.text = label
	_show_hover(true)
	if _controls:
		_controls.call("pulse", "right", 0.1, 0.02)


# --- Each frame (only while a game is played) ---------------------------------------------

func _process(delta: float) -> void:
	if _bridge == null:
		set_process(false)
		return
	if running and _have_game:
		if speed > 0:
			_day_t += delta * speed
			var whole := int(_day_t)
			if whole > 0:
				_day_t -= whole
				advance_days(whole)
				_ships_due = true  # idle ships circle their star day by day
		if _map_due:
			_map_due = false
			_ships_due = false
			if view == "galaxy":
				_refresh_galaxy()
			else:
				_refresh_system_ships()
		elif _ships_due:
			_ships_due = false
			if view == "galaxy":
				_refresh_ships()
			else:
				_refresh_system_ships()
		if view == "system":
			_place_planets()
		if not _held:
			_grip_move()
			_update_hover()
		_place_pick_ring()
	_ui_t += delta
	if _ui_t >= 0.5:
		_ui_t = 0.0
		if running and speed > 0:
			_update_top_line()
		for p in _ui_due.keys():
			match p:
				TOP: _build_top()
				OUT: if _shown(OUT): _build_outliner()
				SEL: if _shown(SEL): _build_selection()
				CARD: if _shown(CARD): _build_card()
				RESEARCH: if _shown(RESEARCH): _build_research()
		_ui_due.clear()
	if not running and _ui_due.is_empty():
		set_process(false)


# --- Saving -----------------------------------------------------------------------------

func _save_command(_request: Dictionary) -> Dictionary:
	if not _have_game:
		return {"ok": false, "error": "there's no game to save"}
	var problem := _save_game(true)
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	_news("Game saved.")
	return {"ok": true, "file": _save_path}


func _game_path() -> String:
	return _lib.world_file(SAVE_FILE) if _lib else ""


var _save_task := -1


# The yearly save writes on a worker thread (the galaxy turned into text is
# the slow part); every other save waits for it and writes straight away.
func _save_game(_always := false, in_background := false) -> String:
	_wait_for_save()
	if not _have_game:
		return ""
	if _save_path.is_empty():
		_save_path = _game_path()
	if _save_path.is_empty():
		return "no place to save"
	var es := []
	for e in empires:
		var wars := []
		for o in e["war"]:
			wars.append([o, e["war"][o]])
		es.append({"name": e["name"], "color": e["color"].to_html(false), "climate": e["climate"], "home": e["home"], "res": e["res"].duplicate(), "ai": e["ai"],
			"known": Marshalls.raw_to_base64(e["known"]), "war": wars, "trade": e.get("trade", 0.0), "trade_last": e.get("trade_last", 0.0),
			"tech": e["tech"].duplicate(), "researching": e["researching"].duplicate(), "progress": e["progress"].duplicate()})
	var st := []
	for s in stars.size():
		var ps := []
		for pl in stars[s]["planets"]:
			if _untouched(pl):
				ps.append([pl["climate"], pl["size"], pl["moons"]])  # most planets: just what it is
				continue
			ps.append({"climate": pl["climate"], "size": pl["size"], "moons": pl["moons"], "owner": pl["owner"], "slots": pl["slots"].duplicate(),
				"building": pl.get("building", {}).duplicate(true), "yard": pl.get("yard", {}).duplicate(true), "capital": pl.get("capital", false),
				"platforms": pl.get("platforms", 0.0), "shield": pl.get("shield", 0.0), "shield_max": pl.get("shield_max", 0.0),
				"integrity": pl.get("integrity", 100.0), "works": pl.get("works", {}).duplicate(true), "hit": pl.get("hit", -1),
				"pop": pl.get("pop", 0.0), "buildings": pl.get("buildings", []).duplicate(), "raising": pl.get("raising", {}).duplicate()})
		st.append({"owner": stars[s]["owner"], "anomaly": stars[s]["anomaly"], "planets": ps})
	# Everything above is new or copied, so only the ships, log and alerts
	# need copying for the background writer (not a deep copy of it all).
	var data := {"version": SAVE_VERSION, "seed": game_seed, "size": size_name, "shape": shape, "day": day, "speed": speed,
		"next_ship": _next_ship, "empires": es, "stars": st, "ships": ships.duplicate(true), "log": log_lines.duplicate(), "view": view,
		"view_star": view_star, "alerts": _alerts.duplicate(true), "winner": winner}
	DirAccess.make_dir_recursive_absolute(_save_path.get_base_dir())
	if in_background:
		_save_task = WorkerThreadPool.add_task(_write_in_background.bind(_save_path, data), false, "SOUL-ar save")
		return ""
	return _lib.write_json(_save_path, data)


func _wait_for_save() -> void:
	if _save_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_save_task)
		_save_task = -1


func _write_in_background(path: String, data: Dictionary) -> void:
	var out := FileAccess.open(path, FileAccess.WRITE)
	if out == null:
		_save_failed.call_deferred("couldn't write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return
	out.store_string(JSON.stringify(data))
	out.close()


func _save_failed(problem: String) -> void:
	push_warning("SOUL-ar: " + problem)


func _load_game() -> bool:
	_wait_for_save()
	_save_path = _game_path()
	_have_game = false
	if _save_path.is_empty() or _lib == null:
		return false
	var got = _lib.read_json(_save_path)
	if typeof(got) != TYPE_DICTIONARY or not int(got.get("version", 0)) in [1, 2, 3, SAVE_VERSION] or not got.get("size") in SIZES or not got.get("shape") in SHAPES:
		return false
	game_seed = int(got["seed"])
	size_name = got["size"]
	shape = got["shape"]
	stars = make_galaxy(game_seed, size_name, shape)
	_owners_changed()
	_star_at = PackedVector3Array()
	var st: Array = got.get("stars", [])
	if st.size() != stars.size():
		return false
	for s in stars.size():
		stars[s]["owner"] = int(st[s]["owner"])
		stars[s]["anomaly"] = bool(st[s]["anomaly"])
		var ps := []
		var saved: Array = st[s]["planets"]
		for i in saved.size():
			var phase: float = stars[s]["planets"][i]["phase"] if i < stars[s]["planets"].size() else 0.0
			var planet_name := "%s %s" % [stars[s]["name"], ROMAN[i]]
			if saved[i] is Array:  # untouched (version 3): climate, size, moons
				var a: Array = saved[i]
				ps.append(_planet(planet_name, a[0], int(a[1]), int(a[2]), phase))
				continue
			var d: Dictionary = saved[i]
			var pl := _planet(planet_name, d["climate"], int(d["size"]), int(d["moons"]), phase)
			pl["owner"] = int(d["owner"])
			pl["slots"] = d["slots"]
			pl["building"] = _ints(d.get("building", {}), ["slot"])
			pl["yard"] = d.get("yard", {})
			if d.get("capital", false):
				pl["capital"] = true
			for k in ["platforms", "shield", "shield_max", "integrity"]:
				pl[k] = float(d.get(k, pl[k]))
			pl["works"] = d.get("works", {})
			pl["hit"] = int(d.get("hit", -1))
			if d.has("pop"):
				pl["pop"] = float(d["pop"])
			elif pl["owner"] >= 0:
				pl["pop"] = CAPITAL_POP if pl.get("capital", false) else 3.0  # a save from before people: a start
			var bs := []
			for b in d.get("buildings", []):
				if BUILDINGS.has(b) and not b in bs:
					bs.append(b)
			pl["buildings"] = bs
			var rz = d.get("raising", {})
			pl["raising"] = rz if typeof(rz) == TYPE_DICTIONARY and BUILDINGS.has(rz.get("kind", "")) else {}
			ps.append(pl)
		stars[s]["planets"] = ps
	empires.clear()
	for e in got.get("empires", []):
		var known := Marshalls.base64_to_raw(e["known"])
		if known.size() != stars.size():
			return false
		var res := {}
		for r in RES:
			res[r] = float(e["res"].get(r, 0.0))
		var wars := {}
		for w in e.get("war", []):
			wars[int(w[0])] = int(w[1])
		empires.append({"name": e["name"], "color": Color(e["color"]), "climate": e["climate"], "home": int(e["home"]), "res": res, "ai": bool(e["ai"]), "known": known,
			"war": wars, "trade": float(e.get("trade", 0.0)), "trade_last": float(e.get("trade_last", 0.0)),
			"tech": _known_techs(e.get("tech", {})), "researching": _researching_of(e.get("researching", {})), "progress": _progress_of(e.get("progress", {}))})
	if empires.is_empty():
		return false
	ships.clear()
	for s in got.get("ships", []):
		var ship: Dictionary = _ints(s, ["id", "empire", "at", "star", "planet"])
		var path := []
		for p in s.get("path", []):
			path.append(int(p))
		ship["path"] = path
		ship["prog"] = float(s.get("prog", 0.0))
		ship["left"] = float(s.get("left", 0.0))
		if not SHIPS.has(ship.get("kind", "")):
			continue
		ship["hp"] = float(s.get("hp", SHIPS[ship["kind"]]["hp"]))
		var route := []
		for r in s.get("route", []):
			route.append(int(r))
		ship["route"] = route
		ships.append(ship)
	day = int(got.get("day", 0))
	speed = int(got.get("speed", 1)) if int(got.get("speed", 1)) in SPEEDS else 1
	_next_ship = int(got.get("next_ship", ships.size() + 1))
	log_lines = got.get("log", [])
	view = got.get("view", "galaxy") if got.get("view") in ["galaxy", "system"] else "galaxy"
	view_star = int(got.get("view_star", -1))
	if view == "system" and (view_star < 0 or view_star >= stars.size()):
		view = "galaxy"
		view_star = -1
	_alerts.clear()
	var al = got.get("alerts", {})
	if typeof(al) == TYPE_DICTIONARY:
		for k in al:
			_alerts[int(k)] = int(al[k])
	_shots.clear()
	_bonuses.clear()
	winner = int(got.get("winner", -1))
	selected = {}
	_day_t = 0.0
	_owners_changed()
	_have_game = true
	return true


func _known_techs(d) -> Dictionary:
	var out := {}
	if typeof(d) == TYPE_DICTIONARY:
		for t in d:
			if TECHS.has(t):
				out[t] = int(d[t])
	return out


func _researching_of(d) -> Dictionary:
	var out := {}
	if typeof(d) == TYPE_DICTIONARY:
		for f in d:
			if f in FIELDS and (d[f] == "" or (TECHS.has(d[f]) and TECHS[d[f]]["field"] == f)):
				out[f] = d[f]
	return out


func _progress_of(d) -> Dictionary:
	var out := {}
	if typeof(d) == TYPE_DICTIONARY:
		for t in d:
			if TECHS.has(t):
				out[t] = float(d[t])
	return out


func _ints(d: Dictionary, keys: Array) -> Dictionary:
	var out := d.duplicate()
	for k in keys:
		if out.has(k):
			out[k] = int(out[k])
	return out


# --- Sounds (made in code) ------------------------------------------------------------------

func _make_sounds() -> void:
	if not _sounds.is_empty():
		return
	_sounds["tick"] = _tone([1800.0], 0.04, 60.0, 0.25)
	_sounds["order"] = _tone([660.0, 990.0], 0.14, 18.0, 0.35)
	_sounds["arrive"] = _tone([523.0, 784.0], 0.22, 10.0, 0.3)
	_sounds["chime"] = _tone([784.0, 1175.0, 1568.0], 0.6, 5.0, 0.3)
	_sounds["deny"] = _tone([220.0, 185.0], 0.18, 14.0, 0.35)
	_sounds["zap"] = _tone([1400.0, 1000.0, 700.0], 0.12, 20.0, 0.25)
	_sounds["boom"] = _rumble(0.7, 5.0, 0.5)
	_sounds["drone"] = _drone_wave()


# A few sine tones one after another (an arpeggio), fading out. 22 kHz mono.
func _tone(notes: Array, seconds: float, decay: float, volume: float) -> AudioStreamWAV:
	var rate := 22050
	var count := int(rate * seconds)
	var data := PackedByteArray()
	data.resize(count * 2)
	var step := float(count) / notes.size()
	for i in count:
		var t := float(i) / rate
		var n: int = mini(int(i / step), notes.size() - 1)
		var local := (i - n * step) / rate
		var v := sin(TAU * float(notes[n]) * t) * exp(-decay * local) * minf(1.0, local / 0.004)
		v *= minf(1.0, (seconds - t) / 0.01)
		data.encode_s16(i * 2, clampi(int(v * volume * 32000.0), -32768, 32767))
	return _wav(data, rate)


# A low noise burst (a ship breaking up): filtered noise, fading out.
func _rumble(seconds: float, decay: float, volume: float) -> AudioStreamWAV:
	var rate := 22050
	var count := int(rate * seconds)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var low := 0.0
	for i in count:
		var t := float(i) / rate
		low += (rng.randf_range(-1.0, 1.0) - low) * 0.08
		var v := (low * 2.5 + sin(TAU * 48.0 * t) * 0.4) * exp(-decay * t) * minf(1.0, t / 0.005)
		data.encode_s16(i * 2, clampi(int(v * volume * 32000.0), -32768, 32767))
	return _wav(data, rate)


# Four seconds of low hum that loops without a seam (whole cycles of each tone).
func _drone_wave() -> AudioStreamWAV:
	var rate := 11025
	var seconds := 4
	var count := rate * seconds
	var data := PackedByteArray()
	data.resize(count * 2)
	var tones := [[55.0, 0.5], [82.5, 0.25], [110.25, 0.15], [0.25, 0.0]]
	for i in count:
		var t := float(i) / rate
		var swell := 0.75 + 0.25 * sin(TAU * 0.25 * t)
		var v := 0.0
		for tone in tones:
			v += sin(TAU * tone[0] * t) * tone[1]
		data.encode_s16(i * 2, clampi(int(v * swell * 9000.0), -32768, 32767))
	var wav := _wav(data, rate)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav


# 16-bit mono samples as a sound.
func _wav(data: PackedByteArray, rate: int) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav


func _start_drone() -> void:
	if _drone >= 0 or not settings["sounds"] or _audio == null or not is_instance_valid(_audio) or not _sounds.has("drone"):
		return
	_drone = int(_audio.call("play", _sounds["drone"], {"bus": "ambient", "volume": 0.35, "loop": true}))


func _sound(kind: String, volume: float) -> void:
	if not settings["sounds"] or not _sounds.has(kind):
		return
	last_sound = kind
	if _audio and is_instance_valid(_audio):
		_audio.call("play", _sounds[kind], {"bus": "ui", "volume": volume})
