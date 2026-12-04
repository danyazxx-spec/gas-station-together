extends Control
## Главное меню: продолжить, новая игра (выбор слота), загрузка, настройки, авторы, выход.

const UI = preload("res://scripts/ui_theme.gd")
const SETTINGS_PANEL = preload("res://scripts/settings_panel.gd")
const VERSION := "версия 0.7"

static var _splash_done := false

var _continue_btn: Button
var _load_btn: Button
var _slots_panel: PanelContainer
var _slots_title: Label
var _slots_box: VBoxContainer
var _settings: PanelContainer
var _credits: PanelContainer
var _mode := "load"
var _armed := ""                # кнопка, ждущая подтверждения: "new3", "del2"…


func _ready() -> void:
	# Запуск с отладочными параметрами (тесты, скриншоты) — сразу в игру.
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and not args.has("--menu"):
		get_tree().change_scene_to_file.call_deferred(Loading.MAIN_SCENE)
		return
	Game.in_game = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UI.make()
	UI.background(self)
	_build_main_column()
	_build_side_panels()
	_refresh()
	if not _splash_done:
		_splash_done = true
		Loading.splash()
	if args.has("--menu"):
		_debug_shot(args)


## Отладка: --menu [--panel=new|load|settings|credits] [--splashshot] --shot=путь
func _debug_shot(args: PackedStringArray) -> void:
	var opts := {}
	for a in args:
		var p := a.trim_prefix("--").split("=", true, 1)
		opts[p[0]] = p[1] if p.size() > 1 else "1"
	if opts.has("autonew") or opts.has("autoload"):
		# Проверка полного пути: меню -> загрузочный экран -> игра (снимок и выход делает main.gd по --shot).
		await get_tree().create_timer(2.5).timeout
		if opts.has("autonew"):
			Game.start_new_game(int(opts.autonew))
		else:
			Game.load_slot(int(opts.autoload))
		Loading.start_game()
		return
	var delay := 0.8 if opts.has("splashshot") else 3.5
	await get_tree().create_timer(delay).timeout
	match opts.get("panel", ""):
		"new": _open_slots("new")
		"load": _open_slots("load")
		"settings": _open_settings()
		"credits": _open_credits()
	if opts.has("tab"):
		var tc: TabContainer = _settings.find_children("*", "TabContainer", true, false)[0]
		tc.current_tab = int(opts.tab)
	await get_tree().create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	if opts.has("shot"):
		get_viewport().get_texture().get_image().save_png(opts.shot)
	get_tree().quit()


func _build_main_column() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	margin.offset_right = 620
	margin.add_theme_constant_override("margin_left", 90)
	margin.add_theme_constant_override("margin_top", 90)
	margin.add_theme_constant_override("margin_bottom", 60)
	add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	margin.add_child(v)
	UI.title_block(v, 78)
	UI.label(v, "симулятор автозаправки «Магистраль»", 22, UI.TEXT_DIM)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 50)
	v.add_child(gap)
	var bw := 380.0
	_continue_btn = _menu_button(v, "Продолжить", _on_continue, bw)
	_menu_button(v, "Новая игра", func() -> void: _open_slots("new"), bw)
	_load_btn = _menu_button(v, "Загрузить игру", func() -> void: _open_slots("load"), bw)
	_menu_button(v, "Настройки", _open_settings, bw)
	_menu_button(v, "Авторы", _open_credits, bw)
	_menu_button(v, "Выход", func() -> void: get_tree().quit(), bw)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(fill)
	UI.label(v, VERSION, 14, Color(1, 1, 1, 0.35))


func _menu_button(parent: Node, text: String, cb: Callable, w: float) -> Button:
	var b := UI.button(parent, text, cb, w)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 24)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return b


func _side_panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.anchor_top = 0.5
	p.anchor_bottom = 0.5
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.offset_right = -70
	p.visible = false
	add_child(p)
	return p


func _build_side_panels() -> void:
	_slots_panel = _side_panel()
	_slots_panel.custom_minimum_size = Vector2(860, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	_slots_panel.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	_slots_title = UI.label(top, "", 28, UI.ACCENT_SOFT)
	_slots_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.button(top, "  Назад  ", _close_panels)
	_slots_box = VBoxContainer.new()
	_slots_box.add_theme_constant_override("separation", 10)
	v.add_child(_slots_box)

	_settings = SETTINGS_PANEL.new()
	_settings.anchor_left = 1.0
	_settings.anchor_right = 1.0
	_settings.anchor_top = 0.5
	_settings.anchor_bottom = 0.5
	_settings.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_settings.grow_vertical = Control.GROW_DIRECTION_BOTH
	_settings.offset_right = -70
	_settings.visible = false
	add_child(_settings)

	_credits = _side_panel()
	_credits.custom_minimum_size = Vector2(760, 0)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 12)
	_credits.add_child(cv)
	var ct := HBoxContainer.new()
	cv.add_child(ct)
	var cl := UI.label(ct, "АВТОРЫ", 28, UI.ACCENT_SOFT)
	cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.button(ct, "  Назад  ", _close_panels)
	var txt := UI.label(cv, "Игра: Gas Station Together — сделана на Godot Engine 4.\n\nМодели (sketchfab.com, CC-BY 4.0):\n• машины — «Generic passenger car pack», Comrade1280\n• колонка — по модели «PEMEX Gas Station», Paul (изменена)\n• аппарат подкачки — «Gas Station», 26d63\n• резервуар — «Gas Tank», Herr Wolf\n• бензовоз — «Fuel Truck», simonthedigger (перекрашен)\n• персонал — «.Fuse Woman 1», Leonardo Carvalho; «Indian Man In Kurta», Pixel_Monster (лицензия Sketchfab Standard)\n\nМодели и текстуры окружения — Poly Haven (polyhaven.com), CC0.\nЗвуки синтезируются самой игрой.", 18)
	txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	txt.custom_minimum_size = Vector2(700, 0)


func _close_panels() -> void:
	_slots_panel.visible = false
	_settings.visible = false
	_credits.visible = false
	_armed = ""


func _open_settings() -> void:
	_close_panels()
	_settings.visible = true


func _open_credits() -> void:
	_close_panels()
	_credits.visible = true


func _open_slots(mode: String) -> void:
	_close_panels()
	_mode = mode
	_slots_title.text = "НОВАЯ ИГРА — ВЫБЕРИТЕ СЛОТ" if mode == "new" else "ЗАГРУЗИТЬ ИГРУ"
	_slots_panel.visible = true
	_fill_slots()


func _refresh() -> void:
	var last := Game.latest_slot()
	_continue_btn.disabled = last == 0
	if last > 0:
		var info := Game.slot_info(last)
		_continue_btn.text = "Продолжить   ·   день %d" % info.day
	else:
		_continue_btn.text = "Продолжить"
	var any := false
	for s in range(1, Game.SLOT_COUNT + 1):
		if not Game.slot_info(s).is_empty():
			any = true
	_load_btn.disabled = not any


static func _play_time(sec: float) -> String:
	var m := int(sec / 60.0)
	if m < 60:
		return "%d мин" % m
	return "%d ч %d мин" % [m / 60, m % 60]


static func _saved_text(info: Dictionary) -> String:
	var s: String = info.saved_at
	if s.length() >= 16:
		# 2026-12-03 16:20:11 -> 03.12.2026 16:20
		return "%s.%s.%s %s" % [s.substr(8, 2), s.substr(5, 2), s.substr(0, 4), s.substr(11, 5)]
	return s


func _fill_slots() -> void:
	for ch in _slots_box.get_children():
		ch.queue_free()
	for s in range(1, Game.SLOT_COUNT + 1):
		var info := Game.slot_info(s)
		var row := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.08, 0.11, 0.15, 0.95) if not info.is_empty() else Color(0.06, 0.08, 0.1, 0.7)
		sb.set_corner_radius_all(10)
		sb.set_content_margin_all(14)
		row.add_theme_stylebox_override("panel", sb)
		_slots_box.add_child(row)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		row.add_child(h)
		var num := UI.label(h, "%d" % s, 34, UI.ACCENT if not info.is_empty() else Color(1, 1, 1, 0.25))
		num.custom_minimum_size = Vector2(40, 0)
		var tv := VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_theme_constant_override("separation", 2)
		h.add_child(tv)
		if info.is_empty():
			UI.label(tv, "Пустой слот", 20, Color(1, 1, 1, 0.45))
		else:
			UI.label(tv, "«%s»   ·   день %d, %s   ·   %s" % [info.name, info.day, Game.clock_text(info.time), Game.money_text(info.money)], 20)
			UI.label(tv, "Репутация %d / 100   ·   в игре %s   ·   сохранено %s" % [int(info.reputation), _play_time(info.play_seconds), _saved_text(info)], 15, UI.TEXT_DIM)
		if _mode == "new":
			var key := "new%d" % s
			var text := "Начать здесь"
			if not info.is_empty():
				text = "Перезаписать?" if _armed == key else "Начать заново"
			UI.button(h, "  %s  " % text, func() -> void: _on_new_in_slot(s, info.is_empty()))
		else:
			var lb := UI.button(h, "  Загрузить  ", func() -> void: _on_load_slot(s))
			lb.disabled = info.is_empty()
			if not info.is_empty():
				var dk := "del%d" % s
				UI.button(h, "  Удалить навсегда?  " if _armed == dk else "  Удалить  ", func() -> void: _on_delete(s))


func _on_new_in_slot(slot: int, empty: bool) -> void:
	var key := "new%d" % slot
	if not empty and _armed != key:
		_armed = key
		_fill_slots()
		return
	Game.start_new_game(slot)
	Loading.start_game()


func _on_load_slot(slot: int) -> void:
	if Game.load_slot(slot):
		Loading.start_game()


func _on_delete(slot: int) -> void:
	var key := "del%d" % slot
	if _armed != key:
		_armed = key
		_fill_slots()
		return
	_armed = ""
	Game.delete_slot(slot)
	_refresh()
	if _load_btn.disabled:
		_close_panels()
	else:
		_fill_slots()


func _on_continue() -> void:
	var last := Game.latest_slot()
	if last > 0 and Game.load_slot(last):
		Loading.start_game()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		_close_panels()
