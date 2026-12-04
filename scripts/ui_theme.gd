extends RefCounted
## Общий стиль меню: тёмные панели, бирюзовые акценты (цвета «Магистрали»).

const ACCENT := Color(0.0, 0.78, 0.82)
const ACCENT_SOFT := Color(0.4, 0.95, 1.0)
const BG := Color(0.04, 0.06, 0.09, 0.94)
const TEXT_DIM := Color(0.62, 0.68, 0.76)
const TITLE := "Gas Station Together"


static func _box(bg: Color, border: Color, width := 0, radius := 10, margin := 12.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin * 1.6
	sb.content_margin_right = margin * 1.6
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	return sb


static func make() -> Theme:
	var t := Theme.new()
	t.default_font = Game.ui_font
	t.default_font_size = 20
	t.set_stylebox("normal", "Button", _box(Color(0.09, 0.12, 0.16, 0.9), Color(1, 1, 1, 0.08), 1))
	t.set_stylebox("hover", "Button", _box(Color(0.0, 0.42, 0.46, 0.95), ACCENT, 2))
	t.set_stylebox("pressed", "Button", _box(Color(0.0, 0.55, 0.6, 1.0), ACCENT_SOFT, 2))
	t.set_stylebox("focus", "Button", _box(Color(0, 0, 0, 0), ACCENT_SOFT, 2))
	t.set_stylebox("disabled", "Button", _box(Color(0.07, 0.08, 0.1, 0.7), Color(1, 1, 1, 0.04), 1))
	t.set_color("font_color", "Button", Color(0.92, 0.95, 1.0))
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(0.45, 0.48, 0.52))
	t.set_stylebox("panel", "PanelContainer", _box(BG, Color(ACCENT, 0.7), 2, 16, 20.0))
	t.set_color("font_color", "Label", Color(0.92, 0.95, 1.0))
	# Ползунки
	var track := _box(Color(0.15, 0.18, 0.22), Color(0, 0, 0, 0), 0, 4, 3.0)
	t.set_stylebox("slider", "HSlider", track)
	var fill := _box(ACCENT, Color(0, 0, 0, 0), 0, 4, 3.0)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", _box(ACCENT_SOFT, Color(0, 0, 0, 0), 0, 4, 3.0))
	# Вкладки
	t.set_stylebox("tab_selected", "TabContainer", _box(Color(0.0, 0.42, 0.46), ACCENT, 0, 8, 8.0))
	t.set_stylebox("tab_unselected", "TabContainer", _box(Color(0.09, 0.12, 0.16), Color(0, 0, 0, 0), 0, 8, 8.0))
	t.set_stylebox("tab_hovered", "TabContainer", _box(Color(0.0, 0.3, 0.34), Color(0, 0, 0, 0), 0, 8, 8.0))
	t.set_stylebox("panel", "TabContainer", _box(Color(0.06, 0.08, 0.11, 0.9), Color(0, 0, 0, 0), 0, 10, 16.0))
	t.set_stylebox("normal", "OptionButton", _box(Color(0.09, 0.12, 0.16, 0.9), Color(1, 1, 1, 0.08), 1, 8, 8.0))
	t.set_stylebox("hover", "OptionButton", _box(Color(0.0, 0.42, 0.46, 0.95), ACCENT, 1, 8, 8.0))
	t.set_stylebox("normal", "CheckButton", _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 8, 6.0))
	t.set_stylebox("hover", "CheckButton", _box(Color(1, 1, 1, 0.05), Color(0, 0, 0, 0), 0, 8, 6.0))
	t.set_stylebox("panel", "PopupMenu", _box(Color(0.07, 0.09, 0.12), ACCENT, 1, 8, 6.0))
	t.set_stylebox("panel", "TooltipPanel", _box(Color(0.07, 0.09, 0.12), ACCENT, 1, 6, 6.0))
	return t


static func label(parent: Node, text: String, size := 20, color := Color(0.92, 0.95, 1.0)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


static func button(parent: Node, text: String, on_press: Callable, min_w := 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 0)
	b.pressed.connect(func() -> void:
		Sfx.play("click", -8.0)
		on_press.call())
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			Sfx.play("click", -22.0, 1.6))
	parent.add_child(b)
	return b


## Большой заголовок игры с подзаголовком.
static func title_block(parent: Node, size := 72) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -6)
	parent.add_child(v)
	var top := label(v, "GAS STATION", size, Color.WHITE)
	top.add_theme_constant_override("outline_size", 10)
	top.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	var font := FontVariation.new()
	font.base_font = Game.ui_font
	font.variation_embolden = 0.9
	font.spacing_glyph = 3
	top.add_theme_font_override("font", font)
	var bottom := label(v, "TOGETHER", int(size * 0.62), ACCENT_SOFT)
	var f2 := FontVariation.new()
	f2.base_font = Game.ui_font
	f2.variation_embolden = 0.6
	f2.spacing_glyph = int(size * 0.32)
	bottom.add_theme_font_override("font", f2)
	bottom.add_theme_constant_override("outline_size", 8)
	bottom.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.5))
	var bar := ColorRect.new()
	bar.color = Color(1.0, 0.75, 0.1)
	bar.custom_minimum_size = Vector2(size * 3.2, 5)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(bar)
	return v


## Фон меню: кадр заправки, затемнённый слева.
static func background(parent: Control) -> void:
	var bg_color := ColorRect.new()
	bg_color.color = Color(0.03, 0.04, 0.06)
	bg_color.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(bg_color)
	if ResourceLoader.exists("res://assets/ui/menu_bg.png"):
		var tr := TextureRect.new()
		tr.texture = load("res://assets/ui/menu_bg.png")
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		parent.add_child(tr)
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.03, 0.05, 0.96))
	grad.set_color(1, Color(0.02, 0.03, 0.05, 0.05))
	grad.add_point(0.42, Color(0.02, 0.03, 0.05, 0.75))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 256
	gt.height = 4
	var shade := TextureRect.new()
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(shade)
