extends Node2D
# Trap — the trickery of NEON ECHO: scripted and predicted traps, all with a
# fair short warning, an escape route and no change mid-jump. Every trap
# supports reset_state() so a retry is instant.
const Fx = preload("res://scripts/fx/Fx.gd")
const TILE := 16.0
const SolidS = preload("res://scripts/game/Solid.gd")

var kind := "spike_pop"
var p := {}
var accent := Color("#FFE600")
var glow_col := Color("#FF3B30")
var player = null
var echoes: Array = []
var gate = null
var is_predicted := false
var level_id := 0

# state machine
var state := 0          # 0 idle, 1 warning, 2 active, 3 recover
var timer := 0.0
var stay_t := 0.0
var fresh := true
var done_permanent := false
var triggered_count := 0
var t := 0.0
var activated_by_zone := false
var _stand_t := 0.0
var _glow: Node2D

# generic geometry (local = world coords because node stays at (0,0))
var zone := Rect2()
var rect := Rect2()
var rect2 := Rect2()
var solid: StaticBody2D = null
var solid2: StaticBody2D = null
var _solid_y0 := 0.0
var _solid_y1 := 0.0
var _spike_dir := "up"
var _travel := 0.0
var _travel_max := 0.0
var _beam_x := 0.0
var _beam_y := 0.0
var _beam_rect := Rect2()
var _fire_t := 0.0
var _speed := 0.0
var _accel := 0.0
var _chase_on := false
var _stop_col := 9999
var _pulse_on := true
var _plate_gate_id := ""
var _hit_rects: Array = []
var _hazard_on := false
var _warn_rect := Rect2()
var _fall_y := 0.0
var _vein: Array = []
var hit_box := Rect2()
var _hazard_fall := false

func setup(kind_: String, params: Dictionary, a_c: Color, g_c: Color) -> void:
	kind = kind_
	p = params
	accent = a_c
	glow_col = g_c
	is_predicted = bool(params.get("pred", false))
	position = Vector2.ZERO
	_glow = Node2D.new()
	_glow.material = Fx.ADD
	add_child(_glow)
	_glow.connect("draw", self, "_draw_glow")
	_init_kind()

func _tiles_rect(x, y, w, h) -> Rect2:
	return Rect2(float(x) * TILE, float(y) * TILE, float(w) * TILE, float(h) * TILE)

func _init_kind() -> void:
	var x := float(p.get("x", 0))
	var y := float(p.get("y", 0))
	var w := float(p.get("w", 1))
	var h := float(p.get("h", 1))
	match kind:
		"spike_pop":
			_spike_dir = "up"
			rect = Rect2(x * TILE, y * TILE, w * TILE, TILE)
			_hit_rects = [rect.grow(-2.0)]
			zone = _trig_zone()
		"spike_drop":
			_spike_dir = "down"
			rect = Rect2(x * TILE, y * TILE, w * TILE, TILE)
			_hit_rects = [rect.grow(-2.0)]
			zone = _trig_zone()
			_travel_max = (float(p.get("floor_y", y + 4)) - y) * TILE
		"crusher":
			rect = _tiles_rect(x, y, w, h)
			_travel_max = float(p.get("drop", 3)) * TILE
			solid = _make_solid(rect)
			hit_box = rect
			zone = _trig_zone()
		"fake_floor":
			rect = _tiles_rect(x, y, w, h)
			solid = _make_solid(rect)
			zone = rect
			solid2 = null
		"faller":
			rect = _tiles_rect(x, y, w, h)
			solid = _make_solid(rect)
			zone = rect
			_hazard_fall = true
		"chaser_wall":
			var dirn := str(p.get("dir", "right"))
			var thick := float(p.get("thick", 2))
			if dirn == "right":
				rect = Rect2(x * TILE, 0.0, thick * TILE, float(p.get("rows", 60)) * TILE)
				_stop_col = float(p.get("stop_x", 9999))
			else:
				rect = Rect2(0.0, y * TILE, float(p.get("cols", 80)) * TILE, thick * TILE)
			zone = Rect2()
			_hazard_on = true
			_hit_rects = [rect.grow(-3.0)]
			_speed = float(p.get("speed", 40))
			_accel = float(p.get("accel", 8))
			_stop_col = float(p.get("stop_x", 9999)) if dirn == "right" else -9999.0
		"laser_pred":
			_hit_rects = []
			zone = _trig_zone()
		"beast":
			rect = Rect2(x * TILE - 7.0, y * TILE - 7.0, 14.0, 14.0)
			_hazard_on = true
			_hit_rects = [rect]
			zone = _trig_zone()
			_speed = float(p.get("speed", 30))
			_accel = float(p.get("accel", 7))
		"echo_plate":
			rect = Rect2(x * TILE, y * TILE, w * TILE, 8.0)
			_plate_gate_id = str(p.get("gate", ""))
		"pulse_plat":
			rect = _tiles_rect(x, y, w, h)
			solid = _make_solid(rect)
			_pulse_on = true
		_:
			rect = _tiles_rect(x, y, w, h)

func _trig_zone() -> Rect2:
	var tx := float(p.get("tx", p.get("x", 0)))
	var tw := float(p.get("tw", 2))
	var ty := float(p.get("ty", -999))
	var th := float(p.get("th", 999))
	if ty <= -100:
		return Rect2((tx) * TILE, -100000.0, tw * TILE, 200000.0)
	return Rect2(tx * TILE, ty * TILE, tw * TILE, th * TILE)

func _make_solid(r: Rect2) -> StaticBody2D:
	var s = SolidS.new()
	add_child(s)
	s.setup(r, accent, glow_col, "solid")
	return s

func set_player(pl) -> void:
	player = pl
	if player != null and not player.is_connected("jumped", self, "_on_player_jumped"):
		player.connect("jumped", self, "_on_player_jumped")

func on_player_jump(col: int) -> void:
	_on_player_jumped_at(col)

func _on_player_jumped(_kind) -> void:
	if player != null:
		_on_player_jumped_at(int(player.position.x / TILE))

func _on_player_jumped_at(col: int) -> void:
	if state != 0 or done_permanent:
		return
	var trig := str(p.get("trig", "zone"))
	if trig != "jump":
		return
	if col >= int(p.get("jtx", p.get("tx", 0))) - 1 and col <= int(p.get("jtx", p.get("tx", 0))) + int(p.get("jtw", 2)) + 1:
		_warn_start()

func _player_floor_in(r: Rect2) -> bool:
	if player == null or not player.visible or player.dead:
		return false
	var pr := Rect2(player.position.x - 5.0, player.position.y - 7.0, 10.0, 14.0)
	return pr.intersects(r)

func _warn_start() -> void:
	state = 1
	var w := float(p.get("warn", 0.30))
	if level_id > 0 and Pred.fair_mode(level_id, int(rect.position.x / TILE)):
		w = w * 1.5
	timer = w
	if kind == "crusher":
		_hazard_on = false
	Snd.sfx_at("warning", _trap_center(), _cam_pos(), -6.0)

func _trap_center() -> Vector2:
	if kind == "chaser_wall" or kind == "beast":
		return position + rect.position + rect.size * 0.5
	if kind == "laser_pred":
		return _beam_rect.get_center()
	return rect.get_center()

func _cam_pos() -> Vector2:
	if player != null:
		return player.global_position
	return global_position

func reset_state() -> void:
	state = 0
	timer = 0.0
	stay_t = 0.0
	done_permanent = false
	_stand_t = 0.0
	_hazard_on = kind == "chaser_wall" or kind == "beast"
	_travel = 0.0
	_fire_t = 0.0
	_pulse_on = true
	_speed = float(p.get("speed", 40)) if kind == "chaser_wall" else float(p.get("speed", 30))
	_chase_on = false
	if kind == "chaser_wall":
		rect = _chaser_start_rect()
		_hit_rects = [rect.grow(-3.0)]
		position = Vector2.ZERO
	if kind == "beast":
		rect = _beast_start_rect()
		_hit_rects = [rect]
	if kind == "crusher":
		rect = _tiles_rect(p.get("x", 0), p.get("y", 0), p.get("w", 1), p.get("h", 1))
		if solid != null:
			solid.position = rect.position + rect.size * 0.5
		_hazard_on = false
	if kind == "faller":
		rect = _tiles_rect(p.get("x", 0), p.get("y", 0), p.get("w", 1), p.get("h", 1))
		_travel = 0.0
		_hit_rects = [rect]
		if solid != null:
			solid.position = rect.position + rect.size * 0.5
			solid.visible = true
	if kind == "spike_drop":
		_travel = 0.0
		rect = Rect2(float(p.get("x", 0)) * TILE, float(p.get("y", 0)) * TILE, float(p.get("w", 1)) * TILE, TILE)
		_hit_rects = [rect.grow(-2.0)]
	if kind == "fake_floor" and solid != null:
		solid.set_solid(true)
		solid.visible = true
	if kind == "pulse_plat":
		_tick_pulse_set(true)
	update()
	if _glow:
		_glow.update()

func _chaser_start_rect() -> Rect2:
	var x := float(p.get("x", 0))
	var thick := float(p.get("thick", 2))
	return Rect2(x * TILE, 0.0, thick * TILE, float(p.get("rows", 60)) * TILE)

func _beast_start_rect() -> Rect2:
	return Rect2(float(p.get("x", 0)) * TILE - 7.0, float(p.get("y", 0)) * TILE - 7.0, 14.0, 14.0)

# ---------------------------------------------------------------- main loop
func _physics_process(dt: float) -> void:
	if player == null:
		return
	t += dt
	match kind:
		"spike_pop", "spike_drop":
			_tick_spike(dt)
		"crusher":
			_tick_crusher(dt)
		"fake_floor":
			_tick_fake_floor(dt)
		"faller":
			_tick_faller(dt)
		"chaser_wall":
			_tick_chaser(dt)
		"laser_pred":
			_tick_laser_pred(dt)
		"beast":
			_tick_beast(dt)
		"echo_plate":
			_tick_echo_plate(dt)
		"pulse_plat":
			_tick_pulse(dt)
	# hazard checks
	if _hazard_on and _hit_rects.size() > 0:
		_check_hazards()
	update()
	_glow.update()

func _check_hazards() -> void:
	if player == null or not player.visible or player.dead:
		return
	var px = player.position.x
	var py = player.position.y
	for r in _hit_rects:
		if px + 5.0 > r.position.x and px - 5.0 < r.end.x and py + 7.0 > r.position.y and py - 7.0 < r.end.y:
			player.hit()
			return

func _idle_trigger_check() -> bool:
	var trig := str(p.get("trig", "zone"))
	match trig:
		"zone":
			var needs_floor := bool(p.get("need_floor", true))
			if _player_floor_in(zone) and (not needs_floor or player.on_floor or _air_ok()):
				return true
		"stand":
			if _player_floor_in(zone) and player.on_floor:
				_stand_t += get_physics_process_delta_time()
				if _stand_t >= float(p.get("stand_delay", 0.4)):
					return true
			else:
				_stand_t = 0.0
		"timer":
			if player.position.x >= zone.position.x and player.position.x <= zone.end.x:
				_stand_t += get_physics_process_delta_time()
				if _stand_t >= float(p.get("delay", 1.0)):
					return true
		"jump":
			return false
	return false

func _air_ok() -> bool:
	# traps triggered by walking zones only fire when the player is on the ground
	# (never under a mid-air player: "the trap never changes mid-jump").
	return not bool(p.get("need_floor", true))

func _tick_spike(dt: float) -> void:
	var warn := float(p.get("warn", 0.30))
	var stay := float(p.get("stay", 0.0))
	var retract := bool(p.get("retract", stay > 0.0))
	match state:
		0:
			if _idle_trigger_check():
				_warn_start()
		1:
			timer -= dt
			if timer <= 0.0:
				state = 2
				_hazard_on = true
				Snd.sfx_at("trap", _trap_center(), _cam_pos(), -4.0)
				if stay > 0.0:
					stay_t = stay
		2:
			if kind == "spike_drop" and _travel < _travel_max:
				_travel = min(_travel_max, _travel + float(p.get("speed", 300.0)) * dt)
				rect = Rect2(float(p.get("x", 0)) * TILE, float(p.get("y", 0)) * TILE + _travel, float(p.get("w", 1)) * TILE, TILE)
				_hit_rects = [rect.grow(-2.0)]
			if stay > 0.0:
				stay_t -= dt
				if stay_t <= 0.0:
					if retract:
						state = 0
						_hazard_on = false
						triggered_count += 1
					else:
						state = 3
						_hazard_on = false
						done_permanent = true
			elif stay <= 0.0 and bool(p.get("once", false)):
				state = 2

func _tick_crusher(dt: float) -> void:
	var warn := float(p.get("warn", 0.4))
	var stay := float(p.get("stay", 0.6))
	var speed := float(p.get("speed", 180.0))
	var retract := bool(p.get("retract", true))
	var base_y := float(p.get("y", 0)) * TILE
	var base_x := float(p.get("x", 0)) * TILE
	match state:
		0:
			if _idle_trigger_check():
				_warn_start()
		1:
			timer -= dt
			if timer <= 0.0:
				state = 2
				_hazard_on = true
				stay_t = stay
		2:
			if _travel < _travel_max:
				_travel = min(_travel_max, _travel + speed * dt)
			elif stay > 0.0:
				stay_t -= dt
				if stay_t <= 0.0:
					if retract:
						state = 3
						_hazard_on = false
					else:
						state = 3
						_hazard_on = false
						done_permanent = true
			rect = Rect2(base_x, base_y + _travel, float(p.get("w", 1)) * TILE, float(p.get("h", 1)) * TILE)
			hit_box = rect
			if solid != null:
				solid.position = rect.position + rect.size * 0.5
			_hit_rects = [rect.grow(-1.0)]
		3:
			if _travel > 0.0 and retract and not done_permanent:
				_travel = max(0.0, _travel - speed * 0.7 * dt)
				rect = Rect2(base_x, base_y + _travel, float(p.get("w", 1)) * TILE, float(p.get("h", 1)) * TILE)
				hit_box = rect
				if solid != null:
					solid.position = rect.position + rect.size * 0.5
				if _travel <= 0.0:
					state = 0
					done_permanent = false
					triggered_count += 1

func _tick_fake_floor(dt: float) -> void:
	var delay := float(p.get("delay", 0.28))
	var respawn := float(p.get("respawn", 2.6))
	match state:
		0:
			if _player_floor_in(zone) and (player.on_floor or kind == "fake_floor"):
				if kind == "fake_floor" and not _touching_top():
					return
				state = 1
				timer = delay
				Snd.sfx_at("warning", rect.get_center(), _cam_pos(), -12.0)
		1:
			timer -= dt
			if timer <= 0.0:
				state = 2
				stay_t = respawn
				if solid != null:
					solid.set_solid(false)
					solid.visible = false
				Snd.sfx_at("break", rect.get_center(), _cam_pos(), -6.0)
		2:
			stay_t -= dt
			if stay_t <= 0.0:
				if not _blocked_by_player():
					state = 0
					if solid != null:
						solid.set_solid(true)
						solid.visible = true

func _touching_top() -> bool:
	# only trigger when standing on / touching this block
	if player == null:
		return false
	var pr := Rect2(player.position.x - 5.0, player.position.y - 7.0, 10.0, 14.0)
	return pr.intersects(rect.grow(1.0))

func _blocked_by_player() -> bool:
	if player == null or not player.visible:
		return false
	var pr := Rect2(player.position.x - 6.0, player.position.y - 8.0, 12.0, 16.0)
	return pr.intersects(rect)

func _tick_faller(dt: float) -> void:
	var delay := float(p.get("delay", 0.3))
	var grav := 720.0
	match state:
		0:
			if player != null and player.on_floor and abs(player.position.x - rect.get_center().x) < rect.size.x * 0.5 + 9.0:
				state = 1
				timer = delay
				Snd.sfx_at("warning", rect.get_center(), _cam_pos(), -12.0)
		1:
			timer -= dt
			if timer <= 0.0:
				state = 2
				_speed = 0.0
				Snd.sfx_at("break", rect.get_center(), _cam_pos(), -8.0)
		2:
			_speed += grav * dt
			var dy := _speed * dt
			_travel += dy
			rect.position.y += dy
			_hit_rects = [rect]
			if solid != null:
				solid.position = rect.position + rect.size * 0.5
			# hazard: block crushes the player
			if _travel > 260.0:
				state = 3
				done_permanent = true
				if solid != null:
					solid.visible = false
					solid.set_solid(false)
		3:
			pass

func _tick_chaser(dt: float) -> void:
	var dirn := str(p.get("dir", "right"))
	if not _chase_on:
		if dirn == "right":
			if player.position.x / TILE >= float(p.get("trig_x", 0)):
				_chase_on = true
		else:
			if player.position.y / TILE <= float(p.get("trig_y", 0)):
				_chase_on = true
		if not _chase_on:
			return
	var maxs := float(p.get("max_speed", 95.0))
	var acc := _accel
	if level_id > 0 and Pred.fair_mode(level_id, int(rect.position.x / TILE)):
		maxs = maxs * 0.72
		acc = acc * 0.7
	_speed = min(maxs, _speed + acc * dt)
	if dirn == "right":
		var nx := rect.position.x + _speed * dt
		if nx <= _stop_col * TILE:
			rect.position.x = nx
			if _speed <= float(p.get("min_speed", 0.0)):
				pass
		_hit_rects = [rect.grow(-3.0)]
	else:
		var ny := rect.position.y - _speed * dt
		if ny >= float(p.get("stop_y", -9999)) * TILE:
			rect.position.y = ny
		_hit_rects = [rect.grow(-3.0)]

func _tick_laser_pred(dt: float) -> void:
	var warn := float(p.get("warn", 0.5))
	var fire := float(p.get("fire", 0.22))
	var cd := float(p.get("cooldown", 1.8))
	var ex := float(p.get("x", 0)) * TILE + 8.0
	var ey := float(p.get("y", 0)) * TILE + 8.0
	var dirn := str(p.get("dir", "down"))
	var length_px := float(p.get("len", 10)) * TILE
	match state:
		0:
			if _idle_trigger_check():
				state = 1
				timer = warn
				_aim_laser(ex, ey, dirn, length_px, warn)
				Snd.sfx_at("warning", Vector2(ex, ey), _cam_pos(), -4.0)
		1:
			timer -= dt
			if timer <= 0.0:
				state = 2
				timer = fire
				_hazard_on = true
				Snd.sfx_at("trap", _beam_rect.get_center(), _cam_pos(), -2.0)
		2:
			timer -= dt
			if timer <= 0.0:
				state = 3
				timer = cd
				_hazard_on = false
		3:
			timer -= dt
			if timer <= 0.0:
				if bool(p.get("repeat", false)):
					state = 0
				else:
					state = 0

func _aim_laser(ex: float, ey: float, dirn: String, length_px: float, warn: float) -> void:
	var lead := float(p.get("lead", 1.0))
	var px = player.position.x + player.vel.x * warn * lead
	var py = player.position.y + player.vel.y * warn * lead * 0.4
	var xmin := float(p.get("xmin", float(p.get("x", 0)) - 20)) * TILE
	var xmax := float(p.get("xmax", float(p.get("x", 0)) + 20)) * TILE + TILE
	match dirn:
		"down":
			_beam_x = clamp(px, xmin, xmax)
			_beam_rect = Rect2(_beam_x - 3.0, ey, 6.0, length_px)
		"up":
			_beam_x = clamp(px, xmin, xmax)
			_beam_rect = Rect2(_beam_x - 3.0, ey - length_px, 6.0, length_px)
		"left":
			_beam_y = py
			_beam_rect = Rect2(ex - length_px, _beam_y - 3.0, length_px, 6.0)
		"right":
			_beam_y = py
			_beam_rect = Rect2(ex, _beam_y - 3.0, length_px, 6.0)
	if dirn == "down" or dirn == "up":
		_hit_rects = [Rect2(_beam_rect.position.x + 1.5, _beam_rect.position.y, 3.0, _beam_rect.size.y)]
	else:
		_hit_rects = [Rect2(_beam_rect.position.x, _beam_rect.position.y + 1.5, _beam_rect.size.x, 3.0)]

func _tick_beast(dt: float) -> void:
	_chase_on = _chase_on or (player.position.x / TILE >= float(p.get("trig_x", 0)))
	if not _chase_on:
		rect = _beast_start_rect()
		_hit_rects = [rect]
		return
	if player.dead:
		return
	var bmax := float(p.get("max_speed", 62.0))
	var bacc := _accel
	if level_id > 0 and Pred.fair_mode(level_id, int(rect.position.x / TILE)):
		bmax = bmax * 0.75
		bacc = bacc * 0.75
	_speed = min(bmax, _speed + bacc * dt)
	var center := rect.position + rect.size * 0.5
	var to = player.position - center
	if to.length() > 1.0:
		center += to.normalized() * _speed * dt
	rect = Rect2(center - Vector2(7, 7), Vector2(14, 14))
	_hit_rects = [rect]

func _tick_echo_plate(dt: float) -> void:
	var on := false
	for e in echoes:
		if e != null and e.shown and e.active:
			if e.position.x > rect.position.x - 6.0 and e.position.x < rect.end.x + 6.0 and abs(e.position.y - (rect.position.y + 2.0)) < 16.0:
				on = true
				break
	if gate != null and gate.has_method("set_open"):
		if gate.open != on:
			gate.set_open(on)
			if on:
				Snd.sfx_at("button", rect.get_center(), _cam_pos(), -4.0)

func _tick_pulse(dt: float) -> void:
	var period := float(p.get("period", 1.8))
	var phase := float(p.get("phase", 0.0))
	var duty := float(p.get("duty", 0.55))
	var k := fposmod(t / period + phase, 1.0)
	var on := k < duty
	if on != _pulse_on:
		_tick_pulse_set(on)

func _tick_pulse_set(on: bool) -> void:
	_pulse_on = on
	if solid != null:
		solid.set_solid(on)
		solid.visible = on
		# warn flicker 0.15 s before vanishing
	if on == false and bool(p.get("warn_flicker", true)) and solid != null:
		pass

# ---------------------------------------------------------------- drawing
func _draw() -> void:
	match kind:
		"spike_pop":
			if state == 1:
				_draw_telegraph(rect, true)
			elif state == 2 or state == 3:
				_draw_spikes(rect, "up")
		"spike_drop":
			if state == 1:
				_draw_telegraph(rect, true)
			elif state == 2:
				_draw_spikes(rect, "down")
		"crusher":
			if state == 1:
				_draw_telegraph(rect, true)
		"fake_floor":
			if state == 1:
				_draw_telegraph(rect, false)
			elif state == 2:
				# dashed outline where the block was
				_draw_dashed(rect, Color(accent.r, accent.g, accent.b, 0.35))
		"faller":
			pass
		"chaser_wall":
			_draw_chaser()
		"laser_pred":
			_draw_laser_pred()
		"beast":
			_draw_beast()
		"echo_plate":
			_draw_plate()
		"pulse_plat":
			pass

func _draw_telegraph(r: Rect2, with_marks: bool) -> void:
	var k := 0.5 + 0.5 * sin(t * 40.0)
	var c := Color(1.0, 0.25, 0.2, 0.55 + 0.45 * k)
	_draw_dashed(r, c)
	if with_marks:
		var n := int(r.size.x / 8.0)
		for i in range(n + 1):
			var x := r.position.x + i * 8.0
			draw_line(Vector2(x, r.end.y), Vector2(x, r.end.y - 4.0 - 2.0 * k), c, 1.2)
		# warning marker
		draw_rect(Rect2(r.get_center().x - 1.5, r.position.y - 10.0, 3.0, 6.0), c, true)
		draw_rect(Rect2(r.get_center().x - 1.5, r.position.y - 3.0, 3.0, 2.0), c, true)

func _draw_dashed(r: Rect2, c: Color) -> void:
	var step := 4.0
	var x := r.position.x
	while x < r.end.x:
		draw_line(Vector2(x, r.position.y), Vector2(min(x + 2.0, r.end.x), r.position.y), c, 1.2)
		draw_line(Vector2(x, r.end.y), Vector2(min(x + 2.0, r.end.x), r.end.y), c, 1.2)
		x += step
	var y := r.position.y
	while y < r.end.y:
		draw_line(Vector2(r.position.x, y), Vector2(r.position.x, min(y + 2.0, r.end.y)), c, 1.2)
		draw_line(Vector2(r.end.x, y), Vector2(r.end.x, min(y + 2.0, r.end.y)), c, 1.2)
		y += step

func _draw_spikes(r: Rect2, d: String) -> void:
	var horiz := true
	var n := max(1, int(round(r.size.x / 8.0)))
	var step := r.size.x / float(n)
	for i in range(n):
		var x0 := r.position.x + i * step
		var p0 := Vector2(x0, r.end.y)
		var p1 := Vector2(x0 + step, r.end.y)
		var tip := Vector2(x0 + step * 0.5, r.position.y)
		draw_colored_polygon(PoolVector2Array([p0, p1, tip]), Color(accent.r * 0.5, accent.g * 0.5, accent.b * 0.5, 1.0))
		draw_polyline(PoolVector2Array([p0, tip, p1]), accent, 1.3, true)
		draw_line(p0.linear_interpolate(tip, 0.55), p1.linear_interpolate(tip, 0.55), Color(1, 1, 1, 0.85), 1.0)

func _draw_chaser() -> void:
	var dirn := str(p.get("dir", "right"))
	var r := rect
	if dirn == "right":
		draw_rect(r, Color("#1a0508"), true)
		draw_rect(r, glow_col, false, 1.6)
		# spikes along the right face
		var n := int(r.size.y / 8.0)
		for i in range(n):
			var y := r.position.y + i * 8.0
			draw_colored_polygon(PoolVector2Array([Vector2(r.end.x, y), Vector2(r.end.x, y + 8.0), Vector2(r.end.x + 7.0, y + 4.0)]), glow_col)
		# danger chevrons inside
		for i in range(int(r.size.y / 16.0)):
			var yy := r.position.y + i * 16.0 + 4.0
			draw_line(Vector2(r.position.x + 3.0, yy), Vector2(r.end.x - 3.0, yy + 7.0), Color(1, 0.4, 0.3, 0.5), 1.2)
			draw_line(Vector2(r.position.x + 3.0, yy + 14.0), Vector2(r.end.x - 3.0, yy + 7.0), Color(1, 0.4, 0.3, 0.5), 1.2)
	else:
		draw_rect(r, Color("#1a0508"), true)
		draw_rect(r, glow_col, false, 1.6)
		var n2 := int(r.size.x / 8.0)
		for i in range(n2):
			var x := r.position.x + i * 8.0
			draw_colored_polygon(PoolVector2Array([Vector2(x, r.position.y), Vector2(x + 8.0, r.position.y), Vector2(x + 4.0, r.position.y - 7.0)]), glow_col)

func _draw_laser_pred() -> void:
	var ex := float(p.get("x", 0)) * TILE + 8.0
	var ey := float(p.get("y", 0)) * TILE + 8.0
	draw_rect(Rect2(ex - 5, ey - 5, 10, 10), Color("#0a0a13"), true)
	draw_rect(Rect2(ex - 5, ey - 5, 10, 10), accent, false, 1.3)
	if state == 1:
		var k := 0.5 + 0.5 * sin(t * 36.0)
		_draw_dashed(_beam_rect, Color(1, 0.3, 0.25, 0.5 + 0.5 * k))
		draw_line(_beam_rect.position, _beam_rect.end, Color(1, 0.4, 0.3, 0.25 + 0.25 * k), 1.0)
	elif state == 2:
		draw_line(_beam_rect.position, _beam_rect.end, Color(1, 1, 1, 0.95), 4.0)
		draw_line(_beam_rect.position, _beam_rect.end, glow_col, 8.0)
		draw_circle(_beam_rect.position, 4.0, Color(1, 1, 1, 0.9))

func _draw_beast() -> void:
	var c := rect.get_center() - position
	var wob := sin(t * 9.0) * 1.5
	# shadowy diamond with eye
	draw_colored_polygon(PoolVector2Array([c + Vector2(0, -9 + wob), c + Vector2(9, 0), c + Vector2(0, 9 - wob), c + Vector2(-9, 0)]), Color("#1b0326"))
	var pts := PoolVector2Array([c + Vector2(0, -9 + wob), c + Vector2(9, 0), c + Vector2(0, 9 - wob), c + Vector2(-9, 0), c + Vector2(0, -9 + wob)])
	draw_polyline(pts, glow_col, 1.5, true)
	draw_circle(c + Vector2(0, wob * 0.3), 2.2, Color(1, 1, 1, 0.9))

func _draw_plate() -> void:
	var r := rect
	var on := false
	if gate != null:
		on = gate.open
	var c := accent if on else Color(0.55, 0.58, 0.68)
	draw_rect(r, Color("#0a0a13"), true)
	draw_rect(r, c, false, 1.4)
	draw_line(Vector2(r.position.x + 3, r.position.y - 3), Vector2(r.end.x - 3, r.position.y - 3), c, 2.0)

func _draw_glow() -> void:
	match kind:
		"spike_pop", "spike_drop":
			if state == 1:
				var k := 0.5 + 0.5 * sin(t * 40.0)
				Fx.glow_wide(_glow, rect.get_center(), Vector2(rect.size.x + 26, rect.size.y + 22), Color(1, 0.3, 0.2), 0.25 + 0.25 * k)
			elif state == 2:
				Fx.glow_wide(_glow, rect.get_center(), Vector2(rect.size.x + 22, rect.size.y + 20), glow_col, 0.35)
		"crusher":
			Fx.glow_wide(_glow, rect.get_center(), rect.size + Vector2(26, 26), glow_col, 0.28)
			if state == 1:
				_draw_warn_glow(rect)
		"fake_floor":
			if state == 1:
				_draw_warn_glow(rect)
		"faller":
			if state == 1:
				_draw_warn_glow(rect)
		"chaser_wall":
			Fx.glow_wide(_glow, rect.get_center(), rect.size + Vector2(40, 40), glow_col, 0.3)
		"laser_pred":
			if state == 2:
				var c := _beam_rect.get_center()
				_glow.draw_line(_beam_rect.position, _beam_rect.end, Color(glow_col.r, glow_col.g, glow_col.b, 0.6), 20.0)
				Fx.glow(_glow, c, max(_beam_rect.size.x, _beam_rect.size.y) * 0.5, glow_col, 0.4)
			elif state == 1:
				Fx.glow(_glow, _beam_rect.get_center(), 10.0, glow_col, 0.4)
		"beast":
			Fx.glow(_glow, rect.get_center() - position, 20.0, glow_col, 0.65)
		"echo_plate":
			Fx.glow_wide(_glow, rect.get_center() - position, Vector2(rect.size.x + 20, 24), glow_col, 0.25)
		"pulse_plat":
			if _pulse_on:
				Fx.glow_wide(_glow, rect.get_center() - position, rect.size + Vector2(22, 22), glow_col, 0.22)

func _draw_warn_glow(r: Rect2) -> void:
	var k := 0.5 + 0.5 * sin(t * 36.0)
	Fx.glow_wide(_glow, r.get_center() - position, r.size + Vector2(30, 30), Color(1, 0.3, 0.2), 0.2 + 0.25 * k)
