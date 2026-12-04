extends CanvasLayer
## Аккуратные плашки над машинами и людьми (вместо 3D-надписей): экранные карточки, привязанные
## к точке в мире. Тёмная полупрозрачная панель с цветной полосой слева (цвет топлива, роли или
## тревоги), заголовок, подпись, «чипы» услуг и товаров, тонкая шкала (терпение, прогресс) и
## облачко с репликой. Карточка уменьшается и плавно исчезает с расстоянием, ближние — поверх дальних.
##
## Источник регистрируется через register(node, высота) и отдаёт описание методом tag_info():
## {title, accent: Color, value, sub, chips: [[текст, готово?]], bar: 0..1 (или нет), bar_color,
##  speech, max_dist}. Пустой словарь — плашку не показывать.

const UPDATE_EVERY := 0.1
const BG := Color(0.06, 0.08, 0.11, 0.9)
const TEXT_DIM := Color(0.72, 0.78, 0.86)

var _tags := {}            # node -> {root, panel, dot, title, value, sub, chips, bar, speech, speech_label, height, info, sig}
var _timer := 0.0
var _font: Font


func _ready() -> void:
	layer = 4
	_font = Game.ui_font


func register(n: Node3D, height: float) -> void:
	if _tags.has(n):
		_tags[n].height = height
		return
	var t := _make_tag()
	t.height = height
	_tags[n] = t


# --- Сборка карточки ---

func _style(bg: Color, radius: int, accent := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	if accent.a > 0.0:
		sb.border_color = accent
		sb.border_width_left = 4
	return sb


func _label(parent: Node, size: int, color: Color, bold := false) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.25))
		l.add_theme_constant_override("outline_size", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _make_tag() -> Dictionary:
	var root := VBoxContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_theme_constant_override("separation", 0)
	root.visible = false
	add_child(root)

	# Облачко с репликой.
	var speech := PanelContainer.new()
	var ss := _style(Color(0.97, 0.97, 0.95, 0.96), 12)
	ss.set_content_margin_all(8)
	ss.content_margin_left = 12
	ss.content_margin_right = 12
	ss.shadow_color = Color(0, 0, 0, 0.3)
	ss.shadow_size = 4
	speech.add_theme_stylebox_override("panel", ss)
	speech.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	speech.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(speech)
	var speech_label := _label(speech, 15, Color(0.12, 0.13, 0.16))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(gap)

	# Основная панель.
	var panel := PanelContainer.new()
	var ps := _style(BG, 9, Color.WHITE)
	ps.content_margin_left = 12
	ps.content_margin_right = 12
	ps.content_margin_top = 7
	ps.content_margin_bottom = 8
	ps.shadow_color = Color(0, 0, 0, 0.35)
	ps.shadow_size = 6
	ps.shadow_offset = Vector2(0, 2)
	panel.add_theme_stylebox_override("panel", ps)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(head)
	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(10, 10)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.add_theme_stylebox_override("panel", _style(Color.WHITE, 5))
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(dot)
	var title := _label(head, 17, Color(0.97, 0.98, 1.0), true)
	var value := _label(head, 17, Color(1.0, 0.86, 0.45), true)
	var sub := _label(v, 13, TEXT_DIM)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 5)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(chips)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(150, 6)
	bar.max_value = 1.0
	bar.add_theme_stylebox_override("background", _style(Color(1, 1, 1, 0.12), 3))
	bar.add_theme_stylebox_override("fill", _style(Color(0.4, 0.9, 0.5), 3))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(bar)

	# Хвостик-указатель под панелью.
	var tail_box := Control.new()
	tail_box.custom_minimum_size = Vector2(16, 8)
	tail_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tail_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tail_box)
	var tail := Polygon2D.new()
	tail.polygon = PackedVector2Array([Vector2(0, 0), Vector2(16, 0), Vector2(8, 8)])
	tail.color = BG
	tail_box.add_child(tail)

	return {"root": root, "panel": panel, "panel_style": ps, "dot": dot, "title": title, "value": value, "sub": sub,
		"chips": chips, "bar": bar, "speech": speech, "speech_label": speech_label, "gap": gap, "height": 2.0, "info": {}, "sig": ""}


func _chip(parent: Node, text: String, done: bool, accent: Color) -> void:
	var p := PanelContainer.new()
	var col := Color(0.2, 0.62, 0.35, 0.9) if done else Color(accent.r, accent.g, accent.b, 0.28)
	var sb := _style(col, 7)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 1
	sb.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(p)
	_label(p, 12, Color(0.95, 0.97, 1.0), done).text = ("✓ " if done else "") + text


func _apply(t: Dictionary, info: Dictionary) -> void:
	var sig := var_to_str(info)
	if sig == t.sig:
		return
	t.sig = sig
	var accent: Color = info.get("accent", Color(0.4, 0.85, 0.95))
	(t.panel_style as StyleBoxFlat).border_color = accent
	((t.dot as Panel).get_theme_stylebox("panel") as StyleBoxFlat).bg_color = accent
	t.title.text = String(info.get("title", ""))
	t.value.text = String(info.get("value", ""))
	t.value.visible = t.value.text != ""
	t.sub.text = String(info.get("sub", ""))
	t.sub.visible = t.sub.text != ""
	for c in t.chips.get_children():
		c.queue_free()
	var chips: Array = info.get("chips", [])
	for c in chips:
		_chip(t.chips, String(c[0]), bool(c[1]), accent)
	t.chips.visible = not chips.is_empty()
	var has_bar := info.has("bar")
	t.bar.visible = has_bar
	if has_bar:
		var r := clampf(float(info.bar), 0.0, 1.0)
		t.bar.value = r
		var bc: Color = info.get("bar_color", Color(0.95, 0.3, 0.25).lerp(Color(0.35, 0.9, 0.45), r))
		(t.bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = bc
	var speech := String(info.get("speech", ""))
	t.speech.visible = speech != ""
	t.gap.visible = speech != ""
	t.speech_label.text = speech
	t.panel.visible = t.title.text != "" or t.sub.text != ""
	# Размер пересчитывается по содержимому.
	t.root.reset_size()


# --- Кадр ---

func _process(delta: float) -> void:
	visible = not Game.ui_open
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_timer -= delta
	var refresh := _timer <= 0.0
	if refresh:
		_timer = UPDATE_EVERY
	var order: Array = []
	for n in _tags.keys():
		var t: Dictionary = _tags[n]
		if not is_instance_valid(n) or not (n as Node).is_inside_tree():
			t.root.queue_free()
			_tags.erase(n)
			continue
		if refresh:
			t.info = n.tag_info() if n.has_method("tag_info") else {}
			if not t.info.is_empty():
				_apply(t, t.info)
		var info: Dictionary = t.info
		var root: Control = t.root
		if info.is_empty() or not (n as Node3D).is_visible_in_tree():
			root.visible = false
			continue
		var world: Vector3 = (n as Node3D).global_position + Vector3(0, float(t.height), 0)
		if cam.is_position_behind(world):
			root.visible = false
			continue
		var dist := cam.global_position.distance_to(world)
		var max_d := float(info.get("max_dist", 32.0))
		if dist > max_d:
			root.visible = false
			continue
		var k := clampf(9.0 / maxf(dist, 0.1), 0.55, 1.0)
		var p := cam.unproject_position(world)
		root.visible = true
		root.scale = Vector2(k, k)
		root.position = p - Vector2(root.size.x * 0.5 * k, root.size.y * k)
		root.modulate.a = clampf((max_d - dist) / 6.0, 0.0, 1.0)
		order.append([dist, root])
	if refresh and order.size() > 1:
		# Ближние карточки рисуются поверх дальних.
		order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		for i in range(order.size()):
			move_child(order[i][1], i)
