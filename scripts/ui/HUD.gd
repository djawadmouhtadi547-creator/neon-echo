extends CanvasLayer
# HUD — level title, death counter, timer, gem indicator, hint, boss bar, banners.
var level = null
var ui = null
var accent := Color("#FFE600")
var glow_col := Color("#FF3B30")

var title_l: Label
var stats_l: Label
var hint_l: Label
var banner_l: Label
var banner_sub: Label
var boss_box: Control
var boss_name: Label
var boss_phase: Label
var boss_pips: Label
var bar_bg: ColorRect
var bar_fg: ColorRect
var _banner_t := 0.0
var _hint_t := 0.0
var _last_deaths := -1
var _last_sec := -1

func setup(level_ref, ui_ref) -> void:
	level = level_ref
	ui = ui_ref
	layer = 10
	pause_mode = Node.PAUSE_MODE_PROCESS
	accent = level.accent
	glow_col = level.glow_col
	_build()

func _build() -> void:
	var root := Control.new()
	ui.full_rect(root)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	title_l = ui.label("", 18, ui.TITLE, -1, true)
	ui.place(title_l, 640, 14, 616, 26)
	title_l.text = Ar.s("%s — %s" % [Game.world_info(level.world)["ar"], Game.level_name(level.level_id)], "%s — %s" % [Game.world_info(level.world)["en"], Game.level_name(level.level_id)])
	root.add_child(title_l)

	stats_l = ui.label("", 16, ui.TEXT, -1)
	ui.place(stats_l, 24, 14, 560, 26)
	stats_l.align = Label.ALIGN_RIGHT if not Ar.rtl() else Label.ALIGN_LEFT
	root.add_child(stats_l)

	hint_l = ui.label("", 17, Color(1, 1, 1, 0.9), Label.ALIGN_CENTER)
	ui.place(hint_l, 190, 56, 900, 48)
	hint_l.autowrap = false
	root.add_child(hint_l)

	banner_l = ui.label("", 30, Color("#FFFFFF"), Label.ALIGN_CENTER, true)
	ui.place(banner_l, 140, 120, 1000, 40)
	root.add_child(banner_l)
	banner_sub = ui.label("", 17, ui.DIM, Label.ALIGN_CENTER)
	ui.place(banner_sub, 140, 160, 1000, 24)
	root.add_child(banner_sub)

	# boss bar
	boss_box = Control.new()
	ui.place(boss_box, 390, 630, 500, 74)
	boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(boss_box)
	boss_name = ui.label("", 20, ui.TITLE, Label.ALIGN_CENTER, true)
	ui.place(boss_name, 0, 0, 500, 26)
	boss_box.add_child(boss_name)
	boss_phase = ui.label("", 13, ui.DIM, Label.ALIGN_CENTER)
	boss_phase.hide()
	boss_box.add_child(boss_phase)
	bar_bg = ColorRect.new()
	bar_bg.color = Color(1, 1, 1, 0.14)
	ui.place(bar_bg, 0, 32, 500, 8)
	boss_box.add_child(bar_bg)
	bar_fg = ColorRect.new()
	bar_fg.color = glow_col
	ui.place(bar_fg, 0, 32, 500, 8)
	boss_box.add_child(bar_fg)
	boss_pips = ui.label("", 18, Color("#FFFFFF"), Label.ALIGN_CENTER, true)
	ui.place(boss_pips, 0, 44, 500, 26)
	boss_box.add_child(boss_pips)
	boss_box.hide()

func show_banner(ar_text: String, en_text: String, sub_ar: String = "", sub_en: String = "") -> void:
	banner_l.text = Ar.s(ar_text, en_text)
	banner_sub.text = Ar.s(sub_ar, sub_en) if (sub_ar != "" or sub_en != "") else ""
	_banner_t = 2.4

func show_hint(ar_text: String, en_text: String) -> void:
	hint_l.text = Ar.para(ar_text, 42) if Ar.rtl() else en_text
	_hint_t = 5.0

func _process(dt: float) -> void:
	if level == null:
		return
	var deaths_phrase := Ar.s("موت %d" % level.deaths_this_run, "deaths %d" % level.deaths_this_run)
	var time_str := Game.fmt_time(level.time_s)
	var gem_phrase := Ar.s("جوهرة %s" % ("◆" if level.gem_got else "◇"), "gem %s" % ("◆" if level.gem_got else "◇"))
	stats_l.text = "%s   |   %s   |   %s" % [deaths_phrase, time_str, gem_phrase]
	if _hint_t > 0.0:
		_hint_t -= dt
		hint_l.modulate = Color(1, 1, 1, clamp(_hint_t / 0.8, 0.0, 1.0))
	else:
		hint_l.text = ""
	if _banner_t > 0.0:
		_banner_t -= dt
		var a := clamp(_banner_t / 0.6, 0.0, 1.0)
		banner_l.modulate = Color(1, 1, 1, a)
		banner_sub.modulate = Color(1, 1, 1, a)
	else:
		banner_l.text = ""
		banner_sub.text = ""
	# boss bar
	var b = level.boss
	if b != null and b.active and b.state != "dead":
		boss_box.show()
		var nm := Ar.s(b.boss_name_ar, b.boss_name_en)
		boss_name.text = nm
		boss_pips.text = "● ● ●".substr(0, max(0, b.hits_left) * 2) if b.core_open else "◇ ◇ ◇"
		bar_fg.rect_size.x = 500.0 * clamp(float(b.hits_left) / 3.0, 0.0, 1.0)
		bar_fg.color = Color(1, 1, 1, 0.9) if b.core_open else Color(glow_col.r, glow_col.g, glow_col.b, 0.35 + 0.3 * float(b.phase - 1) / 2.0)
	else:
		boss_box.hide()
	# low-time red tint? nothing
	if _last_deaths != level.deaths_this_run:
		_last_deaths = level.deaths_this_run
		stats_l.add_color_override("font_color", Color(1, 0.75, 0.7) if _last_deaths > 0 else ui.TEXT)
