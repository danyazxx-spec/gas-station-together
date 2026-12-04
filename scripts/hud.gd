extends CanvasLayer
## Интерфейс: деньги, время, репутация, запасы топлива, подсказки, уведомления, итоги дня.

var player: Node = null

var _root: Control
var _money: Label
var _clock: Label
var _rep: Label
var _rep_bar: ProgressBar
var _stock_rows := {}
var _prompt: Label
var _held: Label
var _work_bar: ProgressBar
var _crosshair: Label
var _notify_box: VBoxContainer
var _help: Label
var _help_on := true
var _day_panel: PanelContainer
var _day_box: VBoxContainer


func _ready() -> void:
	layer = 10
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var theme := Theme.new()
	theme.default_font = Game.ui_font
	theme.default_font_size = 20
	_root.theme = theme
	add_child(_root)

	_build_top_left()
	_build_top_right()
	_build_center()
	_build_notifications()
	_build_help()
	_build_day_panel()

	Game.notify.connect(_on_notify)
	Game.day_ended.connect(_on_day_ended)
	Game.day_started.connect(_on_day_started)


func _panel(pos: Vector2, min_size: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.06, 0.09, 0.72)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	sb.border_color = Color(0.0, 0.75, 0.8, 0.5)
	sb.border_width_left = 3
	p.add_theme_stylebox_override("panel", sb)
	p.position = pos
	p.custom_minimum_size = min_size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(p)
	return p


func _label(parent: Node, text: String, size := 20, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _build_top_left() -> void:
	var p := _panel(Vector2(20, 20), Vector2(270, 0))
	var v := VBoxContainer.new()
	p.add_child(v)
	var title := _label(v, Game.station_title().to_upper(), 15, Color(0.4, 0.95, 1.0))
	Game.sign_changed.connect(func() -> void: title.text = Game.station_title().to_upper())
	title.add_theme_constant_override("outline_size", 0)
	_money = _label(v, "", 34, Color(0.55, 1.0, 0.6))
	_clock = _label(v, "", 20)
	_rep = _label(v, "", 16, Color(0.85, 0.88, 0.95))
	_rep_bar = ProgressBar.new()
	_rep_bar.max_value = 100
	_rep_bar.show_percentage = false
	_rep_bar.custom_minimum_size = Vector2(0, 8)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(1.0, 0.78, 0.2)
	fill.set_corner_radius_all(4)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.12)
	bg.set_corner_radius_all(4)
	_rep_bar.add_theme_stylebox_override("fill", fill)
	_rep_bar.add_theme_stylebox_override("background", bg)
	v.add_child(_rep_bar)


func _build_top_right() -> void:
	var p := _panel(Vector2.ZERO, Vector2(300, 0))
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.offset_left = -320
	p.offset_right = -20
	p.offset_top = 20
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	_label(v, "РЕЗЕРВУАРЫ  ·  ЦЕНА ЗА ЛИТР", 14, Color(0.4, 0.95, 1.0))
	for id in Game.fuel_order:
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 1)
		v.add_child(row)
		var l := _label(row, "", 17)
		var bar := ProgressBar.new()
		bar.max_value = Game.fuels[id].capacity
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 7)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Game.fuel_color(id).lightened(0.15)
		fill.set_corner_radius_all(3)
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(1, 1, 1, 0.1)
		bg.set_corner_radius_all(3)
		bar.add_theme_stylebox_override("fill", fill)
		bar.add_theme_stylebox_override("background", bg)
		row.add_child(bar)
		_stock_rows[id] = {"label": l, "bar": bar}


func _build_center() -> void:
	_crosshair = _label(_root, "•", 26, Color(1, 1, 1, 0.85))
	_crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place(_crosshair, Vector2(0.5, 0.5), Vector2(0.5, 0.5), Rect2(-20, -22, 40, 40))

	_prompt = _label(_root, "", 22, Color(1, 1, 1))
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_prompt, Vector2(0, 1), Vector2(1, 1), Rect2(0, -180, 0, 40))

	_held = _label(_root, "", 18, Color(1, 0.85, 0.4))
	_held.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_held, Vector2(0, 1), Vector2(1, 1), Rect2(0, -135, 0, 30))

	_work_bar = ProgressBar.new()
	_work_bar.max_value = 1.0
	_work_bar.show_percentage = false
	var wf := StyleBoxFlat.new()
	wf.bg_color = Color(0.3, 1.0, 0.6)
	wf.set_corner_radius_all(4)
	var wb := StyleBoxFlat.new()
	wb.bg_color = Color(0, 0, 0, 0.5)
	wb.set_corner_radius_all(4)
	_work_bar.add_theme_stylebox_override("fill", wf)
	_work_bar.add_theme_stylebox_override("background", wb)
	_work_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_work_bar)
	_place(_work_bar, Vector2(0.5, 0.5), Vector2(0.5, 0.5), Rect2(-90, 26, 180, 10))
	_work_bar.visible = false


func _place(c: Control, anchor_tl: Vector2, anchor_br: Vector2, r: Rect2) -> void:
	## Привязка к краям экрана: r — смещения от якорей (x, y, ширина, высота).
	c.anchor_left = anchor_tl.x
	c.anchor_top = anchor_tl.y
	c.anchor_right = anchor_br.x
	c.anchor_bottom = anchor_br.y
	c.offset_left = r.position.x
	c.offset_top = r.position.y
	c.offset_right = r.position.x + r.size.x
	c.offset_bottom = r.position.y + r.size.y


func _build_notifications() -> void:
	_notify_box = VBoxContainer.new()
	_notify_box.position = Vector2(20, 230)
	_notify_box.size = Vector2(700, 300)
	_notify_box.add_theme_constant_override("separation", 4)
	_notify_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_notify_box)


func _build_help() -> void:
	_help = _label(_root, "", 15, Color(1, 1, 1, 0.75))
	_update_help()
	Settings.changed.connect(_update_help)
	_place(_help, Vector2(0, 1), Vector2(1, 1), Rect2(20, -70, -40, 56))


func _build_day_panel() -> void:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)
	_day_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.05, 0.08, 0.94)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(26)
	sb.border_color = Color(0.0, 0.75, 0.8, 0.8)
	sb.set_border_width_all(2)
	_day_panel.add_theme_stylebox_override("panel", sb)
	_day_panel.custom_minimum_size = Vector2(880, 0)
	_day_panel.visible = false
	center.add_child(_day_panel)
	_day_box = VBoxContainer.new()
	_day_box.add_theme_constant_override("separation", 12)
	_day_panel.add_child(_day_box)

func _update_help() -> void:
	var k := func(a: String) -> String: return Settings.key_name(a)
	_help.text = "%s%s%s%s — ходить   %s — бег   Мышь — смотреть   %s — взять / вставить / повесить пистолет   ЛКМ на кассе — купюры сдачи и кнопки терминала\n%s — лить топливо   %s — лить медленно (для точности)   %s — предложить услугу   %s — положить на место   %s — строительство   %s — планшет   Esc — меню   %s — скрыть" % [
		k.call("move_forward"), k.call("move_left"), k.call("move_back"), k.call("move_right"), k.call("sprint"), k.call("interact"),
		k.call("pour_fast"), k.call("pour_slow"), k.call("offer"), k.call("drop"), k.call("build"), k.call("tablet"), k.call("toggle_help")]


func _process(_delta: float) -> void:
	_money.text = Game.money_text(Game.money)
	_clock.text = "День %d   ·   %s" % [Game.day, Game.clock_text()]
	if not Game.is_open_for_customers() and Game.day_running:
		_clock.text += "   ·   закрываемся"
	_rep.text = "Репутация: %d / 100" % int(Game.reputation)
	if not Game.bills.is_empty():
		var late := Game.overdue_bills().size()
		_rep.text += "\nСчета: %s%s" % [Game.money_text(Game.unpaid_total()), ("  · просрочено %d" % late) if late > 0 else ""]
	_rep_bar.value = Game.reputation
	for id in Game.fuel_order:
		var f: Dictionary = Game.fuels[id]
		var row: Dictionary = _stock_rows[id]
		var pending := Game.pending_litres(id)
		row.label.text = "%s   %d л   ·   %s%s" % [f.name, int(f.stock), ("%.2f ₽" % f.price).replace(".", ","), ("   (+%d в пути)" % int(pending)) if pending > 0.0 else ""]
		row.label.add_theme_color_override("font_color", Game.COLOR_BAD if f.stock < 500.0 else Color.WHITE)
		row.bar.value = f.stock

	_root.visible = not Game.ui_open
	_help.visible = _help_on and (player == null or not player.build_mode)
	if player != null:
		var prompt: String = player.get_prompt()
		_prompt.text = prompt
		_crosshair.modulate = Color(0.4, 1.0, 0.8) if prompt != "" else Color.WHITE
		if player.held_nozzle != null:
			_held.text = "В руке: пистолет %s (колонка %d)" % [player.held_nozzle.fuel_name(), player.held_nozzle.pump.pump_number]
		elif player.held_tool != null:
			_held.text = "В руке: %s   [Q] — положить на место" % player.held_tool.display_name().to_lower()
		else:
			_held.text = ""
		_work_bar.visible = player.work_progress >= 0.0
		if _work_bar.visible:
			_work_bar.value = player.work_progress

	if Input.is_action_just_pressed("toggle_help"):
		_help_on = not _help_on
	if _day_panel.visible and Input.is_action_just_pressed("next_day"):
		Game.start_next_day()


func _on_notify(text: String, color: Color) -> void:
	var l := _label(_notify_box, text, 18, color)
	if _notify_box.get_child_count() > 6:
		_notify_box.get_child(0).queue_free()
	var tw := l.create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.0)
	tw.tween_callback(l.queue_free)


func _on_day_started(_d: int) -> void:
	_day_panel.visible = false


func _on_day_ended(s: Dictionary) -> void:
	for ch in _day_box.get_children():
		ch.queue_free()
	var gross: float = s.revenue + s.services_revenue + s.tips - s.fuel_cost + float(s.get("goods_revenue", 0.0)) - float(s.get("goods_cost", 0.0))
	var cash_change: float = Game.money - float(s.money_start)
	_label(_day_box, "ИТОГИ ДНЯ %d" % int(s.day), 28, Color(0.4, 0.95, 1.0))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 40)
	_day_box.add_child(cols)
	var left := _day_column(cols, "КЛИЕНТЫ")
	_day_row(left, "Обслужено", "%d" % int(s.customers_served))
	_day_row(left, "Уехали недовольными", "%d" % int(s.customers_lost), Game.COLOR_BAD if int(s.customers_lost) > 0 else Color.WHITE)
	_day_row(left, "Проехали мимо", "%d" % int(s.passed_by))
	for reason in s.passed_reasons:
		_day_row(left, "   " + String(reason), "%d" % int(s.passed_reasons[reason]), Color(0.7, 0.75, 0.82), 15)
	_day_row(left, "Продано топлива", "%.0f л" % float(s.litres_sold))
	_day_row(left, "Доп. услуги", "%d шт." % int(s.services_done))
	var right := _day_column(cols, "ДЕНЬГИ")
	_day_row(right, "Выручка за топливо", Game.money_text(s.revenue))
	_day_row(right, "Доп. услуги", Game.money_text(s.services_revenue))
	_day_row(right, "Магазин (%d шт.)" % int(s.get("goods_sold", 0)), Game.money_text(s.get("goods_revenue", 0.0)))
	_day_row(right, "Чаевые", Game.money_text(s.tips))
	_day_row(right, "Себестоимость проданного", _minus(s.fuel_cost), Color(0.85, 0.75, 0.7))
	_day_row(right, "Валовая прибыль", Game.money_text(gross), Game.COLOR_GOOD if gross >= 0.0 else Game.COLOR_BAD)
	_day_row(right, "Закупки топлива", _minus(s.purchases), Color(0.85, 0.75, 0.7))
	_day_row(right, "Оплачено счетов", _minus(s.get("bills_paid", 0.0)), Color(0.85, 0.75, 0.7))
	_day_row(right, "Зарплаты", _minus(s.get("wages", 0.0)), Color(0.85, 0.75, 0.7))
	var till: float = s.get("till_diff", 0.0)
	if absf(till) >= 1.0:
		_day_row(right, "Ошибки на кассе", Game.money_text(till), Game.COLOR_BAD if till < 0.0 else Game.COLOR_GOOD)
	if float(s.get("unpaid", 0.0)) > 0.0:
		_day_row(right, "Уехали не заплатив", _minus(s.unpaid), Game.COLOR_BAD)
	var sep := HSeparator.new()
	_day_box.add_child(sep)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 40)
	_day_box.add_child(foot)
	_label(foot, "Касса за день: %s" % Game.money_text(cash_change), 20, Game.COLOR_GOOD if cash_change >= 0.0 else Game.COLOR_BAD)
	_label(foot, "В кассе: %s" % Game.money_text(Game.money), 20)
	_label(foot, "Репутация: %d / 100" % int(Game.reputation), 20)
	_label(_day_box, "Пришли счета: аренда и электричество — %s. Всего к оплате: %s (планшет [%s] → «Финансы»)." % [
		Game.money_text(s.expenses), Game.money_text(Game.unpaid_total()), Settings.key_name("tablet")], 17, Game.COLOR_WARN)
	for id in Game.fuel_order:
		if Game.fuels[id].stock < 800.0 and Game.pending_litres(id) <= 0.0:
			_label(_day_box, "Мало %s в резервуаре — закажите бензовоз [%s]." % [Game.fuel_name(id), Settings.key_name("tablet")], 17, Game.COLOR_WARN)
	var hint := _label(_day_box, "[%s] — следующий день" % Settings.key_name("next_day"), 20, Color(0.4, 0.95, 1.0))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_day_panel.visible = true


func _minus(v: float) -> String:
	return ("−" if v > 0.0 else "") + Game.money_text(v)


func _day_column(parent: Node, title: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	parent.add_child(v)
	_label(v, title, 14, Color(0.6, 0.68, 0.78))
	return v


func _day_row(parent: Node, caption: String, value: String, color := Color.WHITE, size := 18) -> void:
	var h := HBoxContainer.new()
	parent.add_child(h)
	var l := _label(h, caption, size, Color(0.85, 0.88, 0.95) if size >= 18 else color)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var r := _label(h, value, size, color)
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT