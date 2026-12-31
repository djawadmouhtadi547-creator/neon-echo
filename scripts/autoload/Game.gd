extends Node
# ----------------------------------------------------------------------------
# Game — persistent state, settings, save file, input bindings, world palette.
# ----------------------------------------------------------------------------
signal lang_changed
signal save_changed

const TILE := 16.0
const SAVE_PATH := "user://neon_echo_save.json"

const ACTIONS := ["move_left", "move_right", "jump", "dash", "attack", "grapple", "pause", "restart"]
const REMAPPABLE := ["jump", "dash", "attack", "grapple", "pause", "restart"]
const DEFAULT_KEYS := {
	"move_left": [KEY_LEFT, KEY_A],
	"move_right": [KEY_RIGHT, KEY_D],
	"jump": [KEY_SPACE, KEY_UP, KEY_W, KEY_Z],
	"dash": [KEY_SHIFT, KEY_K, KEY_X],
	"attack": [KEY_J, KEY_C],
	"grapple": [KEY_L, KEY_E],
	"pause": [KEY_ESCAPE, KEY_P],
	"restart": [KEY_R]
}
const DEFAULT_JOY := {
	"jump": [0], "dash": [2], "attack": [3], "grapple": [1], "pause": [6], "restart": [4]
}
const ACTION_LABELS := {
	"jump": ["قفز", "Jump"], "dash": ["انطلاق", "Dash"], "attack": ["نبضة", "Pulse"],
	"grapple": ["خطاف", "Grapple"], "pause": ["إيقاف", "Pause"], "restart": ["إعادة", "Restart"],
	"move_left": ["حركة يسار", "Move left"], "move_right": ["حركة يمين", "Move right"]
}
# World palettes: accent (edges), glow, pipe/background color, faint electric color
const WORLDS := [
	{"id": 1, "ar": "مدينة الشرر", "en": "Spark City", "accent": "ffe600", "glow": "ff3b30", "pipe": "8a2be2", "faint": "6d5bff", "bg": "05040c"},
	{"id": 2, "ar": "مصنع المرايا", "en": "Mirror Factory", "accent": "ff5ec4", "glow": "ff2d95", "pipe": "ff2d95", "faint": "b23cff", "bg": "0a0410"},
	{"id": 3, "ar": "أبراج الأسلاك", "en": "Wire Towers", "accent": "4df3ff", "glow": "2d8cff", "pipe": "2d8cff", "faint": "20d9c0", "bg": "030a12"},
	{"id": 4, "ar": "أعماق الفراغ", "en": "Void Depths", "accent": "9d6bff", "glow": "6c2bff", "pipe": "5b2bd9", "faint": "3b1f8a", "bg": "03020a"},
	{"id": 5, "ar": "عقل الآلة", "en": "Machine Mind", "accent": "ff5a1f", "glow": "ff2d2d", "pipe": "ff3b6b", "faint": "ffb000", "bg": "0c0404"}
]
const WORLD_ABILITIES := {
	1: [], 2: ["dash"], 3: ["dash", "wall_jump"], 4: ["dash", "wall_jump", "double_jump"], 5: ["dash", "wall_jump", "double_jump", "grapple"]
}

var lang := "ar"
var music_vol := 0.7
var sfx_vol := 0.8
var shake_on := true
var bindings := {}
var levels := {}        # "12" -> {"done": bool, "gem": bool, "time": float, "deaths": int}
var endings := {"normal": false, "secret": false}
var total_deaths := 0
var current_level := 1
var index_levels := {}  # "12" -> {"ar","en","world","boss":bool,"mech":[]}
var story := {}
var seen_story := {}
var _font_cache := {}
var _font_data := {}
var settings_return := "menu"

func _ready() -> void:
	pause_mode = Node.PAUSE_MODE_PROCESS
	randomize()
	_load_index()
	_load_story()
	load_save()
	apply_bindings()
	if story.has("intro") == false:
		story = {"intro": [], "loading_quotes": []}

# ------------------------------------------------------------------ data files
func _load_index() -> void:
	var f := File.new()
	if f.open("res://levels/index.json", File.READ) == OK:
		var parsed = parse_json(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			index_levels = parsed.get("levels", {})
			# ensure every level 1..50 has a row
	for i in range(1, 51):
		if not index_levels.has(str(i)):
			index_levels[str(i)] = {"ar": "مرحلة %d" % i, "en": "Level %d" % i, "world": int((i - 1) / 10) + 1, "boss": false, "mech": []}

func _load_story() -> void:
	var f := File.new()
	if f.open("res://data/story.json", File.READ) == OK:
		var parsed = parse_json(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			story = parsed

func world_of(level_id: int) -> int:
	return int((level_id - 1) / 10) + 1

func world_info(w: int) -> Dictionary:
	return WORLDS[clamp(w - 1, 0, 4)]

func world_color(w: int, key: String = "accent") -> Color:
	return Color("#" + WORLDS[clamp(w - 1, 0, 4)][key])

func level_name(level_id: int) -> String:
	var row: Dictionary = index_levels.get(str(level_id), {})
	return row.get("ar", "") if lang == "ar" else row.get("en", "")

func level_name_display(level_id: int) -> String:
	if lang == "ar":
		return Ar.line(level_name(level_id))
	return level_name(level_id)

# ------------------------------------------------------------------ save file
func _default_save() -> Dictionary:
	return {
		"version": 1, "lang": "ar", "music": 0.7, "sfx": 0.8, "shake": true,
		"bindings": {}, "levels": {}, "endings": {"normal": false, "secret": false},
		"total_deaths": 0, "story_seen": {}
	}

func load_save() -> void:
	var d := _default_save()
	var f := File.new()
	if f.file_exists(SAVE_PATH) and f.open(SAVE_PATH, File.READ) == OK:
		var parsed = parse_json(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			for k in d.keys():
				if parsed.has(k):
					d[k] = parsed[k]
	lang = d.get("lang", "ar")
	music_vol = float(d.get("music", 0.7))
	sfx_vol = float(d.get("sfx", 0.8))
	shake_on = bool(d.get("shake", true))
	bindings = d.get("bindings", {})
	if typeof(bindings) != TYPE_DICTIONARY:
		bindings = {}
	levels = d.get("levels", {})
	if typeof(levels) != TYPE_DICTIONARY:
		levels = {}
	endings = d.get("endings", {"normal": false, "secret": false})
	total_deaths = int(d.get("total_deaths", 0))
	seen_story = d.get("story_seen", {})
	if typeof(seen_story) != TYPE_DICTIONARY:
		seen_story = {}
	Ar.set_lang(lang)

func save_game() -> void:
	var d := {
		"version": 1, "lang": lang, "music": music_vol, "sfx": sfx_vol, "shake": shake_on,
		"bindings": bindings, "levels": levels, "endings": endings, "total_deaths": total_deaths,
		"story_seen": seen_story
	}
	var f := File.new()
	if f.open(SAVE_PATH, File.WRITE) == OK:
		f.store_string(to_json(d))
		f.close()
	emit_signal("save_changed")

func set_lang(l: String) -> void:
	if l == lang:
		return
	lang = l
	Ar.set_lang(l)
	save_game()
	emit_signal("lang_changed")

func level_done(id: int) -> bool:
	return bool(levels.get(str(id), {}).get("done", false))

func level_gem(id: int) -> bool:
	return bool(levels.get(str(id), {}).get("gem", false))

func level_unlocked(id: int) -> bool:
	if id <= 1:
		return true
	return level_done(id - 1)

func highest_unlocked() -> int:
	var n := 1
	for i in range(1, 51):
		if level_done(i):
			n = max(n, min(50, i + 1))
	return n

func record_result(id: int, time_s: float, deaths: int, gem: bool, completed: bool = true) -> void:
	var key := str(id)
	var row: Dictionary = levels.get(key, {"done": false, "gem": false, "time": 0.0, "deaths": 0})
	if completed:
		row["done"] = true
		if float(row.get("time", 0.0)) <= 0.0 or time_s < float(row.get("time", 0.0)):
			row["time"] = time_s
	if gem:
		row["gem"] = true
	row["deaths"] = int(row.get("deaths", 0)) + deaths
	levels[key] = row
	if completed:
		# bosses complete a world -> unlock next world's first level already handled by chain
		pass
	save_game()

func gems_count() -> int:
	var c := 0
	for i in range(1, 51):
		if level_gem(i):
			c += 1
	return c

func completed_count() -> int:
	var c := 0
	for i in range(1, 51):
		if level_done(i):
			c += 1
	return c

func all_gems() -> bool:
	return gems_count() >= 50

func fmt_time(t: float) -> String:
	var m := int(t) / 60
	var s := int(t) % 60
	var cs := int((t - floor(t)) * 100.0)
	return "%02d:%02d.%02d" % [m, s, cs]

# ------------------------------------------------------------------ input bindings
func apply_bindings() -> void:
	for a in ACTIONS:
		if not InputMap.has_action(a):
			InputMap.add_action(a, 0.35)
		InputMap.action_erase_events(a)
		if a == "move_left":
			_add_key(a, KEY_LEFT); _add_key(a, KEY_A)
			_add_axis(a, 0, -1.0)
			continue
		if a == "move_right":
			_add_key(a, KEY_RIGHT); _add_key(a, KEY_D)
			_add_axis(a, 0, 1.0)
			continue
		var row: Dictionary = bindings.get(a, {})
		var keys: Array = row.get("keys", DEFAULT_KEYS.get(a, []))
		for k in keys:
			_add_key(a, int(k))
		var joys: Array = row.get("joy", DEFAULT_JOY.get(a, []))
		for j in joys:
			_add_joy(a, int(j))
		if a == "jump":
			_add_axis(a, 0, -1.0)

func _add_key(action: String, code: int) -> void:
	var ev := InputEventKey.new()
	ev.scancode = code
	InputMap.action_add_event(action, ev)

func _add_joy(action: String, button: int) -> void:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.pressure = 1.0
	InputMap.action_add_event(action, ev)

func _add_axis(action: String, axis: int, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)

func rebind_key(action: String, code: int) -> void:
	var row: Dictionary = bindings.get(action, {}).duplicate(true)
	var keys: Array = row.get("keys", DEFAULT_KEYS.get(action, []).duplicate())
	# replace primary key, drop duplicates on other actions
	for other in ACTIONS:
		if other == action or other == "move_left" or other == "move_right":
			continue
		var orow: Dictionary = bindings.get(other, {}).duplicate(true)
		if orow.has("keys"):
			orow["keys"] = _remove_val(orow["keys"], code)
			bindings[other] = orow
	keys = [code]
	row["keys"] = keys
	bindings[action] = row
	apply_bindings()
	save_game()

func _remove_val(arr: Array, v) -> Array:
	var out: Array = []
	for x in arr:
		if int(x) != int(v):
			out.append(x)
	return out

func rebind_joy(action: String, button: int) -> void:
	var row: Dictionary = bindings.get(action, {}).duplicate(true)
	row["joy"] = [button]
	bindings[action] = row
	apply_bindings()
	save_game()

func binding_label(action: String) -> String:
	if action == "move_left":
		return "← / A"
	if action == "move_right":
		return "→ / D"
	var row: Dictionary = bindings.get(action, {})
	var keys: Array = row.get("keys", DEFAULT_KEYS.get(action, []))
	var str_keys: Array = []
	for k in keys:
		str_keys.append(OS.get_scancode_string(int(k)))
	return PoolStringArray(str_keys).join(" / ") if str_keys.size() > 0 else "-"

func joy_label(action: String) -> String:
	var row: Dictionary = bindings.get(action, {})
	var joys: Array = row.get("joy", DEFAULT_JOY.get(action, []))
	if joys.size() == 0:
		return "-"
	return "Joy %d" % int(joys[0])

# ------------------------------------------------------------------ fonts
func font(size: int, bold: bool = false) -> DynamicFont:
	var key := "%d_%s" % [size, "b" if bold else "r"]
	if _font_cache.has(key):
		return _font_cache[key]
	var path := "res://fonts/DejaVuSans-Bold.ttf" if bold else "res://fonts/DejaVuSans.ttf"
	if not _font_data.has(path):
		var fd := DynamicFontData.new()
		fd.font_path = path
		_font_data[path] = fd
	var f := DynamicFont.new()
	f.font_data = _font_data[path]
	f.size = size
	f.use_filter = true
	f.extra_spacing_bottom = 0
	_font_cache[key] = f
	return f

# convenience: localized string with language fallback
func t(ar: String, en: String) -> String:
	return Ar.s(ar, en)
