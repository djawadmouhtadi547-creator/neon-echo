extends Node2D
# Boss — five bosses, three phases each, every one copies the player's habits
# (Pred.style) in its timing, aims at the player's predicted position and
# exposes a core after each attack (hit it with the echo pulse to advance).
#   watcher | twin | weaver | shadow | self
const Fx = preload("res://scripts/fx/Fx.gd")
const TILE := 16.0

signal defeated
signal phase_changed(phase)
signal hp_changed(hits_left, phase)

class Shot:
	extends Area2D
	const Fx = preload("res://scripts/fx/Fx.gd")
	var vel := Vector2.ZERO
	var radius := 6.0
	var life := 4.0
	var color := Color("#FF3B30")
	var dead := false
	var trail: Array = []

	func setup(pos: Vector2, v: Vector2, r: float, lf: float, c: Color) -> void:
		position = pos
		vel = v
		radius = r
		life = lf
		color = c
		collision_layer = 0
		collision_mask = 2
		monitoring = true
		monitorable = false
		var sh := CollisionShape2D.new()
		var cs := CircleShape2D.new()
		cs.radius = r - 1.0
		sh.shape = cs
		add_child(sh)
		add_to_group("projectile")

	func kill() -> void:
		if dead:
			return
		dead = true
		visible = false
		monitoring = false
		remove_from_group("projectile")

	func _physics_process(dt: float) -> void:
		if dead:
			return
		position += vel * dt
		life -= dt
		if life <= 0.0:
			kill()
			return
		for b in get_overlapping_bodies():
			if b.has_method("hit"):
				b.hit()
		update()

	func _draw() -> void:
		draw_circle(Vector2.ZERO, radius, color)
		draw_circle(Vector2.ZERO, radius * 0.45, Color(1, 1, 1, 0.9))
		draw_arc(Vector2.ZERO, radius + 1.5, 0.0, TAU, 14, Color(1, 1, 1, 0.35), 1.0, true)

var kind := "watcher"
var arena := Rect2()
var player = null
var level = null
var phase := 1
var hits_left := 3
var state := "intro"
var timer := 1.2
var t := 0.0
var body := Vector2.ZERO
var body2 := Vector2.ZERO
var has_twin := false
var core_open := false
var core_radius := 14.0
var core_on_twin := false
var shots: Array = []
var attack_i := 0
var attack_name := ""
var tele_rects: Array = []
var hazard_rects: Array = []
var delayed: Array = []
var style := {}
var attack_dur := 0.0
var attack_total := 0.0
var _attack_after := 0.0
var spark_list: Array = []
var _glow: Node2D
var _hover_y := 0.0
var _rest_a := Vector2.ZERO
var _rest_b := Vector2.ZERO
var _dash_from := Vector2.ZERO
var _dash_to := Vector2.ZERO
var _dash_from2 := Vector2.ZERO
var _dash_to2 := Vector2.ZERO
var _dash_a := false
var _dash_b := false
var _strike_x := 0.0
var _strike_y := 0.0
var _strike_kind := ""
var _hurt_t := 0.0
var _dead_t := 0.0
var _phase_banner := 0.0
var _body_radius := 11.0
var lock := {}
var _last_dash_dir := 1.0
var _dash_dir_set := false
var _mode_t := 0.0
var _grapple_burst := false
var _spin := 0.0
var _warn_ring := 0.0
var _telegraph_t := 0.0
var accent := Color("#FFE600")
var glow_col := Color("#FF3B30")
var boss_name_ar := ""
var boss_name_en := ""
var active := false

func setup(kind_: String, arena_px: Rect2, player_ref, level_ref, accent_c: Color, glow_c: Color) -> void:
	kind = kind_
	arena = arena_px
	player = player_ref
	level = level_ref
	accent = accent_c
	glow_col = glow_c
	core_radius = 15.0 if kind != "self" else 16.0
	match kind:
		"watcher":
			boss_name_ar = "المراقب"; boss_name_en = "The Watcher"
		"twin":
			boss_name_ar = "التوأم"; boss_name_en = "The Twin"
			has_twin = true
		"weaver":
			boss_name_ar = "ناسج الأسلاك"; boss_name_en = "The Wire Weaver"
		"shadow":
			boss_name_ar = "الظل"; boss_name_en = "The Shadow"
		"self":
			boss_name_ar = "أنت"; boss_name_en = "Yourself"
	_hover_y = arena.position.y + 36.0
	_rest_a = Vector2(arena.get_center().x - 40.0, _hover_y)
	_rest_b = Vector2(arena.get_center().x + 40.0, _hover_y)
	body = _rest_a if not has_twin else Vector2(_rest_a.x - 14.0, _hover_y)
	body2 = _rest_b
	_glow = Node2D.new()
	_glow.material = Fx.ADD
	add_child(_glow)
	_glow.connect("draw", self, "_draw_glow")
	style = Pred.style()
	state = "intro"
	timer = 1.3
	update()
	_glow.update()

func cam_pos() -> Vector2:
	return arena.get_center()

# ------------------------------------------------------------------ run
func _physics_process(dt: float) -> void:
	if not active or state == "dead":
		if state == "dead":
			_dead_t += dt
		return
	t += dt
	_spin += dt
	# delayed actions
	var i := 0
	while i < delayed.size():
		delayed[i][0] -= dt
		if delayed[i][0] <= 0.0:
			var fn: String = delayed[i][1]
			var args: Array = delayed[i][2]
			delayed.remove(i)
			callv(fn, args)
		else:
			i += 1
	# shots upkeep
	var j := 0
	while j < shots.size():
		if shots[j].dead or shots[j].life <= 0.0 or not arena.grow(40.0).has_point(shots[j].position):
			if not shots[j].dead:
				shots[j].kill()
			shots[j].queue_free()
			shots.remove(j)
		else:
			j += 1
	match state:
		"intro":
			timer -= dt
			if timer <= 0.0:
				state = "idle"
				timer = _idle_time()
		"idle":
			_move_resting(dt)
			timer -= dt
			if timer <= 0.0:
				_begin_telegraph()
		"telegraph":
			_telegraph_move(dt)
			timer -= dt
			_telegraph_t = timer
			if timer <= 0.0:
				_begin_attack()
		"attack":
			_attack_move(dt)
			timer -= dt
			if timer <= 0.0 and not _dash_a and not _dash_b:
				_end_attack()
		"exposed":
			_move_resting(dt)
			timer -= dt
			if timer <= 0.0:
				core_open = false
				state = "idle"
				timer = _idle_time()
		"hurt":
			_hurt_t -= dt
			if _hurt_t <= 0.0:
				state = "exposed"
				timer = 1.0
		"phase_shift":
			timer -= dt
			_phase_banner = timer
			if timer <= 0.0:
				state = "idle"
				timer = _idle_time() * 0.7
	# contact & hazards
	_check_contact()
	update()
	_glow.update()
	emit_signal("hp_changed", hits_left, phase)

func _idle_time() -> float:
	var base: float = lerp(1.05, 0.5, float(phase - 1) / 2.0)
	return base * lerp(1.12, 0.85, clamp(float(style.get("aggression", 0.5)), 0.0, 1.0))

func _move_resting(dt: float) -> void:
	var target := _rest_a if not has_twin else Vector2(arena.get_center().x + sin(t * 0.7) * 34.0 - 26.0, _hover_y)
	if kind == "weaver":
		target = Vector2(clamp(player.position.x, arena.position.x + 30.0, arena.end.x - 30.0), _hover_y)
		body = body.linear_interpolate(target, clamp(dt * 1.2, 0.0, 1.0))
	elif kind == "self":
		target = Vector2(clamp(player.position.x * 0.4 + arena.get_center().x * 0.6, arena.position.x + 36.0, arena.end.x - 36.0), _hover_y)
		body = body.linear_interpolate(target, clamp(dt * 1.5, 0.0, 1.0))
	else:
		body = body.linear_interpolate(target, clamp(dt * 2.0, 0.0, 1.0))
	if has_twin:
		body2 = Vector2(arena.get_center().x * 2.0 - body.x, body.y)

func _check_contact() -> void:
	if player == null or not player.visible or player.dead:
		return
	var px = player.position.x
	var py = player.position.y
	if abs(px - body.x) < _body_radius + 4.0 and abs(py - body.y) < _body_radius + 6.0:
		var safe_a: bool = core_open and state == "exposed" and not core_on_twin and abs(px - body.x) < core_radius and abs(py - body.y) < core_radius + 2.0
		if not safe_a:
			player.hit()
	if has_twin:
		if abs(px - body2.x) < _body_radius + 4.0 and abs(py - body2.y) < _body_radius + 6.0:
			var safe_b: bool = core_open and state == "exposed" and core_on_twin and abs(px - body2.x) < core_radius and abs(py - body2.y) < core_radius + 2.0
			if not safe_b:
				player.hit()
	for r in hazard_rects:
		if px + 5.0 > r.position.x and px - 5.0 < r.end.x and py + 7.0 > r.position.y and py - 7.0 < r.end.y:
			player.hit()
			return

# ------------------------------------------------------------------ attacks
func _clear_attack() -> void:
	tele_rects.clear()
	hazard_rects.clear()
	_dash_a = false
	_dash_b = false
	attack_name = ""

func _tele_time() -> float:
	var base := 0.5
	if attack_name == "cables" or attack_name == "sweep":
		base = 0.58
	if attack_name == "orbs" or attack_name == "gaze" or attack_name == "rain_orbs":
		base = 0.4
	if attack_name == "drop" or attack_name == "slam" or attack_name == "rain" or attack_name == "saw":
		base = 0.5
	return max(0.32, base - 0.05 * float(phase - 1))

func _trigger_sound() -> void:
	Snd.sfx("warning", -4.0, 0.8)

func _pick_attack() -> String:
	match kind:
		"watcher":
			var seq1 := ["slam", "gaze", "sweep"]
			return seq1[attack_i % 3]
		"twin":
			var seq2 := ["dash_cross", "orbs", "copy"]
			return seq2[attack_i % 3]
		"weaver":
			var seq3 := ["cables", "rain", "saw"]
			return seq3[attack_i % 3]
		"shadow":
			var seq4 := ["dash", "echo_hunter", "drop"]
			return seq4[attack_i % 3]
		"self":
			var seq5 := ["dash_mirror", "slam", "rain_orbs"]
			if phase >= 3 and attack_i % 2 == 1:
				return "mixed"
			return seq5[attack_i % 3]
	return "slam"

func _lock_pattern() -> void:
	lock = {}
	match attack_name:
		"slam", "drop", "copy", "mixed":
			lock["x"] = _predict_x()
		"sweep":
			var rows: Array = [player.position.y]
			if phase >= 2:
				rows.append(player.position.y + (46.0 if player.position.y < arena.get_center().y else -46.0))
			lock["rows"] = rows
		"gaze", "dash_mirror":
			lock["targets"] = _aim_points(1 + phase)
			if attack_name == "dash_mirror":
				lock["y"] = player.position.y
		"orbs":
			lock["n"] = 3 + phase
			lock["tp"] = player.position + Vector2(player.vel.x * 0.25, 0)
		"rain_orbs":
			lock["n"] = 5 + phase * 2
		"dash_cross":
			lock["y1"] = body.y
			lock["y2"] = body2.y
		"dash":
			lock["y"] = player.position.y
			lock["dir"] = float(_last_dash_dir)
		"cables":
			var crows: Array = []
			for i in range(phase):
				crows.append(clamp(player.position.y + (float(i) * 52.0 if i > 0 else 0.0), arena.position.y + 18.0, arena.end.y - 14.0))
			lock["rows"] = crows
		"rain":
			lock["xs"] = _rain_xs()
		"saw":
			var srows: Array = []
			for i in range(1 + (phase - 1)):
				srows.append(arena.position.y + 34.0 + float(i) * 30.0)
			lock["rows"] = srows

func _telegraph_move(dt: float) -> void:
	# preview exactly the locked danger rects (they never move once shown)
	match attack_name:
		"slam", "drop", "copy", "mixed":
			telegraph_floor_marker(float(lock.get("x", arena.get_center().x)), 30.0)
		"sweep":
			tele_rects = []
			for y in lock.get("rows", []):
				tele_rects.append(_hband(y, 14.0))
		"gaze":
			telegraph_aim_lines()
		"orbs":
			telegraph_aim_lines()
		"rain_orbs":
			tele_rects = []
		"dash_cross":
			tele_rects = [_hband(float(lock.get("y1", body.y)), 12.0), _hband(float(lock.get("y2", body2.y)), 12.0)]
		"dash":
			tele_rects = [_hband(float(lock.get("y", body.y)), 12.0)]
		"dash_mirror":
			tele_rects = [_hband(float(lock.get("y", body.y)), 12.0)]
		"cables":
			tele_rects = []
			for y in lock.get("rows", []):
				tele_rects.append(Rect2(arena.position.x + 2.0, y - 4.0, arena.size.x - 4.0, 8.0))
		"rain":
			telegraph_rain()
		"saw":
			tele_rects = []
			for y in lock.get("rows", []):
				tele_rects.append(Rect2(arena.position.x + 2.0, y - 4.0, arena.size.x - 4.0, 8.0))
		"echo_hunter":
			tele_rects = []

func _hband(y: float, h: float) -> Rect2:
	return Rect2(arena.position.x + 4.0, y - h * 0.5, arena.size.x - 8.0, h)

func _vstrip(x: float, w: float) -> Rect2:
	return Rect2(x - w * 0.5, arena.position.y + 6.0, w, arena.size.y - 12.0)

func telegraph_floor_marker(x: float, w: float) -> void:
	tele_rects = [Rect2(x - w * 0.5, arena.end.y - 12.0, w, 12.0)]

func telegraph_aim_lines() -> void:
	tele_rects = []
	for tp in lock.get("targets", []):
		var from := body if attack_name != "dash_mirror" else Vector2(body.x, arena.position.y + 20.0)
		var d: Vector2 = tp - from
		tele_rects.append(Rect2(min(from.x, tp.x), from.y - 2.0, max(8.0, abs(d.x)), 4.0))

func _aim_points(n: int) -> Array:
	var out: Array = []
	var lead := 0.32
	var base = player.position + Vector2(player.vel.x * lead, clamp(player.vel.y * lead * 0.5, -22.0, 22.0))
	for i in range(n):
		var off := Vector2(0, (float(i) - float(n - 1) * 0.5) * 26.0)
		out.append(base + off)
	return out

func telegraph_rain() -> void:
	tele_rects = []
	for x in lock.get("xs", []):
		tele_rects.append(Rect2(x - 6.0, arena.position.y + 4.0, 12.0, arena.size.y - 8.0))

func _rain_xs() -> Array:
	var out: Array = []
	var px := _predict_x()
	out.append(px)
	if phase >= 2:
		out.append(clamp(px + 44.0, arena.position.x + 16.0, arena.end.x - 16.0))
	if phase >= 3:
		out.append(clamp(px - 44.0, arena.position.x + 16.0, arena.end.x - 16.0))
	return out

func _predict_x() -> float:
	var lead := 0.34
	var x = player.position.x + player.vel.x * lead
	if player.on_floor and abs(player.vel.x) > 20.0:
		x += sign(player.vel.x) * float(style.get("edge", 1.6)) * 10.0
	return clamp(x, arena.position.x + 16.0, arena.end.x - 16.0)

func _begin_telegraph() -> void:
	_clear_attack()
	attack_name = _pick_attack()
	_lock_pattern()
	state = "telegraph"
	_telegraph_t = _tele_time()
	timer = _telegraph_t
	_trigger_sound()

func _begin_attack() -> void:
	state = "attack"
	tele_rects.clear()
	attack_dur = 0.5
	_strike_x = float(lock.get("x", _strike_x))
	_strike_y = float(lock.get("y", _strike_y))
	match attack_name:
		"slam":
			_slam_attack()
		"gaze":
			_gaze_attack()
		"sweep":
			_sweep_attack()
		"dash_cross":
			_dash_cross_attack()
		"orbs":
			_orbs_attack()
		"copy":
			_copy_attack()
		"cables":
			_cables_attack()
		"rain":
			_rain_attack()
		"saw":
			_saw_attack()
		"dash":
			_dash_attack()
		"echo_hunter":
			_echo_hunter_attack()
		"drop":
			_drop_attack()
		"dash_mirror":
			_dash_mirror_attack()
		"rain_orbs":
			_rain_orbs_attack()
		"mixed":
			_mixed_attack()
	attack_total = attack_dur
	timer = attack_dur

func _attack_move(dt: float) -> void:
	if _dash_a:
		var k := 1.0 - clamp(timer / max(0.01, attack_total), 0.0, 1.0)
		body = _dash_from.linear_interpolate(_dash_to, clamp(k, 0.0, 1.0))
	if _dash_b and has_twin:
		var k2 := 1.0 - clamp(timer / max(0.01, attack_total), 0.0, 1.0)
		body2 = _dash_from2.linear_interpolate(_dash_to2, clamp(k2, 0.0, 1.0))
	if attack_name == "echo_hunter":
		_echo_hunt_step(dt)

func _end_attack() -> void:
	hazard_rects.clear()
	tele_rects.clear()
	_dash_a = false
	_dash_b = false
	if kind == "twin":
		body = Vector2(_rest_a.x - 14.0, _hover_y)
		body2 = Vector2(_rest_b.x, _hover_y)
	attack_i += 1
	core_open = true
	core_on_twin = has_twin and (attack_i % 2 == 0)
	state = "exposed"
	timer = max(0.75, 1.4 - 0.18 * float(phase - 1))
	Snd.sfx("echo_near", -4.0, 1.4)

func _slam_attack() -> void:
	_dash_from = body
	_dash_to = Vector2(_strike_x, arena.end.y - 16.0)
	_dash_a = true
	attack_dur = 0.34 - 0.03 * float(phase - 1)
	_after(attack_dur, "_slam_impact")
	_after(attack_dur + 0.25, "_return_to_hover")

func _slam_impact() -> void:
	if state != "attack":
		return
	var floor_y := arena.end.y - 10.0
	var n := 1 + (phase - 1)
	for i in range(n):
		var dirn := 1.0 if i % 2 == 0 else -1.0
		var spd := 95.0 + 14.0 * float(phase - 1) + 10.0 * float(i)
		_spawn_shot(Vector2(_strike_x + dirn * 14.0, floor_y), Vector2(dirn * spd, 0.0), 6.0, 2.2, glow_col)
	Snd.sfx("boss_phase", -12.0, 1.5)
	if level != null and level.has_method("shake"):
		level.shake(3.0)

func _return_to_hover() -> void:
	_dash_a = false
	_dash_b = false
	body = Vector2(clamp(body.x, arena.position.x + 24.0, arena.end.x - 24.0), _hover_y)
	_dash_to = body
	_dash_from = body

func _gaze_attack() -> void:
	var pts: Array = lock.get("targets", [])
	attack_dur = 0.6
	for i in range(pts.size()):
		_after(0.12 * float(i), "_gaze_fire", [pts[i]])
	_after(0.12 * float(pts.size()) + 0.15, "_return_to_hover")

func _gaze_fire(target: Vector2) -> void:
	if state == "dead" or state == "idle":
		return
	var d: Vector2 = (target - body)
	if d.length() < 2.0:
		d = Vector2(0, 1)
	var spd := 78.0 + 14.0 * float(phase - 1)
	_spawn_shot(body + d.normalized() * 14.0, d.normalized() * spd, 5.5, 3.2, glow_col)

func _sweep_attack() -> void:
	hazard_rects = []
	for y in lock.get("rows", []):
		hazard_rects.append(_hband(y, 12.0))
	attack_dur = 0.22 + 0.04 * float(phase - 1)
	Snd.sfx("boss_phase", -10.0, 1.8)

func _dash_cross_attack() -> void:
	var cx := arena.get_center().x
	_dash_from = body
	_dash_to = Vector2(arena.end.x - 18.0 if body.x < cx else arena.position.x + 18.0, float(lock.get("y1", body.y)))
	_dash_from2 = body2
	_dash_to2 = Vector2(arena.position.x + 18.0 if _dash_to.x > cx else arena.end.x - 18.0, float(lock.get("y2", body2.y)))
	_dash_a = true
	_dash_b = true
	attack_dur = 0.42
	_after(attack_dur + 0.25, "_return_to_hover")

func _orbs_attack() -> void:
	attack_dur = 0.75
	for i in range(int(lock.get("n", 4))):
		_after(0.11 * float(i), "_orb_fire", [i, int(lock.get("n", 4))])
	_after(0.11 * float(int(lock.get("n", 4))) + 0.2, "_return_to_hover")

func _orb_fire(i: int, n: int) -> void:
	if state == "dead" or state == "idle":
		return
	var side := -1.0 if i % 2 == 0 else 1.0
	var edge_x := arena.position.x + 6.0 if side < 0 else arena.end.x - 6.0
	var y := arena.position.y + (arena.size.y * (0.25 + 0.5 * float(i) / float(max(1, n - 1))))
	var from := Vector2(edge_x, y)
	var target: Vector2 = lock.get("tp", player.position)
	_spawn_shot(from, (target - from).normalized() * (70.0 + 12.0 * float(phase - 1)), 6.0, 4.5, glow_col)

func _copy_attack() -> void:
	_dash_from = body
	_dash_to = Vector2(_strike_x, arena.end.y - 16.0)
	_dash_a = true
	_dash_from2 = body2
	_dash_to2 = Vector2(clamp(arena.get_center().x * 2.0 - _strike_x, arena.position.x + 16.0, arena.end.x - 16.0), arena.end.y - 16.0)
	_dash_b = true
	attack_dur = 0.36
	_after(attack_dur, "_slam_impact")
	_after(attack_dur + 0.3, "_return_to_hover")

func _cables_attack() -> void:
	hazard_rects = []
	for y in lock.get("rows", []):
		hazard_rects.append(Rect2(arena.position.x + 2.0, y - 4.0, arena.size.x - 4.0, 8.0))
	attack_dur = 0.24 + 0.03 * float(phase - 1)
	Snd.sfx("boss_phase", -10.0, 1.7)

func _rain_attack() -> void:
	hazard_rects = []
	for x in lock.get("xs", []):
		hazard_rects.append(Rect2(x - 5.0, arena.position.y + 6.0, 10.0, arena.size.y - 12.0))
	attack_dur = 0.2 + 0.03 * float(phase - 1)
	Snd.sfx("boss_phase", -10.0, 2.0)

func _saw_attack() -> void:
	var rows: Array = lock.get("rows", [])
	for i in range(rows.size()):
		_after(0.09 * float(i), "_saw_fire", [i])
	attack_dur = 0.3

func _saw_fire(i: int) -> void:
	if state == "dead" or state == "idle":
		return
	var rows: Array = lock.get("rows", [])
	if i >= rows.size():
		return
	var y: float = rows[i]
	var side := 1.0 if i % 2 == 0 else -1.0
	var from := Vector2(arena.position.x + 8.0 if side > 0 else arena.end.x - 8.0, y)
	_spawn_shot(from, Vector2(side * (86.0 + 10.0 * float(phase - 1)), 0.0), 9.0, 4.0, accent)

func _dash_attack() -> void:
	var dirn: float = float(lock.get("dir", 1.0))
	_dash_from = body
	_dash_to = Vector2(arena.end.x - 18.0 if dirn > 0.0 else arena.position.x + 18.0, float(lock.get("y", body.y)))
	_dash_a = true
	attack_dur = 0.36
	_after(attack_dur + 0.22, "_return_to_hover")

func _echo_hunter_attack() -> void:
	attack_dur = 1.7

func _echo_hunt_step(dt: float) -> void:
	if level == null or not level.has_method("get_delayed_player_pos"):
		return
	var tp: Vector2 = level.get_delayed_player_pos(1.2)
	if tp == Vector2.ZERO:
		tp = player.position
	var d := tp - body
	if d.length() > 2.0:
		body += d.normalized() * min(d.length(), 122.0 * dt)
	body = Vector2(clamp(body.x, arena.position.x + 14.0, arena.end.x - 14.0), clamp(body.y, arena.position.y + 14.0, arena.end.y - 14.0))

func _drop_attack() -> void:
	_dash_from = Vector2(_strike_x, arena.position.y + 18.0)
	_dash_to = Vector2(_strike_x, arena.end.y - 16.0)
	_dash_a = true
	body = _dash_from
	attack_dur = 0.26
	_after(attack_dur, "_slam_impact")
	_after(attack_dur + 0.25, "_return_to_hover")

func _dash_mirror_attack() -> void:
	_dash_from = body
	_dash_to = Vector2(arena.end.x - 20.0 if body.x < arena.get_center().x else arena.position.x + 20.0, _strike_y)
	_dash_a = true
	attack_dur = 0.34
	var pts: Array = lock.get("targets", [])
	for i in range(pts.size()):
		_after(0.08 * float(i), "_gaze_fire", [pts[i]])
	_after(attack_dur + 0.22, "_return_to_hover")

func _rain_orbs_attack() -> void:
	attack_dur = 0.7
	var n := int(lock.get("n", 8))
	for i in range(n):
		_after(0.06 * float(i), "_ring_fire", [i, n])
	_after(0.06 * float(n) + 0.15, "_return_to_hover")

func _ring_fire(i: int, n: int) -> void:
	if state == "dead" or state == "idle":
		return
	var ang := TAU * float(i) / float(n) + t
	var from := body + Vector2(cos(ang), sin(ang)) * 28.0
	var target = player.position + Vector2(player.vel.x * 0.28, 0.0)
	_spawn_shot(from, (target - from).normalized() * (72.0 + 12.0 * float(phase - 1)), 5.5, 3.6, glow_col)

func _mixed_attack() -> void:
	_dash_from = body
	_dash_to = Vector2(_strike_x, arena.end.y - 16.0)
	_dash_a = true
	attack_dur = 0.32
	_after(attack_dur, "_slam_impact")
	var pts: Array = lock.get("targets", [])
	for i in range(pts.size()):
		_after(0.08 * float(i), "_gaze_fire", [pts[i]])
	_after(attack_dur + 0.25, "_return_to_hover")

func _spawn_shot(pos: Vector2, v: Vector2, r: float, lf: float, c: Color) -> void:
	var s = Shot.new()
	add_child(s)
	s.setup(pos, v, r, lf, c)

func _after(delay: float, fn: String, args: Array = []) -> void:
	delayed.append([delay, fn, args])

# ------------------------------------------------------------------ damage
func take_hit(pulse_pos: Vector2) -> bool:
	if not core_open or state != "exposed":
		return false
	var cp := body2 if core_on_twin else body
	if pulse_pos.distance_to(cp) > core_radius + 26.0:
		return false
	hits_left -= 1
	Snd.sfx("boss_hit", 2.0, 1.0 + 0.1 * float(3 - hits_left))
	if level != null and level.has_method("shake"):
		level.shake(4.0)
	if level != null and level.has_method("burst"):
		level.burst(cp, glow_col, 16)
	if hits_left <= 0:
		_core_closed()
		if phase >= 3:
			_die()
		else:
			state = "phase_shift"
			timer = 1.25
			phase += 1
			hits_left = 3
			_phase_banner = timer
			emit_signal("phase_changed", phase)
			Snd.sfx("boss_phase")
			if level != null and level.has_method("shake"):
				level.shake(7.0)
			for r in hazard_rects:
				pass
			hazard_rects.clear()
			tele_rects.clear()
			delayed.clear()
			_dash_a = false
			_dash_b = false
			core_open = false
			state = "phase_shift"
			timer = 1.25
	else:
		_core_closed_hide()
		state = "hurt"
		_hurt_t = 0.3
	emit_signal("hp_changed", hits_left, phase)
	return true

func _core_closed() -> void:
	core_open = false

func _core_closed_hide() -> void:
	core_open = false

func _die() -> void:
	state = "dead"
	core_open = false
	_dead_t = 0.0
	hazard_rects.clear()
	tele_rects.clear()
	delayed.clear()
	for s in shots:
		if not s.dead:
			s.kill()
	shoot_all_off()
	Snd.sfx("win", -4.0)
	Snd.sfx("boss_phase", 0.0, 0.6)
	if level != null and level.has_method("burst"):
		level.burst(body, glow_col, 46)
	if level != null and level.has_method("shake"):
		level.shake(9.0)
	emit_signal("defeated")

func shoot_all_off() -> void:
	for s in shots:
		if not s.dead:
			s.kill()

# ------------------------------------------------------------------ pulse / reset
func pulse_hit(pulse_pos: Vector2) -> bool:
	var hit := false
	for s in shots:
		if not s.dead and s.position.distance_to(pulse_pos) < 22.0:
			s.kill()
			hit = true
			Snd.sfx("break", -6.0, 1.3)
	return take_hit(pulse_pos) or hit

func reset_for_retry() -> void:
	if state == "dead":
		return
	core_open = false
	hits_left = 3
	delayed.clear()
	hazard_rects.clear()
	tele_rects.clear()
	_dash_a = false
	_dash_b = false
	shots.clear()
	for s in get_children():
		if s is Shot or s.has_method("kill"):
			s.queue_free()
	body = Vector2(_rest_a.x - (14.0 if has_twin else 0.0), _hover_y)
	body2 = _rest_b
	state = "idle"
	timer = 1.1
	attack_i = 0
	emit_signal("hp_changed", hits_left, phase)

func on_player_dash(dirv: Vector2) -> void:
	_last_dash_dir = float(sign(dirv.x)) if abs(dirv.x) > 0.1 else _last_dash_dir

# ------------------------------------------------------------------ drawing
func _draw() -> void:
	# telegraph previews
	for r in tele_rects:
		_draw_dashed(r, Color(1.0, 0.35, 0.25, 0.5 + 0.4 * sin(t * 30.0)))
	for r in hazard_rects:
		draw_rect(r, Color(1, 0.9, 0.85, 0.85), true)
		draw_rect(r, glow_col, false, 1.5)
	_draw_boss_shape(body, false)
	if has_twin:
		_draw_boss_shape(body2, true)
	# core
	if core_open:
		var cp := body2 if core_on_twin else body
		var k := 0.5 + 0.5 * sin(t * 12.0)
		draw_circle(cp, core_radius * 0.55 + k * 1.5, Color(1, 1, 1, 0.95))
		draw_arc(cp, core_radius * 0.8 + k * 2.0, 0.0, TAU, 20, Color(1, 0.95, 0.8, 0.85), 1.6, true)

func _draw_boss_shape(at: Vector2, is_twin: bool) -> void:
	var c := accent if not is_twin else Color(1.0, 0.35, 0.45)
	var gc := glow_col
	match kind:
		"watcher":
			var pts := PoolVector2Array([at + Vector2(0, -16), at + Vector2(16, 0), at + Vector2(0, 16), at + Vector2(-16, 0)])
			draw_colored_polygon(pts, Color("#0c0a16"))
			pts.append(pts[0])
			draw_polyline(pts, c, 2.0, true)
			# iris follows the player
			var look: Vector2 = (player.position - at).normalized() * 5.0 if player != null else Vector2.ZERO
			draw_circle(at + look, 6.5, c)
			draw_circle(at + look, 3.2, Color("#0a0a13"))
			draw_circle(at + look, 1.2, Color(1, 1, 1, 0.95))
		"twin":
			var pts2 := PoolVector2Array([at + Vector2(0, -12), at + Vector2(12, -2), at + Vector2(4, 14), at + Vector2(-12, 4)])
			draw_colored_polygon(pts2, Color("#0c0a16"))
			pts2.append(pts2[0])
			draw_polyline(pts2, c, 2.0, true)
			draw_circle(at + Vector2(0, 0), 3.5, Color(1, 1, 1, 0.9))
		"weaver":
			draw_circle(at, 11.0, Color("#0c0a16"))
			draw_arc(at, 11.0, 0.0, TAU, 20, c, 2.0, true)
			for i in range(4):
				var ang := -PI * 0.5 + (float(i) - 1.5) * 0.6 + sin(t * 3.0 + i) * 0.2
				var p1 := at + Vector2(cos(ang), sin(ang)) * 28.0
				draw_line(at, p1, Color(c.r, c.g, c.b, 0.75), 1.4, true)
				draw_circle(p1, 2.0, c)
			draw_circle(at, 4.0, Color(1, 1, 1, 0.9))
		"shadow":
			var h := 24.0
			draw_rect(Rect2(at.x - 9.0, at.y - h * 0.5, 18.0, h), Color("#0b0716"), true)
			draw_rect(Rect2(at.x - 9.0, at.y - h * 0.5, 18.0, h), c, false, 1.8)
			var look2: float = sign(player.position.x - at.x) if player != null else 1.0
			draw_circle(at + Vector2(3.0 * look2, -4.0), 2.2, Color(1, 1, 1, 0.95))
			draw_circle(at + Vector2(-4.0 * look2, -4.0), 1.6, Color(1, 1, 1, 0.7))
			# wisps
			for i in range(3):
				var kk := fposmod(t * 0.8 + float(i) * 0.33, 1.0)
				draw_circle(at + Vector2(sin(t * 2.0 + i * 2.0) * 9.0, 12.0 + kk * 8.0), 2.5 * (1.0 - kk), Color(c.r, c.g, c.b, 0.5 * (1.0 - kk)))
		"self":
			# silhouette of the player, doubled
			draw_rect(Rect2(at.x - 10.0, at.y - 15.0, 20.0, 28.0), Color("#160808"), true)
			draw_rect(Rect2(at.x - 10.0, at.y - 15.0, 20.0, 28.0), c, false, 2.0)
			var look3: float = sign(player.position.x - at.x) if player != null else 1.0
			draw_rect(Rect2(at.x + (2.0 if look3 > 0.0 else -8.0), at.y - 6.0, 5.0, 9.0), Color(1, 0.95, 0.9, 0.95), true)
	# phase banner ring
	if state == "phase_shift":
		var k2 := 1.0 - clamp(_phase_banner / 1.25, 0.0, 1.0)
		draw_arc(at, 16.0 + k2 * 30.0, 0.0, TAU, 24, Color(1, 1, 1, 0.5 * (1.0 - k2)), 2.0, true)

func _draw_dashed(r: Rect2, c: Color) -> void:
	var step := 6.0
	var x := r.position.x
	while x < r.end.x:
		draw_line(Vector2(x, r.position.y), Vector2(min(x + 3.0, r.end.x), r.position.y), c, 1.4)
		draw_line(Vector2(x, r.end.y), Vector2(min(x + 3.0, r.end.x), r.end.y), c, 1.4)
		x += step
	draw_rect(r, Color(c.r, c.g, c.b, 0.12), true)

func _draw_glow() -> void:
	Fx.glow(_glow, body, 42.0, glow_col, 0.35)
	Fx.glow(_glow, body, 22.0, accent, 0.3)
	if has_twin:
		Fx.glow(_glow, body2, 36.0, glow_col, 0.3)
	if core_open:
		var cp := body2 if core_on_twin else body
		var k := 0.5 + 0.5 * sin(t * 12.0)
		Fx.glow(_glow, cp, 30.0 + k * 8.0, Color(1, 0.95, 0.75), 0.8)
	for r in tele_rects:
		Fx.glow_wide(_glow, r.get_center(), r.size + Vector2(30, 24), Color(1, 0.3, 0.2), 0.18 + 0.12 * sin(t * 30.0))
	for r in hazard_rects:
		Fx.glow_wide(_glow, r.get_center(), r.size + Vector2(26, 24), glow_col, 0.5)
	for s in shots:
		if not s.dead:
			Fx.glow(_glow, s.position, s.radius * 3.0, s.color, 0.5)
