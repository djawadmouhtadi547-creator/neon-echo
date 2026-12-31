extends KinematicBody2D
# ----------------------------------------------------------------------------
# Player — Silk-song style agility: variable jump, coyote time, jump buffer,
# squash & stretch, plus unlockable Dash / Wall jump / Double jump / Grapple
# and a short "echo pulse" used in boss fights and against capsules.
# ----------------------------------------------------------------------------
signal died
signal respawned
signal jumped(kind)
signal dashed(dirv)
signal landed(power)
signal attacked(pos, dirv)
signal grappled(pos)

const Fx = preload("res://scripts/fx/Fx.gd")

const W := 10.0
const H := 14.0
const MAX_RUN := 132.0
const ACCEL := 1500.0
const AIR_ACCEL := 1050.0
const FRICTION := 1700.0
const AIR_FRICTION := 380.0
const GRAV := 1150.0
const MAX_FALL := 430.0
const JUMP_V := 352.0
const JUMP_CUT := 0.42
const COYOTE := 0.10
const JUMP_BUFFER := 0.12
const DASH_SPEED := 310.0
const DASH_TIME := 0.13
const DASH_CD := 0.42
const WALL_JUMP_V := 345.0
const WALL_JUMP_PUSH := 200.0
const WALL_SLIDE := 78.0
const DJUMP_V := 320.0
const GRAPPLE_RANGE := 132.0
const GRAPPLE_SPEED := 430.0
const GRAPPLE_TIME := 0.42
const GRAPPLE_BOOST := 250.0
const ATTACK_CD := 0.30
const ATTACK_TIME := 0.14
const PULSE_REACH := 26.0

var abilities := {"dash": false, "wall_jump": false, "double_jump": false, "grapple": false}
var gravity_dir := Vector2(0, 1)
var control_rotation := 0.0
var invert_controls := false
var ext_force := Vector2.ZERO
var facing := 1
var control_enabled := true
var dead := false
var invuln := 0.0
var color := Color("#7DD3FF")
var trail_color := Color("#39A8FF")

var _col: CollisionShape2D
var _glow: Node2D

# runtime
var vel := Vector2.ZERO
var on_floor := false
var _was_floor := false
var coyote := 0.0
var jump_buf := 0.0
var jumping := false
var air_dash_ok := true
var double_ok := false
var dash_t := 0.0
var dash_cd := 0.0
var dash_vec := Vector2.ZERO
var attack_cd := 0.0
var attack_t := 0.0
var attack_dir := Vector2.RIGHT
var grappling := false
var grapple_pos := Vector2.ZERO
var grapple_t := 0.0
var wall_dir := 0
var wall_sliding := false
var lock_t := 0.0
var squash := Vector2(1, 1)
var trail: Array = []
var ghosts: Array = []
var _trail_tick := 0
var exhaust := 0.0
var echo_phase := 0.0
var pulse_targets: Array = []   # filled by Level; objects hit by the pulse

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	_col = CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.extents = Vector2(W * 0.5, H * 0.5)
	_col.shape = sh
	add_child(_col)
	_glow = Node2D.new()
	_glow.material = Fx.ADD
	add_child(_glow)
	_glow.connect("draw", self, "_draw_glow")
	connect("landed", self, "_on_landed_fx")

func _on_landed_fx(power: float) -> void:
	squash = Vector2(1.0 + 0.28 * power, 1.0 - 0.28 * power)

func axis_right() -> Vector2:
	return Vector2(cos(control_rotation), sin(control_rotation))

func set_gravity(g: Vector2) -> void:
	gravity_dir = g.normalized()
	vel = Vector2.ZERO
	dash_t = 0.0
	grappling = false
	jumping = false

func set_abilities(list: Array) -> void:
	for k in abilities.keys():
		abilities[k] = list.has(k)
	double_ok = abilities["double_jump"]

func reset_at(pos: Vector2, keep_time: bool = false) -> void:
	position = pos
	vel = Vector2.ZERO
	dead = false
	invuln = 0.55
	jumping = false
	coyote = 0.0
	jump_buf = 0.0
	dash_t = 0.0
	dash_cd = 0.0
	attack_t = 0.0
	attack_cd = 0.0
	grappling = false
	wall_dir = 0
	wall_sliding = false
	lock_t = 0.0
	squash = Vector2(1.0, 1.0)
	trail.clear()
	ghosts.clear()
	air_dash_ok = true
	double_ok = abilities["double_jump"]
	control_enabled = true
	ext_force = Vector2.ZERO
	invert_controls = false
	visible = true
	update()
	if _glow:
		_glow.update()
	emit_signal("respawned")

func hit() -> bool:
	if dead or invuln > 0.0:
		return false
	kill()
	return true

func kill() -> void:
	if dead:
		return
	dead = true
	control_enabled = false
	grappling = false
	dash_t = 0.0
	emit_signal("died")

func _physics_process(dt: float) -> void:
	if dead:
		return
	if invuln > 0.0:
		invuln -= dt
	if dash_cd > 0.0:
		dash_cd -= dt
	if attack_cd > 0.0:
		attack_cd -= dt
	if attack_t > 0.0:
		attack_t -= dt
	if lock_t > 0.0:
		lock_t -= dt
	if exhaust > 0.0:
		exhaust -= dt
	var ef := ext_force
	ext_force = Vector2.ZERO
	var g := gravity_dir
	var up := -g
	var R := axis_right()
	var ix := 0.0
	var jump_pressed := false
	var jump_held := false
	var dash_pressed := false
	var attack_pressed := false
	var grapple_pressed := false
	var grapple_held := false
	if control_enabled:
		ix = Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
		if abs(ix) < 0.25:
			ix = 0.0
		if invert_controls:
			ix = -ix
		jump_pressed = Input.is_action_just_pressed("jump")
		jump_held = Input.is_action_pressed("jump")
		dash_pressed = Input.is_action_just_pressed("dash")
		attack_pressed = Input.is_action_just_pressed("attack")
		grapple_pressed = Input.is_action_just_pressed("grapple")
		grapple_held = Input.is_action_pressed("grapple")

	on_floor = is_on_floor()

	# ---------------- grapple state
	if grappling:
		grapple_t += dt
		var to := grapple_pos - global_position
		if grapple_t > GRAPPLE_TIME or not grapple_held or to.length() < 9.0:
			grappling = false
			var vx0 := vel.dot(R)
			var vg0 := vel.dot(g)
			if to.length() < 9.0:
				vg0 = min(vg0, -GRAPPLE_BOOST)
			vel = R * vx0 + g * vg0
		else:
			vel = to.normalized() * GRAPPLE_SPEED
			vel = move_and_slide(vel, up)
			_post_move(dt)
			return

	# ---------------- dash state
	if dash_t > 0.0:
		dash_t -= dt
		vel = dash_vec * DASH_SPEED
		ghosts.append([position, 0.20, facing, _glow.rotation if false else 0.0])
		vel = move_and_slide(vel, up)
		if dash_t <= 0.0:
			vel = dash_vec * MAX_RUN * 0.82
		_post_move(dt)
		return

	# ---------------- normal movement
	var vx := vel.dot(R)
	var vg := vel.dot(g)
	var accel := ACCEL if on_floor else AIR_ACCEL
	var fric := FRICTION if on_floor else AIR_FRICTION

	if ix != 0.0:
		if lock_t <= 0.0 or true:
			facing = 1 if ix > 0.0 else -1
		vx = move_toward(vx, ix * MAX_RUN, accel * dt)
	else:
		vx = move_toward(vx, 0.0, fric * dt)

	# coyote / jump buffer timers
	if on_floor:
		coyote = COYOTE
		air_dash_ok = true
		double_ok = abilities["double_jump"]
		if not _was_floor:
			pass
	else:
		coyote = max(0.0, coyote - dt)
	if jump_pressed:
		jump_buf = JUMP_BUFFER
	else:
		jump_buf = max(0.0, jump_buf - dt)

	# wall detection from last slide collisions
	wall_dir = 0
	wall_sliding = false
	if not on_floor:
		for i in range(get_slide_count()):
			var col = get_slide_collision(i)
			if col == null:
				continue
			var n: Vector2 = col.normal
			if abs(n.dot(g)) < 0.4 and abs(n.dot(R)) > 0.75:
				wall_dir = 1 if n.dot(R) > 0.0 else -1
				break

	# external force (wind zones)
	vx += ef.dot(R) * dt
	vg += ef.dot(g) * dt
	# gravity
	vg += GRAV * dt
	if vg > MAX_FALL:
		vg = MAX_FALL
	if wall_dir != 0 and abilities["wall_jump"] and ix * wall_dir < 0.0 and vg > 0.0:
		wall_sliding = true
		vg = min(vg, WALL_SLIDE)

	# jumping
	if jump_buf > 0.0 and lock_t <= 0.0:
		if coyote > 0.0:
			vg = -JUMP_V
			coyote = 0.0
			jump_buf = 0.0
			jumping = true
			squash = Vector2(0.78, 1.26)
			emit_signal("jumped", "ground")
		elif wall_dir != 0 and abilities["wall_jump"] and not on_floor:
			vg = -WALL_JUMP_V
			vx = float(wall_dir) * WALL_JUMP_PUSH
			facing = wall_dir
			jump_buf = 0.0
			jumping = true
			lock_t = 0.11
			wall_dir = 0
			wall_sliding = false
			squash = Vector2(0.8, 1.24)
			emit_signal("jumped", "wall")
		elif not on_floor and abilities["double_jump"] and double_ok:
			vg = -DJUMP_V
			double_ok = false
			jump_buf = 0.0
			jumping = true
			squash = Vector2(0.8, 1.24)
			exhaust = 0.25
			emit_signal("jumped", "double")
	# variable jump height
	if jumping:
		if vg >= 0.0:
			jumping = false
		elif not jump_held or not control_enabled:
			if vg < -JUMP_V * JUMP_CUT:
				vg = -JUMP_V * JUMP_CUT
			jumping = false

	# dash trigger
	if dash_pressed and abilities["dash"] and dash_cd <= 0.0 and (on_floor or air_dash_ok):
		var dd := ix if ix != 0.0 else float(facing)
		if dd == 0.0:
			dd = 1.0
		facing = 1 if dd > 0.0 else -1
		dash_vec = R * sign(dd)
		dash_t = DASH_TIME
		dash_cd = DASH_CD
		jumping = false
		if not on_floor:
			air_dash_ok = false
		emit_signal("dashed", dash_vec)
		_sfx("dash")
		ghosts.append([position, 0.20, facing, 0.0])
		vel = dash_vec * DASH_SPEED
		vel = move_and_slide(vel, up)
		_post_move(dt)
		return

	# pulse attack
	if attack_pressed and attack_cd <= 0.0 and lock_t <= 0.0:
		attack_cd = ATTACK_CD
		attack_t = ATTACK_TIME
		attack_dir = R * float(facing)
		emit_signal("attacked", position + attack_dir * PULSE_REACH * 0.9, attack_dir)
		_sfx("dash", -6.0, 1.5)

	# grapple trigger
	if grapple_pressed and abilities["grapple"] and not grappling:
		var anchor = _find_anchor(R, up)
		if anchor != null:
			grappling = true
			grapple_pos = anchor.global_position
			grapple_t = 0.0
			jumping = false
			emit_signal("grappled", grapple_pos)
			_sfx("grapple")

	vel = R * vx + g * vg
	vel = move_and_slide(vel, up)

	# landing
	on_floor = is_on_floor()
	if on_floor and not _was_floor:
		var power := clamp(vg / MAX_FALL, 0.0, 1.0)
		if power > 0.25:
			emit_signal("landed", power)
			_sfx("land", -4.0 + power * 4.0, 0.9 + power * 0.3)
	_post_move(dt)

func _post_move(dt: float) -> void:
	_was_floor = is_on_floor()
	# trail
	_trail_tick += 1
	if _trail_tick % 2 == 0:
		trail.append(position)
		if trail.size() > 14:
			trail.pop_front()
	# ghosts decay
	var i := 0
	while i < ghosts.size():
		ghosts[i][1] -= dt
		if ghosts[i][1] <= 0.0:
			ghosts.remove(i)
		else:
			i += 1
	# squash relax
	squash = squash.linear_interpolate(Vector2(1, 1), clamp(dt * 13.0, 0.0, 1.0))
	update()
	if _glow:
		_glow.update()

func _find_anchor(R: Vector2, up: Vector2):
	if not is_inside_tree():
		return null
	var best = null
	var best_score := 1e9
	for n in get_tree().get_nodes_in_group("grapple_point"):
		var d: Vector2 = n.global_position - global_position
		var dist := d.length()
		if dist > GRAPPLE_RANGE or dist < 10.0:
			continue
		var dn := d / dist
		# prefer points above and ahead of the player
		var bias := 0.0
		if dn.dot(up) > 0.2:
			bias -= 18.0
		if dn.dot(R * float(facing)) > 0.2:
			bias -= 14.0
		var score := dist + bias
		if score < best_score:
			best_score = score
			best = n
	return best

func _sfx(name: String, extra: float = 0.0, pitch: float = 1.0) -> void:
	Snd.sfx(name, extra, pitch)

func _draw() -> void:
	# body (squash & stretch anchored at the feet: shift so bottom stays put)
	draw_set_transform(Vector2(0, 0), 0.0, squash)
	var c := color
	if invuln > 0.0 and int(invuln * 20.0) % 2 == 0:
		c = Color(1, 1, 1, 0.85)
	draw_rect(Rect2(-W * 0.5, -H * 0.5, W, H), c, true)
	# inner core highlight
	draw_rect(Rect2(-W * 0.5 + 2.0, -H * 0.5 + 2.0, W - 4.0, H - 4.0), Color(0.85, 0.96, 1.0, 0.55), true)
	# visor / eye toward facing
	var vxp := (W * 0.5 - 4.2) if facing > 0 else (-W * 0.5 + 0.8)
	draw_rect(Rect2(vxp, -2.8, 3.4, 5.6), Color(0.05, 0.07, 0.16, 0.95), true)
	var eye_x := (W * 0.5 - 3.2) if facing > 0 else (-W * 0.5 + 1.4)
	draw_rect(Rect2(eye_x, -1.5, 2.0, 3.0), Color(0.95, 0.99, 1.0, 1.0), true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1, 1))

func _draw_glow() -> void:
	# aura
	Fx.glow(_glow, Vector2.ZERO, 22.0, trail_color, 0.30)
	# trail polyline
	var n := trail.size()
	if n >= 2:
		var prev: Vector2 = trail[n - 1] - position
		for i in range(n - 2, -1, -1):
			var p: Vector2 = trail[i] - position
			var k := float(i) / float(n)
			var w := 1.0 + k * 4.0
			_glow.draw_line(p, prev, Color(trail_color.r, trail_color.g, trail_color.b, 0.10 + k * 0.35), w, true)
			prev = p
	# dash ghosts
	for gh in ghosts:
		var k2: float = clamp(gh[1] / 0.20, 0.0, 1.0)
		var gp: Vector2 = gh[0] - position
		_glow.draw_rect(Rect2(gp - Vector2(W * 0.5, H * 0.5), Vector2(W, H)), Color(trail_color.r, trail_color.g, trail_color.b, 0.45 * k2), true)
	# pulse arc
	if attack_t > 0.0:
		var k3 := attack_t / ATTACK_TIME
		var tip := attack_dir * (PULSE_REACH * (1.15 - 0.35 * k3))
		Fx.glow(_glow, tip, 16.0 + 8.0 * k3, Color(0.85, 0.98, 1.0), 0.65 * k3)
		_glow.draw_line(tip - Vector2(-attack_dir.y, attack_dir.x) * 9.0, tip + Vector2(-attack_dir.y, attack_dir.x) * 9.0, Color(1, 1, 1, 0.8 * k3), 2.0, true)
	# grapple rope
	if grappling:
		var to := grapple_pos - position
		_glow.draw_line(Vector2.ZERO, to, Color(0.55, 0.95, 1.0, 0.7), 1.5, true)
		Fx.glow(_glow, to, 10.0, Color(0.6, 0.95, 1.0), 0.7)
	# wall slide sparks cue
	if wall_sliding and wall_dir != 0:
		var wp := axis_right() * float(wall_dir) * (W * 0.5 + 1.0)
		Fx.glow(_glow, wp, 6.0, Color(1.0, 0.95, 0.7), 0.5)
	# exhaustion puff ring (after double jump)
	if exhaust > 0.0:
		var k4 := 1.0 - exhaust / 0.25
		Fx.glow(_glow, Vector2(0, H * 0.5), 8.0 + 8.0 * k4, Color(0.7, 0.9, 1.0), 0.35 * (1.0 - k4))
