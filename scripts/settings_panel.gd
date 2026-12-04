extends PanelContainer
## Окно настроек (общее для главного меню и паузы): графика, звук, управление.

const UI = preload("res://scripts/ui_theme.gd")

signal closed

var _wait_action := ""          # ждём нажатия клавиши для этого действия
var _bind_buttons := {}         # действие -> Button
var _quality_hint: Label


func _ready() -> void:
	custom_minimum_size = Vector2(860, 600)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var title := UI.label(top, "НАСТРОЙКИ", 28, UI.ACCENT_SOFT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.button(top, "  Назад  ", func() -> void: close())
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(tabs)
	_build_graphics(tabs)
	_build_sound(tabs)
	_build_controls(tabs)
	Settings.changed.connect(_refresh_bindings)


func close() -> void:
	_wait_action = ""
	Settings.save_settings()
	visible = false
	closed.emit()


# --- Вспомогательное ---

func _page(tabs: TabContainer, name_text: String) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.name = name_text
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	sc.add_child(v)
	return v


func _row(parent: Node, caption: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	parent.add_child(h)
	var l := UI.label(h, caption, 19)
	l.custom_minimum_size = Vector2(320, 0)
	return h


func _slider(parent: Node, caption: String, lo: float, hi: float, step: float, value: float, fmt: Callable, on_change: Callable) -> HSlider:
	var h := _row(parent, caption)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(300, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(s)
	var val := UI.label(h, fmt.call(value), 19, UI.TEXT_DIM)
	val.custom_minimum_size = Vector2(90, 0)
	s.value_changed.connect(func(x: float) -> void:
		val.text = fmt.call(x)
		on_change.call(x))
	return s


func _check(parent: Node, caption: String, value: bool, on_change: Callable) -> CheckButton:
	var h := _row(parent, caption)
	var c := CheckButton.new()
	c.button_pressed = value
	c.toggled.connect(func(on: bool) -> void:
		Sfx.play("click", -8.0)
		on_change.call(on))
	h.add_child(c)
	return c


func _options(parent: Node, caption: String, items: Array, selected: int, on_change: Callable) -> OptionButton:
	var h := _row(parent, caption)
	var o := OptionButton.new()
	for it in items:
		o.add_item(it)
	o.selected = selected
	o.custom_minimum_size = Vector2(300, 0)
	o.item_selected.connect(func(i: int) -> void:
		Sfx.play("click", -8.0)
		on_change.call(i))
	h.add_child(o)
	return o


static func _pct(x: float) -> String:
	return "%d%%" % int(round(x * 100.0))


# --- Графика ---

func _build_graphics(tabs: TabContainer) -> void:
	var v := _page(tabs, "Графика")
	_options(v, "Качество графики", ["Низкое", "Среднее", "Высокое"], Game.quality, func(i: int) -> void:
		Game.set_quality(i)
		_quality_hint.text = _quality_text())
	_quality_hint = UI.label(v, _quality_text(), 15, UI.TEXT_DIM)
	_quality_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_check(v, "Полный экран", Settings.fullscreen, func(on: bool) -> void:
		Settings.fullscreen = on
		Settings.apply_window())
	_check(v, "Вертикальная синхронизация", Settings.vsync, func(on: bool) -> void:
		Settings.vsync = on
		Settings.apply_window())
	var fps_values := [0, 30, 60, 120, 144]
	_options(v, "Ограничение кадров", ["Без ограничения", "30", "60", "120", "144"], maxi(0, fps_values.find(Settings.max_fps)), func(i: int) -> void:
		Settings.max_fps = fps_values[i]
		Settings.apply_window())
	_slider(v, "Разрешение 3D (масштаб)", 0.5, 1.0, 0.05, Settings.render_scale, _pct, func(x: float) -> void:
		Settings.render_scale = x
		Settings.apply_window())
	_slider(v, "Поле зрения (FOV)", 55.0, 100.0, 1.0, Settings.fov, func(x: float) -> String: return "%d°" % int(x), func(x: float) -> void:
		Settings.fov = x
		Settings.changed.emit())


func _quality_text() -> String:
	return ["Без SSAO, отражений и объёмного тумана, короткие тени — для слабых компьютеров.",
		"SSAO, отражения в лужах и окнах, тени на 110 м.",
		"Всё включено: глобальное освещение SDFGI, объёмный туман, тени на 160 м."][Game.quality]


# --- Звук ---

func _build_sound(tabs: TabContainer) -> void:
	var v := _page(tabs, "Звук")
	for pair in [["Master", "Общая громкость"], ["Effects", "Машины, колонки, инструменты"], ["Ambient", "Окружение (ветер, дождь, птицы)"], ["UI", "Интерфейс"]]:
		var bus: String = pair[0]
		_slider(v, pair[1], 0.0, 1.0, 0.05, Settings.volume[bus], _pct, func(x: float) -> void:
			Settings.volume[bus] = x
			Settings.apply_audio())
	var h := _row(v, "")
	UI.button(h, "  Проверить звук  ", func() -> void: Sfx.play("cash", -4.0))


# --- Управление ---

func _build_controls(tabs: TabContainer) -> void:
	var v := _page(tabs, "Управление")
	_slider(v, "Чувствительность мыши", 0.2, 3.0, 0.05, Settings.mouse_sens, func(x: float) -> String: return "%.2f" % x, func(x: float) -> void:
		Settings.mouse_sens = x)
	_check(v, "Инвертировать мышь по вертикали", Settings.invert_y, func(on: bool) -> void:
		Settings.invert_y = on)
	var hint := UI.label(v, "Нажмите на клавишу справа от действия, затем нужную клавишу или кнопку мыши. Esc — отмена.", 15, UI.TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	for a in Settings.ACTIONS:
		var act: String = a[0]
		var l := UI.label(grid, a[1], 18)
		l.custom_minimum_size = Vector2(320, 0)
		var b := Button.new()
		b.custom_minimum_size = Vector2(240, 0)
		b.pressed.connect(func() -> void:
			Sfx.play("click", -8.0)
			_wait_action = act
			_refresh_bindings())
		grid.add_child(b)
		_bind_buttons[act] = b
	var h := HBoxContainer.new()
	v.add_child(h)
	UI.button(h, "  Сбросить управление  ", func() -> void: Settings.reset_bindings())
	_refresh_bindings()


func _refresh_bindings() -> void:
	for act in _bind_buttons:
		var b: Button = _bind_buttons[act]
		b.text = "… нажмите клавишу …" if act == _wait_action else Settings.key_name(act)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _wait_action != "":
		var accept := false
		if event is InputEventKey and event.pressed and not event.echo:
			if (event as InputEventKey).keycode == KEY_ESCAPE:
				_wait_action = ""
				_refresh_bindings()
				get_viewport().set_input_as_handled()
				return
			accept = true
		elif event is InputEventMouseButton and event.pressed:
			accept = true
		if accept:
			Settings.rebind(_wait_action, event)
			_wait_action = ""
			_refresh_bindings()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()
