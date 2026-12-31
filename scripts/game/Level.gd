extends Node2D
# ----------------------------------------------------------------------------
# Level — loads a level JSON, builds every entity, runs prediction/echo/boss
# and handles instant retries (< 0.5 s), checkpoints, gems and completion.
# ----------------------------------------------------------------------------
signal level_completed(level_id)
signal boss_banner(ar_text, en_text, sub_ar, sub_en)
signal hint_shown(ar_text, en_text)
signal respawn_flash

const Fx = preload("res://scripts/fx/Fx.gd")
const SolidS = preload("res://scripts/game/Solid.gd")
const MoverS = preload("res://scripts/game/Mover.gd")
const HazardS = preload("res://scripts/game/Hazard.gd")
const TrapS = preload("res://scripts/game/Trap.gd")
const EchoS = preload("res://scripts/game/Echo.gd")
const BossS = preload("res://scripts/game/Boss.gd")
const WP = preload("res://scripts/game/WorldPieces.gd")
const PlayerS = preload("res://scripts/game/Player.gd")
const BgS = preload("res://scripts/game/Background.gd")
const TILE := 16.0

var level_id := 1
var world := 1
var data := {}
var accent := Color("#FFE600")
var glow_col := Color("#FF3B30")
var size_tiles := Vector2(40, 23)
var size_px := Vector2(640, 368)

var player = null
var camera: Camera2D
var bg = null
var sparks = null
var boss = null
var arena := Rect2()
var echo_list: Array = []
var traps: Array = []
var resettables: Array = []
var hazards: Array = []
var movers: Array = []
var gates := {}
var buttons := {}
var launchers: Array = []
var portals: Array = []
var zones: Array = []
var exit_node = null
var checkpoints: Array = []
var fake_doors: Array = []
var gem_node = null
var gem_expected := true
var gem_got := false
var exit_flee_cfg := {}
var exit_flee_positions: Array = []
var exit_flee_i := 0
var exit_flee_warn := 0.0
var exit_flee_count := 0
var exit_available := true

var frames: Array = []
var respawn_pos := Vector2.ZERO
var default_gravity := Vector2(0, 1)
var cam_rot_target := 0.0
var cam_rot_current := 0.0
var cam_shake := 0.0
var cam_shake_t := 0.0
var slow_scale := 1.0
var cur_grav_zone := ""
var _cur_grav := Vector2(0, 1)
var _rot_state := 0.0
var _dbg_zone := 0
var _in_slow := false
var _zone_state := {}

var deaths_this_run := 0
var time_s := 0.0
var running := false
var completed := false
var _dying := false
var _respawn_t := 0.0
var _boss_dead_t := -1.0
var _hint_t := 0.0
var _hesit_t := 0.0
var _hesit_col := -1
var _standing_t := 0.0
var _last_col := -1
var _must_land_for_trap := false
var _rot_angle := 0.0
var _locked_hint := false
var _frame_cap := 9000

func _exit_tree() -> void:
	Engine.time_scale = 1.0

# ------------------------------------------------------------------ setup
func setup(id: int) -> bool:
	level_id = id
	world = Game.world_of(id)
	accent = Game.world_color(world, "accent")
	glow_col = Game.world_color(world, "glow")
	var path := "res://levels/world%d/level_%02d.json" % [world, id]
	var f := File.new()
	if not f.file_exists(path) or f.open(path, File.READ) != OK:
		push_error("Level file missing: " + path)
		return false
	var parsed = parse_json(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Bad level json: " + path)
		return false
	data = parsed
	var sz = data.get("size", [40, 23])
	size_tiles = Vector2(float(sz[0]), float(sz[1]))
	size_px = size_tiles * TILE
	_build()
	return true

func _build() -> void:
	bg = BgS.new()
	bg.setup(world)
	add_child(bg)

	camera = Camera2D.new()
	camera.zoom = Vector2(2, 2)
	camera.smoothing_enabled = true
	camera.smoothing_speed = 9.0
	camera.current = true
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(size_px.x)
	camera.limit_bottom = int(size_px.y)
	add_child(camera)

	sparks = Fx.Sparks.new()
	sparks.material = Fx.ADD
	sparks.z_index = 8
	add_child(sparks)

	if data.has("dark"):
		var dv := float(data.get("dark", 0.4))
		var cm := CanvasModulate.new()
		cm.color = Color(dv, dv, min(1.0, dv * 1.12), 1.0)
		add_child(cm)

	# boundaries
	_add_blocker(Rect2(-32, -64, 32, size_px.y + 128))
	_add_blocker(Rect2(size_px.x, -64, 32, size_px.y + 128))
	_add_blocker(Rect2(-32, -32, size_px.x + 64, 32))

	# static solids
	for s in data.get("solids", []):
		if typeof(s) == TYPE_ARRAY and s.size() >= 4:
			_add_solid(Rect2(float(s[0]) * TILE, float(s[1]) * TILE, float(s[2]) * TILE, float(s[3]) * TILE))
	# fake walls: look solid, can be walked through (maze illusion)
	for fw in data.get("fake_walls", []):
		var fs = SolidS.new()
		add_child(fs)
		fs.setup(Rect2(float(fw[0]) * TILE, float(fw[1]) * TILE, float(fw[2]) * TILE, float(fw[3]) * TILE), accent, glow_col, "ghost")
		fs.set_solid(false)
		fs.glow_on = false
		fs._glow.visible = false
		fs.update()
	# hidden walls: invisible but solid
	for hw in data.get("hidden_walls", []):
		_add_blocker(Rect2(float(hw[0]) * TILE, float(hw[1]) * TILE, float(hw[2]) * TILE, float(hw[3]) * TILE))

	# player first (so entities can hold its reference)
	player = PlayerS.new()
	add_child(player)
	player.set_abilities(Game.WORLD_ABILITIES.get(world, []))
	var sp = data.get("spawn", [2, 2])
	respawn_pos = tile_stand_px(float(sp[0]), float(sp[1]))
	player.reset_at(respawn_pos)
	player.connect("died", self, "_on_player_died")
	player.connect("jumped", self, "_on_player_jumped")
	player.connect("dashed", self, "_on_player_dashed")
	player.connect("attacked", self, "_on_player_attacked")
	camera.position = player.position
	z_index = 0

	_build_environment()
	_build_entities()
	_build_exit_and_checkpoints()
	_build_traps()
	_build_boss()

	# start
	running = true
	Pred.start_run(level_id)
	_hint_t = 4.5
	if data.has("hint_ar") or data.has("hint_en"):
		emit_signal("hint_shown", str(data.get("hint_ar", "")), str(data.get("hint_en", "")))
	camera.reset_smoothing()
	camera.force_update_scroll()

func _build_environment() -> void:
	# hazards
	for h in data.get("hazards", []):
		var kind := str(h.get("t", "spikes"))
		match kind:
			"spikes":
				var hz = HazardS.new()
				add_child(hz)
				hz.setup_spikes(spike_rect(h), str(h.get("d", "up")), accent, glow_col)
				hazards.append(hz)
			"saw":
				var hz2 = HazardS.new()
				add_child(hz2)
				var pth: Array = []
				for pt in h.get("path", []):
					pth.append(Vector2((float(pt[0]) + 0.5) * TILE, (float(pt[1]) + 0.5) * TILE))
				var c0 := Vector2((float(h.get("x", 0)) + 0.5) * TILE, (float(h.get("y", 0)) + 0.5) * TILE)
				if pth.size() == 0:
					pth = [c0]
				hz2.setup_saw(pth[0], float(h.get("r", 6.0)), pth, float(h.get("speed", 60.0)), accent, glow_col)
				hazards.append(hz2)
			"laser":
				var hz3 = HazardS.new()
				add_child(hz3)
				hz3.setup_laser(Vector2((float(h.get("x", 0)) + 0.5) * TILE, (float(h.get("y", 0)) + 0.5) * TILE),
					str(h.get("d", "down")), float(h.get("len", 6)) * TILE, float(h.get("on", 0.9)), float(h.get("off", 1.2)),
					float(h.get("phase", 0.0)), accent, glow_col)
				hazards.append(hz3)

func spike_rect(h: Dictionary) -> Rect2:
	var x := float(h.get("x", 0))
	var y := float(h.get("y", 0))
	var n := float(h.get("n", 1))
	var d := str(h.get("d", "up"))
	if d == "left" or d == "right":
		return Rect2(x * TILE, y * TILE, TILE, n * TILE)
	return Rect2(x * TILE, y * TILE, n * TILE, TILE)

func _build_entities() -> void:
	# capsules
	for c in data.get("capsules", []):
		var cap = WP.Capsule.new()
		add_child(cap)
		var cx := (float(c.get("x", 0)) + 0.5) * TILE
		var cy := (float(c.get("y", 0)) + 0.5) * TILE
		cap.setup(Vector2(cx, cy), float(c.get("half", 3)) * TILE, float(c.get("speed", 30.0)), accent, glow_col)
		resettables.append(cap)
	# movers
	for m in data.get("movers", []):
		var mv = MoverS.new()
		add_child(mv)
		var rect := Rect2(float(m.get("x", 0)) * TILE, float(m.get("y", 0)) * TILE, float(m.get("w", 2)) * TILE, 8.0)
		var to: Array = m.get("to", [m.get("x", 0), m.get("y", 0)])
		var to_center := Vector2((float(to[0]) + float(m.get("w", 2)) * 0.5) * TILE, float(to[1]) * TILE + 4.0)
		var md := str(m.get("mode", "pingpong"))
		mv.setup_platform(rect, accent, glow_col, to_center, float(m.get("t", 2.4)), md)
		mv.speed = float(m.get("speed", 70.0))
		mv.hold = float(m.get("hold", 0.3))
		mv.player_ref = player
		var trig := str(m.get("trigger", ""))
		if trig.begins_with("btn:"):
			mv.wait_btn = trig.substr(4)
			mv.mode = "trig"
		if trig.begins_with("zone:") or trig == "auto" or trig == "":
			pass
		if md == "trig" or md == "once" or mv.wait_btn != "":
			mv._state = 0
		movers.append(mv)
		resettables.append(mv)
	# spinners
	for sp in data.get("spinners", []):
		var sv = MoverS.new()
		add_child(sv)
		var cx := (float(sp.get("cx", 0)) + 0.5) * TILE
		var cy := (float(sp.get("cy", 0)) + 0.5) * TILE
		var pv: Array = sp.get("pivot", [sp.get("cx", 0), sp.get("cy", 0)])
		var pivot := Vector2((float(pv[0]) + 0.5) * TILE, (float(pv[1]) + 0.5) * TILE)
		var radius := Vector2(cx, cy).distance_to(pivot)
		sv.setup_spinner(Vector2(cx, cy), float(sp.get("len", 2)) * TILE, accent, glow_col, pivot, radius, float(sp.get("speed", 0.9)), float(sp.get("ang", 0.0)))
		resettables.append(sv)
	# conveyors
	for cv in data.get("conveyors", []):
		var cvec = MoverS.new()
		add_child(cvec)
		cvec.setup_conveyor(Rect2(float(cv.get("x", 0)) * TILE, float(cv.get("y", 0)) * TILE, float(cv.get("w", 2)) * TILE, 8.0), accent, glow_col, float(cv.get("speed", 60.0)))
		resettables.append(cvec)
	# launchers
	for l in data.get("launchers", []):
		var ln = WP.Launcher.new()
		add_child(ln)
		var w := float(l.get("w", 1))
		ln.setup(Vector2(float(l.get("x", 0)) * TILE + w * 8.0, float(l.get("y", 0)) * TILE - 4.0), str(l.get("dir", "up")), float(l.get("power", 520.0)), w, accent, glow_col)
		launchers.append(ln)
		resettables.append(ln)
	# buttons
	for b in data.get("buttons", []):
		var bt = WP.Plate.new()
		add_child(bt)
		var bid := str(b.get("id", "a"))
		bt.setup(Vector2((float(b.get("x", 0)) + 0.5) * TILE, float(b.get("y", 0)) * TILE - 3.0), bid, str(b.get("mode", "hold")), accent, glow_col)
		bt.connect("toggled", self, "_on_button_toggled", [bid])
		if not buttons.has(bid):
			buttons[bid] = []
		buttons[bid].append(bt)
		resettables.append(bt)
	# gates
	for g in data.get("gates", []):
		var gt = WP.Gate.new()
		add_child(gt)
		var gid := str(g.get("id", "a"))
		gt.setup(Rect2(float(g.get("x", 0)) * TILE, float(g.get("y", 0)) * TILE, float(g.get("w", 1)) * TILE, float(g.get("h", 1)) * TILE), gid, accent, glow_col, bool(g.get("invert", false)))
		gates[gid] = gt
		resettables.append(gt)
	# portals
	var plist: Array = data.get("portals", [])
	var i := 0
	while i + 1 < plist.size():
		var a = plist[i]
		var b2 = plist[i + 1]
		var pa = Vector2((float(a.get("x", 0)) + 0.5) * TILE, (float(a.get("y", 0)) + 0.5) * TILE)
		var pb = Vector2((float(b2.get("x", 0)) + 0.5) * TILE, (float(b2.get("y", 0)) + 0.5) * TILE)
		var p1 = WP.Warp.new()
		add_child(p1)
		p1.setup(pa, pb, accent, glow_col)
		var p2 = WP.Warp.new()
		add_child(p2)
		p2.setup(pb, pa, accent, glow_col)
		portals.append(p1)
		portals.append(p2)
		resettables.append(p1)
		resettables.append(p2)
		i += 2
	# anchors
	for a2 in data.get("anchors", []):
		var an = WP.Anchor.new()
		add_child(an)
		an.setup(Vector2((float(a2[0]) + 0.5) * TILE, (float(a2[1]) + 0.5) * TILE), accent, glow_col)
	# zones
	for z in data.get("zones", []):
		var zn = WP.Zone.new()
		add_child(zn)
		zn.setup(Rect2(float(z.get("x", 0)) * TILE, float(z.get("y", 0)) * TILE, float(z.get("w", 1)) * TILE, float(z.get("h", 1)) * TILE), str(z.get("t", "wind")), z, accent)
		zones.append(zn)

func _build_exit_and_checkpoints() -> void:
	var ex: Array = data.get("exit", [5, 5])
	exit_node = WP.Exit.new()
	add_child(exit_node)
	exit_node.setup(exit_px(float(ex[0]), float(ex[1])), accent, glow_col)
	exit_node.connect("reached", self, "_on_exit_reached")
	if data.has("door_flee"):
		exit_flee_cfg = data["door_flee"]
		exit_flee_positions = []
		for fp in exit_flee_cfg.get("positions", []):
			exit_flee_positions.append(exit_px(float(fp[0]), float(fp[1])))
		if exit_flee_positions.size() > 0:
			exit_node.position = exit_flee_positions[0]
		exit_flee_i = 0
		exit_flee_count = 0
	# checkpoints
	var cps: Array = []
	if data.has("checkpoint"):
		cps.append(data["checkpoint"])
	for c2 in data.get("checkpoints", []):
		cps.append(c2)
	for cp in cps:
		var node = WP.Checkpoint.new()
		add_child(node)
		node.setup(Vector2((float(cp[0]) + 0.5) * TILE, (float(cp[1]) + 1.0) * TILE - 8.0), accent, glow_col, tile_stand_px(float(cp[0]), float(cp[1])))
		checkpoints.append(node)
	# gems
	if data.has("gem") and data["gem"] != null:
		var gm: Array = data["gem"]
		gem_node = WP.Gem.new()
		add_child(gem_node)
		gem_node.setup(Vector2((float(gm[0]) + 0.5) * TILE, (float(gm[1]) + 0.5) * TILE), accent, glow_col, true)
		gem_node.connect("picked", self, "_on_gem_picked")
		gem_expected = true
	else:
		gem_expected = false
	# fake doors
	for fd in data.get("fake_doors", []):
		var fdn = WP.FakeDoor.new()
		add_child(fdn)
		fdn.setup(exit_px(float(fd[0]), float(fd[1])), accent, glow_col)
		fdn.connect("broke", self, "_on_fake_door_break")
		fake_doors.append(fdn)

func _noop() -> void:
	pass

func _build_traps() -> void:
	for t in data.get("traps", []):
		var tr = TrapS.new()
		add_child(tr)
		tr.setup(str(t.get("t", "spike_pop")), t, accent, glow_col)
		tr.level_id = level_id
		tr.set_player(player)
		tr.echoes = echo_list
		tr.gate = gates.get(str(t.get("gate", "")), null)
		traps.append(tr)
		resettables.append(tr)
	# predicted candidates (armed before play, chosen from the player's learned habits)
	var cands: Array = data.get("trap_candidates", [])
	var budget := int(data.get("trap_budget", 0))
	if cands.size() > 0 and budget > 0:
		var chosen: Array = Pred.choose_traps(level_id, cands, budget)
		for ci in chosen:
			var c: Dictionary = cands[ci]
			var warn := 0.34
			var stay := 0.85
			if Pred.fair_mode(level_id, int(c.get("x", 0))):
				warn = 0.5
				stay = 0.65
			var params := {"x": c.get("x", 0), "y": c.get("y", 0), "w": c.get("w", 1), "trig": "zone",
				"tx": c.get("x", 0), "tw": c.get("w", 1), "need_floor": true, "warn": warn, "stay": stay, "retract": true, "pred": true}
			var tp = TrapS.new()
			add_child(tp)
			tp.setup("spike_pop", params, accent, glow_col)
			tp.level_id = level_id
			tp.set_player(player)
			traps.append(tp)
			resettables.append(tp)
	# echoes
	var echo_defs: Array = []
	var e = data.get("echo", null)
	if typeof(e) == TYPE_ARRAY:
		echo_defs = e
	elif typeof(e) == TYPE_BOOL and e:
		echo_defs = [2.0]
	elif typeof(e) == TYPE_REAL or typeof(e) == TYPE_INT:
		echo_defs = [float(e)]
	for dl in echo_defs:
		var ec = EchoS.new()
		add_child(ec)
		ec.delay = float(dl)
		ec.player = player
		ec.visible = false
		ec.color = Color("#FF2D55")
		if bool(data.get("echo_mirror", false)):
			ec.mirror = true
			ec.mirror_cx = size_px.x * 0.5
		echo_list.append(ec)
		resettables.append(ec)

func _build_boss() -> void:
	var bk := str(data.get("boss", ""))
	if bk == "":
		return
	var ar: Array = data.get("arena", [2, 3, size_tiles.x - 4, size_tiles.y - 6])
	arena = Rect2(float(ar[0]) * TILE, float(ar[1]) * TILE, float(ar[2]) * TILE, float(ar[3]) * TILE)
	boss = BossS.new()
	add_child(boss)
	boss.setup(bk, arena, player, self, accent, glow_col)
	boss.active = true
	boss.connect("defeated", self, "_on_boss_defeated")
	boss.connect("phase_changed", self, "_on_boss_phase")
	boss.boss_name_ar = _boss_title(bk, 0)
	boss.boss_name_en = _boss_title(bk, 1)
	# lock the camera into the arena for the fight
	camera.limit_left = int(arena.position.x)
	camera.limit_top = int(arena.position.y)
	camera.limit_right = int(arena.end.x)
	camera.limit_bottom = int(arena.end.y)
	exit_node.opened = false
	exit_node.visible = false
	exit_available = false
	boss.active = true
	emit_signal("boss_banner", boss.boss_name_ar, boss.boss_name_en, "٣ أطوار", "3 phases")

func _boss_title(kind: String, idx: int) -> String:
	var row = {"watcher": ["المراقب", "The Watcher"], "twin": ["التوأم", "The Twin"], "weaver": ["ناسج الأسلاك", "The Wire Weaver"], "shadow": ["الظل", "The Shadow"], "self": ["أنت", "Yourself"]}.get(kind, ["الزعيم", "Boss"])
	return row[idx]

# ------------------------------------------------------------------ coordinate helpers
func tile_stand_px(col: float, row: float) -> Vector2:
	return Vector2((col + 0.5) * TILE, (row + 1.0) * TILE - 7.0)

func exit_px(col: float, row: float) -> Vector2:
	return Vector2((col + 0.5) * TILE, (row + 1.0) * TILE - 10.0)

func _add_solid(r: Rect2) -> void:
	var s = SolidS.new()
	add_child(s)
	s.setup(r, accent, glow_col, "solid")

func _add_blocker(r: Rect2) -> void:
	var b := StaticBody2D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	var cs := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.extents = r.size * 0.5
	cs.shape = sh
	cs.position = r.position + r.size * 0.5
	b.add_child(cs)
	add_child(b)

# ------------------------------------------------------------------ input events from player
func _on_player_jumped(kind) -> void:
	var col := int(player.position.x / TILE)
	var ed := _edge_ahead(col)
	Pred.record_jump(level_id, col, ed)
	_hesit_t = 0.0
	Snd.sfx("jump" if kind == "ground" else ("double_jump" if kind == "double" else "wall_jump"), -5.0, 1.0 + (0.12 if kind == "double" else 0.0))

func _on_player_dashed(dirv) -> void:
	var col := int(player.position.x / TILE)
	Pred.record_dash(level_id, col)
	if boss != null and boss.active:
		boss.on_player_dash(dirv)
	sparks.emit(player.position, Color("#39A8FF"), 6, 60.0, 0.3, 2.0, -dirv, 1.2, 120.0)

func _on_player_attacked(pos: Vector2, dirv: Vector2) -> void:
	sparks.emit(pos, Color("#BFF3FF"), 5, 70.0, 0.25, 2.0, dirv, 1.4, 60.0)
	if boss != null and boss.active and boss.state != "dead":
		boss.pulse_hit(pos)
	for n in get_tree().get_nodes_in_group("pulse_target"):
		if n.has_method("pulse_hit") and n.position.distance_to(pos) < 24.0:
			n.pulse_hit()
			sparks.emit(n.position, Color("#FF7A6B"), 10, 90.0, 0.35, 2.2, Vector2.ZERO, PI, 200.0)

func _edge_ahead(col: int) -> float:
	# distance (tiles) to the pit edge in front of the player, -1 if none within 9 tiles
	if player == null:
		return -1.0
	var dirn = player.facing
	var foot_row := int((player.position.y + 7.0 + 2.0) / TILE)
	for dx in range(1, 10):
		var c: int = col + int(dirn) * dx
		if not _tile_has_floor(c, foot_row) and _tile_has_floor(c, foot_row + 1) == false:
			# is there a gap at all? check that the column under is empty for 3 tiles
			if not _tile_has_floor(c, foot_row + 1) and not _tile_has_floor(c, foot_row + 2) and not _tile_has_floor(c, foot_row + 3):
				return float(dx - 1)
	return -1.0

var _solid_cells := {}
func _index_solids() -> void:
	_solid_cells.clear()
	for s in data.get("solids", []):
		if typeof(s) == TYPE_ARRAY and s.size() >= 4:
			for x in range(int(s[0]), int(s[0] + s[2])):
				for y in range(int(s[1]), int(s[1] + s[3])):
					_solid_cells["%d,%d" % [x, y]] = true

func _tile_has_floor(col: int, row: int) -> bool:
	if _solid_cells.empty():
		_index_solids()
	return _solid_cells.has("%d,%d" % [col, row])

# ------------------------------------------------------------------ button / gate plumbing
func _on_button_toggled(_active: bool, bid: String) -> void:
	var arr: Array = buttons.get(bid, [])
	var any := false
	for b in arr:
		if b != null and b.active:
			any = true
	for gid in gates.keys():
		var gt = gates[gid]
		if gid == bid or gid.begins_with(bid + "_"):
			gt.set_open(any != gt.invert)
	for mv in movers:
		if mv.wait_btn == bid and any:
			mv.trigger(0.05)

# ------------------------------------------------------------------ gem / fake door
func _on_gem_picked() -> void:
	gem_got = true
	Snd.sfx("gem")
	sparks.emit(gem_node.position, glow_col, 18, 95.0, 0.5, 2.4, Vector2.ZERO, PI, 120.0)
	sparks.emit(gem_node.position, accent, 10, 60.0, 0.45, 2.0, Vector2.ZERO, PI, 60.0)

func _on_fake_door_break(pos: Vector2) -> void:
	sparks.emit(pos + Vector2(0, -4), accent, 20, 110.0, 0.5, 2.4, Vector2.ZERO, PI, 260.0)

# ------------------------------------------------------------------ death & respawn
func _on_player_died() -> void:
	if _dying or completed:
		return
	_dying = true
	deaths_this_run += 1
	Game.total_deaths += 1
	Pred.record_death(level_id, int(player.position.x / TILE))
	sparks.emit(player.position, Color("#7DD3FF"), 22, 110.0, 0.45, 2.4, Vector2.ZERO, PI, 180.0)
	sparks.emit(player.position, accent, 8, 70.0, 0.4, 2.0, Vector2.ZERO, PI, 90.0)
	Snd.sfx("death", -2.0)
	shake(5.0)
	_respawn_t = 0.15

func _respawn() -> void:
	_dying = false
	frames.clear()
	for r in resettables:
		if r != null and is_instance_valid(r) and r.has_method("reset_state"):
			r.reset_state()
	for h in hazards:
		h.reset_state()
	for tr in traps:
		tr.echoes = echo_list
	if boss != null and boss.active:
		boss.reset_for_retry()
	# exit flee reset
	if exit_flee_positions.size() > 0 and not completed:
		exit_flee_i = 0
		exit_flee_count = 0
		exit_flee_warn = 0.0
		exit_node.position = exit_flee_positions[0]
		exit_node.fleeing = false
		exit_node.opened = exit_available
	for fd in fake_doors:
		fd.broken = false
		fd.update()
	# gravity / rotation reset
	_set_gravity(Vector2(0, 1), 0.0)
	Engine.time_scale = 1.0
	_in_slow = false
	cur_grav_zone = ""
	_cur_grav = Vector2(0, 1)
	_rot_state = 0.0
	player.reset_at(respawn_pos)
	player.set_abilities(Game.WORLD_ABILITIES.get(world, []))
	camera.position = player.position + Vector2(0, -8)
	camera.offset = Vector2.ZERO
	if arena.size.x > 0.0:
		camera.limit_left = int(arena.position.x)
		camera.limit_top = int(arena.position.y)
		camera.limit_right = int(arena.end.x)
		camera.limit_bottom = int(arena.end.y)
	camera.reset_smoothing()
	_hesit_t = 0.0
	Snd.sfx("retry", -10.0, 1.1)
	emit_signal("respawn_flash")

# ------------------------------------------------------------------ boss callbacks
func _on_boss_defeated() -> void:
	_boss_dead_t = 0.0

func _on_boss_phase(p: int) -> void:
	shake(5.0)
	emit_signal("boss_banner", boss.boss_name_ar + " — الطور " + str(p), boss.boss_name_en + " — phase " + str(p), "", "")

func get_delayed_player_pos(delay: float) -> Vector2:
	var idx := frames.size() - 1 - int(delay * 60.0)
	if idx < 0 or idx >= frames.size():
		return Vector2.ZERO
	return frames[idx][0]

func burst(pos: Vector2, col: Color, n: int) -> void:
	sparks.emit(pos, col, n, 120.0, 0.55, 2.6, Vector2.ZERO, PI, 220.0)

func shake(amount: float) -> void:
	if not Game.shake_on:
		return
	cam_shake = max(cam_shake, amount * 0.5)
	cam_shake_t = max(cam_shake_t, 0.22)
	# shake decays in _physics_process
func shake_raw(amount: float) -> void:
	cam_shake = max(cam_shake, amount)

# ------------------------------------------------------------------ gravity / rotation
func _set_gravity(g: Vector2, rot_rad: float) -> void:
	player.gravity_dir = g.normalized()
	player.control_rotation = rot_rad
	player.air_dash_ok = true
	player.double_ok = player.abilities["double_jump"]
	cam_rot_target = rot_rad
	if rot_rad == 0.0:
		camera.limit_left = 0
		camera.limit_top = 0
		camera.limit_right = int(size_px.x)
		camera.limit_bottom = int(size_px.y)
	else:
		camera.limit_left = -100000
		camera.limit_top = -100000
		camera.limit_right = 100000
		camera.limit_bottom = 100000

# ------------------------------------------------------------------ main loop
func _physics_process(dt: float) -> void:
	if not running or player == null:
		return
	if _dying:
		_respawn_t -= dt
		if _respawn_t <= 0.0:
			_respawn()
		return
	time_s += dt
	Pred.add_time(level_id, dt)

	# frame recording for echoes / shadow boss / imitation
	if frames.size() >= _frame_cap:
		frames.pop_front()
	frames.append([player.position, player.facing])

	# echoes
	for e2 in echo_list:
		e2.set_from_buffer(frames, player.position, not player.dead)

	# camera
	var look := Vector2(clamp(player.vel.x * 0.06, -10.0, 10.0), -6.0)
	camera.position = player.position + look
	cam_rot_current = lerp_angle(cam_rot_current, cam_rot_target, clamp(dt * 7.0, 0.0, 1.0))
	camera.rotation = cam_rot_current
	if cam_shake_t > 0.0:
		cam_shake_t -= dt
		cam_shake = max(0.0, cam_shake - dt * 18.0)
		camera.offset = Vector2(rand_range(-1.0, 1.0), rand_range(-1.0, 1.0)) * cam_shake
	else:
		camera.offset = camera.offset.linear_interpolate(Vector2.ZERO, clamp(dt * 16.0, 0.0, 1.0))

	# collision shape camera limits when no boss arena: follow the level bounds
	_update_zones(dt)
	_apply_belt(dt)
	_update_checkpoints()
	_update_flee(dt)
	_check_kill_plane()
	_update_hesitation(dt)

	# boss death → open exit
	if _boss_dead_t >= 0.0:
		_boss_dead_t += dt
		if _boss_dead_t > 0.9 and not exit_available:
			exit_available = true
			exit_node.position = exit_px(float(data.get("exit", [5, 5])[0]), float(data.get("exit", [5, 5])[1]))
			exit_node.opened = true
			exit_node.visible = true
			Snd.sfx("checkpoint", -2.0)
			burst(exit_node.position, accent, 16)
			# unlock the camera
			camera.limit_left = 0
			camera.limit_top = 0
			camera.limit_right = int(size_px.x)
			camera.limit_bottom = int(size_px.y)

func _update_zones(dt: float) -> void:
	var gravity := Vector2(0, 1)
	var rot := 0.0
	var slow := false
	var wind := Vector2.ZERO
	var invert := false
	for z in zones:
		if z.inside:
			match z.kind:
				"wind":
					wind += z.wind
				"slow":
					slow = true
				"invert":
					invert = true
				"grav":
					gravity = Vector2(0, -1) if z.grav == "up" else Vector2(0, 1)
					rot = 0.0
				"rot":
					var nr := deg2rad(float(z.rot))
					if _rot_state != nr:
						_rot_state = nr
						Snd.sfx("portal", -4.0, 0.8)
						shake(3.0)
	if _rot_state != 0.0:
		rot = _rot_state
		gravity = Vector2(-sin(rot), cos(rot))
	if wind != Vector2.ZERO:
		player.ext_force += wind
	player.invert_controls = invert
	if slow != _in_slow:
		_in_slow = slow
		set_slow(slow)
	if _cur_grav != gravity or cam_rot_target != rot:
		_cur_grav = gravity
		_set_gravity(gravity, rot)

func _apply_belt(dt: float) -> void:
	if player == null or not player.on_floor:
		return
	for i in range(player.get_slide_count()):
		var c = player.get_slide_collision(i)
		if c != null and c.collider != null and c.collider.get("belt") != null and abs(float(c.collider.belt)) > 0.1:
			player.position.x += float(c.collider.belt) * dt * 0.5
			break

func set_slow(on: bool) -> void:
	if on:
		Engine.time_scale = 0.55
	else:
		Engine.time_scale = 1.0

func _update_checkpoints() -> void:
	for cp in checkpoints:
		if cp.activated:
			var px: Vector2 = cp.respawn_px
			if respawn_pos != px:
				respawn_pos = px

func _update_flee(dt: float) -> void:
	if exit_flee_positions.size() == 0 or completed or not exit_available:
		return
	var max_moves := int(exit_flee_cfg.get("moves", 99))
	var radius := float(exit_flee_cfg.get("radius", 30.0))
	var warn := float(exit_flee_cfg.get("warn", 0.22))
	var d = player.position.distance_to(exit_node.position + Vector2(0, -4))
	if exit_flee_warn > 0.0:
		exit_flee_warn -= dt
		exit_node.fleeing = true
		if exit_flee_warn <= 0.0:
			exit_flee_i += 1
			exit_flee_count += 1
			if exit_flee_i < exit_flee_positions.size() and exit_flee_count <= max_moves:
				burst(exit_node.position, accent, 14)
				exit_node.position = exit_flee_positions[exit_flee_i]
				Snd.sfx("portal", -2.0, 1.4)
				exit_node.fleeing = false
			else:
				exit_node.fleeing = false
	elif d < radius and exit_flee_count < max_moves and exit_flee_i + 1 < exit_flee_positions.size():
		exit_flee_warn = warn
		Snd.sfx("warning", -4.0, 1.3)

func _check_kill_plane() -> void:
	if player.position.y > size_px.y + 28.0:
		player.kill()
	elif player.position.x < -20.0 or player.position.y < -40.0:
		player.kill()

func _update_hesitation(dt: float) -> void:
	if player.on_floor:
		var ix: float = Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
		if abs(ix) < 0.15 and abs(player.vel.x) < 12.0:
			_standing_t += dt
			_hesit_col = int(player.position.x / TILE)
		else:
			if _standing_t > 0.55 and _hesit_col >= 0:
				Pred.record_hesitate(level_id, _hesit_col)
			_standing_t = 0.0
			_hesit_col = -1
	else:
		_standing_t = 0.0

func _on_exit_reached() -> void:
	if not running or completed or not exit_available:
		return
	_complete()

func _complete() -> void:
	completed = true
	running = false
	Engine.time_scale = 1.0
	player.control_enabled = false
	player.vel = Vector2.ZERO
	Snd.sfx("win", -2.0)
	burst(exit_node.position, accent, 26)
	burst(exit_node.position, Color(1, 1, 1), 12)
	Game.record_result(level_id, time_s, deaths_this_run, gem_got, true)
	Pred.save_data()
	emit_signal("level_completed", level_id)

func force_complete_for_test() -> void:
	_complete()
