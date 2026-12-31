extends Node
# ----------------------------------------------------------------------------
# Pred — the prediction / imitation brain.
# Learns the player's habits (where they jump, where they dash, where they
# hesitate, where they die), stores them between sessions, picks which
# "predicted" traps are armed when a level loads, drives the imitator and
# the bosses' mimicry, and softens difficulty after repeated deaths.
# ----------------------------------------------------------------------------
const PATH := "user://neon_echo_pred.json"

var data := {"g": {}, "lv": {}}
var dirty := false

func _ready() -> void:
	pause_mode = Node.PAUSE_MODE_PROCESS
	load_data()

func _empty_global() -> Dictionary:
	return {"jumps": 0, "edge_sum": 0.0, "edge_n": 0, "dashes": 0, "hesits": 0, "deaths": 0, "runs": 0, "time": 0.0}

func _empty_level() -> Dictionary:
	return {"jump_cols": {}, "dash_cols": {}, "hesit_cols": {}, "deaths": {}, "jumps": 0, "dashes": 0,
		"hesits": 0, "deaths_n": 0, "runs": 0, "time": 0.0, "edge_sum": 0.0, "edge_n": 0}

func load_data() -> void:
	data = {"g": _empty_global(), "lv": {}}
	var f := File.new()
	if f.file_exists(PATH) and f.open(PATH, File.READ) == OK:
		var parsed = parse_json(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			var pg = parsed.get("g", {})
			if typeof(pg) == TYPE_DICTIONARY:
				for k in data["g"].keys():
					if pg.has(k):
						data["g"][k] = pg[k]
			var pl = parsed.get("lv", {})
			if typeof(pl) == TYPE_DICTIONARY:
				for lid in pl.keys():
					var row: Dictionary = _empty_level()
					var src = pl[lid]
					if typeof(src) == TYPE_DICTIONARY:
						for k in row.keys():
							if src.has(k):
								row[k] = src[k]
					data["lv"][lid] = row

func save_data() -> void:
	var f := File.new()
	if f.open(PATH, File.WRITE) == OK:
		f.store_string(to_json(data))
		f.close()
		dirty = false

func reset_all() -> void:
	data = {"g": _empty_global(), "lv": {}}
	save_data()

func lv(id) -> Dictionary:
	var key := str(id)
	if not data["lv"].has(key):
		data["lv"][key] = _empty_level()
	return data["lv"][key]

func _bump(d: Dictionary, key) -> void:
	var k := str(key)
	d[k] = int(d.get(k, 0)) + 1

# ---------------------------------------------------------------- recording
func start_run(id) -> void:
	var l := lv(id)
	l["runs"] = int(l.get("runs", 0)) + 1
	data["g"]["runs"] = int(data["g"].get("runs", 0)) + 1
	dirty = true

func add_time(id, dt: float) -> void:
	var l := lv(id)
	l["time"] = float(l.get("time", 0.0)) + dt
	data["g"]["time"] = float(data["g"].get("time", 0.0)) + dt
	dirty = true

func record_jump(id, col: int, edge_dist: float) -> void:
	var l := lv(id)
	_bump(l["jump_cols"], col)
	l["jumps"] = int(l.get("jumps", 0)) + 1
	var g: Dictionary = data["g"]
	g["jumps"] = int(g.get("jumps", 0)) + 1
	if edge_dist >= 0.0 and edge_dist <= 4.0:
		l["edge_sum"] = float(l.get("edge_sum", 0.0)) + edge_dist
		l["edge_n"] = int(l.get("edge_n", 0)) + 1
		g["edge_sum"] = float(g.get("edge_sum", 0.0)) + edge_dist
		g["edge_n"] = int(g.get("edge_n", 0)) + 1
	dirty = true

func record_dash(id, col: int) -> void:
	var l := lv(id)
	_bump(l["dash_cols"], col)
	l["dashes"] = int(l.get("dashes", 0)) + 1
	data["g"]["dashes"] = int(data["g"].get("dashes", 0)) + 1
	dirty = true

func record_hesitate(id, col: int) -> void:
	var l := lv(id)
	_bump(l["hesit_cols"], col)
	l["hesits"] = int(l.get("hesits", 0)) + 1
	data["g"]["hesits"] = int(data["g"].get("hesits", 0)) + 1
	dirty = true

func record_death(id, col: int) -> void:
	var l := lv(id)
	_bump(l["deaths"], int(col / 2) * 2)
	l["deaths_n"] = int(l.get("deaths_n", 0)) + 1
	data["g"]["deaths"] = int(data["g"].get("deaths", 0)) + 1
	dirty = true
	save_data()

func deaths_near(id, col: int) -> int:
	var l := lv(id)
	var d: Dictionary = l["deaths"]
	var total := 0
	for k in d.keys():
		var kc := int(float(str(k)))
		if abs(kc - col) <= 3:
			total += int(d[k])
	return total

func fair_mode(id, col: int) -> bool:
	return deaths_near(id, col) >= 10

# ---------------------------------------------------------------- habit model
func habit() -> Dictionary:
	var g: Dictionary = data["g"]
	var runs := max(1.0, float(g.get("runs", 0)))
	var edge := 1.6
	if int(g.get("edge_n", 0)) >= 4:
		edge = clamp(float(g.get("edge_sum", 0.0)) / float(g.get("edge_n", 1)), 0.6, 3.6)
	return {
		"edge": edge,
		"jump_p": clamp(float(g.get("jumps", 0)) / runs, 0.0, 1.0),
		"dash_p": clamp(float(g.get("dashes", 0)) / runs, 0.0, 1.0),
		"hesit_p": clamp(float(g.get("hesits", 0)) / runs, 0.0, 1.0),
		"deaths": int(g.get("deaths", 0)),
		"frames_known": int(g.get("time", 0.0)) > 5.0
	}

# Where, approaching an edge at column `edge_col` moving right, the player
# habitually jumps (tile column).
func predicted_jump_col(edge_col: int) -> int:
	var h := habit()
	var back := int(round(float(h["edge"])))
	return int(max(1, edge_col - back))

func habit_quality() -> float:
	# 0..1 confidence in the learned habit
	var g: Dictionary = data["g"]
	return clamp(float(g.get("runs", 0)) / 12.0, 0.0, 1.0)

# ---------------------------------------------------------------- trap choice
func _score_cand(l: Dictionary, c: Dictionary, rng_roll: float) -> float:
	var x := int(c.get("x", 0))
	var k := str(c.get("k", "jump"))
	var s := 0.2 + rng_roll * 0.3
	var jc: Dictionary = l["jump_cols"]
	var dc: Dictionary = l["dash_cols"]
	var hc: Dictionary = l["hesit_cols"]
	match k:
		"jump":
			for dx in [-1, 0, 1]:
				s += float(jc.get(str(x + dx), 0)) * 1.2
			for dx in [0, 1]:
				s += float(hc.get(str(x + dx), 0)) * 0.5
		"land":
			for dx in [-3, -2, -1, 0]:
				s += float(jc.get(str(x + dx), 0)) * 0.9
		"dash":
			for dx in [-1, 0, 1]:
				s += float(dc.get(str(x + dx), 0)) * 1.2
		"hesit":
			for dx in [-1, 0, 1]:
				s += float(hc.get(str(x + dx), 0)) * 1.2
			s += float(jc.get(str(x), 0)) * 0.4
		"any":
			for dx in [-1, 0, 1]:
				s += float(jc.get(str(x + dx), 0)) * 0.5 + float(dc.get(str(x + dx), 0)) * 0.4 + float(hc.get(str(x + dx), 0)) * 0.4
		_:
			s += 0.1
	return s

# candidates: [{x, k, id}]; budget = how many armed traps the level allows.
# Returns Array of indices into candidates.
func choose_traps(id, candidates: Array, budget: int) -> Array:
	var out: Array = []
	if budget <= 0 or candidates.size() == 0:
		return out
	var l := lv(id)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(id) * 7919 + candidates.size() * 31 + 17
	var scored: Array = []
	for i in range(candidates.size()):
		var score := _score_cand(l, candidates[i], rng.randf())
		# ease off on spots that killed the player many times already
		if fair_mode(id, int(candidates[i].get("x", 0))):
			score -= 5.0
		scored.append([score, i])
	scored.sort_custom(self, "_sort_scored")
	for i in range(min(budget, scored.size())):
		if float(scored[i][0]) < 0.0:
			break
		out.append(int(scored[i][1]))
	return out

func _sort_scored(a, b) -> bool:
	return float(a[0]) > float(b[0])

# Preference weights for bosses: 0..1 each
func style() -> Dictionary:
	var h := habit()
	return {
		"aggression": clamp(0.35 + float(h["jump_p"]) * 0.4 + float(h["dash_p"]) * 0.3, 0.2, 1.0),
		"edge": float(h["edge"]),
		"dash_p": float(h["dash_p"]),
		"jump_p": float(h["jump_p"]),
		"hesit_p": float(h["hesit_p"]),
		"known": habit_quality()
	}
