extends Reference
# UiKit — shared fonts, RTL-aware labels, neon-styled buttons and panels.
const TEXT := Color("#DDEBFA")
const TITLE := Color("#F4FAFF")
const DIM := Color("#8C96AD")
const CYAN := Color("#7DD3FF")

var accent := Color("#FFE600")

func set_accent(c: Color) -> void:
	accent = c

func _auto_align() -> int:
	return Label.ALIGN_RIGHT if Ar.rtl() else Label.ALIGN_LEFT

func label(text: String, size: int, color: Color = TEXT, align: int = -1, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.align = _auto_align() if align == -1 else align
	l.valign = Label.VALIGN_CENTER
	l.add_font_override("font", Game.font(size, bold))
	l.add_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# raw text already in the active language (not shaped)
func raw_label(text: String, size: int, color: Color = TEXT, align: int = -1, bold: bool = false) -> Label:
	return label(text, size, color, align, bold)

# bilingual paragraph: wraps manually for Arabic, auto-aligns RTL
func para(ar: String, en: String, size: int, color: Color = TEXT, max_chars: int = 60, align: int = -1) -> Label:
	var txt: String = Ar.para(ar, max_chars) if Ar.rtl() else en
	return label(txt, size, color, align)

func heading(ar: String, en: String, size: int = 36, color: Color = TITLE) -> Label:
	return label(Ar.s(ar, en), size, color, Label.ALIGN_CENTER, true)

func style_box(bg: Color, border: Color, bw: int = 1, radius: int = 4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb

func style_button(b: Button, primary: bool = false) -> void:
	var bg := Color("#12121f") if not primary else Color(accent.r * 0.22, accent.g * 0.22, accent.b * 0.22, 1.0)
	var bg_hover := Color("#1f2036") if not primary else Color(accent.r * 0.34, accent.g * 0.34, accent.b * 0.34, 1.0)
	var border := Color(accent.r, accent.g, accent.b, 0.55 if not primary else 0.95)
	b.add_stylebox_override("normal", style_box(bg, border, 1))
	b.add_stylebox_override("hover", style_box(bg_hover, accent, 2))
	b.add_stylebox_override("pressed", style_box(bg_hover, Color(1, 1, 1, 0.9), 2))
	b.add_stylebox_override("focus", style_box(Color(0, 0, 0, 0), Color(accent.r, accent.g, accent.b, 0.35), 1))
	b.add_stylebox_override("disabled", style_box(Color("#0b0b14"), Color("#2a2f42"), 1))
	b.add_color_override("font_color", TITLE)
	b.add_color_override("font_color_hover", Color(1, 1, 1))
	b.add_color_override("font_color_pressed", accent)
	b.add_color_override("font_color_disabled", Color("#4b5268"))
	b.add_color_override("font_color_focus", TITLE)
	b.connect("mouse_entered", Snd, "sfx", ["ui_move", -14.0, 1.0])

func button(ar: String, en: String, w: int = 300, h: int = 42, size: int = 20, primary: bool = false) -> Button:
	var b := Button.new()
	b.text = Ar.s(ar, en)
	if Ar.rtl():
		b.text = " " + b.text + " "
	b.align = Button.ALIGN_CENTER
	b.rect_min_size = Vector2(w, h)
	b.focus_mode = Control.FOCUS_ALL
	b.add_font_override("font", Game.font(size))
	style_button(b, primary)
	return b

func bind(b: BaseButton, target: Object, method: String, args: Array = []) -> void:
	if args.size() == 0:
		b.connect("pressed", target, method)
	else:
		b.connect("pressed", target, method, args)
	b.connect("pressed", Snd, "sfx", ["ui_select", -8.0, 1.0])

func panel_bg(color: Color = Color("#07070f"), alpha: float = 0.86) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(color.r, color.g, color.b, alpha)
	r.rect_min_size = Vector2(0, 0)
	return r

func full_rect(c: Control) -> void:
	c.anchor_left = 0.0
	c.anchor_top = 0.0
	c.anchor_right = 1.0
	c.anchor_bottom = 1.0
	c.margin_left = 0.0
	c.margin_top = 0.0
	c.margin_right = 0.0
	c.margin_bottom = 0.0

func place(c: Control, x: float, y: float, w: float, h: float) -> void:
	c.anchor_left = 0.0
	c.anchor_top = 0.0
	c.anchor_right = 0.0
	c.anchor_bottom = 0.0
	c.margin_left = x
	c.margin_top = y
	c.margin_right = x + w
	c.margin_bottom = y + h

func center(c: Control, w: float, h: float, y: float) -> void:
	c.anchor_left = 0.5
	c.anchor_top = 0.0
	c.anchor_right = 0.5
	c.anchor_bottom = 0.0
	c.margin_left = -w * 0.5
	c.margin_top = y
	c.margin_right = w * 0.5
	c.margin_bottom = y + h

func card(w: float, h: float) -> Panel:
	var p := Panel.new()
	var sb := style_box(Color("#0b0c18"), Color(accent.r, accent.g, accent.b, 0.5), 1, 6)
	p.add_stylebox_override("panel", sb)
	p.rect_min_size = Vector2(w, h)
	return p

func clear_children(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()
