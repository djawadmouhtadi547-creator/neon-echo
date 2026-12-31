extends Reference
# ----------------------------------------------------------------------------
# Fx — shared glow helpers (additive gradient sprites) and recycled particle
# pool. No WorldEnvironment/glow post-process: GLES2 friendly and 60 FPS.
# ----------------------------------------------------------------------------
const ADD = preload("res://fx/add_material.tres")
const GLOW = preload("res://fx/glow.png")
const GLOW_BIG = preload("res://fx/glow_big.png")
const BEAM = preload("res://fx/glow_beam.png")

static func glow(canvas: CanvasItem, center: Vector2, radius: float, color: Color, alpha: float = 0.5) -> void:
	canvas.draw_texture_rect(GLOW, Rect2(center - Vector2(radius, radius), Vector2(radius * 2.0, radius * 2.0)), false, Color(color.r, color.g, color.b, alpha))

static func glow_wide(canvas: CanvasItem, center: Vector2, size: Vector2, color: Color, alpha: float = 0.5) -> void:
	canvas.draw_texture_rect(GLOW_BIG, Rect2(center - size * 0.5, size), false, Color(color.r, color.g, color.b, alpha))

static func beam(canvas: CanvasItem, center: Vector2, size: Vector2, color: Color, alpha: float = 0.5, rot: float = 0.0) -> void:
	if rot != 0.0:
		canvas.draw_set_transform(center, rot, Vector2(1, 1))
		canvas.draw_texture_rect(BEAM, Rect2(-size * 0.5, size), false, Color(color.r, color.g, color.b, alpha))
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1, 1))
	else:
		canvas.draw_texture_rect(BEAM, Rect2(center - size * 0.5, size), false, Color(color.r, color.g, color.b, alpha))

static func a(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, alpha)

# ---------------------------------------------------------------------------
class Sparks:
	extends Node2D
	var parts: Array = []
	var max_parts := 220

	func emit(pos: Vector2, color: Color, n: int, speed: float, life: float, size: float = 2.0,
			dir: Vector2 = Vector2.ZERO, spread: float = PI, grav: float = 420.0) -> void:
		if parts.size() > max_parts:
			parts = parts.slice(parts.size() - max_parts, parts.size())
		for i in range(n):
			var ang: float
			if dir == Vector2.ZERO:
				ang = randf() * TAU
			else:
				ang = dir.angle() + (randf() - 0.5) * spread
			var sp := speed * (0.35 + randf() * 0.9)
			var lf := life * (0.55 + randf() * 0.7)
			parts.append([pos, Vector2(cos(ang), sin(ang)) * sp, lf, lf, color, size * (0.6 + randf() * 0.8), grav])

	func _process(delta: float) -> void:
		if parts.empty():
			return
		var i := 0
		while i < parts.size():
			var p = parts[i]
			p[2] -= delta
			if p[2] <= 0.0:
				parts.remove(i)
				continue
			p[1].y += p[6] * delta
			p[0] += p[1] * delta
			parts[i] = p
			i += 1
		update()

	func _draw() -> void:
		for p in parts:
			var k: float = clamp(p[2] / p[3], 0.0, 1.0)
			var col: Color = p[4]
			var s: float = p[5]
			draw_rect(Rect2(p[0] - Vector2(s, s) * 0.5, Vector2(s, s)), Color(col.r, col.g, col.b, k))
