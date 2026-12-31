extends StaticBody2D
# Solid block: dark body, inner frame, neon edge, additive red/neon halo.
const Fx = preload("res://scripts/fx/Fx.gd")

var box := Rect2()          # local rect centred on the node
var accent := Color("#FFE600")
var glow_col := Color("#FF3B30")
var style := "solid"        # "solid" | "red" | "ice" | "ghost"
var _glow: Node2D
var glow_on := true
var _shape: CollisionShape2D

func setup(px_rect: Rect2, accent_c: Color, glow_c: Color, style_: String = "solid") -> void:
	position = px_rect.position + px_rect.size * 0.5
	box = Rect2(-px_rect.size * 0.5, px_rect.size)
	accent = accent_c
	glow_col = glow_c
	style = style_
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
	update()
	_glow.update()

func set_solid(on: bool) -> void:
	collision_layer = 1 if on else 0

func _draw() -> void:
	var r := box
	var fill := Color("#0a0a13")
	if style == "red":
		fill = Color("#35100a")
	if style == "ice":
		fill = Color("#0a1620")
	draw_rect(r, fill, true)
	# inner grid for large blocks
	if r.size.x >= 24.0 and r.size.y >= 24.0:
		var gcol := Color(accent.r, accent.g, accent.b, 0.10)
		var x := r.position.x + 12.0
		while x < r.end.x - 4.0:
			draw_line(Vector2(x, r.position.y + 2.0), Vector2(x, r.end.y - 2.0), gcol, 1.0)
			x += 12.0
		var y := r.position.y + 12.0
		while y < r.end.y - 4.0:
			draw_line(Vector2(r.position.x + 2.0, y), Vector2(r.end.x - 2.0, y), gcol, 1.0)
			y += 12.0
	# outer edge + inner frame
	var edge := accent
	if style == "red":
		edge = Color("#FF7A2B")
		draw_rect(r.grow(-1.0), Color("#FF4A2B"), true)
		draw_rect(r.grow(-4.0), Color("#35100a"), true)
	draw_rect(r, edge, false, 1.6)
	draw_rect(r.grow(-3.5), Color(edge.r, edge.g, edge.b, 0.45), false, 1.0)
	draw_rect(r.grow(-6.0), Color(edge.r, edge.g, edge.b, 0.14), false, 1.0)
	if style == "ghost":
		draw_rect(r, Color(accent.r, accent.g, accent.b, 0.25), true)

func _draw_glow() -> void:
	if not glow_on:
		return
	var r := box
	var c := glow_col
	# soft halo under the block
	Fx.glow_wide(_glow, Vector2.ZERO, Vector2(r.size.x * 1.5 + 24.0, r.size.y * 1.5 + 30.0), c, 0.10)
	# glowing edges
	var a := 0.42
	_glow.draw_line(r.position, Vector2(r.end.x, r.position.y), Color(c.r, c.g, c.b, a), 3.0)
	_glow.draw_line(Vector2(r.position.x, r.end.y), r.end, Color(c.r, c.g, c.b, a), 3.0)
	_glow.draw_line(r.position, Vector2(r.position.x, r.end.y), Color(c.r, c.g, c.b, a), 3.0)
	_glow.draw_line(Vector2(r.end.x, r.position.y), r.end, Color(c.r, c.g, c.b, a), 3.0)
	# corner accents
	Fx.glow(_glow, r.position, 7.0, c, 0.6)
	Fx.glow(_glow, Vector2(r.end.x, r.position.y), 7.0, c, 0.6)
	Fx.glow(_glow, Vector2(r.position.x, r.end.y), 7.0, c, 0.6)
	Fx.glow(_glow, r.end, 7.0, c, 0.6)
