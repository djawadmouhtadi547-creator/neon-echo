extends Node
# ----------------------------------------------------------------------------
# Ar — Arabic shaping + RTL visual ordering for Godot 3.5.
# Godot 3.5 has no BiDi and no Arabic joining, so every Arabic string is
# converted here: letters -> Arabic Presentation Forms-B (U+FE70..U+FEFF),
# lam-alef ligatures included, then each line is reordered for display
# (RTL tokens reversed, Latin/digit tokens kept left-to-right).
# ----------------------------------------------------------------------------

var lang: String = "ar"

# letter -> [isolated, final, initial, medial] (or [isolated, final])
var FORMS := {}
var HARAKAT := {}

func _init() -> void:
	_add("ء", [0xFE80])
	_add("آ", [0xFE81, 0xFE82])
	_add("أ", [0xFE83, 0xFE84])
	_add("ؤ", [0xFE85, 0xFE86])
	_add("إ", [0xFE87, 0xFE88])
	_add("ئ", [0xFE89, 0xFE8A, 0xFE8B, 0xFE8C])
	_add("ا", [0xFE8D, 0xFE8E])
	_add("ب", [0xFE8F, 0xFE90, 0xFE91, 0xFE92])
	_add("ة", [0xFE93, 0xFE94])
	_add("ت", [0xFE95, 0xFE96, 0xFE97, 0xFE98])
	_add("ث", [0xFE99, 0xFE9A, 0xFE9B, 0xFE9C])
	_add("ج", [0xFE9D, 0xFE9E, 0xFE9F, 0xFEA0])
	_add("ح", [0xFEA1, 0xFEA2, 0xFEA3, 0xFEA4])
	_add("خ", [0xFEA5, 0xFEA6, 0xFEA7, 0xFEA8])
	_add("د", [0xFEA9, 0xFEAA])
	_add("ذ", [0xFEAB, 0xFEAC])
	_add("ر", [0xFEAD, 0xFEAE])
	_add("ز", [0xFEAF, 0xFEB0])
	_add("س", [0xFEB1, 0xFEB2, 0xFEB3, 0xFEB4])
	_add("ش", [0xFEB5, 0xFEB6, 0xFEB7, 0xFEB8])
	_add("ص", [0xFEB9, 0xFEBA, 0xFEBB, 0xFEBC])
	_add("ض", [0xFEBD, 0xFEBE, 0xFEBF, 0xFEC0])
	_add("ط", [0xFEC1, 0xFEC2, 0xFEC3, 0xFEC4])
	_add("ظ", [0xFEC5, 0xFEC6, 0xFEC7, 0xFEC8])
	_add("ع", [0xFEC9, 0xFECA, 0xFECB, 0xFECC])
	_add("غ", [0xFECD, 0xFECE, 0xFECF, 0xFED0])
	_add("ف", [0xFED1, 0xFED2, 0xFED3, 0xFED4])
	_add("ق", [0xFED5, 0xFED6, 0xFED7, 0xFED8])
	_add("ك", [0xFED9, 0xFEDA, 0xFEDB, 0xFEDC])
	_add("ل", [0xFEDD, 0xFEDE, 0xFEDF, 0xFEE0])
	_add("م", [0xFEE1, 0xFEE2, 0xFEE3, 0xFEE4])
	_add("ن", [0xFEE5, 0xFEE6, 0xFEE7, 0xFEE8])
	_add("ه", [0xFEE9, 0xFEEA, 0xFEEB, 0xFEEC])
	_add("و", [0xFEED, 0xFEEE])
	_add("ى", [0xFEEF, 0xFEF0])
	_add("ي", [0xFEF1, 0xFEF2, 0xFEF3, 0xFEF4])
	_add("پ", [0xFB56, 0xFB57, 0xFB58, 0xFB59])
	_add("چ", [0xFB7A, 0xFB7B, 0xFB7C, 0xFB7D])
	_add("ژ", [0xFB8A, 0xFB8B])
	_add("گ", [0xFB92, 0xFB93, 0xFB94, 0xFB95])
	# harakat (dropped: the bundled font has presentation forms, not mark positioning)
	for r in [[0x064B, 0x065F], [0x0670, 0x0670], [0x06D6, 0x06ED]]:
		for c in range(r[0], r[1] + 1):
			HARAKAT[c] = true

func _add(ch: String, forms: Array) -> void:
	FORMS[ch.ord_at(0)] = forms

func set_lang(l: String) -> void:
	lang = l

func rtl() -> bool:
	return lang == "ar"

# Public display helper: pick language then shape.
func s(ar: String, en: String) -> String:
	if lang == "ar":
		return visual(ar)
	return en

# Shape a string already in the active language.
func line(t: String) -> String:
	if lang == "ar":
		return visual(t)
	return t

# Paragraph: manual word-wrap on the logical text, then shape every line.
func para(t: String, max_chars: int = 42) -> String:
	if lang != "ar":
		return t
	var out: Array = []
	for raw_line in t.split("\n"):
		for logical in _wrap_logical(raw_line, max_chars):
			out.append(visual(logical))
	return PoolStringArray(out).join("\n")

func _wrap_logical(line_text: String, max_chars: int) -> Array:
	var words := line_text.split(" ", false)
	var lines: Array = []
	var cur := ""
	for w in words:
		var candidate: String = w if cur == "" else cur + " " + w
		if candidate.length() <= max_chars or cur == "":
			cur = candidate
		else:
			lines.append(cur)
			cur = w
	if cur != "":
		lines.append(cur)
	if lines.empty():
		lines.append("")
	return lines

func _is_letter(cp: int) -> bool:
	return FORMS.has(cp)

func _joins_fwd(cp: int) -> bool:
	if not FORMS.has(cp):
		return false
	return FORMS[cp].size() == 4

func _is_arabic_cp(cp: int) -> bool:
	return (cp >= 0x0600 and cp <= 0x06FF) or (cp >= 0xFB50 and cp <= 0xFEFF)

func shape(text: String) -> String:
	var cps: Array = []
	for i in range(text.length()):
		cps.append(text.ord_at(i))
	var n := cps.size()
	var out := PoolStringArray()
	var prev_cp := -1
	var prev_join = false
	var i := 0
	while i < n:
		var cp: int = cps[i]
		if HARAKAT.has(cp):
			i += 1
			continue
		# lam + alef ligature
		if cp == 0x0644 and i + 1 < n and _is_lam_alef_partner(cps[i + 1]):
			var lig := _ligature(cps[i + 1], prev_join)
			out.append(char(lig))
			prev_join = false
			prev_cp = cp
			i += 2
			continue
		if FORMS.has(cp):
			var nxt := -1
			var j := i + 1
			while j < n and HARAKAT.has(cps[j]):
				j += 1
			if j < n:
				nxt = cps[j]
			var next_join: bool = nxt >= 0 and (_is_letter(nxt))
			var forms: Array = FORMS[cp]
			var glyph := 0
			if forms.size() == 4:
				if prev_join and next_join:
					glyph = forms[3]
				elif prev_join:
					glyph = forms[1]
				elif next_join:
					glyph = forms[2]
				else:
					glyph = forms[0]
			elif forms.size() == 2:
				glyph = forms[1] if prev_join else forms[0]
			else:
				glyph = forms[0]
			out.append(char(glyph))
			prev_join = _joins_fwd(cp)
			prev_cp = cp
		else:
			out.append(char(cp))
			prev_join = false
			prev_cp = cp
		i += 1
	return out.join("")

func _is_lam_alef_partner(cp: int) -> bool:
	return cp == 0x0627 or cp == 0x0622 or cp == 0x0623 or cp == 0x0625

func _ligature(alef_cp: int, final_form: bool) -> int:
	match alef_cp:
		0x0627: return 0xFEFC if final_form else 0xFEFB
		0x0622: return 0xFEF6 if final_form else 0xFEF5
		0x0623: return 0xFEF8 if final_form else 0xFEF7
		0x0625: return 0xFEFA if final_form else 0xFEF9
	return 0xFEFB

func _is_ltr_token(tok: String) -> bool:
	var has_ltr := false
	for i in range(tok.length()):
		var cp := tok.ord_at(i)
		if _is_arabic_cp(cp):
			return false
		if (cp >= 0x30 and cp <= 0x39) or (cp >= 0x41 and cp <= 0x5A) or (cp >= 0x61 and cp <= 0x7A):
			has_ltr = true
	return has_ltr

# Visual reorder of one shaped line (space separated tokens).
func visual(text: String) -> String:
	var lines := text.split("\n")
	var vis_lines := PoolStringArray()
	for ln in lines:
		vis_lines.append(_visual_token_line(ln))
	return vis_lines.join("\n")

func _visual_token_line(ln: String) -> String:
	var shaped := shape(ln)
	var tokens := shaped.split(" ", true)
	var out := PoolStringArray()
	for i in range(tokens.size() - 1, -1, -1):
		var t: String = tokens[i]
		if _is_ltr_token(t):
			out.append(t)
		else:
			out.append(_rev(t))
	return out.join(" ")

func _rev(s: String) -> String:
	var out := PoolStringArray()
	for i in range(s.length() - 1, -1, -1):
		var ch := s.substr(i, 1)
		if ch == "(":
			ch = ")"
		elif ch == ")":
			ch = "("
		elif ch == "[":
			ch = "]"
		elif ch == "]":
			ch = "["
		out.append(ch)
	return out.join("")
