extends Node
## Режим строительства [B]: перемещение, поворот, покупка и продажа построек.
## Наведитесь на постройку и нажмите ЛКМ, чтобы взять её; 1–8 — купить новую из каталога.

const B = preload("res://scripts/build.gd")
const P = preload("res://scripts/placeables.gd")
const GRID := 0.5
const BOUNDS := Rect2(-44.0, -28.0, 88.0, 46.8)   # x от -44 до 44, z от -28 до 18.8 (до трассы)
const SELL_SHARE := 0.5

var main: Node
var player: Node
var active := false

var holding: Node3D = null
var holding_new := false
var _orig_transform := Transform3D.IDENTITY
var _rot_deg := 0.0
var _hover: Node3D = null
var _reason := ""

var _indicator: MeshInstance3D
var _ind_mat: StandardMaterial3D
var _ui: CanvasLayer
var _info: Label
var _status: Label


func setup(main_node: Node, player_node: Node) -> void:
	main = main_node
	player = player_node
	_indicator = MeshInstance3D.new()
	_indicator.mesh = BoxMesh.new()
	_ind_mat = StandardMaterial3D.new()
	_ind_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ind_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ind_mat.no_depth_test = false
	_indicator.material_override = _ind_mat
	_indicator.top_level = true
	_indicator.visible = false
	_indicator.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_indicator)
	_build_ui()


# --- Интерфейс ---

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 12
	add_child(_ui)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var theme := Theme.new()
	theme.default_font = Game.ui_font
	theme.default_font_size = 18
	root.theme = theme
	_ui.add_child(root)

	var title := _label(root, "РЕЖИМ СТРОИТЕЛЬСТВА   ·   [B] — выйти", 24, Color(1.0, 0.8, 0.3))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor(title, Vector2(0, 0), Vector2(1, 0), Rect2(0, 18, 0, 34))

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.06, 0.09, 0.85)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(14)
	sb.border_color = Color(1.0, 0.75, 0.2, 0.7)
	sb.set_border_width_all(2)
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	_anchor(panel, Vector2(0.5, 1), Vector2(0.5, 1), Rect2(-760, -232, 1520, 212))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	_info = _label(v, "", 20)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 30)
	grid.add_theme_constant_override("v_separation", 4)
	v.add_child(grid)
	for i in range(P.BUY_ORDER.size()):
		var t: String = P.BUY_ORDER[i]
		var info: Dictionary = P.CATALOG[t]
		var key := "%d" % ((i % 10 + 1) % 10)
		if i >= 10:
			key = "Shift+" + key
		_label(grid, "[%s] %s — %s" % [key, info.name, Game.money_text(info.price)], 15, Color(0.85, 0.92, 1.0))
	_status = _label(v, "", 15, Color(0.6, 0.85, 0.7))
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ui.visible = false


func _label(parent: Node, text: String, size := 18, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _anchor(c: Control, tl: Vector2, br: Vector2, r: Rect2) -> void:
	c.anchor_left = tl.x
	c.anchor_top = tl.y
	c.anchor_right = br.x
	c.anchor_bottom = br.y
	c.offset_left = r.position.x
	c.offset_top = r.position.y
	c.offset_right = r.position.x + r.size.x
	c.offset_bottom = r.position.y + r.size.y


# --- Вход и выход ---

func toggle() -> void:
	if active:
		exit_mode()
	else:
		enter_mode()


func enter_mode() -> void:
	if player.held_tool != null:
		player.held_tool.put_back()
	if player.held_nozzle != null:
		player.held_nozzle.hang_on_pump()
	active = true
	player.build_mode = true
	_ui.visible = true


func exit_mode() -> void:
	if holding != null:
		_cancel()
	active = false
	player.build_mode = false
	_ui.visible = false
	_indicator.visible = false
	_hover = null


# --- Управление ---

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("build") and not Game.ui_open:
		toggle()
		get_viewport().set_input_as_handled()
		return
	if not active or Game.ui_open:
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				_primary()
			MOUSE_BUTTON_RIGHT:
				if holding != null:
					_cancel()
			MOUSE_BUTTON_WHEEL_UP:
				_rot_deg += 15.0
			MOUSE_BUTTON_WHEEL_DOWN:
				_rot_deg -= 15.0
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).physical_keycode
		if key == KEY_R:
			_rot_deg += -90.0 if (event as InputEventKey).shift_pressed else 90.0
		elif key == KEY_X or key == KEY_DELETE:
			_sell()
		elif key == KEY_ESCAPE and holding != null:
			_cancel()
			get_viewport().set_input_as_handled()
		elif (key >= KEY_1 and key <= KEY_9) or key == KEY_0:
			var i := 9 if key == KEY_0 else int(key - KEY_1)
			if (event as InputEventKey).shift_pressed:
				i += 10             # Shift + цифра — вторая страница каталога
			if i < P.BUY_ORDER.size():
				_start_new(P.BUY_ORDER[i])


func _primary() -> void:
	if holding != null:
		_place()
	elif _hover != null:
		var why: String = main.placeable_busy_reason(_hover)
		if why != "":
			Game.say("Сейчас нельзя переместить: %s" % why, Game.COLOR_WARN)
			return
		holding = _hover
		holding_new = false
		_orig_transform = holding.global_transform
		_rot_deg = rad_to_deg(holding.global_rotation.y)


func _start_new(ptype: String) -> void:
	if holding != null:
		_cancel()
	var price: float = P.CATALOG[ptype].price
	if Game.money < price:
		Game.say("Не хватает денег на «%s» (%s)" % [P.CATALOG[ptype].name, Game.money_text(price)], Game.COLOR_BAD)
		return
	if P.CATALOG[ptype].get("interior", false) and main.store_root() == null:
		Game.say("Сначала нужен магазин", Game.COLOR_WARN)
		return
	holding = main.add_placeable(ptype)
	holding_new = true
	_rot_deg = rad_to_deg(main.store_root().global_rotation.y) if P.CATALOG[ptype].get("interior", false) else 0.0
	holding.global_position = _ground_point(_floor_y(holding))


func _place() -> void:
	if _reason != "":
		Game.say("Здесь нельзя поставить: %s" % _reason, Game.COLOR_BAD)
		return
	var ptype := String(holding.get_meta("ptype"))
	var info: Dictionary = P.CATALOG[ptype]
	if holding_new:
		Game.add_money(-info.price)
		Game.stats.builds += info.price
		Game.say("Построено: %s за %s" % [info.name, Game.money_text(info.price)], Game.COLOR_GOOD)
	main.on_placeable_moved(holding)
	main.sync_layout()
	holding = null
	holding_new = false


func _cancel() -> void:
	if holding == null:
		return
	if holding_new:
		main.remove_placeable(holding)
	else:
		holding.global_transform = _orig_transform
		main.on_placeable_moved(holding)
	holding = null
	holding_new = false


func _sell() -> void:
	if holding != null or _hover == null:
		return
	var ptype := String(_hover.get_meta("ptype"))
	var info: Dictionary = P.CATALOG[ptype]
	if info.get("unique", false):
		Game.say("«%s» нельзя продать, только переместить" % info.name, Game.COLOR_WARN)
		return
	if ptype == "pump" and main.pumps.size() <= 1:
		Game.say("Нужна хотя бы одна колонка", Game.COLOR_WARN)
		return
	if ptype == "register" and main.registers.size() <= 1:
		Game.say("Нужна хотя бы одна касса", Game.COLOR_WARN)
		return
	var why: String = main.placeable_busy_reason(_hover)
	if why != "":
		Game.say("Сейчас нельзя продать: %s" % why, Game.COLOR_WARN)
		return
	var refund: float = info.price * SELL_SHARE
	Game.add_money(refund)
	Game.say("Продано: %s, возврат %s" % [info.name, Game.money_text(refund)], Game.COLOR_INFO)
	main.remove_placeable(_hover)
	_hover = null


# --- Кадр ---

func _process(_delta: float) -> void:
	if not active:
		return
	if holding != null:
		var fy := _floor_y(holding)
		var p := _ground_point(fy)
		var g := GRID * (0.5 if fy > 0.0 else 1.0)    # внутри магазина шаг мельче
		p.x = snappedf(p.x, g)
		p.z = snappedf(p.z, g)
		holding.global_position = Vector3(p.x, fy, p.z)
		holding.global_rotation = Vector3(0, deg_to_rad(_rot_deg), 0)
		_reason = check_placement(holding)
		_show_indicator(holding, Color(0.3, 1.0, 0.4, 0.35) if _reason == "" else Color(1.0, 0.25, 0.2, 0.4))
		var name_text: String = P.CATALOG[holding.get_meta("ptype")].name
		_info.text = "%s:  [ЛКМ] Поставить   [R] Повернуть на 90°   Колесо мыши — на 15°   [ПКМ] Отмена%s" % [
			name_text, ("   —   нельзя: " + _reason) if _reason != "" else ""]
	else:
		_hover = _find_hover()
		if _hover != null:
			var info: Dictionary = P.CATALOG[_hover.get_meta("ptype")]
			_show_indicator(_hover, Color(1.0, 0.85, 0.2, 0.3))
			var sell := "" if info.get("unique", false) else "   [X] Продать за %s" % Game.money_text(info.price * SELL_SHARE)
			_info.text = "«%s»:  [ЛКМ] Переместить%s" % [info.name, sell]
		else:
			_indicator.visible = false
			_info.text = "Наведитесь на постройку, чтобы переместить её, или выберите новую клавишами 1–0"
	_status.text = "Уют: %.1f — даёт +%.1f к репутации в конце каждого дня (максимум +3)   ·   Кофейных автоматов: %d" % [
		Game.comfort, minf(3.0, Game.comfort * 0.12), Game.coffee_machines]


func _ground_point(height := 0.0) -> Vector3:
	var cam: Camera3D = player.camera
	var o := cam.global_position
	var d := -cam.global_basis.z
	var t := 18.0
	if d.y < -0.02:
		t = minf((height - o.y) / d.y, 30.0)
	var p := o + d * t
	p.y = height
	return p


## Высота пола для постройки: внутренние стоят на полу магазина.
func _floor_y(root: Node3D) -> float:
	if P.CATALOG[root.get_meta("ptype")].get("interior", false) and main.store_root() != null:
		return main.store_root().global_position.y + P.STORE_FLOOR
	return 0.0


func _find_hover() -> Node3D:
	var cam: Camera3D = player.camera
	var from := cam.global_position
	var to := from - cam.global_basis.z * 18.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 4, [player.get_rid()])
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return null
	var n: Node = hit.collider
	while n != null and not n.has_meta("ptype"):
		n = n.get_parent()
	return n as Node3D


func _footprint_half(root: Node3D, angle := INF) -> Vector2:
	var size: Vector2 = P.size_of(root)
	var a := root.global_rotation.y if angle == INF else angle
	var c := absf(cos(a))
	var s := absf(sin(a))
	return Vector2(c * size.x + s * size.y, s * size.x + c * size.y) * 0.5


## Прямоугольник постройки внутри магазина (в координатах магазина).
func _interior_rect(root: Node3D, store: Node3D) -> Rect2:
	var lp := store.to_local(root.global_position)
	var h := _footprint_half(root, root.global_rotation.y - store.global_rotation.y)
	return Rect2(lp.x - h.x, lp.z - h.y, h.x * 2.0, h.y * 2.0)


func _check_interior(root: Node3D, info: Dictionary) -> String:
	var store: Node3D = main.store_root()
	if store == null:
		return "нет магазина"
	if holding_new and Game.money < float(info.price):
		return "не хватает денег"
	var rect := _interior_rect(root, store)
	if not P.store_inside().encloses(rect):
		return "ставится только внутри магазина"
	var inner := rect.grow(-0.05)
	for b in P.STORE_BLOCKED:
		if inner.intersects(b):
			return "здесь проход от двери"
	for other in main.placeables:
		if other == root or not is_instance_valid(other) or not P.CATALOG[other.get_meta("ptype")].get("interior", false):
			continue
		if inner.intersects(_interior_rect(other, store)):
			return "мешает «%s»" % P.CATALOG[other.get_meta("ptype")].name
	return ""


## Пустая строка — можно ставить, иначе причина.
func check_placement(root: Node3D) -> String:
	var ptype := String(root.get_meta("ptype"))
	var info: Dictionary = P.CATALOG[ptype]
	if info.get("interior", false):
		return _check_interior(root, info)
	var h := _footprint_half(root)
	var pos := root.global_position
	if pos.x - h.x < BOUNDS.position.x or pos.x + h.x > BOUNDS.end.x or pos.z - h.y < BOUNDS.position.y or pos.z + h.y > BOUNDS.end.y:
		return "за пределами участка"
	if holding_new and Game.money < float(info.price):
		return "не хватает денег"
	if info.get("overhead", false):
		return ""
	for other in main.placeables:
		if other == root or not is_instance_valid(other):
			continue
		var oinfo: Dictionary = P.CATALOG[other.get_meta("ptype")]
		if oinfo.get("overhead", false) or oinfo.get("interior", false):
			continue
		var oh := _footprint_half(other)
		var op: Vector3 = other.global_position
		if absf(pos.x - op.x) < h.x + oh.x - 0.05 and absf(pos.z - op.z) < h.y + oh.y - 0.05:
			return "мешает «%s»" % oinfo.name
	return ""


func _show_indicator(root: Node3D, color: Color) -> void:
	var size: Vector2 = P.size_of(root)
	(_indicator.mesh as BoxMesh).size = Vector3(size.x + 0.2, 0.06, size.y + 0.2)
	_indicator.global_transform = Transform3D(Basis(Vector3.UP, root.global_rotation.y), root.global_position + Vector3(0, 0.04, 0))
	_ind_mat.albedo_color = color
	_indicator.visible = true
