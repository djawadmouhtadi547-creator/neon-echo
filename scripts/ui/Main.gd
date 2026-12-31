extends Node
# ----------------------------------------------------------------------------
# Main — root scene: screens (menu, world map, settings, story, endings),
# level lifetime, HUD, pause, level-complete overlay and input routing.
# ----------------------------------------------------------------------------
const UiKitS = preload("res://scripts/ui/UiKit.gd")
const LevelS = preload("res://scripts/game/Level.gd")
const HudS = preload("res://scripts/ui/HUD.gd")
const MenuBgS = preload("res://scripts/ui/MenuBackdrop.gd")

const ABILITY_NAMES := {
	"dash": ["انطلاق", "Dash"], "wall_jump": ["قفز الجدار", "Wall jump"],
	"double_jump": ["قفزة مزدوجة", "Double jump"], "grapple": ["خطاف", "Grapple"]
}
const SPEAKERS := {
	"echo": ["الصدى", "Echo", "FF4D6D"], "machine": ["الآلة", "The Machine", "FFE600"], "hero": ["أنت", "You", "7DD3FF"]
}

var ui
var screen_layer: CanvasLayer
var screen_root: Control
var overlay_layer: CanvasLayer
var overlay_root: Control
var menu_bg = null
var level = null
var hud = null
var cur_screen := "menu"
var _pause_open := false
var _bind_action := ""
var _settings_from := "menu"
var _story_lines: Array = []
var _story_idx := 0
var _story_next := ""
var _story_args: Array = []
var _story_speaker_l: Label
var _story_text_l: Label
var _story_hint_l: Label
var _story_prog_l: Label
var _story_card: Panel
var _complete_shown := false
var _story_overlay_open := false

func _ready() -> void:
	pause_mode = Node.PAUSE_MODE_PROCESS
	ui = UiKitS.new()
	screen_layer = CanvasLayer.new()
	screen_layer.layer = 5
	screen_layer.pause_mode = Node.PAUSE_MODE_PROCESS
	add_child(screen_layer)
	screen_root = Control.new()
	screen_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen_layer.add_child(screen_root)
	ui.full_rect(screen_root)
	overlay_layer = CanvasLayer.new()
	overlay_layer.layer = 20
	overlay_layer.pause_mode = Node.PAUSE_MODE_PROCESS
	add_child(overlay_layer)
	overlay_root = Control.new()
	overlay_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_layer.add_child(overlay_root)
	ui.full_rect(overlay_root)
	show_menu()
	if "--autotest" in OS.get_cmdline_args():
		call_deferred("_autotest")
	elif "--mechtest" in OS.get_cmdline_args():
		call_deferred("_mechtest")
	elif "--uitest" in OS.get_cmdline_args():
		call_deferred("_uitest")

# ------------------------------------------------------------------ helpers
func _free_level() -> void:
	if level != null and is_instance_valid(level):
		level.queue_free()
	level = null
	if hud != null and is_instance_valid(hud):
		hud.queue_free()
	hud = null

func _clear_all_ui() -> void:
	ui.clear_children(overlay_root)
	ui.clear_children(screen_root)
	menu_bg = null
	_story_overlay_open = false

func _make_bg(world_id: int) -> void:
	menu_bg = MenuBgS.new()
	ui.full_rect(menu_bg)
	screen_root.add_child(menu_bg)
	menu_bg.set_world(world_id)
	menu_bg.rect_min_size = Vector2(1280, 720)

# ------------------------------------------------------------------ main menu
func show_menu() -> void:
	get_tree().paused = false
	_pause_open = false
	_bind_action = ""
	_free_level()
	_clear_all_ui()
	cur_screen = "menu"
	Snd.play_music("menu")
	_make_bg(1)
	var t = ui.heading("صدى النيون", "NEON ECHO", 66, Color("#FFFFFF"))
	ui.place(t, 240, 150, 800, 80)
	screen_root.add_child(t)
	var sub = ui.label(Ar.s("الآلة تتعلّم منك", "The machine learns from you"), 20, Color("#AEB9D0"), Label.ALIGN_CENTER)
	ui.place(sub, 340, 232, 600, 28)
	screen_root.add_child(sub)

	var box := VBoxContainer.new()
	ui.place(box, 480, 300, 320, 300)
	box.alignment = BoxContainer.ALIGN_CENTER
	box.add_constant_override("separation", 12)
	screen_root.add_child(box)
	var started := Game.completed_count() > 0
	var b_start = ui.button("متابعة" if started else "ابدأ اللعب", "Continue" if started else "Start", 320, 46, 22, true)
	ui.bind(b_start, self, "_menu_start")
	box.add_child(b_start)
	var b_map = ui.button("خريطة العوالم", "World map", 320, 46, 20)
	ui.bind(b_map, self, "show_worldmap", [Game.world_of(Game.highest_unlocked())])
	box.add_child(b_map)
	var b_set = ui.button("الإعدادات", "Settings", 320, 46, 20)
	ui.bind(b_set, self, "show_settings", ["menu"])
	box.add_child(b_set)
	var b_quit = ui.button("خروج", "Quit", 320, 46, 20)
	b_quit.connect("pressed", get_tree(), "quit")
	box.add_child(b_quit)
	b_start.grab_focus()

	var foot = ui.label(Ar.s("المراحل المنجزة %d/50   ◆ الجواهر %d/50   ☠ الموتات %d" % [Game.completed_count(), Game.gems_count(), Game.total_deaths],
		"Levels %d/50   ◆ Gems %d/50   ☠ Deaths %d" % [Game.completed_count(), Game.gems_count(), Game.total_deaths]), 16, Color("#7F8AA3"), Label.ALIGN_CENTER)
	ui.place(foot, 240, 664, 800, 26)
	screen_root.add_child(foot)
	var ver = ui.label("NEON ECHO  ·  Godot 3.5 GLES2", 13, Color("#4F586E"), Label.ALIGN_CENTER)
	ui.place(ver, 240, 690, 800, 20)
	screen_root.add_child(ver)

func _menu_start() -> void:
	if Game.completed_count() == 0 and not Game.seen_story.get("intro", false):
		Game.seen_story["intro"] = true
		Game.save_game()
		play_story(["intro", "before_world_1"], "_after_story_start_level", [1])
	else:
		_enter_level(Game.highest_unlocked())

func _enter_level(id: int) -> void:
	var w := Game.world_of(id)
	var key := "before_world_%d" % w
	if id == w * 10 - 9 and w >= 2 and not Game.seen_story.get(key, false):
		Game.seen_story[key] = true
		Game.save_game()
		play_story([key], "_after_story_start_level", [id])
	else:
		start_level(id)

func _after_story_start_level(id: int) -> void:
	start_level(id)

# ------------------------------------------------------------------ world map
func show_worldmap(focus_world: int = 1) -> void:
	get_tree().paused = false
	_pause_open = false
	_bind_action = ""
	_free_level()
	_clear_all_ui()
	cur_screen = "map"
	Snd.play_music("menu")
	_make_bg(clamp(focus_world, 1, 5))
	var t = ui.heading("خريطة العوالم", "World map", 34, Color("#FFFFFF"))
	ui.place(t, 240, 18, 800, 44)
	screen_root.add_child(t)
	var sub = ui.label(Ar.s("اختر مرحلة مفتوحة — كل زعيم يكمل عالمه", "Pick an unlocked level — every boss completes its world"), 15, Color("#8C96AD"), Label.ALIGN_CENTER)
	ui.place(sub, 240, 60, 800, 22)
	screen_root.add_child(sub)
	for w in range(1, 6):
		_build_world_column(w, 20.0 + float(w - 1) * 250.0)
	var back = ui.button("رجوع", "Back", 200, 40, 18)
	ui.bind(back, self, "show_menu")
	ui.place(back, 24, 668, 200, 40)
	screen_root.add_child(back)
	var foot = ui.label(Ar.s("◆ الجواهر %d/50" % Game.gems_count(), "◆ Gems %d/50" % Game.gems_count()), 16, Color("#AEB9D0"), Label.ALIGN_CENTER)
	ui.place(foot, 840, 676, 240, 24)
	screen_root.add_child(foot)

func _build_world_column(w: int, x: float) -> void:
	var info: Dictionary = Game.world_info(w)
	var wc := Color("#" + str(info["accent"]))
	var card := Panel.new()
	var sb = ui.style_box(Color("#090a14"), Color(wc.r, wc.g, wc.b, 0.55), 2, 6)
	card.add_stylebox_override("panel", sb)
	ui.place(card, x, 92, 240, 566)
	screen_root.add_child(card)
	var head = ui.label(Ar.s("%d · %s" % [w, info["ar"]], "%d · %s" % [w, info["en"]]), 18, wc, Label.ALIGN_CENTER, true)
	ui.place(head, 0, 10, 240, 26)
	card.add_child(head)
	var ab: Array = Game.WORLD_ABILITIES.get(w, [])
	var ab_text := "—"
	if ab.size() > 0:
		var names: Array = []
		for a in ab:
			names.append(Ar.s(ABILITY_NAMES[a][0], ABILITY_NAMES[a][1]))
		ab_text = PoolStringArray(names).join(" · ")
	var ab_l = ui.label(Ar.s("القدرات: " + ab_text if ab.size() > 0 else "بلا قدرات خاصة", "Abilities: " + ab_text if ab.size() > 0 else "No special abilities"), 12, Color("#8C96AD"), Label.ALIGN_CENTER)
	ui.place(ab_l, 6, 38, 228, 20)
	card.add_child(ab_l)
	for i in range(1, 11):
		var id := (w - 1) * 10 + i
		var unlocked := Game.level_unlocked(id)
		var done := Game.level_done(id)
		var gem := Game.level_gem(id)
		var is_boss := (i == 10)
		var label_text := ("%d %s" % [id, "♛" if is_boss else ""]) + ("  ◆" if gem else "")
		if Ar.rtl():
			label_text = ("♛ " if is_boss else "") + str(id) + ("  ◆" if gem else "")
		var b := Button.new()
		b.text = label_text
		b.rect_min_size = Vector2(104, 46)
		b.add_font_override("font", Game.font(17, is_boss))
		b.focus_mode = Control.FOCUS_ALL
		ui.style_button(b, done)
		if not unlocked:
			b.disabled = true
		else:
			if done:
				b.add_color_override("font_color", wc)
			ui.bind(b, self, "_on_map_level", [id])
		b.hint_tooltip = Ar.s(Game.level_name(id), Game.index_levels.get(str(id), {}).get("en", ""))
		var col := (i - 1) % 2
		var row := (i - 1) / 2
		ui.place(b, 12 + col * 110, 70 + row * 56, 104, 46)
		card.add_child(b)
	# world footer: boss name hint
	var wkey := str(w)
	var boss_ar: String = ["", "المراقب", "التوأم", "ناسج الأسلاك", "الظل", "أنت"][w]
	var boss_en: String = ["", "The Watcher", "The Twin", "The Wire Weaver", "The Shadow", "Yourself"][w]
	var bl = ui.label(Ar.s("الزعيم: " + boss_ar if w < 5 else "الزعيم: أنت", "Boss: " + boss_en), 13, Color("#8C96AD"), Label.ALIGN_CENTER)
	ui.place(bl, 6, 380, 228, 22)
	card.add_child(bl)
	var quote = ui.label(Ar.s(Game.story.get("loading_quotes", [{}])[(w - 1) % 8].get("ar", "") if Game.story.get("loading_quotes", []).size() > 0 else "", Game.story.get("loading_quotes", [{}])[(w - 1) % 8].get("en", "") if Game.story.get("loading_quotes", []).size() > 0 else ""), 12, Color("#5F576E"), Label.ALIGN_CENTER)
	quote.autowrap = false
	ui.place(quote, 12, 500, 216, 56)
	quote.clip_text = true
	card.add_child(quote)

func _on_map_level(id: int) -> void:
	_enter_level(id)

# ------------------------------------------------------------------ settings
func show_settings(from: String = "menu") -> void:
	_settings_from = from
	_bind_action = ""
	if from == "menu":
		cur_screen = "settings"
		ui.clear_children(overlay_root)
	ui.clear_children(overlay_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.05, 0.94)
	ui.full_rect(dim)
	overlay_root.add_child(dim)
	var t = ui.heading("الإعدادات", "Settings", 34, Color("#FFFFFF"))
	ui.place(t, 240, 26, 800, 44)
	overlay_root.add_child(t)
	var x := 380.0
	var y := 96.0
	var w := 520.0
	# language
	var lang_b = ui.button("English" if Ar.rtl() else "العربية", "English" if Ar.rtl() else "العربية", 180, 40, 18)
	ui.bind(lang_b, self, "_toggle_lang")
	_settings_row(y, "اللغة", "Language", [lang_b], 180.0)
	y += 54.0
	# music
	var mval = ui.label("%d%%" % int(round(Game.music_vol * 100.0)), 17, ui.TEXT, Label.ALIGN_CENTER)
	var m_minus = ui.button("−", "−", 44, 38, 20)
	ui.bind(m_minus, self, "_vol_step", ["music", -0.1])
	var m_plus = ui.button("+", "+", 44, 38, 20)
	ui.bind(m_plus, self, "_vol_step", ["music", 0.1])
	_settings_row(y, "الموسيقى", "Music", [m_minus, mval, m_plus], 44.0, 44.0, 44.0, mval)
	y += 54.0
	var sval = ui.label("%d%%" % int(round(Game.sfx_vol * 100.0)), 17, ui.TEXT, Label.ALIGN_CENTER)
	var s_minus = ui.button("−", "−", 44, 38, 20)
	ui.bind(s_minus, self, "_vol_step", ["sfx", -0.1])
	var s_plus = ui.button("+", "+", 44, 38, 20)
	ui.bind(s_plus, self, "_vol_step", ["sfx", 0.1])
	_settings_row(y, "المؤثرات", "Sound FX", [s_minus, sval, s_plus], 44.0, 44.0, 44.0, sval)
	y += 54.0
	var sh_b = ui.button("مفعّل" if Game.shake_on else "معطّل", "On" if Game.shake_on else "Off", 180, 40, 18)
	ui.bind(sh_b, self, "_toggle_shake")
	_settings_row(y, "اهتزاز الكاميرا", "Camera shake", [sh_b], 180.0)
	y += 60.0
	var kb_head = ui.label(Ar.s("تغيير الأزرار — اضغط الزر ثم اضغط المفتاح أو زر اليد الجديد", "Key bindings — click a button, then press the new key or pad button"), 14, Color("#8C96AD"), Label.ALIGN_CENTER)
	ui.place(kb_head, 240, y, 800, 22)
	overlay_root.add_child(kb_head)
	y += 30.0
	for a in Game.REMAPPABLE:
		var names: Array = Game.ACTION_LABELS[a]
		var key_b = ui.button(Game.binding_label(a), Game.binding_label(a), 168, 36, 15)
		key_b.clip_text = true
		ui.bind(key_b, self, "_begin_rebind", [a, "key"])
		var joy_b = ui.button(Game.joy_label(a), Game.joy_label(a), 96, 36, 15)
		ui.bind(joy_b, self, "_begin_rebind", [a, "joy"])
		if _bind_action == a:
			key_b.text = Ar.s("اضغط…", "Press…")
			joy_b.disabled = true
		_settings_row(y, names[0], names[1], [key_b, joy_b], 168.0, 96.0)
		y += 46.0
	var reset_b = ui.button("إعادة الأزرار الافتراضية", "Reset bindings", 240, 40, 17)
	ui.bind(reset_b, self, "_reset_bindings")
	_settings_row(y, "استعادة الافتراضي", "Restore defaults", [reset_b], 240.0)
	y += 54.0
	var back = ui.button("رجوع", "Back", 200, 42, 19, true)
	ui.bind(back, self, "_settings_back")
	ui.place(back, 540, 660, 200, 42)
	overlay_root.add_child(back)
	back.grab_focus()

func _settings_row(y: float, ar: String, en: String, controls: Array, w1: float = 180.0, w2: float = 44.0, w3: float = 44.0, extra: Label = null) -> void:
	var lbl = ui.label(Ar.s(ar, en), 19, ui.TEXT, -1)
	if Ar.rtl():
		ui.place(lbl, 640, y, 280, 40)
		lbl.align = Label.ALIGN_RIGHT
	else:
		ui.place(lbl, 360, y, 280, 40)
		lbl.align = Label.ALIGN_LEFT
	overlay_root.add_child(lbl)
	var total := 0.0
	for c in controls:
		total += c.rect_min_size.x + 8.0
	var cx := 360.0
	if Ar.rtl():
		cx = 648.0 - total
	else:
		cx = 360.0
	for c in controls:
		ui.place(c, cx, y + 1.0, c.rect_min_size.x, 38.0)
		overlay_root.add_child(c)
		cx += c.rect_min_size.x + 8.0

func _toggle_lang() -> void:
	Game.set_lang("en" if Ar.rtl() else "ar")
	show_settings(_settings_from)

func _vol_step(which: String, delta: float) -> void:
	if which == "music":
		Game.music_vol = clamp(Game.music_vol + delta, 0.0, 1.0)
		Snd.refresh_volume()
	else:
		Game.sfx_vol = clamp(Game.sfx_vol + delta, 0.0, 1.0)
		Snd.sfx("ui_select", -6.0, 1.0)
	Game.save_game()
	show_settings(_settings_from)

func _toggle_shake() -> void:
	Game.shake_on = not Game.shake_on
	Game.save_game()
	show_settings(_settings_from)

func _begin_rebind(action: String, kind: String) -> void:
	_bind_action = action
	show_settings(_settings_from)

func _reset_bindings() -> void:
	Game.bindings = {}
	Game.apply_bindings()
	Game.save_game()
	show_settings(_settings_from)

func _settings_back() -> void:
	_bind_action = ""
	if _settings_from == "menu":
		show_menu()
	else:
		show_pause_overlay()

# ------------------------------------------------------------------ pause
func _input(event) -> void:
	if _bind_action != "":
		if event is InputEventKey and event.pressed and not event.echo:
			if event.scancode == KEY_ESCAPE:
				_bind_action = ""
				show_settings(_settings_from)
				get_tree().set_input_as_handled()
				return
			Game.rebind_key(_bind_action, event.scancode)
			_bind_action = ""
			Snd.sfx("ui_select", -6.0, 1.0)
			show_settings(_settings_from)
			get_tree().set_input_as_handled()
		elif event is InputEventJoypadButton and event.pressed:
			Game.rebind_joy(_bind_action, event.button_index)
			_bind_action = ""
			Snd.sfx("ui_select", -6.0, 1.0)
			show_settings(_settings_from)
			get_tree().set_input_as_handled()
		return
	if cur_screen == "level" and level != null and is_instance_valid(level) and not level.completed and not _story_overlay_open:
		if event.is_action_pressed("pause"):
			toggle_pause()
			get_tree().set_input_as_handled()
		elif event.is_action_pressed("restart") and not _pause_open:
			restart_level()
			get_tree().set_input_as_handled()

func toggle_pause() -> void:
	if _pause_open:
		get_tree().paused = false
		_pause_open = false
		ui.clear_children(overlay_root)
		Snd.sfx("ui_select", -8.0, 0.9)
	else:
		get_tree().paused = true
		_pause_open = true
		show_pause_overlay()

func show_pause_overlay() -> void:
	ui.clear_children(overlay_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.05, 0.82)
	ui.full_rect(dim)
	overlay_root.add_child(dim)
	var t = ui.heading("إيقاف مؤقت", "Paused", 40, Color("#FFFFFF"))
	ui.place(t, 240, 150, 800, 54)
	overlay_root.add_child(t)
	var nm = ui.label(Ar.s("%s — %s" % [Game.world_info(level.world)["ar"], Game.level_name(level.level_id)], "%s — %s" % [Game.world_info(level.world)["en"], Game.level_name(level.level_id)]), 18, Color("#8C96AD"), Label.ALIGN_CENTER)
	ui.place(nm, 240, 206, 800, 26)
	overlay_root.add_child(nm)
	var box := VBoxContainer.new()
	ui.place(box, 480, 262, 320, 380)
	box.alignment = BoxContainer.ALIGN_CENTER
	box.add_constant_override("separation", 10)
	overlay_root.add_child(box)
	var b_res = ui.button("متابعة", "Resume", 320, 44, 20, true)
	ui.bind(b_res, self, "toggle_pause")
	box.add_child(b_res)
	var b_retry = ui.button("إعادة المرحلة", "Restart level", 320, 44, 19)
	ui.bind(b_retry, self, "restart_level")
	box.add_child(b_retry)
	var b_set = ui.button("الإعدادات", "Settings", 320, 44, 19)
	ui.bind(b_set, self, "show_settings", ["pause"])
	box.add_child(b_set)
	var b_map = ui.button("خريطة العوالم", "World map", 320, 44, 19)
	ui.bind(b_map, self, "show_worldmap", [level.world])
	box.add_child(b_map)
	var b_menu = ui.button("القائمة الرئيسية", "Main menu", 320, 44, 19)
	ui.bind(b_menu, self, "show_menu")
	box.add_child(b_menu)
	b_res.grab_focus()

func restart_level() -> void:
	if level == null or not is_instance_valid(level):
		return
	var id: int = level.level_id
	get_tree().paused = false
	_pause_open = false
	start_level(id)

# ------------------------------------------------------------------ levels
func start_level(id: int) -> void:
	get_tree().paused = false
	_pause_open = false
	_bind_action = ""
	_clear_all_ui()
	_free_level()
	cur_screen = "level"
	_complete_shown = false
	level = LevelS.new()
	add_child(level)
	if not level.setup(id):
		show_worldmap(Game.world_of(id))
		return
	hud = HudS.new()
	add_child(hud)
	hud.setup(level, ui)
	level.connect("level_completed", self, "_on_level_completed")
	level.connect("boss_banner", hud, "show_banner")
	level.connect("hint_shown", hud, "show_hint")
	Snd.play_music("boss" if level.boss != null else "world%d" % level.world)

func _on_level_completed(id: int) -> void:
	if _complete_shown:
		return
	_complete_shown = true
	_show_complete_overlay(id)

func _show_complete_overlay(id: int) -> void:
	ui.clear_children(overlay_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.05, 0.78)
	ui.full_rect(dim)
	overlay_root.add_child(dim)
	var card = ui.card(620, 340)
	ui.center(card, 620, 340, 170)
	overlay_root.add_child(card)
	var t = ui.heading("اكتملت المرحلة", "Level complete", 34, Color("#FFFFFF"))
	ui.place(t, 0, 22, 620, 44)
	card.add_child(t)
	var nm = ui.label(Ar.s("%s — %s" % [Game.world_info(Game.world_of(id))["ar"], Game.level_name(id)], "%s — %s" % [Game.world_info(Game.world_of(id))["en"], Game.level_name(id)]), 20, Color("#AEB9D0"), Label.ALIGN_CENTER)
	ui.place(nm, 20, 70, 580, 28)
	card.add_child(nm)
	var row: Dictionary = Game.levels.get(str(id), {})
	var t_str := Game.fmt_time(float(row.get("time", level.time_s)))
	var gem_txt := Ar.s("الجوهرة: ◆ جُمِعت" if level.gem_got else "الجوهرة: ◇ لم تُجمع", "Gem: ◆ collected" if level.gem_got else "Gem: ◇ missed")
	var stats = ui.label(Ar.s("الوقت %s   |   الموتات %d   |   %s" % [t_str, level.deaths_this_run, gem_txt], "Time %s   |   Deaths %d   |   %s" % [t_str, level.deaths_this_run, gem_txt]), 18, Color("#DDEBFA"), Label.ALIGN_CENTER)
	ui.place(stats, 20, 110, 580, 26)
	card.add_child(stats)
	var hbox := HBoxContainer.new()
	ui.place(hbox, 30, 200, 560, 52)
	hbox.alignment = BoxContainer.ALIGN_CENTER
	hbox.add_constant_override("separation", 14)
	card.add_child(hbox)
	var is_final := id == 50
	var b_next = ui.button("النهاية" if is_final else "التالي", "Ending" if is_final else "Next", 200, 46, 20, true)
	ui.bind(b_next, self, "_on_next_pressed", [id])
	hbox.add_child(b_next)
	var b_retry = ui.button("إعادة", "Retry", 150, 46, 18)
	ui.bind(b_retry, self, "_retry_from_overlay", [id])
	hbox.add_child(b_retry)
	var b_map = ui.button("الخريطة", "Map", 150, 46, 18)
	ui.bind(b_map, self, "show_worldmap", [Game.world_of(id)])
	hbox.add_child(b_map)
	b_next.grab_focus()

func _retry_from_overlay(id: int) -> void:
	start_level(id)

func _on_next_pressed(id: int) -> void:
	ui.clear_children(overlay_root)
	if id == 50:
		play_story(["after_world_5"], "_ending_story_done", [])
		return
	if id % 10 == 0:
		var w: int = id / 10
		play_story(["after_world_%d" % w], "_after_boss_story", [w])
		return
	_enter_level(id + 1)

func _after_boss_story(w: int) -> void:
	show_worldmap(w + 1)

func _ending_story_done() -> void:
	show_ending(Game.all_gems())

# ------------------------------------------------------------------ story
func play_story(sections: Array, next_method: String, next_args: Array = []) -> void:
	var lines: Array = []
	for sec in sections:
		var arr = Game.story.get(sec, [])
		if typeof(arr) == TYPE_ARRAY:
			lines += arr
	if lines.empty():
		callv(next_method, next_args)
		return
	_story_lines = lines
	_story_idx = 0
	_story_next = next_method
	_story_args = next_args
	_story_overlay_open = true
	ui.clear_children(overlay_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.05, 0.88)
	ui.full_rect(dim)
	overlay_root.add_child(dim)
	var bg := MenuBgS.new()
	ui.full_rect(bg)
	overlay_root.add_child(bg)
	bg.set_world(1 if Game.world_of(Game.highest_unlocked()) <= 1 else Game.world_of(Game.highest_unlocked()))
	_story_card = ui.card(820, 300)
	ui.center(_story_card, 820, 300, 210)
	overlay_root.add_child(_story_card)
	_story_speaker_l = ui.label("", 20, Color("#FFE600"), Label.ALIGN_CENTER, true)
	ui.place(_story_speaker_l, 20, 18, 780, 30)
	_story_card.add_child(_story_speaker_l)
	_story_text_l = ui.label("", 24, Color("#F2F8FF"), Label.ALIGN_CENTER)
	ui.place(_story_text_l, 50, 76, 720, 130)
	_story_text_l.valign = Label.VALIGN_CENTER
	_story_text_l.autowrap = true
	_story_text_l.clip_text = false
	_story_card.add_child(_story_text_l)
	_story_prog_l = ui.label("", 14, Color("#6E7890"), Label.ALIGN_CENTER)
	ui.place(_story_prog_l, 20, 232, 780, 20)
	_story_card.add_child(_story_prog_l)
	_story_hint_l = ui.label(Ar.s("اضغط للاستمرار ▸", "Click to continue ▸"), 15, Color("#8C96AD"), Label.ALIGN_CENTER)
	ui.place(_story_hint_l, 20, 258, 780, 24)
	_story_card.add_child(_story_hint_l)
	var adv := Button.new()
	adv.flat = true
	adv.focus_mode = Control.FOCUS_ALL
	for st in ["normal", "hover", "pressed", "focus"]:
		adv.add_stylebox_override(st, ui.style_box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0))
	adv.anchor_left = 0.0
	adv.anchor_top = 0.0
	adv.anchor_right = 1.0
	adv.anchor_bottom = 1.0
	overlay_root.add_child(adv)
	ui.bind(adv, self, "_story_advance")
	adv.grab_focus()
	_story_refresh()

func _story_refresh() -> void:
	if _story_idx >= _story_lines.size():
		return
	var ln: Dictionary = _story_lines[_story_idx]
	var sp := str(ln.get("sp", "echo"))
	var row: Array = SPEAKERS.get(sp, SPEAKERS["echo"])
	_story_speaker_l.text = Ar.s(row[0], row[1])
	_story_speaker_l.add_color_override("font_color", Color("#" + str(row[2])))
	if Ar.rtl():
		_story_text_l.text = Ar.para(str(ln.get("ar", "")), 34)
	else:
		_story_text_l.text = str(ln.get("en", ""))
	_story_prog_l.text = "%d / %d" % [_story_idx + 1, _story_lines.size()]

func _story_advance() -> void:
	if not _story_overlay_open:
		return
	_story_idx += 1
	if _story_idx >= _story_lines.size():
		_story_overlay_open = false
		var m := _story_next
		var a := _story_args
		_story_next = ""
		_story_args = []
		ui.clear_children(overlay_root)
		callv(m, a)
	else:
		Snd.sfx("ui_select", -12.0, 1.1)
		_story_refresh()

# ------------------------------------------------------------------ endings
func show_ending(secret: bool) -> void:
	get_tree().paused = false
	_pause_open = false
	_free_level()
	_clear_all_ui()
	cur_screen = "ending"
	Snd.play_music("world5")
	_make_bg(5)
	var t = ui.heading("النهاية السرية" if secret else "النهاية", "Secret ending" if secret else "Ending", 40, Color("#FFFFFF"))
	ui.place(t, 240, 40, 800, 54)
	screen_root.add_child(t)
	var sub = ui.label(Ar.s("صدى النيون — شكرًا للعبك" if secret else "صدى النيون — النهاية", "NEON ECHO — thank you for playing" if secret else "NEON ECHO — the end"), 18, Color("#8C96AD"), Label.ALIGN_CENTER)
	ui.place(sub, 240, 96, 800, 26)
	screen_root.add_child(sub)
	var lines: Array = Game.story.get("ending_secret" if secret else "ending_normal", [])
	var y := 140.0
	var card = ui.card(900, 420)
	ui.place(card, 190, 136, 900, 420)
	screen_root.add_child(card)
	var body_text := ""
	for ln in lines:
		body_text += (str(ln.get("ar", "")) if Ar.rtl() else str(ln.get("en", ""))) + "\n"
	var body = ui.label(Ar.para(body_text, 40) if Ar.rtl() else body_text, 20, Color("#DDEBFA"), Label.ALIGN_CENTER)
	ui.place(body, 40, 24, 820, 280)
	body.valign = Label.VALIGN_CENTER
	card.add_child(body)
	var gem_l = ui.label(Ar.s("الجواهر المجموعة: %d/50" % Game.gems_count(), "Gems collected: %d/50" % Game.gems_count()), 17, Color("#FFE600"), Label.ALIGN_CENTER)
	ui.place(gem_l, 40, 310, 820, 26)
	card.add_child(gem_l)
	var meta = ui.label(Ar.s("المراحل %d/50   |   الموتات %d" % [Game.completed_count(), Game.total_deaths], "Levels %d/50   |   Deaths %d" % [Game.completed_count(), Game.total_deaths]), 15, Color("#8C96AD"), Label.ALIGN_CENTER)
	ui.place(meta, 40, 340, 820, 22)
	card.add_child(meta)
	if not secret:
		var hint = ui.label(Ar.s("اجمع كل الجواهر الخمسين لتفتح النهاية الأخرى.", "Collect all fifty gems to unlock the other ending."), 14, Color("#6E7890"), Label.ALIGN_CENTER)
		ui.place(hint, 40, 372, 820, 22)
		card.add_child(hint)
	var b_menu = ui.button("القائمة الرئيسية", "Main menu", 260, 44, 19, true)
	ui.bind(b_menu, self, "show_menu")
	ui.place(b_menu, 510, 660, 260, 44)
	screen_root.add_child(b_menu)
	b_menu.grab_focus()
	if secret:
		Game.endings["secret"] = true
	else:
		Game.endings["normal"] = true
	Game.save_game()


# ------------------------------------------------------------------ automated smoke test (dev)
func _autotest() -> void:
	print("AUTOTEST START")
	var tested := 0
	var only := -1
	var args := OS.get_cmdline_args()
	for ai in range(args.size()):
		if args[ai] == "--testlevel" and ai + 1 < args.size():
			only = int(args[ai + 1])
	for id in range(1, 51):
		if only > 0 and id != only:
			continue
		var path := "res://levels/world%d/level_%02d.json" % [Game.world_of(id), id]
		if not File.new().file_exists(path):
			continue
		tested += 1
		start_level(id)
		yield(get_tree(), "physics_frame")
		yield(get_tree(), "physics_frame")
		var frames := 260
		for f in range(frames):
			Input.action_press("move_right")
			if f % 14 == 6:
				Input.action_press("jump")
			elif f % 14 == 9:
				Input.action_release("jump")
			if f % 23 == 11:
				Input.action_press("dash")
			elif f % 23 == 12:
				Input.action_release("dash")
			if f % 17 == 3:
				Input.action_press("attack")
			elif f % 17 == 4:
				Input.action_release("attack")
			if f % 31 == 20:
				Input.action_press("grapple")
			elif f % 31 == 24:
				Input.action_release("grapple")
			if f % 40 == 0:
				Input.action_press("move_left")
				Input.action_release("move_right")
			elif f % 40 == 8:
				Input.action_release("move_left")
				Input.action_press("move_right")
			yield(get_tree(), "physics_frame")
		for a in ["move_right", "move_left", "jump", "dash", "attack", "grapple"]:
			Input.action_release(a)
		if level != null and is_instance_valid(level):
			if not level.completed:
				level.force_complete_for_test()
				yield(get_tree(), "physics_frame")
		print("AUTOTEST level %d OK (time=%.1f deaths=%d)" % [id, level.time_s if level != null else -1.0, level.deaths_this_run if level != null else -1])
		# dismiss the complete overlay
		ui.clear_children(overlay_root)
		yield(get_tree(), "physics_frame")
	print("AUTOTEST DONE tested=%d" % tested)
	get_tree().quit()


# ------------------------------------------------------------------ mechanics test (dev)
func _step(n: int = 1) -> void:
	for i in range(n):
		yield(get_tree(), "physics_frame")

func _mechtest() -> void:
	print("MECHTEST START")
	# --- wall jump climb (level 21)
	start_level(21)
	yield(_step(3), "completed")
	var p = level.player
	p.reset_at(Vector2(16.5 * 16.0, 56.0 * 16.0 - 7.0))
	var min_y: float = p.position.y
	var since_jump := 100
	var hold := -1
	for f in range(900):
		if hold < 0:
			Input.action_press("move_left"); Input.action_release("move_right")
		else:
			Input.action_press("move_right"); Input.action_release("move_left")
		since_jump += 1
		var touching: bool = p.wall_dir != 0 and not p.on_floor
		if since_jump > 9 and (p.on_floor or touching):
			Input.action_press("jump")
			since_jump = 0
			if touching:
				hold = int(p.wall_dir)
		elif since_jump > 2:
			Input.action_release("jump")
		min_y = min(min_y, p.position.y)
		yield(_step(1), "completed")
	Input.action_release("move_left"); Input.action_release("move_right"); Input.action_release("jump")
	print("MECHTEST walljump: start_y=%.0f min_y=%.0f climbed=%d px (expect >200) on_floor=%s" % [56.0 * 16.0 - 7.0, min_y, int((56.0 * 16.0 - 7.0) - min_y), str(p.on_floor)])

	# --- double jump (level 31)
	start_level(31)
	yield(_step(3), "completed")
	p = level.player
	p.reset_at(level.respawn_pos)
	var base_y: float = p.position.y
	var low1 := base_y
	Input.action_press("jump")
	yield(_step(16), "completed")
	Input.action_release("jump")
	yield(_step(2), "completed")
	Input.action_press("jump")
	for f in range(30):
		low1 = min(low1, p.position.y)
		yield(_step(1), "completed")
	Input.action_release("jump")
	print("MECHTEST doublejump: rise=%d px (expect >75)" % int(base_y - low1))

	# --- dash gap (level 11)
	start_level(11)
	yield(_step(3), "completed")
	p = level.player
	p.reset_at(Vector2(14.5 * 16.0, 19.0 * 16.0 - 7.0))
	var max_x: float = p.position.x
	Input.action_press("move_right")
	yield(_step(8), "completed")
	Input.action_press("jump")
	yield(_step(10), "completed")
	Input.action_press("dash")
	yield(_step(2), "completed")
	Input.action_release("dash")
	for f in range(40):
		max_x = max(max_x, p.position.x)
		yield(_step(1), "completed")
	Input.action_release("jump"); Input.action_release("move_right")
	print("MECHTEST dash: max_x tiles=%.1f (from 14.5, expect >20.5)" % (max_x / 16.0))

	# --- grapple (level 41)
	start_level(41)
	yield(_step(3), "completed")
	p = level.player
	p.reset_at(Vector2(11.2 * 16.0, 19.0 * 16.0 - 7.0))
	Input.action_press("jump")
	yield(_step(10), "completed")
	Input.action_press("grapple")
	var min_y2: float = p.position.y
	for f in range(30):
		min_y2 = min(min_y2, p.position.y)
		yield(_step(1), "completed")
	Input.action_release("grapple"); Input.action_release("jump")
	print("MECHTEST grapple: start_y=%.0f min_y=%.0f (expect < start-40)" % [19.0 * 16.0 - 7.0, min_y2])

	# --- echo plate (level 45)
	start_level(45)
	yield(_step(3), "completed")
	p = level.player
	p.reset_at(level.respawn_pos)
	# walk to the plate and stand on it
	Input.action_press("move_right")
	for f in range(90):
		yield(_step(1), "completed")
	Input.action_release("move_right")
	yield(_step(75), "completed")
	var gate = level.gates.get("ep")
	var gate_opened := false
	Input.action_press("move_right")
	for f in range(120):
		yield(_step(1), "completed")
		if gate != null and gate.open:
			gate_opened = true
	Input.action_release("move_right")
	print("MECHTEST echo_plate: gate opened by echo=%s (expect true)" % str(gate_opened))

	# --- boss phases & defeat (level 10, 20, 30, 40, 50)
	for bid in [10, 20, 30, 40, 50]:
		start_level(bid)
		yield(_step(3), "completed")
		var b = level.boss
		b.state = "exposed"; b.core_open = true
		for ph in range(3):
			for k in range(3):
				b.state = "exposed"; b.core_open = true
				b.take_hit(b.body2 if b.core_on_twin else b.body)
			yield(_step(4), "completed")
		var dead: bool = (b.state == "dead")
		var opened := false
		for f in range(80):
			yield(_step(1), "completed")
			if level.exit_available:
				opened = true
				break
		print("MECHTEST boss level %d: defeated=%s exit_opened=%s" % [bid, str(dead), str(opened)])

	# --- gravity flip (level 34)
	start_level(34)
	yield(_step(3), "completed")
	p = level.player
	p.reset_at(Vector2(17.0 * 16.0, 19.0 * 16.0 - 7.0))
	Input.action_press("move_right")
	for f in range(70):
		yield(_step(1), "completed")
	Input.action_release("move_right")
	yield(_step(60), "completed")
	print("MECHTEST gravity_flip: y=%.0f (expect < 140 near ceiling)" % p.position.y)

	# --- rotating world (level 44)
	start_level(44)
	yield(_step(3), "completed")
	p = level.player
	p.reset_at(Vector2(17.0 * 16.0, 30.0 * 16.0 - 7.0))
	Input.action_press("move_right")
	for f in range(120):
		yield(_step(1), "completed")
	Input.action_release("move_right")
	yield(_step(60), "completed")
	print("MECHTEST rotworld: x=%.0f cam_rot=%.2f (expect x<60, cam_rot~1.57)" % [p.position.x, level.camera.rotation])
	print("MECHTEST DONE")
	get_tree().quit()


# ------------------------------------------------------------------ UI flow test (dev)
func _uitest() -> void:
	print("UITEST START")
	show_menu()
	yield(_step(2), "completed")
	print("UITEST menu ok, buttons=%d" % screen_root.get_child_count())
	show_worldmap(1)
	yield(_step(2), "completed")
	print("UITEST map ok")
	show_settings("menu")
	yield(_step(2), "completed")
	Game.set_lang("en")
	show_settings("menu")
	yield(_step(2), "completed")
	Game.set_lang("ar")
	show_settings("menu")
	yield(_step(1), "completed")
	Game.rebind_key("jump", KEY_F)
	Game.rebind_joy("dash", 5)
	Game.bindings = {}
	Game.apply_bindings()
	show_menu()
	yield(_step(1), "completed")
	# story flow
	play_story(["intro", "before_world_1"], "_after_story_start_level", [1])
	yield(_step(2), "completed")
	var guard := 0
	while _story_overlay_open and guard < 60:
		_story_advance()
		guard += 1
		yield(_step(1), "completed")
	print("UITEST story done (advanced %d), level=%s" % [guard, str(level != null and level.level_id == 1)])
	yield(_step(4), "completed")
	# pause
	toggle_pause()
	yield(_step(2), "completed")
	print("UITEST pause open=%s tree_paused=%s" % [str(_pause_open), str(get_tree().paused)])
	show_settings("pause")
	yield(_step(1), "completed")
	_settings_back()
	yield(_step(1), "completed")
	show_pause_overlay()
	yield(_step(1), "completed")
	toggle_pause()
	yield(_step(2), "completed")
	# complete overlay + next
	level.force_complete_for_test()
	yield(_step(2), "completed")
	print("UITEST complete overlay shown=%s" % str(_complete_shown))
	_on_next_pressed(1)
	yield(_step(5), "completed")
	print("UITEST next level loaded=%s (expect 2)" % str(level.level_id if level != null else -1))
	# fake completion of world 1 -> story -> world map
	Game.levels["10"] = {"done": true, "gem": true, "time": 50.0, "deaths": 1}
	_on_next_pressed(10)
	yield(_step(2), "completed")
	guard = 0
	while _story_overlay_open and guard < 40:
		_story_advance()
		guard += 1
		yield(_step(1), "completed")
	yield(_step(2), "completed")
	print("UITEST after boss story -> screen=%s (expect map)" % cur_screen)
	# endings
	show_ending(false)
	yield(_step(2), "completed")
	show_ending(true)
	yield(_step(2), "completed")
	print("UITEST endings ok, screen=%s" % cur_screen)
	# all worlds story sections exist
	for sec in ["intro", "before_world_1", "after_world_1", "before_world_2", "after_world_2", "before_world_3", "after_world_3", "before_world_4", "after_world_4", "before_world_5", "after_world_5", "ending_normal", "ending_secret"]:
		if not Game.story.has(sec) or Game.story[sec].size() == 0:
			print("UITEST WARN missing story section " + sec)
	print("UITEST DONE")
	get_tree().quit()
