extends Reference
# WorldPieces — small self-drawing entities used by Level.
# Usage: const WP = preload("res://scripts/game/WorldPieces.gd"); WP.Gem.new()

# --------------------------------------------------------------------------- Gem
class Gem:
	extends Area2D
	signal picked
	const Fx = preload("res://scripts/fx/Fx.gd")
	var accent := Color("#FFE600")
	var glow_col := Color("#FF3B30")
	var collected := false
	var t := 0.0
	var _glow: Node2D
	var big := false

	func setup(pos_px: Vector2, a_c: Color, g_c: Color, is_big: bool = false) -> void:
		accent = a_c
		glow_col = g_c
		big = is_big
		position = pos_px
		collision_layer = 0
		collision_mask = 2
		monitoring = true
		monitorable = false
		var sh := CollisionShape2D.new()
		var cs := CircleShape2D.new()
		cs.radius = 9.0 if not big else 12.0
		sh.shape = cs
		add_child(sh)
		_glow = Node2D.new()
		_glow.material = Fx.ADD
		add_child(_glow)
		_glow.connect("draw", self, "_draw_glow")
		update()
		_glow.update()

	func _physics_process(dt: float) -> void:
		if collected:
			return
		t += dt
		for b in get_overlapping_bodies():
			if b.has_method("hit"):
				collected = true
				visible = false
				emit_signal("picked")
				return
		update()
		_glow.update()

	func _draw() -> void:
		var s := 6.0 if not big else 8.0
		var bob := sin(t * 3.0) * 1.5
		var c := accent
		var pts := PoolVector2Array([
			Vector2(0, -s + bob), Vector2(s * 0.8, bob), Vector2(0, s + bob), Vector2(-s * 0.8, bob)])
		draw_colored_polygon(pts, Color(c.r, c.g, c.b, 0.85))
		pts.append(pts[0])
		draw_polyline(pts, Color(1, 1, 1, 0.95), 1.2, true)
		draw_line(Vector2(-s * 0.4, bob), Vector2(s * 0.4, bob), Color(1, 1, 1, 0.55), 1.0)
		draw_line(Vector2(0, -s * 0.6 + bob), Vector2(0, s * 0.6 + bob), Color(1, 1, 1, 0.35), 1.0)

	func _draw_glow() -> void:
		if collected:
			return
		var c := glow_col
		var bob := sin(t * 3.0) * 1.5
		Fx.glow(_glow, Vector2(0, bob), 16.0 if not big else 22.0, c, 0.55)
		Fx.glow(_glow, Vector2(0, bob), 8.0, accent, 0.6)
		# pulsing ring
		var k := 0.5 + 0.5 * sin(t * 4.0)
		_glow.draw_arc(Vector2(0, bob), 10.0 + k * 3.0, 0.0, TAU, 20, Color(c.r, c.g, c.b, 0.35 * (1.0 - k * 0.5)), 1.0, true)

# --------------------------------------------------------------------------- Checkpoint (two small flags)
class Checkpoint:
	extends Area2D
	const Fx = preload("res://scripts/fx/Fx.gd")
	var accent := Color("#FFE600")
	var glow_col := Color("#FF3B30")
	var activated := false
	var t := 0.0
	var _glow: Node2D
	var respawn_px := Vector2.ZERO

	func setup(pos_px: Vector2, a_c: Color, g_c: Color, spawn_px: Vector2) -> void:
		accent = a_c
		glow_col = g_c
		position = pos_px
		respawn_px = spawn_px
		collision_layer = 0
		collision_mask = 2
		monitoring = true
		monitorable = false
		var sh := CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		rs.extents = Vector2(8.0, 14.0)
		sh.shape = rs
		sh.position = Vector2(0, -6)
		add_child(sh)
		_glow = Node2D.new()
		_glow.material = Fx.ADD
		add_child(_glow)
		_glow.connect("draw", self, "_draw_glow")
		update()
		_glow.update()

	func _physics_process(dt: float) -> void:
		t += dt
		if not activated:
			for b in get_overlapping_bodies():
				if b.has_method("hit") and not b.dead:
					activated = true
					Snd.sfx("checkpoint")
					update()
					_glow.update()
					break
		update()
		_glow.update()

	func _draw() -> void:
		var c := accent if activated else Color(0.55, 0.58, 0.68)
		# post
		draw_line(Vector2(0, 8), Vector2(0, -12), Color(0.8, 0.85, 0.95), 1.4)
		# two small flags on the post
		var wave := sin(t * 5.0) * 1.6 if activated else 0.0
		draw_colored_polygon(PoolVector2Array([Vector2(0, -12), Vector2(8, -9 + wave), Vector2(0, -6)]), c)
		draw_colored_polygon(PoolVector2Array([Vector2(0, -4), Vector2(-8, -1 - wave), Vector2(0, 2)]), c)
		draw_rect(Rect2(-3, 7, 6, 2), Color(0.8, 0.85, 0.95, 0.9), true)

	func _draw_glow() -> void:
		var c := glow_col if activated else Color(0.4, 0.45, 0.6)
		Fx.glow(_glow, Vector2(0, -4), 14.0 if activated else 8.0, c, 0.5 if activated else 0.2)

# --------------------------------------------------------------------------- Exit door
class Exit:
	extends Area2D
	signal reached
	const Fx = preload("res://scripts/fx/Fx.gd")
	var accent := Color("#FFE600")
	var glow_col := Color("#FF3B30")
	var opened := true
	var t := 0.0
	var _glow: Node2D
	var fleeing := false
	var pulse := 0.0

	func setup(pos_px: Vector2, a_c: Color, g_c: Color) -> void:
		accent = a_c
		glow_col = g_c
		position = pos_px
		collision_layer = 0
		collision_mask = 2
		monitoring = true
		monitorable = false
		var sh := CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		rs.extents = Vector2(6.0, 10.0)
		sh.shape = rs
		sh.position = Vector2(0, -2)
		add_child(sh)
		_glow = Node2D.new()
		_glow.material = Fx.ADD
		add_child(_glow)
		_glow.connect("draw", self, "_draw_glow")
		update()
		_glow.update()

	func _physics_process(dt: float) -> void:
		t += dt
		if opened and not fleeing:
			for b in get_overlapping_bodies():
				if b.has_method("hit") and not b.dead:
					emit_signal("reached")
					opened = false
					return
		update()
		_glow.update()

	func _draw() -> void:
		var c := accent if opened else Color(0.5, 0.5, 0.6)
		# door arch (upside down U)
		draw_rect(Rect2(-7, -12, 14, 22), Color("#0a0a13"), true)
		draw_line(Vector2(-7, 10), Vector2(-7, -5), c, 1.6)
		draw_line(Vector2(7, 10), Vector2(7, -5), c, 1.6)
		draw_arc(Vector2(0, -5), 7.0, PI, TAU, 10, c, 1.6, true)
		if opened:
			# inner light slit
			var k := 0.6 + 0.4 * sin(t * 4.0)
			draw_rect(Rect2(-2.5, -10, 5, 19), Color(c.r, c.g, c.b, 0.5 + 0.3 * k), true)
		draw_rect(Rect2(-9, 9, 18, 2), c, true)

	func _draw_glow() -> void:
		if not opened:
			return
		Fx.glow(_glow, Vector2(0, -2), 24.0 + 3.0 * sin(t * 4.0), glow_col, 0.55)
		Fx.glow(_glow, Vector2(0, -2), 12.0, accent, 0.55)

# --------------------------------------------------------------------------- Fake door (troll)
class FakeDoor:
	extends Area2D
	signal broke(pos)
	const Fx = preload("res://scripts/fx/Fx.gd")
	var accent := Color("#FFE600")
	var glow_col := Color("#FF3B30")
	var broken := false
	var t := 0.0
	var _glow: Node2D

	func setup(pos_px: Vector2, a_c: Color, g_c: Color) -> void:
		accent = a_c
		glow_col = g_c
		position = pos_px
		collision_layer = 0
		collision_mask = 2
		monitoring = true
		monitorable = false
		var sh := CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		rs.extents = Vector2(7.0, 10.0)
		sh.shape = rs
		sh.position = Vector2(0, -2)
		add_child(sh)
		_glow = Node2D.new()
		_glow.material = Fx.ADD
		add_child(_glow)
		_glow.connect("draw", self, "_draw_glow")
		update()
		_glow.update()

	func _physics_process(dt: float) -> void:
		t += dt
		if not broken:
			for b in get_overlapping_bodies():
				if b.has_method("hit") and not b.dead:
					broken = true
					Snd.sfx("break")
					emit_signal("broke", position)
					update()
					_glow.update()
					return
		update()
		_glow.update()

	func _draw() -> void:
		if broken:
			return
		var c := accent
		draw_rect(Rect2(-7, -12, 14, 22), Color("#0a0a13"), true)
		draw_line(Vector2(-7, 10), Vector2(-7, -5), c, 1.6)
		draw_line(Vector2(7, 10), Vector2(7, -5), c, 1.6)
		draw_arc(Vector2(0, -5), 7.0, PI, TAU, 10, c, 1.6, true)
		draw_rect(Rect2(-2.5, -10, 5, 19), Color(c.r, c.g, c.b, 0.45), true)

	func _draw_glow() -> void:
		if broken:
			return
		Fx.glow(_glow, Vector2(0, -2), 22.0, glow_col, 0.5)

# --------------------------------------------------------------------------- Launcher pad
class Launcher:
	extends Area2D
	const Fx = preload("res://scripts/fx/Fx.gd")
	var accent := Color("#FFE600")
	var glow_col := Color("#FF3B30")
	var dirv := Vector2(0, -1)
	var power := 520.0
	var width_px := 16.0
	var t := 0.0
	var cooldown := 0.0
	var _glow: Node2D
	var on_launch = null

	func setup(pos_px: Vector2, d: String, pwr: float, w_tiles: float, a_c: Color, g_c: Color) -> void:
		accent = a_c
		glow_col = g_c
		power = pwr
		width_px = w_tiles * 16.0
		match d:
			"up": dirv = Vector2(0, -1)
			"down": dirv = Vector2(0, 1)
			"left": dirv = Vector2(-1, 0)
			"right": dirv = Vector2(1, 0)
		position = pos_px
		collision_layer = 0
		collision_mask = 2
		monitoring = true
		monitorable = false
		var sh := CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		if abs(dirv.y) > 0.5:
			rs.extents = Vector2(width_px * 0.5, 5.0)
		else:
			rs.extents = Vector2(5.0, width_px * 0.5)
		sh.shape = rs
		add_child(sh)
		_glow = Node2D.new()
		_glow.material = Fx.ADD
		add_child(_glow)
		_glow.connect("draw", self, "_draw_glow")
		update()
		_glow.update()

	func reset_state() -> void:
		cooldown = 0.0

	func _physics_process(dt: float) -> void:
		t += dt
		if cooldown > 0.0:
			cooldown -= dt
		elif on_launch != null:
			for b in get_overlapping_bodies():
				if b.has_method("hit") and not b.dead and not b.grappling and b.dash_t <= 0.0:
					b.vel = dirv * power
					b.jumping = false
					b.double_ok = b.abilities["double_jump"]
					b.air_dash_ok = true
					cooldown = 0.28
					Snd.sfx("launch", -2.0)
					on_launch.call(self)
					break
		update()
		_glow.update()

	func _draw() -> void:
		var w := width_px
		var horiz := abs(dirv.y) > 0.5
		if horiz:
			draw_rect(Rect2(-w * 0.5, -4, w, 8), Color("#0a0a13"), true)
			draw_rect(Rect2(-w * 0.5, -4, w, 8), accent, false, 1.5)
			# glowing arrows
			var off := fposmod(t * 40.0, 12.0)
			var x := -w * 0.5 + 4.0 + off
			while x < w * 0.5 - 3.0:
				var dy := -dirv.y * 3.0
				draw_line(Vector2(x - 3.0 * -dirv.y, 0), Vector2(x, dy), Color(1, 1, 1, 0.9), 1.4)
				draw_line(Vector2(x + 3.0 * -dirv.y, 0), Vector2(x, dy), Color(1, 1, 1, 0.9), 1.4)
				x += 12.0
		else:
			draw_rect(Rect2(-4, -w * 0.5, 8, w), Color("#0a0a13"), true)
			draw_rect(Rect2(-4, -w * 0.5, 8, w), accent, false, 1.5)
			var off2 := fposmod(t * 40.0, 12.0)
			var y := -w * 0.5 + 4.0 + off2
			while y < w * 0.5 - 3.0:
				var dx := dirv.x * 3.0
				draw_line(Vector2(0, y - 3.0), Vector2(dx, y), Color(1, 1, 1, 0.9), 1.4)
				draw_line(Vector2(0, y + 3.0), Vector2(dx, y), Color(1, 1, 1, 0.9), 1.4)
				y += 12.0

	func _draw_glow() -> void:
		Fx.glow_wide(_glow, Vector2.ZERO, Vector2(width_px + 26.0, 40.0) if abs(dirv.y) > 0.5 else Vector2(40.0, width_px + 26.0), glow_col, 0.3)
		var p := dirv * 22.0
		Fx.glow(_glow, p, 10.0 + 2.0 * sin(t * 6.0), accent, 0.4)

# --------------------------------------------------------------------------- Button plate
class Plate:
	extends Area2D
	signal toggled(active)
	const Fx = preload("res://scripts/fx/Fx.gd")
	var accent := Color("#FFE600")
	var glow_col := Color("#FF3B30")
	var id := ""
	var mode := "hold"      # hold | toggle
	var pressed := false
	var active := false
	var t := 0.0
	var _glow: Node2D
	var width_px := 14.0

	func setup(pos_px: Vector2, btn_id: String, m: String, a_c: Color, g_c: Color) -> void:
		accent = a_c
		glow_col = g_c
		id = btn_id
		mode = m
		position = pos_px
		collision_layer = 0
		collision_mask = 2
		monitoring = true
		monitorable = false
		var sh := CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		rs.extents = Vector2(7.0, 5.0)
		sh.shape = rs
		add_child(sh)
		_glow = Node2D.new()
		_glow.material = Fx.ADD
		add_child(_glow)
		_glow.connect("draw", self, "_draw_glow")
		update()
		_glow.update()

	func reset_state() -> void:
		pressed = false
		active = false
		emit_signal("toggled", false)

	func _physics_process(dt: float) -> void:
		t += dt
		var now := false
		for b in get_overlapping_bodies():
			if b.has_method("hit") and not b.dead:
				now = true
				break
		if now != pressed:
			pressed = now
			if mode == "hold":
				active = now
				emit_signal("toggled", active)
				Snd.sfx("button", -4.0)
			else:
				if now:
					active = not active
					emit_signal("toggled", active)
					Snd.sfx("button", -2.0)
		update()
		_glow.update()

	func _draw() -> void:
		var c := accent if active else Color(0.55, 0.58, 0.68)
		var h := 5.0 if not active else 2.0
		draw_rect(Rect2(-8, 3, 16, 3), Color("#0a0a13"), true)
		draw_rect(Rect2(-7, 3 - h, 14, h), c, true)
		draw_rect(Rect2(-7, 3 - h, 14, h), Color(1, 1, 1, 0.6), false, 1.0)

	func _draw_glow() -> void:
		Fx.glow(_glow, Vector2(0, 0), 14.0, glow_col, 0.45 if active else 0.15)

# --------------------------------------------------------------------------- Gate (solid barrier until opened)
class Gate:
	extends StaticBody2D
	const Fx = preload("res://scripts/fx/Fx.gd")
	var box := Rect2()
	var accent := Color("#FFE600")
	var glow_col := Color("#FF3B30")
	var open := false
	var invert := false
	var id := ""
	var t := 0.0
	var _shape: CollisionShape2D
	var _glow: Node2D

	func setup(px_rect: Rect2, gate_id: String, a_c: Color, g_c: Color, inv: bool = false) -> void:
		id = gate_id
		invert = inv
		accent = a_c
		glow_col = g_c
		position = px_rect.position + px_rect.size * 0.5
		box = Rect2(-px_rect.size * 0.5, px_rect.size)
		collision_layer = 1
		collision_mask = 0
		_shape = CollisionShape2D.new()
		var sh := RectangleShape2D.new()
		sh.extents = px_rect.size * 0.5
		_shape.shape = sh
		add_child(_shape)
		_glow = Node2D.new()
		_glow.material = Fx.ADD
		add_child(_glow)
		_glow.connect("draw", self, "_draw_glow")
		open = invert
		set_open(open)
		update()
		_glow.update()

	func set_open(o: bool) -> void:
		open = o
		collision_layer = 0 if open else 1
		visible = true
		update()
		if _glow:
			_glow.update()

	func reset_state() -> void:
		set_open(invert)

	func _physics_process(dt: float) -> void:
		t += dt
		if visible:
			update()
			_glow.update()

	func _draw() -> void:
		if open:
			return
		draw_rect(box, Color("#10101c"), true)
		var r := box
		draw_rect(r, accent, false, 1.5)
		# vertical bars
		var x := r.position.x + 5.0
		while x < r.end.x - 2.0:
			draw_line(Vector2(x, r.position.y + 1.0), Vector2(x, r.end.y - 1.0), Color(accent.r, accent.g, accent.b, 0.5), 1.5)
			x += 6.0
		draw_rect(r.grow(-2.5), Color(accent.r, accent.g, accent.b, 0.3), false, 1.0)

	func _draw_glow() -> void:
		if open:
			return
		Fx.glow_wide(_glow, Vector2.ZERO, box.size + Vector2(24, 24), glow_col, 0.22)
		_glow.draw_rect(box.grow(1.5), Color(glow_col.r, glow_col.g, glow_col.b, 0.5), false, 2.5)

# --------------------------------------------------------------------------- Portal
class Warp:
	extends Area2D
	signal teleported
	const Fx = preload("res://scripts/fx/Fx.gd")
	var accent := Color("#FFE600")
	var glow_col := Color("#FF3B30")
	var target_px := Vector2.ZERO
	var cooldown := 0.0
	var t := 0.0
	var _glow: Node2D

	func setup(pos_px: Vector2, to_px: Vector2, a_c: Color, g_c: Color) -> void:
		accent = a_c
		glow_col = g_c
		position = pos_px
		target_px = to_px
		collision_layer = 0
		collision_mask = 2
		monitoring = true
		monitorable = false
		var sh := CollisionShape2D.new()
		var cs := CircleShape2D.new()
		cs.radius = 9.0
		sh.shape = cs
		add_child(sh)
		_glow = Node2D.new()
		_glow.material = Fx.ADD
		add_child(_glow)
		_glow.connect("draw", self, "_draw_glow")
		update()
		_glow.update()

	func reset_state() -> void:
		cooldown = 0.0

	func _physics_process(dt: float) -> void:
		t += dt
		if cooldown > 0.0:
			cooldown -= dt
		else:
			for b in get_overlapping_bodies():
				if b.has_method("hit") and not b.dead:
					b.position = target_px
					b.vel = Vector2.ZERO
					b.invuln = max(b.invuln, 0.25)
					b.trail.clear()
					cooldown = 0.5
					Snd.sfx("portal", -2.0)
					emit_signal("teleported")
					break
		update()
		_glow.update()

	func _draw() -> void:
		draw_arc(Vector2.ZERO, 8.0, 0.0, TAU, 18, accent, 1.6, true)
		draw_arc(Vector2.ZERO, 4.5 + sin(t * 5.0) * 1.2, 0.0, TAU, 14, Color(1, 1, 1, 0.8), 1.2, true)

	func _draw_glow() -> void:
		Fx.glow(_glow, Vector2.ZERO, 20.0, glow_col, 0.6)
		Fx.glow(_glow, Vector2.ZERO, 9.0, accent, 0.6)

# --------------------------------------------------------------------------- Zone (wind / slow / gravity / rotation trigger)
class Zone:
	extends Area2D
	var kind := "wind"      # wind | slow | grav | rot
	var wind := Vector2.ZERO
	var scale_t := 1.0
	var grav := "down"
	var rot := 90
	var inside := false
	var box := Rect2()
	var accent := Color("#FFE600")

	func setup(px_rect: Rect2, zkind: String, params: Dictionary, a_c: Color) -> void:
		kind = zkind
		accent = a_c
		position = px_rect.position + px_rect.size * 0.5
		box = Rect2(-px_rect.size * 0.5, px_rect.size)
		wind = Vector2(float(params.get("fx", 0)), float(params.get("fy", 0)))
		scale_t = float(params.get("scale", 0.5))
		grav = str(params.get("g", "down"))
		rot = int(params.get("rot", 90))
		collision_layer = 0
		collision_mask = 2
		monitoring = true
		monitorable = false
		var sh := CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		rs.extents = px_rect.size * 0.5
		sh.shape = rs
		add_child(sh)
		update()

	func _physics_process(dt: float) -> void:
		var now := false
		for b in get_overlapping_bodies():
			if b.has_method("hit"):
				now = true
				break
		inside = now

	func _draw() -> void:
		if kind == "wind":
			var a := Color(accent.r, accent.g, accent.b, 0.12)
			draw_rect(box, a, true)
			var wd := wind.normalized() if wind.length() > 0.01 else Vector2.RIGHT
			for i in range(6):
				var k := fposmod(float(i) / 6.0 + OS.get_ticks_msec() / 900.0, 1.0)
				var p := box.position + Vector2(fposmod(k * box.size.x, box.size.x), box.size.y * (0.2 + 0.6 * fposmod(float(i) * 0.37, 1.0)))
				draw_line(p, p + wd * 8.0, Color(accent.r, accent.g, accent.b, 0.35), 1.0)
		elif kind == "slow":
			draw_rect(box, Color(0.5, 0.8, 1.0, 0.07), true)
			draw_rect(box, Color(0.5, 0.8, 1.0, 0.25), false, 1.0)
		elif kind == "invert":
			draw_rect(box, Color(1.0, 0.35, 0.4, 0.07), true)
			draw_rect(box, Color(1.0, 0.35, 0.4, 0.3), false, 1.0)

# --------------------------------------------------------------------------- Grapple anchor
class Anchor:
	extends Node2D
	const Fx = preload("res://scripts/fx/Fx.gd")
	var accent := Color("#FFE600")
	var glow_col := Color("#FF3B30")
	var t := 0.0
	var _glow: Node2D

	func setup(pos_px: Vector2, a_c: Color, g_c: Color) -> void:
		accent = a_c
		glow_col = g_c
		position = pos_px
		add_to_group("grapple_point")
		_glow = Node2D.new()
		_glow.material = Fx.ADD
		add_child(_glow)
		_glow.connect("draw", self, "_draw_glow")
		update()
		_glow.update()

	func _physics_process(dt: float) -> void:
		t += dt
		update()
		_glow.update()

	func _draw() -> void:
		draw_circle(Vector2.ZERO, 3.2, Color("#0a0a13"))
		draw_arc(Vector2.ZERO, 4.2, 0.0, TAU, 12, accent, 1.5, true)
		draw_circle(Vector2.ZERO, 1.6, accent)

	func _draw_glow() -> void:
		Fx.glow(_glow, Vector2.ZERO, 12.0 + 2.0 * sin(t * 5.0), glow_col, 0.6)
		_glow.draw_arc(Vector2.ZERO, 8.0, 0.0, TAU, 16, Color(accent.r, accent.g, accent.b, 0.35), 1.0, true)

# --------------------------------------------------------------------------- Capsule enemy
class Capsule:
	extends Area2D
	const Fx = preload("res://scripts/fx/Fx.gd")
	var accent := Color("#FFE600")
	var glow_col := Color("#FF3B30")
	var x0 := 0.0
	var x1 := 0.0
	var speed := 34.0
	var dirn := 1.0
	var destroyed := false
	var t := 0.0
	var _glow: Node2D
	var y := 0.0

	func setup(center_px: Vector2, half_w_px: float, spd: float, a_c: Color, g_c: Color) -> void:
		accent = a_c
		glow_col = g_c
		position = center_px
		y = center_px.y
		x0 = center_px.x - half_w_px
		x1 = center_px.x + half_w_px
		speed = spd
		collision_layer = 0
		collision_mask = 2
		monitoring = true
		monitorable = false
		add_to_group("pulse_target")
		add_to_group("resettable")
		var sh := CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		rs.extents = Vector2(5.0, 5.0)
		sh.shape = rs
		add_child(sh)
		_glow = Node2D.new()
		_glow.material = Fx.ADD
		add_child(_glow)
		_glow.connect("draw", self, "_draw_glow")
		update()
		_glow.update()

	func reset_state() -> void:
		destroyed = false
		visible = true
		monitoring = true
		position = Vector2((x0 + x1) * 0.5, y)

	func pulse_hit() -> void:
		if destroyed:
			return
		destroyed = true
		visible = false
		monitoring = false
		Snd.sfx("break", -2.0)

	func _physics_process(dt: float) -> void:
		if destroyed:
			return
		t += dt
		position.x += dirn * speed * dt
		if position.x > x1:
			position.x = x1
			dirn = -1.0
		elif position.x < x0:
			position.x = x0
			dirn = 1.0
		position.y = y + sin(t * 4.0) * 1.2
		for b in get_overlapping_bodies():
			if b.has_method("hit"):
				b.hit()
		update()
		_glow.update()

	func _draw() -> void:
		# small red capsule
		draw_rect(Rect2(-5, -4, 10, 8), Color("#FF2D3B"), true)
		draw_rect(Rect2(-6, -2.4, 12, 4.8), Color("#FFE1C2"), false, 0.0)
		draw_arc(Vector2(-5, 0), 4.0, PI * 0.5, PI * 1.5, 6, Color("#FF2D3B"), 1.6)
		draw_arc(Vector2(5, 0), 4.0, -PI * 0.5, PI * 0.5, 6, Color("#FF2D3B"), 1.6)
		draw_line(Vector2(0, -4), Vector2(0, 4), Color(1, 1, 1, 0.5), 1.0)

	func _draw_glow() -> void:
		Fx.glow(_glow, Vector2.ZERO, 14.0, Color("#FF2D3B"), 0.55)
