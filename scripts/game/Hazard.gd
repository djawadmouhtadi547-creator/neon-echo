extends Area2D
# Hazards: striped spikes, moving saws and timed lasers. Area2D on mask 2 (player).
const Fx = preload("res://scripts/fx/Fx.gd")

var kind := "spikes"
var accent := Color("#FFE600")
var glow_col := Color("#FF3B30")
var rect := Rect2()
var dirn := "up"
var radius := 7.0
var path: Array = []
var speed := 60.0
var laser_on_t := 0.9
var laser_off_t := 1.3
var laser_phase := 0.0
var laser_len := 64.0
var laser_w := 4.0
var laser_on := false
var t := 0.0
var active_now := true
var disabled := false
var damage := 1
var _path_i := 0
var _path_dir := 1
var _glow: Node2D
var _shape: CollisionShape2D
var _warn_flash := 0.0

func _make_glow() -> void:
	_glow = Node2D.new()
	_glow.material = Fx.ADD
	add_child(_glow)
	_glow.connect("draw", self, "_draw_glow")

func setup_spikes(px_rect: Rect2, d: String, a_c: Color, g_c: Color) -> void:
	kind = "spikes"
	dirn = d
	accent = a_c
	glow_col = g_c
	position = px_rect.position + px_rect.size * 0.5
	rect = Rect2(-px_rect.size * 0.5, px_rect.size)
	collision_layer = 0
	collision_mask = 2
	monitoring = true
	monitorable = false
	_shape = CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.extents = Vector2(rect.size.x * 0.5 - 2.0, rect.size.y * 0.5 - 3.0)
	_shape.shape = sh
	add_child(_shape)
	_make_glow()
	update()
	_glow.update()

func setup_saw(center_px: Vector2, r: float, path_px: Array, spd: float, a_c: Color, g_c: Color) -> void:
	kind = "saw"
	accent = a_c
	glow_col = g_c
	radius = r
	path = path_px
	speed = spd
	position = center_px
	collision_layer = 0
	collision_mask = 2
	monitoring = true
	monitorable = false
	_shape = CollisionShape2D.new()
	var sh := CircleShape2D.new()
	sh.radius = max(3.0, r - 1.5)
	_shape.shape = sh
	add_child(_shape)
	_make_glow()
	update()
	_glow.update()

func setup_laser(origin_px: Vector2, d: String, length_px: float, on_t: float, off_t: float, phase_t: float, a_c: Color, g_c: Color) -> void:
	kind = "laser"
	dirn = d
	accent = a_c
	glow_col = g_c
	laser_len = length_px
	laser_on_t = max(0.15, on_t)
	laser_off_t = max(0.15, off_t)
	laser_phase = phase_t
	laser_w = 6.0
	position = origin_px
	collision_layer = 0
	collision_mask = 2
	monitoring = false
	monitorable = false
	var sz := Vector2(laser_len, laser_w)
	if d == "up" or d == "down":
		sz = Vector2(laser_w, laser_len)
	_shape = CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.extents = sz * 0.5
	_shape.shape = sh
	_shape.position = _laser_offset(d, laser_len)
	add_child(_shape)
	_make_glow()
	update()
	_glow.update()

func _laser_offset(d: String, ln: float) -> Vector2:
	match d:
		"down": return Vector2(0, ln * 0.5)
		"up": return Vector2(0, -ln * 0.5)
		"right": return Vector2(ln * 0.5, 0)
		"left": return Vector2(-ln * 0.5, 0)
	return Vector2.ZERO

func reset_state() -> void:
	t = 0.0
	active_now = true
	if kind == "saw" and path.size() > 0:
		_path_i = 0
		_path_dir = 1
		position = path[0]
		update()
		if _glow:
			_glow.update()

func disable(on: bool) -> void:
	disabled = on
	if on:
		monitoring = false

func _physics_process(dt: float) -> void:
	if disabled:
		return
	t += dt
	match kind:
		"spikes":
			_check_hit()
		"saw":
			if path.size() >= 2:
				var target: Vector2 = path[_path_i]
				var d := target - position
				var step := speed * dt
				if d.length() <= step:
					position = target
					_path_i += _path_dir
					if _path_i >= path.size():
						_path_i = path.size() - 2
						_path_dir = -1
					elif _path_i < 0:
						_path_i = 1
						_path_dir = 1
				else:
					position += d.normalized() * step
			_check_hit()
			update()
			_glow.update()
		"laser":
			var total := laser_on_t + laser_off_t
			var local := fposmod(t + laser_phase, total)
			var on := local < laser_on_t
			var warn := local > total - 0.32
			if on != laser_on:
				laser_on = on
				monitoring = on
			if warn and not on and _warn_flash <= 0.0:
				_warn_flash = 0.0001
				if is_inside_tree():
					Snd.sfx_at("warning", global_position, _cam_pos(), -8.0)
			if laser_on:
				_check_hit()
			update()
			_glow.update()

func _cam_pos() -> Vector2:
	var vp = get_viewport()
	if vp:
		return vp.get_camera_position() if vp.has_method("get_camera_position") else global_position
	return global_position

func _check_hit() -> void:
	for b in get_overlapping_bodies():
		if b.has_method("hit"):
			b.hit()

func _draw() -> void:
	if kind == "spikes":
		_draw_spikes()
	elif kind == "saw":
		_draw_saw()
	elif kind == "laser":
		_draw_laser()

func _draw_spikes() -> void:
	var r := rect
	var horiz := dirn == "up" or dirn == "down"
	var total := r.size.x if horiz else r.size.y
	var n := max(1, int(round(total / 8.0)))
	var step := total / float(n)
	var col_base := Color(accent.r * 0.55, accent.g * 0.55, accent.b * 0.55, 1.0)
	var edge := Color(1, 1, 1, 0.9)
	for i in range(n):
		var p0: Vector2
		var p1: Vector2
		var tip: Vector2
		match dirn:
			"up":
				var x0 := r.position.x + i * step
				p0 = Vector2(x0, r.end.y)
				p1 = Vector2(x0 + step, r.end.y)
				tip = Vector2(x0 + step * 0.5, r.position.y)
			"down":
				var x1 := r.position.x + i * step
				p0 = Vector2(x1, r.position.y)
				p1 = Vector2(x1 + step, r.position.y)
				tip = Vector2(x1 + step * 0.5, r.end.y)
			"left":
				var y0 := r.position.y + i * step
				p0 = Vector2(r.end.x, y0)
				p1 = Vector2(r.end.x, y0 + step)
				tip = Vector2(r.position.x, y0 + step * 0.5)
			"right":
				var y1 := r.position.y + i * step
				p0 = Vector2(r.position.x, y1)
				p1 = Vector2(r.position.x, y1 + step)
				tip = Vector2(r.end.x, y1 + step * 0.5)
		draw_colored_polygon(PoolVector2Array([p0, p1, tip]), col_base)
		draw_polyline(PoolVector2Array([p0, tip, p1]), accent, 1.4, true)
		# stripes
		var mid := (p0 + p1) * 0.5
		var a1 := p0.linear_interpolate(tip, 0.55)
		var a2 := p1.linear_interpolate(tip, 0.55)
		draw_line(a1, a2, edge, 1.0, true)
		draw_line(mid.linear_interpolate(tip, 0.15), mid.linear_interpolate(tip, 0.85), Color(accent.r, accent.g, accent.b, 0.55), 1.0, true)

func _draw_saw() -> void:
	var rot := t * 9.0
	var col := Color(accent.r, accent.g, accent.b, 1.0)
	var pts := PoolVector2Array()
	var teeth := 9
	for i in range(teeth * 2):
		var a := rot + TAU * float(i) / float(teeth * 2)
		var rr := radius if i % 2 == 0 else radius * 0.72
		pts.append(Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(pts, Color(accent.r * 0.35, accent.g * 0.35, accent.b * 0.35, 1.0))
	pts.append(pts[0])
	draw_polyline(pts, col, 1.3, true)
	draw_circle(Vector2.ZERO, radius * 0.28, Color(1, 1, 1, 0.75))

func _draw_laser() -> void:
	# emitter housing
	var em := Rect2(-4, -4, 8, 8)
	draw_rect(em, Color("#0a0a13"), true)
	draw_rect(em, accent, false, 1.2)
	if laser_on:
		draw_circle(Vector2.ZERO, 2.2, Color(1, 1, 1, 0.95))

func _draw_glow() -> void:
	if kind == "spikes":
		var r := rect
		Fx.glow_wide(_glow, Vector2.ZERO, Vector2(r.size.x + 26.0, r.size.y + 22.0), glow_col, 0.20)
		# red halo along spikes
		var horiz := dirn == "up" or dirn == "down"
		if horiz:
			var y := r.position.y if dirn == "down" else r.end.y
			_glow.draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(glow_col.r, glow_col.g, glow_col.b, 0.45), 3.0)
		else:
			var x := r.position.x if dirn == "left" else r.end.x
			_glow.draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(glow_col.r, glow_col.g, glow_col.b, 0.45), 3.0)
	elif kind == "saw":
		Fx.glow(_glow, Vector2.ZERO, radius + 12.0, glow_col, 0.65)
		Fx.glow(_glow, Vector2.ZERO, radius * 0.8, accent, 0.35)
	elif kind == "laser":
		# warning pre-glow
		var total := laser_on_t + laser_off_t
		var local := fposmod(t + laser_phase, total)
		var warn := local > total - 0.32 and not laser_on
		if laser_on:
			var off := _laser_offset(dirn, laser_len)
			_glow.draw_line(Vector2.ZERO, off * 2.0, Color(glow_col.r, glow_col.g, glow_col.b, 0.5), laser_w * 2.6 + 6.0, true)
			_glow.draw_line(Vector2.ZERO, off * 2.0, Color(1, 1, 1, 0.95), laser_w, true)
			Fx.glow(_glow, off * 2.0, 12.0, glow_col, 0.45)
		elif warn:
			var k := 1.0 - (total - local) / 0.32
			var off2 := _laser_offset(dirn, laser_len) * 2.0
			var flick := 0.25 + 0.55 * abs(sin(t * 42.0))
			_glow.draw_line(Vector2.ZERO, off2, Color(glow_col.r, glow_col.g, glow_col.b, flick * 0.55), 1.5 + k, true)
			Fx.glow(_glow, off2, 8.0, glow_col, flick * 0.6)
		else:
			var off3 := _laser_offset(dirn, laser_len) * 2.0
			_glow.draw_line(Vector2.ZERO, off3, Color(glow_col.r, glow_col.g, glow_col.b, 0.08), 1.0)
