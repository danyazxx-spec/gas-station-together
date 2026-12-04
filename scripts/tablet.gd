extends CanvasLayer
## Планшет управляющего [Tab]: цены на топливо, заказ бензовоза, финансы дня.

const SIGN = preload("res://scripts/station_sign.gd")

var player: Node = null

var _root: Control
var _panel: PanelContainer
var _header: Label
var _tabs: TabContainer
var _price_rows := {}
var _order_rows := {}
var _service_rows := {}
var _washer_label: Label
var _washer_btn: Button
var _staff_box: VBoxContainer
var _staff_sig := ""
var _orders_list: Label
var _finance: Label
var _bills_box: VBoxContainer
var _bills_sig := ""
var _loan_new: VBoxContainer
var _loan_active: VBoxContainer
var _loan_offer: Label
var _loan_status: Label
var _loan_take: Button
var _loan_repay: Button
var _loan_amount := 20000.0
var _loan_days := 10
var _shop_rows := {}
var _expand_label: Label
var _expand_btn: Button
var _refresh_timer := 0.0


func _ready() -> void:
	layer = 20
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	var theme := Theme.new()
	theme.default_font = Game.ui_font
	theme.default_font_size = 18
	_root.theme = theme
	add_child(_root)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)

	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.1, 0.97)
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(24)
	sb.border_color = Color(0.0, 0.75, 0.8, 0.9)
	sb.set_border_width_all(3)
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.anchor_left = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -560
	_panel.offset_right = 560
	_panel.offset_top = -330
	_panel.offset_bottom = 330
	_root.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	_panel.add_child(v)

	var top := HBoxContainer.new()
	v.add_child(top)
	var title := _label(top, "ПЛАНШЕТ УПРАВЛЯЮЩЕГО", 22, Color(0.4, 0.95, 1.0))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header = _label(top, "", 20)
	var close := Button.new()
	close.text = "  Закрыть [%s]  " % Settings.key_name("tablet")
	close.pressed.connect(close_tablet)
	top.add_child(close)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_tabs)
	_build_prices_tab()
	_build_orders_tab()
	_build_services_tab()
	_build_staff_tab()
	_build_finance_tab()
	_build_sign_tab()
	_build_loan_tab()
	_build_shop_tab()

	_root.visible = false


func _label(parent: Node, text: String, size := 18, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _margin(tab_name: String) -> VBoxContainer:
	var m := MarginContainer.new()
	m.name = tab_name
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 16)
	_tabs.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	m.add_child(v)
	return v


# --- Вкладка «Цены» ---

func _build_prices_tab() -> void:
	var v := _margin("Цены")
	_label(v, "Цены на стеле и колонках меняются сразу. Чем дешевле конкурентов, тем больше клиентов заезжает; слишком дорого — проезжают мимо и ворчат.", 16, Color(0.75, 0.8, 0.9)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 14)
	v.add_child(grid)
	for h in ["Топливо", "Ваша цена", "Изменить", "У конкурентов", "Себестоимость", "Наценка с литра", "Спрос"]:
		_label(grid, h, 15, Color(0.5, 0.75, 0.85))
	for id in Game.fuel_order:
		_label(grid, Game.fuel_name(id), 20, Game.fuel_color(id).lightened(0.3))
		var price := _label(grid, "", 22)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 6)
		grid.add_child(hb)
		for step in [-2.0, -Game.PRICE_STEP, Game.PRICE_STEP, 2.0]:
			var b := Button.new()
			b.text = ("%+.1f" % step).replace(".", ",")
			b.custom_minimum_size = Vector2(58, 36)
			b.pressed.connect(_on_price_step.bind(id, step))
			hb.add_child(b)
		var market := _label(grid, "", 18)
		var cost := _label(grid, "", 18)
		var margin := _label(grid, "", 18)
		var demand := _label(grid, "", 18)
		_price_rows[id] = {"price": price, "market": market, "cost": cost, "margin": margin, "demand": demand}


func _on_price_step(fuel_id: String, step: float) -> void:
	Game.change_price(fuel_id, step)
	_refresh()


# --- Вкладка «Закупка топлива» ---

func _build_orders_tab() -> void:
	var v := _margin("Закупка топлива")
	_label(v, "Бензовоз приезжает примерно через %d ч после заказа. Доставка — %s за рейс, оплата сразу. Когда он приедет, подойдите к точке слива слева от навеса и нажмите E." % [int(Game.DELIVERY_MINUTES / 60.0 + 0.5), Game.money_text(Game.DELIVERY_FEE)], 16, Color(0.75, 0.8, 0.9)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var grid := GridContainer.new()
	grid.columns = 3 + Game.ORDER_SIZES.size()
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 12)
	v.add_child(grid)
	_label(grid, "Топливо", 15, Color(0.5, 0.75, 0.85))
	_label(grid, "Резервуар", 15, Color(0.5, 0.75, 0.85))
	_label(grid, "Опт сегодня", 15, Color(0.5, 0.75, 0.85))
	for litres in Game.ORDER_SIZES:
		_label(grid, "Заказать %d л" % int(litres), 15, Color(0.5, 0.75, 0.85))
	for id in Game.fuel_order:
		_label(grid, Game.fuel_name(id), 20, Game.fuel_color(id).lightened(0.3))
		var stock := _label(grid, "", 17)
		var cost := _label(grid, "", 17)
		var buttons: Array[Button] = []
		for litres in Game.ORDER_SIZES:
			var b := Button.new()
			b.custom_minimum_size = Vector2(140, 40)
			b.pressed.connect(_on_order.bind(id, litres))
			grid.add_child(b)
			buttons.append(b)
		_order_rows[id] = {"stock": stock, "cost": cost, "buttons": buttons}
	_label(v, "Заказы", 18, Color(0.4, 0.95, 1.0))
	_orders_list = _label(v, "", 17)


func _on_order(fuel_id: String, litres: float) -> void:
	Game.place_order(fuel_id, litres)
	_refresh()


# --- Вкладка «Услуги» ---

func _build_services_tab() -> void:
	var v := _margin("Услуги")
	_label(v, "Клиенты иногда сами просят услугу (видно над машиной), а остальным можно предложить её клавишей [F]. Чаще соглашаются, если это действительно нужно: грязные фары, приспущенное колесо. Возьмите инструмент со стойки «Сервис» у колонки и держите ЛКМ, наведясь на нужное место машины.", 16, Color(0.75, 0.8, 0.9)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 14)
	v.add_child(grid)
	for h in ["Услуга", "Цена", "Изменить", "Обычная цена", "Готовность клиентов"]:
		_label(grid, h, 15, Color(0.5, 0.75, 0.85))
	for sid in Game.service_order:
		_label(grid, Game.service_name(sid), 19)
		var price := _label(grid, "", 21)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 6)
		grid.add_child(hb)
		for step in [-50.0, -10.0, 10.0, 50.0]:
			var b := Button.new()
			b.text = "%+d" % int(step)
			b.custom_minimum_size = Vector2(58, 36)
			b.pressed.connect(_on_service_step.bind(sid, step))
			hb.add_child(b)
		var fair := _label(grid, Game.money_text(Game.services[sid].fair), 18)
		fair.add_theme_color_override("font_color", Color(0.7, 0.75, 0.8))
		var appeal := _label(grid, "", 18)
		_service_rows[sid] = {"price": price, "appeal": appeal}
	_label(v, "Расходники", 18, Color(0.4, 0.95, 1.0))
	var hb2 := HBoxContainer.new()
	hb2.add_theme_constant_override("separation", 20)
	v.add_child(hb2)
	_washer_label = _label(hb2, "", 18)
	_washer_btn = Button.new()
	_washer_btn.custom_minimum_size = Vector2(0, 40)
	_washer_btn.pressed.connect(func() -> void:
		Game.buy_washer_pack()
		_refresh())
	hb2.add_child(_washer_btn)


func _on_service_step(sid: String, step: float) -> void:
	Game.change_service_price(sid, step)
	_refresh()


# --- Вкладка «Персонал» ---

func _build_staff_tab() -> void:
	var v := _margin("Персонал")
	_label(v, "Заправщики сами обслуживают клиентов: заправляют, делают и предлагают услуги. Кассир встаёт за свободную открытую кассу — медленнее вас и иногда ошибается со сдачей. Управляющий (дорогой!) ведёт хозяйство: встречает бензовоз, держит цены актуальными, заказывает топливо и товар по порогам ниже, оплачивает счета. Раскладывать товар и жарить хот-доги — по-прежнему ваше дело. Зарплата списывается в конце дня.", 15, Color(0.75, 0.8, 0.9)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_build_manager_cfg(v)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_staff_box = VBoxContainer.new()
	_staff_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_staff_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_staff_box)


## Настройки управляющего: что он делает сам и пороги закупок.
func _build_manager_cfg(v: VBoxContainer) -> void:
	var cfg: Dictionary = Game.manager_cfg
	var box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.04)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(10)
	box.add_theme_stylebox_override("panel", sb)
	v.add_child(box)
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 18)
	g.add_theme_constant_override("v_separation", 6)
	box.add_child(g)
	var check := func(key: String, text: String) -> CheckBox:
		var c := CheckBox.new()
		c.text = text
		c.button_pressed = bool(cfg[key])
		c.toggled.connect(func(on: bool) -> void: cfg[key] = on)
		g.add_child(c)
		return c
	var spin := func(key: String, lo: float, hi: float, step: float, suffix: String) -> SpinBox:
		var s := SpinBox.new()
		s.min_value = lo
		s.max_value = hi
		s.step = step
		s.value = float(cfg[key])
		s.suffix = suffix
		s.custom_minimum_size = Vector2(130, 0)
		s.value_changed.connect(func(x: float) -> void: cfg[key] = x)
		g.add_child(s)
		return s
	_label(g, "УПРАВЛЯЮЩИЙ:", 15, Color(1.0, 0.8, 0.4))
	check.call("prices", "Держать цены под рынок")
	check.call("bills", "Оплачивать счета")
	_label(g, "", 14)
	check.call("fuel", "Заказывать топливо, если меньше")
	spin.call("fuel_below", 500.0, 5500.0, 250.0, " л")
	_label(g, "заказ по", 15, Color(0.75, 0.8, 0.9)).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	spin.call("fuel_order", 500.0, 4000.0, 500.0, " л")
	check.call("goods", "Закупать товар, если на складе меньше")
	spin.call("goods_below", 0.0, 60.0, 2.0, " шт.")
	_label(g, "оставлять в кассе", 15, Color(0.75, 0.8, 0.9)).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	spin.call("reserve", 0.0, 100000.0, 1000.0, " ₽")


func _rebuild_staff() -> void:
	var sig := str(Game.staff.map(func(s: Dictionary) -> int: return int(s.id))) + "|" + str(Game.candidates.map(func(s: Dictionary) -> int: return int(s.id))) + "|" + str(int(Game.money / 1000.0)) + "|" + str(Game.staff.map(func(s: Dictionary) -> int: return int(s.get("sick_until", 0))))
	if sig == _staff_sig:
		return
	_staff_sig = sig
	for ch in _staff_box.get_children():
		ch.queue_free()
	_label(_staff_box, "В штате (%d), зарплаты %s в день" % [Game.staff.size(), Game.money_text(Game.total_wages())], 18, Color(0.4, 0.95, 1.0))
	if Game.staff.is_empty():
		_label(_staff_box, "Пока никого — всё делаете сами.", 16, Color(0.7, 0.75, 0.8))
	for s in Game.staff:
		_staff_row(s, true)
	_label(_staff_box, "Кандидаты на сегодня", 18, Color(0.4, 0.95, 1.0))
	if Game.candidates.is_empty():
		_label(_staff_box, "Новые кандидаты появятся завтра.", 16, Color(0.7, 0.75, 0.8))
	for s in Game.candidates:
		_staff_row(s, false)


func _staff_row(s: Dictionary, hired: bool) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	_staff_box.add_child(row)
	var n := _label(row, s.name, 19)
	n.custom_minimum_size = Vector2(150, 0)
	if hired and not Game.staff_available(s):
		n.text += "  (больничный до дня %d)" % int(s.sick_until)
		n.add_theme_color_override("font_color", Game.COLOR_BAD)
	var r := _label(row, Game.role_name(s.role), 17, Color(1.0, 0.8, 0.4) if s.role == "manager" else Color(0.5, 0.95, 0.9))
	r.custom_minimum_size = Vector2(130, 0)
	var skills := _label(row, "скорость %s   точность %s   продажи %s" % [Game.skill_text(s.speed), Game.skill_text(s.accuracy), Game.skill_text(s.sales)], 17)
	skills.custom_minimum_size = Vector2(420, 0)
	var w := _label(row, Game.money_text(s.wage) + " / день", 17)
	w.custom_minimum_size = Vector2(150, 0)
	var b := Button.new()
	b.custom_minimum_size = Vector2(120, 36)
	if hired:
		b.text = "Уволить"
		b.pressed.connect(func() -> void:
			Game.fire(s)
			_refresh())
	else:
		var why := Game.can_hire(s)
		b.text = "Нанять"
		b.disabled = why != ""
		b.tooltip_text = why
		b.pressed.connect(func() -> void:
			Game.hire(s)
			_refresh())
	row.add_child(b)


# --- Вкладка «Вывеска» ---

func _build_sign_tab() -> void:
	var v := _margin("Вывеска")
	_label(v, "Название заправки на навесе, стеле и колонках. Шрифт, размер, положение и цвет — для надписи на навесе (видно сразу, закройте планшет и посмотрите).", 16, Color(0.75, 0.8, 0.9)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Предпросмотр: белая полоса как облицовка навеса.
	var strip := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.96, 0.96, 0.97)
	sb.border_color = Color(0.0, 0.8, 0.85)
	sb.border_width_top = 4
	sb.border_width_bottom = 4
	sb.set_content_margin_all(6)
	strip.add_theme_stylebox_override("panel", sb)
	strip.custom_minimum_size = Vector2(0, 74)
	v.add_child(strip)
	var preview := Label.new()
	preview.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	strip.add_child(preview)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	var s: Dictionary = Game.sign
	var changed := func() -> void:
		Game.sign_changed.emit()
		preview.text = String(s.name)
		preview.add_theme_font_override("font", SIGN.font(int(s.font)))
		preview.add_theme_font_size_override("font_size", int(46 * float(s.size)))
		preview.add_theme_color_override("font_color", SIGN.COLORS[int(s.color)][1])
		preview.horizontal_alignment = [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER, HORIZONTAL_ALIGNMENT_RIGHT][int(s.align)]
	_label(grid, "Название", 17, Color(0.5, 0.75, 0.85))
	var name_edit := LineEdit.new()
	name_edit.text = String(s.name)
	name_edit.max_length = SIGN.MAX_NAME
	name_edit.custom_minimum_size = Vector2(300, 0)
	name_edit.text_changed.connect(func(t: String) -> void:
		if t.strip_edges() != "":
			s.name = t.strip_edges()
			changed.call())
	grid.add_child(name_edit)
	_label(grid, "Шрифт", 17, Color(0.5, 0.75, 0.85))
	var fonts := OptionButton.new()
	for f in SIGN.FONTS:
		fonts.add_item(f[0])
	fonts.selected = int(s.font)
	fonts.item_selected.connect(func(i: int) -> void:
		s.font = i
		changed.call())
	grid.add_child(fonts)
	_label(grid, "Цвет", 17, Color(0.5, 0.75, 0.85))
	var colors := OptionButton.new()
	for col in SIGN.COLORS:
		colors.add_item(col[0])
	colors.selected = int(s.color)
	colors.item_selected.connect(func(i: int) -> void:
		s.color = i
		changed.call())
	grid.add_child(colors)
	_label(grid, "Выравнивание", 17, Color(0.5, 0.75, 0.85))
	var align := OptionButton.new()
	for a in SIGN.ALIGN:
		align.add_item(a)
	align.selected = int(s.align)
	grid.add_child(align)
	var sliders := GridContainer.new()
	sliders.columns = 3
	sliders.add_theme_constant_override("h_separation", 18)
	v.add_child(sliders)
	var size_s := _sign_slider(sliders, "Размер", 0.4, 1.15, 0.05, float(s.size), func(x: float) -> String: return "%d%%" % int(round(x * 100.0)), func(x: float) -> void:
		s.size = x
		changed.call())
	var off_s := _sign_slider(sliders, "Сдвиг по горизонтали", -14.0, 14.0, 0.25, float(s.offset), func(x: float) -> String: return ("%+.2f м" % x).replace(".", ","), func(x: float) -> void:
		s.offset = x
		changed.call())
	var h_s := _sign_slider(sliders, "Сдвиг по вертикали", -0.3, 0.3, 0.01, float(s.height), func(x: float) -> String: return ("%+.2f м" % x).replace(".", ","), func(x: float) -> void:
		s.height = x
		changed.call())
	align.item_selected.connect(func(i: int) -> void:
		s.align = i
		s.offset = 0.0
		off_s.value = 0.0
		changed.call())
	var reset := Button.new()
	reset.text = "  Вернуть как было  "
	reset.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	reset.pressed.connect(func() -> void:
		var d: Dictionary = SIGN.default_sign()
		for k in d:
			s[k] = d[k]
		name_edit.text = String(s.name)
		fonts.selected = int(s.font)
		colors.selected = int(s.color)
		align.selected = int(s.align)
		size_s.value = float(s.size)
		off_s.value = float(s.offset)
		h_s.value = float(s.height)
		changed.call())
	v.add_child(reset)
	changed.call()


# --- Вкладка «Магазин» ---

func _build_shop_tab() -> void:
	var v := _margin("Магазин")
	_label(v, "Покупатели по пути к кассе берут напитки из холодильников, снеки со стеллажей и хот-доги из мармита. Товар закупается на склад, а раскладываете его вы: подойдите к стеллажу или холодильнику и нажмите E. Хот-доги жарятся на гриле стенда (ЛКМ по грилю), снимите вовремя — иначе сгорят. Новые стеллажи, холодильники и стенды — в режиме строительства [B].", 16, Color(0.75, 0.8, 0.9)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 22)
	grid.add_theme_constant_override("v_separation", 12)
	v.add_child(grid)
	for h in ["Товар", "Цена", "Изменить", "Закупка", "Спрос", "В зале / склад", "Закупить партию"]:
		_label(grid, h, 15, Color(0.5, 0.75, 0.85))
	for gid in Game.goods_order:
		var g: Dictionary = Game.goods[gid]
		_label(grid, String(g.name), 19)
		var price := _label(grid, "", 19)
		var hb := HBoxContainer.new()
		grid.add_child(hb)
		for step in [-10.0, 10.0]:
			var b := Button.new()
			b.text = "%+d" % int(step)
			b.custom_minimum_size = Vector2(54, 34)
			b.pressed.connect(func() -> void:
				Game.change_goods_price(gid, step)
				_refresh())
			hb.add_child(b)
		_label(grid, "%s / %s" % [Game.money_text(g.cost), g.unit], 17)
		var appeal := _label(grid, "", 17)
		var amount := _label(grid, "", 17)
		var buy := Button.new()
		buy.pressed.connect(func() -> void:
			Game.buy_goods(gid)
			_refresh())
		grid.add_child(buy)
		_shop_rows[gid] = {"price": price, "appeal": appeal, "amount": amount, "buy": buy}
	var sep := HSeparator.new()
	v.add_child(sep)
	_label(v, "РАСШИРЕНИЕ МАГАЗИНА", 18, Color(0.4, 0.95, 1.0))
	_expand_label = _label(v, "", 16)
	_expand_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_expand_btn = Button.new()
	_expand_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_expand_btn.pressed.connect(func() -> void:
		var scene := get_tree().current_scene
		if scene != null and scene.has_method("expand_store"):
			var why: String = scene.expand_store()
			if why != "":
				Game.say("Расширить нельзя: " + why, Game.COLOR_WARN)
		_refresh())
	v.add_child(_expand_btn)


func _refresh_shop() -> void:
	var units: Array = []
	var scene := get_tree().current_scene
	if scene != null and "shop_units" in scene:
		units = scene.shop_units
	for gid in Game.goods_order:
		var g: Dictionary = Game.goods[gid]
		var r: Dictionary = _shop_rows[gid]
		r.price.text = Game.money_text(g.price)
		var ap := Game.goods_appeal(gid)
		r.appeal.text = "высокий" if ap >= 1.1 else ("обычный" if ap >= 0.85 else ("низкий" if ap >= 0.45 else "почти нет"))
		var in_hall := 0
		for u in units:
			if is_instance_valid(u) and u.gid == gid:
				in_hall += int(u.stock)
		r.amount.text = "%d / %d" % [in_hall, int(g.storage)]
		r.amount.add_theme_color_override("font_color", Game.COLOR_BAD if int(g.storage) == 0 else Color.WHITE)
		r.buy.text = "  %d %s — %s  " % [int(g.pack), g.unit, Game.money_text(Game.goods_pack_price(gid))]
		r.buy.disabled = Game.money < Game.goods_pack_price(gid)
	var ext := Game.store_ext
	if ext >= Game.STORE_EXT_MAX:
		_expand_label.text = "Магазин максимального размера: %d м." % int(22 + 4 * ext)
		_expand_btn.visible = false
	else:
		var price: float = Game.STORE_EXT_PRICE[ext]
		_expand_label.text = "Сейчас %d м в ширину. Расширение добавляет 4 м (по 2 м с каждой стороны) — место для новых касс, стеллажей и холодильников. По бокам магазина должно быть свободно. Расширений: %d из %d." % [int(22 + 4 * ext), ext, Game.STORE_EXT_MAX]
		_expand_btn.visible = true
		_expand_btn.text = "  Расширить до %d м — %s  " % [int(26 + 4 * ext), Game.money_text(price)]
		_expand_btn.disabled = Game.money < price


# --- Вкладка «Кредит» ---

func _build_loan_tab() -> void:
	var v := _margin("Кредит")
	_label(v, "Банк «Трасса-Кредит» даёт деньги на развитие. Чем дольше срок, тем больше переплата. Платёж приходит счётом каждое утро и должен быть оплачен до конца дня (вкладка «Финансы»). Просрочка — пеня 10%% в день, а после %d просроченных платежей приезжают коллекторы." % Game.COLLECTORS_AFTER, 16, Color(0.75, 0.8, 0.9)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_loan_new = VBoxContainer.new()
	_loan_new.add_theme_constant_override("separation", 14)
	v.add_child(_loan_new)
	var amounts := HBoxContainer.new()
	amounts.add_theme_constant_override("separation", 10)
	_loan_new.add_child(amounts)
	_label(amounts, "Сумма:", 18, Color(0.5, 0.75, 0.85)).custom_minimum_size = Vector2(110, 0)
	var group := ButtonGroup.new()
	for a in Game.LOAN_AMOUNTS:
		var b := Button.new()
		b.text = "  %s  " % Game.money_text(a)
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = is_equal_approx(a, _loan_amount)
		b.pressed.connect(func() -> void:
			_loan_amount = a
			_refresh())
		amounts.add_child(b)
	var days := HBoxContainer.new()
	days.add_theme_constant_override("separation", 10)
	_loan_new.add_child(days)
	_label(days, "Срок:", 18, Color(0.5, 0.75, 0.85)).custom_minimum_size = Vector2(110, 0)
	var sl := HSlider.new()
	sl.min_value = Game.LOAN_MIN_DAYS
	sl.max_value = Game.LOAN_MAX_DAYS
	sl.step = 1
	sl.value = _loan_days
	sl.custom_minimum_size = Vector2(520, 28)
	days.add_child(sl)
	var days_l := _label(days, "%d дн." % _loan_days, 18)
	sl.value_changed.connect(func(x: float) -> void:
		_loan_days = int(x)
		days_l.text = "%d дн." % _loan_days
		_refresh())
	_loan_offer = _label(_loan_new, "", 18)
	_loan_take = Button.new()
	_loan_take.text = "  Взять кредит  "
	_loan_take.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_loan_take.pressed.connect(func() -> void:
		Game.take_loan(_loan_amount, _loan_days)
		_refresh())
	_loan_new.add_child(_loan_take)
	_loan_active = VBoxContainer.new()
	_loan_active.add_theme_constant_override("separation", 14)
	v.add_child(_loan_active)
	_loan_status = _label(_loan_active, "", 18)
	_loan_repay = Button.new()
	_loan_repay.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_loan_repay.pressed.connect(func() -> void:
		Game.repay_loan()
		_refresh())
	_loan_active.add_child(_loan_repay)


func _refresh_loan() -> void:
	var has := not Game.loan.is_empty()
	_loan_new.visible = not has
	_loan_active.visible = has
	if not has:
		var o := Game.loan_offer(_loan_amount, _loan_days)
		_loan_offer.text = "Получите %s сейчас.\nВернуть %s за %d дн.: переплата %s (%d%%).\nПлатёж — %s каждый день, начиная с завтрашнего." % [
			Game.money_text(o.amount), Game.money_text(o.total), int(o.days), Game.money_text(o.total - o.amount), int(round(o.rate * 100.0)), Game.money_text(o.payment)]
		return
	var l := Game.loan
	var late := Game.overdue_loan_payments()
	_loan_status.text = "Кредит %s, взят в день %d на %d дн.\nВернуть всего %s, по %s в день.\nОплачено платежей: %d из %d. Осталось отдать: %s.\n%s" % [
		Game.money_text(l.amount), int(l.taken_day), int(l.days), Game.money_text(l.total), Game.money_text(l.payment),
		int(l.paid), int(l.days), Game.money_text(Game.loan_left()),
		("ПРОСРОЧЕНО ПЛАТЕЖЕЙ: %d — %s" % [late, "коллекторы уже едут!" if late >= Game.COLLECTORS_AFTER else "оплатите, иначе приедут коллекторы"]) if late > 0 else "Просрочек нет."]
	_loan_status.add_theme_color_override("font_color", Game.COLOR_BAD if late > 0 else Color.WHITE)
	_loan_repay.text = "  Погасить досрочно — %s  " % Game.money_text(Game.loan_left())
	_loan_repay.disabled = Game.money < Game.loan_left()


func _sign_slider(grid: GridContainer, caption: String, lo: float, hi: float, step: float, value: float, fmt: Callable, on_change: Callable) -> HSlider:
	_label(grid, caption, 17, Color(0.5, 0.75, 0.85))
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = step
	sl.value = value
	sl.custom_minimum_size = Vector2(420, 28)
	grid.add_child(sl)
	var val := _label(grid, fmt.call(value), 17)
	val.custom_minimum_size = Vector2(100, 0)
	sl.value_changed.connect(func(x: float) -> void:
		val.text = fmt.call(x)
		on_change.call(x))
	return sl


# --- Вкладка «Финансы» ---

func _build_finance_tab() -> void:
	var v := _margin("Финансы")
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 40)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(cols)
	_finance = _label(cols, "", 15)
	_finance.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	cols.add_child(right)
	_label(right, "СЧЕТА К ОПЛАТЕ", 18, Color(0.4, 0.95, 1.0))
	_label(right, "Аренда и электричество приходят в конце дня. На оплату %d дня, потом каждый день +%d%% пени." % [Game.BILL_DAYS, int(Game.BILL_PENALTY * 100.0)], 14, Color(0.7, 0.75, 0.82)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	_bills_box = VBoxContainer.new()
	_bills_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bills_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_bills_box)
	var credits := _label(v, "Авторы ресурсов: модели машин — «Generic passenger car pack», Comrade1280 (sketchfab.com), CC-BY 4.0; колонка — по модели «PEMEX Gas Station», Paul (sketchfab.com), CC-BY 4.0, изменена; аппарат подкачки — «Gas Station», 26d63, CC-BY 4.0; резервуар — «Gas Tank», Herr Wolf, CC-BY 4.0; бензовоз — «Fuel Truck», simonthedigger, CC-BY 4.0, перекрашен; персонал — «.Fuse Woman 1», Leonardo Carvalho, CC-BY 4.0, и «Indian Man In Kurta», Pixel_Monster, Sketchfab Standard (sketchfab.com). Модели и текстуры окружения — Poly Haven (polyhaven.com), CC0.", 13, Color(0.55, 0.6, 0.68))
	credits.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var hb := HBoxContainer.new()
	v.add_child(hb)
	_label(hb, "Игра сохраняется автоматически каждые 2 минуты, в начале дня и при выходе. Esc — меню (сохранение, настройки, выход).", 15, Color(0.6, 0.65, 0.75))


# --- Открытие и обновление ---

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("tablet"):
		if _root.visible:
			close_tablet()
		else:
			open_tablet()
		get_viewport().set_input_as_handled()
	elif _root.visible and event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		close_tablet()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	# Tab внутри интерфейса переключает фокус, поэтому перехватываем его раньше.
	if _root.visible and event.is_action_pressed("tablet"):
		close_tablet()
		get_viewport().set_input_as_handled()


func open_tablet() -> void:
	_root.visible = true
	Game.ui_open = true
	if player != null:
		player.controls_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh()


func close_tablet() -> void:
	_root.visible = false
	Game.ui_open = false
	if player != null:
		player.controls_enabled = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if not _root.visible:
		return
	_refresh_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = 0.25
		_refresh()


func _rub(v: float) -> String:
	return ("%.2f ₽" % v).replace(".", ",")


func _refresh() -> void:
	_header.text = "День %d · %s · %s   " % [Game.day, Game.clock_text(), Game.money_text(Game.money)]
	for id in Game.fuel_order:
		var f: Dictionary = Game.fuels[id]
		var r: Dictionary = _price_rows[id]
		r.price.text = _rub(f.price)
		var diff: float = f.price - f.market
		r.market.text = _rub(f.market)
		r.price.add_theme_color_override("font_color", Game.COLOR_BAD if diff > f.market * 0.05 else (Game.COLOR_GOOD if diff < 0.0 else Color.WHITE))
		r.cost.text = _rub(f.avg_cost)
		var margin: float = f.price - f.avg_cost
		r.margin.text = "%s (%d%%)" % [_rub(margin), int(round(100.0 * margin / f.price))]
		r.margin.add_theme_color_override("font_color", Game.COLOR_BAD if margin <= 0.0 else Color.WHITE)
		r.demand.text = Game.demand_text(id)

		var o: Dictionary = _order_rows[id]
		var pending := Game.pending_litres(id)
		o.stock.text = "%d / %d л%s" % [int(f.stock), int(f.capacity), ("  (+%d в пути)" % int(pending)) if pending > 0.0 else ""]
		o.stock.add_theme_color_override("font_color", Game.COLOR_BAD if f.stock < 500.0 else Color.WHITE)
		o.cost.text = _rub(f.cost) + " / л"
		var buttons: Array = o.buttons
		for i in range(buttons.size()):
			var litres: float = Game.ORDER_SIZES[i]
			var b: Button = buttons[i]
			var why := Game.can_order(id, litres)
			b.text = Game.money_text(Game.order_price(id, litres))
			b.disabled = why != ""
			b.tooltip_text = why if why != "" else "Включая доставку"

	if Game.orders.is_empty():
		_orders_list.text = "Заказов нет."
	else:
		var lines := PackedStringArray()
		for ord in Game.orders:
			var status := ""
			match ord.status:
				"transit":
					status = "в пути, прибудет около %s" % Game.clock_text(fmod(ord.arrive_abs, 1440.0))
				"arrived", "delivering":
					status = "бензовоз едет к точке слива"
				"unloading":
					status = "идёт слив, осталось %d л" % int(ord.litres_left)
			lines.append("•  %s, %d л — %s" % [Game.fuel_name(ord.fuel), int(ord.litres), status])
		_orders_list.text = "\n".join(lines)

	for sid in Game.service_order:
		var sr: Dictionary = _service_rows[sid]
		sr.price.text = Game.money_text(Game.service_price(sid))
		var ap := Game.service_appeal(sid)
		sr.appeal.text = "высокая" if ap >= 1.1 else ("обычная" if ap >= 0.85 else ("низкая" if ap >= 0.45 else "почти никто"))
	_washer_label.text = "Омывайка: %d канистр (1 канистра на услугу)" % Game.washer_stock
	_washer_label.add_theme_color_override("font_color", Game.COLOR_BAD if Game.washer_stock <= 2 else Color.WHITE)
	_washer_btn.text = "  Купить %d канистр — %s  " % [Game.WASHER_PACK, Game.money_text(Game.WASHER_PACK_PRICE)]
	_washer_btn.disabled = Game.money < Game.WASHER_PACK_PRICE

	_rebuild_staff()
	_rebuild_bills()
	_refresh_loan()
	_refresh_shop()

	var s := Game.stats
	var gross: float = s.revenue + s.services_revenue + s.tips - s.fuel_cost + float(s.get("goods_revenue", 0.0)) - float(s.get("goods_cost", 0.0))
	var power := Game.UTILITIES_PER_DAY + Game.POWER_PER_UNIT * Game.power_units
	_finance.text = "СЕГОДНЯ (день %d)\n\nОбслужено клиентов: %d\nУехали не заплатив / недовольными: %d\nПроехали мимо: %d\n\nВыручка за топливо: %s\nДоп. услуги (%d шт.): %s\nМагазин (%d шт.): %s, себестоимость %s\nЧаевые: %s\nСебестоимость проданного топлива: %s\nВаловая прибыль: %s\nОшибки на кассе: %s\nНе заплатили: %s\n\nЗакупки сегодня (топливо, товар): %s\nСчета в конце дня: аренда %s, электричество %s\nЗарплаты персоналу (в конце дня): %s\nКлиентов обслужил персонал: %d\n\nКофейный автомат: %d чашек, %s\nУют: %.1f (+%.1f репутации в конце дня)\nРепутация: %d / 100" % [
		Game.day, s.customers_served, s.customers_lost, s.passed_by,
		Game.money_text(s.revenue), int(s.services_done), Game.money_text(s.services_revenue),
		int(s.get("goods_sold", 0)), Game.money_text(s.get("goods_revenue", 0.0)), Game.money_text(s.get("goods_cost", 0.0)),
		Game.money_text(s.tips), Game.money_text(s.fuel_cost), Game.money_text(gross),
		Game.money_text(s.get("till_diff", 0.0)), Game.money_text(s.get("unpaid", 0.0)),
		Game.money_text(s.purchases), Game.money_text(Game.RENT_PER_DAY), Game.money_text(power), Game.money_text(Game.total_wages()), int(s.staff_served), int(s.coffee_sold), Game.money_text(s.coffee_revenue), Game.comfort, minf(3.0, Game.comfort * 0.12), int(Game.reputation)]


func _rebuild_bills() -> void:
	var sig := str(Game.bills.map(func(b: Dictionary) -> String: return "%d:%d" % [int(b.id), int(b.amount)])) + "|%d|%d" % [int(Game.money), Game.day]
	if sig == _bills_sig:
		return
	_bills_sig = sig
	for ch in _bills_box.get_children():
		ch.queue_free()
	if Game.bills.is_empty():
		_label(_bills_box, "Неоплаченных счетов нет.", 16, Color(0.7, 0.75, 0.8))
		return
	for b in Game.bills:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		_bills_box.add_child(row)
		var late := int(b.due_day) < Game.day
		var t := _label(row, String(b.title), 16, Game.COLOR_BAD if late else Color.WHITE)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var due := "до конца дня" if int(b.due_day) == Game.day else "до дня %d" % int(b.due_day)
		_label(row, ("просрочен" if late else due), 14, Game.COLOR_BAD if late else Color(0.7, 0.75, 0.82))
		var a := _label(row, Game.money_text(b.amount), 17)
		a.custom_minimum_size = Vector2(100, 0)
		a.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var pay := Button.new()
		pay.text = "Оплатить"
		pay.disabled = Game.money < float(b.amount)
		pay.tooltip_text = "не хватает денег" if pay.disabled else ""
		pay.pressed.connect(func() -> void:
			Game.pay_bill(b)
			_refresh())
		row.add_child(pay)
	var all := Button.new()
	all.text = "  Оплатить все — %s  " % Game.money_text(Game.unpaid_total())
	all.disabled = Game.money < Game.unpaid_total()
	all.size_flags_horizontal = Control.SIZE_SHRINK_END
	all.pressed.connect(func() -> void:
		for b in Game.bills.duplicate():
			Game.pay_bill(b)
		_refresh())
	_bills_box.add_child(all)
