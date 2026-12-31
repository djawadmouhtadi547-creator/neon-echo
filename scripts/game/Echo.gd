extends Node2D
# Echo — red copy of the player that replays their recorded movement with a delay.
# Touching it kills. Position is driven by Level (shared frame buffer).
const Fx = preload("res://scripts/fx/Fx.gd")

const W := 10.0
const H := 14.0

var delay := 2.0
var color := Color("#FF2D55")
var trail_color := Color("#FF1F4B")
var facing := 1
var shown := false
var active := true
var mirror := false
var mirror_cx := 0.0
var player = null
var _glow: Node2D
var trail: Array = []
var _trail_tick := 0

func _ready() -> void:
	_glow = Node2D.new()
	_glow.material = Fx.ADD
	add_child(_glow)
	_glow.connect("draw", self, "_draw_glow")

func set_from_buffer(frames: Array, player_pos: Vector2, player_alive: bool) -> void:
	if not active or not player_alive:
		if shown:
			shown = false
			visible = false
		return
	var idx := frames.size() - 1 - int(delay * 60.0)
	if idx < 0:
		if shown:
			shown = false
			visible = false
		return
	var fr = frames[idx]
	var new_pos: Vector2 = fr[0]
	if mirror:
		new_pos.x = mirror_cx * 2.0 - new_pos.x
	if not shown:
		shown = true
		visible = true
		Snd.sfx("echo_near", -10.0, 0.8)
		trail.clear()
		position = new_pos
		facing = fr[1]
		trail.append(new_pos)
		update()
		_glow.update()
		return
	position = new_pos
	facing = -int(fr[1]) if mirror else int(fr[1])
	_trail_tick += 1
	if _trail_tick % 2 == 0:
		trail.append(position)
		if trail.size() > 10:
			trail.pop_front()
	update()
	_glow.update()
	# kill check
	if player != null and player.visible and not player.dead:
		var d: Vector2 = player.position - position
		if abs(d.x) < W - 1.0 and abs(d.y) < H - 1.0:
			player.hit()

func reset_state() -> void:
	shown = false
	visible = false
	trail.clear()
	update()

func _draw() -> void:
	var c := color
	draw_rect(Rect2(-W * 0.5, -H * 0.5, W, H), c, true)
	draw_rect(Rect2(-W * 0.5 + 2.0, -H * 0.5 + 2.0, W - 4.0, H - 4.0), Color(1.0, 0.75, 0.8, 0.45), true)
	var vxp := (W * 0.5 - 4.2) if facing > 0 else (-W * 0.5 + 0.8)
	draw_rect(Rect2(vxp, -2.8, 3.4, 5.6), Color(0.16, 0.02, 0.06, 0.95), true)

func _draw_glow() -> void:
	Fx.glow(_glow, Vector2.ZERO, 20.0, trail_color, 0.34)
	var n := trail.size()
	if n >= 2:
		var prev: Vector2 = trail[n - 1] - position
		for i in range(n - 2, -1, -1):
			var p: Vector2 = trail[i] - position
			var k := float(i) / float(n)
			_glow.draw_line(p, prev, Color(trail_color.r, trail_color.g, trail_color.b, 0.08 + k * 0.30), 1.0 + k * 3.5, true)
			prev = p
