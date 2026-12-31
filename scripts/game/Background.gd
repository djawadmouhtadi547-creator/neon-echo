extends ParallaxBackground
# Parallax neon backdrop: black field, faint electric shapes and purple pipes.
# Pure vector drawing on three ParallaxLayers (no textures, cheap for GLES2).

const AREA := Vector2(1280, 720)

var world := 1
var accent := Color("#FFE600")
var glow_col := Color("#FF3B30")
var pipe := Color("#8a2be2")
var faint := Color("#6d5bff")
var bg_col := Color("#05040c")
var t := 0.0
var _layers: Array = []
var _tick := 0.0
var _seed := 1337

func setup(world_id: int) -> void:
	world = world_id
	accent = Game.world_color(world, "accent")
	glow_col = Game.world_color(world, "glow")
	pipe = Game.world_color(world, "pipe")
	faint = Game.world_color(world, "faint")
	bg_col = Game.world_color(world, "bg")
	_seed = 1337 + world_id * 101
	for cfg in [[0.08, "far"], [0.28, "mid"], [0.55, "near"]]:
		var layer := ParallaxLayer.new()
		layer.motion_scale = Vector2(cfg[0], cfg[0])
		layer.motion_mirroring = AREA
		add_child(layer)
		var art := Node2D.new()
		layer.add_child(art)
		art.connect("draw", self, "_draw_" + str(cfg[1]), [art])
		_layers.append(art)
		art.update()

func _process(dt: float) -> void:
	_tick += dt
	if _tick >= 0.09:
		_tick = 0.0
		t += 0.09
		for a in _layers:
			a.update()

func _rng(k: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = _seed + k
	return r

func _draw_far(c: Node2D) -> void:
	c.draw_rect(Rect2(0, 0, AREA.x, AREA.y), bg_col, true)
	var r := _rng(1)
	# tiny stars / dots
	for i in range(70):
		var p := Vector2(r.randf() * AREA.x, r.randf() * AREA.y)
		var a := 0.10 + 0.25 * abs(sin(t * (0.6 + r.randf()) + float(i)))
		c.draw_circle(p, 1.2 + r.randf() * 1.2, Color(faint.r, faint.g, faint.b, a))
	# faint electric zigzags
	for i in range(6):
		var x0 := r.randf() * AREA.x
		var y0 := r.randf() * AREA.y
		var pts := PoolVector2Array()
		var x := x0
		var y := y0
		pts.append(Vector2(x, y))
		for j in range(7):
			x += 40.0 + r.randf() * 45.0
			y += (r.randf() - 0.5) * 80.0
			pts.append(Vector2(x, y))
		c.draw_polyline(pts, Color(faint.r, faint.g, faint.b, 0.16 + 0.05 * sin(t * 1.3 + i)), 2.0, true)
	# faint concentric rings
	for i in range(5):
		var cc := Vector2(r.randf() * AREA.x, r.randf() * AREA.y)
		var rr := 30.0 + r.randf() * 60.0
		c.draw_arc(cc, rr, 0.0, TAU, 28, Color(faint.r, faint.g, faint.b, 0.10), 1.5, true)
		c.draw_arc(cc, rr * 0.55, 0.0, TAU, 20, Color(faint.r, faint.g, faint.b, 0.08), 1.2, true)

func _draw_mid(c: Node2D) -> void:
	var r := _rng(2)
	# purple pipes: runs with joints and valve rings
	var dark := Color(pipe.r * 0.22, pipe.g * 0.22, pipe.b * 0.22, 1.0)
	var line_c := Color(pipe.r, pipe.g, pipe.b, 0.55)
	for i in range(7):
		var horizontal := r.randf() < 0.65
		var start := Vector2(r.randf() * AREA.x, r.randf() * AREA.y)
		var length := 180.0 + r.randf() * 320.0
		var end := start + (Vector2(length, 0) if horizontal else Vector2(0, length))
		c.draw_line(start, end, dark, 14.0)
		c.draw_line(start, end, line_c, 2.0)
		c.draw_line(start + Vector2(0, 6), end + Vector2(0, 6), Color(pipe.r, pipe.g, pipe.b, 0.25), 1.5)
		c.draw_circle(start, 9.0, dark)
		c.draw_arc(start, 9.0, 0.0, TAU, 16, line_c, 2.0, true)
		c.draw_circle(end, 9.0, dark)
		c.draw_arc(end, 9.0, 0.0, TAU, 16, line_c, 2.0, true)
		# valve rings along the pipe
		for j in range(2):
			var k := 0.3 + 0.4 * float(j)
			var vp := start.linear_interpolate(end, k)
			c.draw_arc(vp, 6.0, 0.0, TAU, 10, Color(pipe.r, pipe.g, pipe.b, 0.45), 1.6, true)
	# a couple of glow vents
	for i in range(4):
		var p := Vector2(r.randf() * AREA.x, r.randf() * AREA.y)
		var rad := 14.0 + 10.0 * sin(t * 1.1 + i)
		c.draw_arc(p, rad, 0.0, TAU, 20, Color(pipe.r, pipe.g, pipe.b, 0.18), 2.0, true)

func _draw_near(c: Node2D) -> void:
	var r := _rng(3)
	# near arcs: bright accents, sparse
	for i in range(4):
		var a0 := r.randf() * TAU
		var cc := Vector2(r.randf() * AREA.x, r.randf() * AREA.y)
		var rr := 40.0 + r.randf() * 50.0
		c.draw_arc(cc, rr, a0, a0 + 1.4 + 0.3 * sin(t * 0.8 + i), 14, Color(accent.r, accent.g, accent.b, 0.14), 2.0, true)
	for i in range(10):
		var p := Vector2(r.randf() * AREA.x, r.randf() * AREA.y)
		var a := 0.05 + 0.08 * abs(sin(t * 1.7 + float(i) * 1.3))
		c.draw_line(p, p + Vector2(28.0, -10.0), Color(accent.r, accent.g, accent.b, a), 1.5)
