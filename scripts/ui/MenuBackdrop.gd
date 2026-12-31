extends Control
# Animated neon backdrop for menus (pure vector + additive glow).
const Fx = preload("res://scripts/fx/Fx.gd")
var accent := Color("#FFE600")
var glow_col := Color("#FF3B30")
var faint := Color("#6D5BFF")
var pipe := Color("#8A2BE2")
var t := 0.0
var _glow: Node2D
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glow = Node2D.new()
	_glow.material = Fx.ADD
	add_child(_glow)
	_glow.connect("draw", self, "_draw_glow")
	_rng.seed = 424242

func set_world(w: int) -> void:
	accent = Game.world_color(w, "accent")
	glow_col = Game.world_color(w, "glow")
	faint = Game.world_color(w, "faint")
	pipe = Game.world_color(w, "pipe")
	update()
	if _glow:
		_glow.update()

func _process(dt: float) -> void:
	t += dt
	if int(t * 12.0) != int((t - dt) * 12.0):
		update()
		_glow.update()

func _draw() -> void:
	var w := 1280.0
	var h := 720.0
	draw_rect(Rect2(0, 0, w, h), Color("#05040c"), true)
	# faint perspective floor lines
	for i in range(14):
		var y := 520.0 + float(i) * float(i) * 1.1
		if y > h:
			break
		draw_line(Vector2(0, y), Vector2(w, y), Color(faint.r, faint.g, faint.b, 0.07), 1.0)
	for i in range(21):
		var x := w * 0.5 + (float(i) - 10.0) * 120.0
		draw_line(Vector2(w * 0.5 + (x - w * 0.5) * 0.25, 520.0), Vector2(x, h), Color(faint.r, faint.g, faint.b, 0.06), 1.0)
	# pipes (purple) left and right
	for side in [0, 1]:
		var base := 70.0 if side == 0 else 1210.0
		var dark := Color(pipe.r * 0.25, pipe.g * 0.25, pipe.b * 0.25, 1.0)
		draw_line(Vector2(base, 0), Vector2(base, h), dark, 26.0)
		draw_line(Vector2(base - 10, 0), Vector2(base - 10, h), Color(pipe.r, pipe.g, pipe.b, 0.45), 2.0)
		draw_line(Vector2(base + 10, 0), Vector2(base + 10, h), Color(pipe.r, pipe.g, pipe.b, 0.45), 2.0)
		for j in range(4):
			var yy := 90.0 + float(j) * 170.0
			draw_rect(Rect2(base - 22, yy, 44, 16), dark, true)
			draw_rect(Rect2(base - 22, yy, 44, 16), Color(pipe.r, pipe.g, pipe.b, 0.55), false, 2.0)
	# electric zigzags
	for i in range(5):
		var x0 := 140.0 + float(i) * 240.0 + sin(t * 0.5 + float(i)) * 20.0
		var y0 := 80.0 + float(i) * 42.0
		var pts := PoolVector2Array([Vector2(x0, y0)])
		var x := x0
		var y := y0
		for j in range(6):
			x += 26.0
			y += (14.0 if j % 2 == 0 else -12.0) + sin(t * 2.0 + float(j) + float(i)) * 6.0
			pts.append(Vector2(x, y))
		draw_polyline(pts, Color(faint.r, faint.g, faint.b, 0.22 + 0.10 * sin(t * 2.4 + float(i))), 2.0, true)
	# corner brackets
	for cx in [[0.0, 0.0, 1.0, 1.0], [w, 0.0, -1.0, 1.0], [0.0, h, 1.0, -1.0], [w, h, -1.0, -1.0]]:
		var ox: float = cx[0]
		var oy: float = cx[1]
		var sx: float = cx[2]
		var sy: float = cx[3]
		draw_line(Vector2(ox + 24 * sx, oy + 60 * sy), Vector2(ox + 24 * sx, oy + 24 * sy), accent, 2.0)
		draw_line(Vector2(ox + 24 * sx, oy + 24 * sy), Vector2(ox + 60 * sx, oy + 24 * sy), accent, 2.0)

func _draw_glow() -> void:
	var c := glow_col
	Fx.glow(_glow, Vector2(640, 250), 330.0, c, 0.12)
	Fx.glow(_glow, Vector2(640, 250), 170.0, accent, 0.10)
	# pulsing emblem rhombus behind the title
	var k := 0.5 + 0.5 * sin(t * 1.6)
	var pts := PoolVector2Array([Vector2(640, 120), Vector2(760, 250), Vector2(640, 380), Vector2(520, 250), Vector2(640, 120)])
	var closed := pts
	_glow.draw_polyline(closed, Color(accent.r, accent.g, accent.b, 0.35 + 0.25 * k), 2.5, true)
	_glow.draw_polyline(PoolVector2Array([Vector2(640, 165), Vector2(712, 250), Vector2(640, 335), Vector2(568, 250), Vector2(640, 165)]), Color(c.r, c.g, c.b, 0.30 + 0.2 * k), 2.0, true)
	Fx.glow(_glow, Vector2(640, 250), 60.0 + 10.0 * k, c, 0.4)
