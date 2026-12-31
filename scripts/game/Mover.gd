extends KinematicBody2D
# Moving platform / spinner / elevator / conveyor.
const Fx = preload("res://scripts/fx/Fx.gd")

var box := Rect2()
var accent := Color("#FFE600")
var glow_col := Color("#FF3B30")
var kind := "platform"      # platform | spinner | conveyor
var from_pos := Vector2.ZERO
var to_pos := Vector2.ZERO
var period := 2.2
var mode := "pingpong"      # pingpong | loop | trig | once
var triggered := false
var retriggerable := false
var hold := 0.0
var hold_t := 0.0
var speed := 70.0
var belt := 0.0
var wait_btn := ""
var t := 0.0
var _state := 0             # trig: 0 wait, 1 going, 2 holding, 3 returning
var spin_pivot := Vector2.ZERO
var spin_radius := 30.0
var spin_len := 32.0
var spin_speed := 0.9
var spin_angle := 0.0
var _glow: Node2D
var _shape: CollisionShape2D
var start_from := Vector2.ZERO
var start_to := Vector2.ZERO
var start_spin_angle := 0.0
var player_ref = null

func setup_platform(px_rect: Rect2, a_c: Color, g_c: Color, move_to: Vector2, per: float, md: String) -> void:
	position = px_rect.position + px_rect.size * 0.5
	box = Rect2(-px_rect.size * 0.5, px_rect.size)
	accent = a_c
	glow_col = g_c
	kind = "platform"
	from_pos = position
	to_pos = move_to
	period = max(0.2, per)
	mode = md
	start_from = from_pos
	start_to = to_pos
	_init_shape(px_rect.size)

func setup_spinner(center: Vector2, length_px: float, a_c: Color, g_c: Color, pivot: Vector2, radius_px: float, spd: float, ang0: float) -> void:
	accent = a_c
	glow_col = g_c
	kind = "spinner"
	spin_len = length_px
	spin_pivot = pivot
	spin_radius = radius_px
	spin_speed = spd
	spin_angle = ang0
	start_spin_angle = ang0
	box = Rect2(-Vector2(length_px * 0.5, 3.0), Vector2(length_px, 6.0))
	position = spin_pivot + Vector2(cos(spin_angle), sin(spin_angle)) * spin_radius
	rotation = spin_angle + PI * 0.5
	_init_shape(Vector2(length_px, 6.0))

func setup_conveyor(px_rect: Rect2, a_c: Color, g_c: Color, belt_speed: float) -> void:
	position = px_rect.position + px_rect.size * 0.5
	box = Rect2(-px_rect.size * 0.5, px_rect.size)
	accent = a_c
	glow_col = g_c
	kind = "conveyor"
	belt = belt_speed
	from_pos = position
	start_from = from_pos
	_init_shape(px_rect.size)

func _init_shape(size: Vector2) -> void:
	collision_layer = 1
	collision_mask = 0
	_shape = CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.extents = size * 0.5
	_shape.shape = sh
	add_child(_shape)
	_glow = Node2D.new()
	_glow.material = Fx.ADD
	add_child(_glow)
	_glow.connect("draw", self, "_draw_glow")
	update()
	_glow.update()

func trigger(wait_time: float = 0.0) -> void:
	if mode == "trig" or mode == "once":
		if _state == 0:
			_state = 1
			hold_t = wait_time
			triggered = true

func reset_state() -> void:
	t = 0.0
	_state = 0
	triggered = false
	if kind == "spinner":
		spin_angle = start_spin_angle
		position = spin_pivot + Vector2(cos(spin_angle), sin(spin_angle)) * spin_radius
		rotation = spin_angle + PI * 0.5
	else:
		position = start_from
		to_pos = start_to

func _physics_process(dt: float) -> void:
	if kind == "conveyor":
		return
	t += dt
	if mode == "trig" and wait_btn == "" and _state == 0 and player_ref != null and is_instance_valid(player_ref):
		var px = player_ref.position
		if abs(px.x - position.x) < box.size.x * 0.5 + 4.0 and px.y > position.y - 11.0 and px.y < position.y + 16.0 and player_ref.on_floor:
			trigger(0.2)
	var target := position
	if kind == "spinner":
		spin_angle += spin_speed * dt
		target = spin_pivot + Vector2(cos(spin_angle), sin(spin_angle)) * spin_radius
		rotation = spin_angle + PI * 0.5
		var v := (target - position) / dt
		move_and_slide(v)
		update()
		_glow.update()
		return
	match mode:
		"pingpong":
			var ph := fposmod(t, period * 2.0)
			var k := ph / period if ph <= period else 2.0 - ph / period
			target = start_from.linear_interpolate(start_to, clamp(k, 0.0, 1.0))
		"loop":
			var k2 := fposmod(t, period) / period
			target = start_from.linear_interpolate(start_to, k2)
		"trig", "once":
			if _state == 1:
				if hold_t > 0.0:
					hold_t -= dt
				else:
					var d := start_to - position
					if d.length() <= speed * dt + 0.5:
						target = start_to
						_state = 2
						hold_t = hold
					else:
						target = position + d.normalized() * speed * dt
			elif _state == 2:
				hold_t -= dt
				if hold_t <= 0.0 and mode == "trig":
					_state = 3
			elif _state == 3:
				var d2 := start_from - position
				if d2.length() <= speed * dt + 0.5:
					target = start_from
					_state = 0
					triggered = false
				else:
					target = position + d2.normalized() * speed * dt
			target = target
	var vel := (target - position) / dt
	move_and_slide(vel)
	update()
	_glow.update()

func _draw() -> void:
	var r := box
	draw_rect(r, Color("#0a0a13"), true)
	draw_rect(r, accent, false, 1.5)
	draw_rect(r.grow(-2.5), Color(accent.r, accent.g, accent.b, 0.4), false, 1.0)
	if kind == "conveyor":
		# chevrons along the belt
		var dirn := 1.0 if belt > 0.0 else -1.0
		var off := fposmod(t * abs(belt) * 0.0 + t * 30.0 * dirn, 10.0)
		var x := r.position.x + 4.0 + off
		while x < r.end.x - 3.0:
			draw_line(Vector2(x, -2.0), Vector2(x + 3.0 * dirn, 0.0), Color(accent.r, accent.g, accent.b, 0.8), 1.0)
			draw_line(Vector2(x + 3.0 * dirn, 0.0), Vector2(x, 2.0), Color(accent.r, accent.g, accent.b, 0.8), 1.0)
			x += 10.0
	if kind == "spinner":
		draw_circle(Vector2.ZERO, 3.0, accent)

func _draw_glow() -> void:
	Fx.glow_wide(_glow, Vector2.ZERO, Vector2(box.size.x * 1.5 + 18.0, box.size.y * 2.0 + 18.0), glow_col, 0.14)
	_glow.draw_rect(box.grow(1.5), Color(glow_col.r, glow_col.g, glow_col.b, 0.42), false, 2.5)
	if kind == "spinner":
		Fx.glow(_glow, Vector2.ZERO, 9.0, glow_col, 0.6)
