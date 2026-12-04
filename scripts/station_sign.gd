extends RefCounted
## Вывески с названием заправки: на навесе (шрифт, размер, положение, цвет настраиваются),
## на стеле с ценами и на колонках (там название подгоняется по ширине).

const GROUP := "station_sign"
const MAX_NAME := 24

## [подпись, шрифты по порядку предпочтения, насыщенность]
const FONTS := [
	["Обычный", ["Segoe UI", "Arial", "Roboto", "Noto Sans"], 600],
	["Широкий", ["Bahnschrift", "Arial", "DejaVu Sans"], 700],
	["Плакатный", ["Impact", "Arial Black", "Arial"], 400],
	["Классический", ["Georgia", "Times New Roman", "DejaVu Serif"], 700],
	["Тонкий", ["Segoe UI Light", "Segoe UI", "Arial"], 300],
	["Моноширинный", ["Consolas", "Courier New", "DejaVu Sans Mono"], 700],
	["Рукописный", ["Segoe Script", "Comic Sans MS", "Arial"], 700],
]
const COLORS := [
	["Бирюзовый", Color(0.0, 0.45, 0.5)],
	["Тёмно-синий", Color(0.05, 0.16, 0.42)],
	["Красный", Color(0.72, 0.06, 0.06)],
	["Зелёный", Color(0.05, 0.42, 0.16)],
	["Оранжевый", Color(0.95, 0.45, 0.02)],
	["Чёрный", Color(0.06, 0.06, 0.07)],
]
const ALIGN := ["По левому краю", "По центру", "По правому краю"]

const CANOPY_HALF := 14.4       # половина длины облицовки навеса, где помещается надпись
const CANOPY_BAND := 0.9        # высота полосы между светящимися линиями

static var _fonts := {}


static func default_sign() -> Dictionary:
	return {"name": "МАГИСТРАЛЬ", "font": 0, "size": 1.0, "align": 1, "offset": 0.0, "height": 0.0, "color": 0}


static func font(i: int) -> Font:
	i = clampi(i, 0, FONTS.size() - 1)
	if not _fonts.has(i):
		var f := SystemFont.new()
		f.font_names = PackedStringArray(FONTS[i][1])
		f.font_weight = FONTS[i][2]
		_fonts[i] = f
	return _fonts[i]


## Сделать надпись вывеской. kind: "canopy" | "pylon" | "pump"; max_w — сколько места по ширине (м).
static func register(label: Label3D, kind: String, max_w: float, side := 1.0) -> void:
	label.set_meta("sign_kind", kind)
	label.set_meta("base_fs", label.font_size)
	label.set_meta("base_pos", label.position)
	label.set_meta("max_w", max_w)
	label.set_meta("side", side)
	label.add_to_group(GROUP)
	apply(label)


static func apply_all(tree: SceneTree) -> void:
	for n in tree.get_nodes_in_group(GROUP):
		apply(n as Label3D)


static func apply(label: Label3D) -> void:
	var s: Dictionary = Game.sign
	var kind := String(label.get_meta("sign_kind"))
	var text := String(s.name)
	label.text = text
	label.font = font(int(s.font))
	var fs := float(label.get_meta("base_fs"))
	if kind == "canopy":
		fs *= clampf(float(s.size), 0.4, 1.15)
	var max_w := float(label.get_meta("max_w"))
	var w := label.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x * label.pixel_size
	if w > max_w and w > 0.0:
		fs *= max_w / w
		w = max_w
	label.font_size = maxi(8, int(fs))
	if kind != "canopy":
		return
	# Положение на облицовке навеса.
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.modulate = COLORS[clampi(int(s.color), 0, COLORS.size() - 1)][1]
	var half_w := w * 0.5
	var cx := float(s.offset)
	match int(s.align):
		0: cx += -CANOPY_HALF + half_w
		2: cx += CANOPY_HALF - half_w
	cx = clampf(cx, -CANOPY_HALF + half_w, CANOPY_HALF - half_w)
	var glyph_h := label.font_size * label.pixel_size * 0.72
	var room := maxf(0.0, (CANOPY_BAND - glyph_h) * 0.5)
	var dy := clampf(float(s.height), -room, room)
	var side := float(label.get_meta("side"))
	label.position = (label.get_meta("base_pos") as Vector3) + Vector3(cx * side, dy, 0)
