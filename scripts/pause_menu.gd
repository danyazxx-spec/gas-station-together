extends CanvasLayer
## Меню паузы [Esc]: продолжить, сохранить, настройки, выход в главное меню или из игры.
## Здесь же значок «Игра сохранена» при автосохранении.

const UI = preload("res://scripts/ui_theme.gd")
const SETTINGS_PANEL = preload("res://scripts/settings_panel.gd")

var player: Node = null
var build_mode: Node = null

var _root: Control
var _panel: PanelContainer
var _info: Label
var _save_btn: Button
var _settings: PanelContainer
var _saved_label: Label
var _quit_armed := false
var _quit_btn: Button


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = UI.make()
	_root.visible = false
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.02, 0.04, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	_panel = PanelContainer.new()
	center.add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	_panel.add_child(v)
	UI.title_block(v, 46)
	_info = UI.label(v, "", 16, UI.TEXT_DIM)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 12)
	v.add_child(gap)
	var w := 420.0
	UI.button(v, "Продолжить", resume, w)
	_save_btn = UI.button(v, "Сохранить игру", _on_save, w)
	UI.button(v, "Настройки", _open_settings, w)
	UI.button(v, "Выйти в главное меню", _on_menu, w)
	_quit_btn = UI.button(v, "Выйти из игры", _on_quit, w)
	for b in v.get_children():
		if b is Button:
			(b as Button).add_theme_font_size_override("font_size", 22)

	_settings = SETTINGS_PANEL.new()
	_settings.visible = false
	center.add_child(_settings)
	_settings.closed.connect(func() -> void: _panel.visible = true)

	_saved_label = UI.label(self, "Игра сохранена", 16, Color(0.75, 1.0, 0.85))
	_saved_label.anchor_left = 1.0
	_saved_label.anchor_right = 1.0
	_saved_label.anchor_top = 1.0
	_saved_label.anchor_bottom = 1.0
	_saved_label.offset_left = -260
	_saved_label.offset_right = -24
	_saved_label.offset_top = -110
	_saved_label.offset_bottom = -86
	_saved_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_saved_label.modulate.a = 0.0
	Game.saved.connect(_on_saved)


func is_open() -> bool:
	return _root.visible


func open() -> void:
	_root.visible = true
	_panel.visible = true
	_settings.visible = false
	_quit_armed = false
	_quit_btn.text = "Выйти из игры"
	_save_btn.text = "Сохранить игру"
	_save_btn.disabled = Game.current_slot <= 0
	_info.text = "День %d, %s   ·   %s   ·   %s" % [Game.day, Game.clock_text(), Game.money_text(Game.money),
		("слот %d, автосохранение каждые 2 мин" % Game.current_slot) if Game.current_slot > 0 else "игра без сохранения"]
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func resume() -> void:
	_root.visible = false
	get_tree().paused = false
	if not Game.ui_open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _open_settings() -> void:
	_panel.visible = false
	_settings.visible = true


func _on_save() -> void:
	Game.save_game()
	_save_btn.text = "Сохранено ✓"


func _on_menu() -> void:
	Game.save_game()
	Game.in_game = false
	Loading.to_menu()


func _on_quit() -> void:
	if not _quit_armed and Game.current_slot <= 0:
		_quit_armed = true
		_quit_btn.text = "Игра не сохранится. Точно выйти?"
		return
	Game.save_game()
	get_tree().quit()


func _on_saved() -> void:
	var tw := _saved_label.create_tween()
	tw.tween_property(_saved_label, "modulate:a", 1.0, 0.2)
	tw.tween_interval(1.8)
	tw.tween_property(_saved_label, "modulate:a", 0.0, 0.6)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE):
		return
	if _root.visible:
		if not _settings.visible:
			resume()
		get_viewport().set_input_as_handled()
		return
	# Esc сначала закрывает планшет и отменяет перенос постройки — это делают они сами.
	if Game.ui_open or Loading.busy:
		return
	if build_mode != null and build_mode.active and build_mode.holding != null:
		return
	open()
	get_viewport().set_input_as_handled()
