extends Node
## Настройки игры (автозагрузка «Settings»): графика, звук, управление. Хранятся в user://settings.json.

const PATH := "user://settings.json"
const BUSES := ["Effects", "Ambient", "UI"]

## Действия, которые можно переназначить: [действие, подпись].
const ACTIONS := [
	["move_forward", "Вперёд"], ["move_back", "Назад"], ["move_left", "Влево"], ["move_right", "Вправо"],
	["sprint", "Бег"], ["jump", "Прыжок"], ["interact", "Взять / вставить / повесить"],
	["pour_fast", "Лить топливо"], ["pour_slow", "Лить медленно"], ["offer", "Предложить услугу"],
	["drop", "Положить на место"], ["tablet", "Планшет"], ["build", "Строительство"],
	["next_day", "Следующий день"], ["toggle_help", "Подсказки на экране"], ["quality", "Сменить качество графики"],
]

signal changed

# Графика
var fullscreen := false
var vsync := true
var fov := 72.0
var render_scale := 1.0
var max_fps := 0            # 0 — без ограничения
# Звук, 0..1
var volume := {"Master": 0.8, "Effects": 1.0, "Ambient": 0.8, "UI": 0.9}
# Управление
var mouse_sens := 1.0       # множитель
var invert_y := false
var bindings := {}          # действие -> {"key": physical_keycode} или {"mouse": кнопка}

var _defaults := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for b in BUSES:
		if AudioServer.get_bus_index(b) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")
	for a in ACTIONS:
		_defaults[a[0]] = _current_binding(a[0])
	load_settings()
	apply_all()


# --- Применение ---

func apply_all() -> void:
	apply_window()
	apply_audio()
	apply_bindings()
	changed.emit()


func apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = max_fps
	var vp := get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if render_scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = render_scale


func apply_audio() -> void:
	for bus in volume:
		var i := AudioServer.get_bus_index(bus)
		if i >= 0:
			var v: float = volume[bus]
			AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
			AudioServer.set_bus_mute(i, v <= 0.001)


func apply_bindings() -> void:
	for a in ACTIONS:
		var act: String = a[0]
		if bindings.has(act):
			_set_binding(act, bindings[act])


## Чувствительность мыши (радиан на пиксель).
func mouse_factor() -> float:
	return 0.0022 * mouse_sens


# --- Переназначение клавиш ---

func _current_binding(action: String) -> Dictionary:
	if not InputMap.has_action(action):
		return {}
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			return {"key": int((ev as InputEventKey).physical_keycode)}
		if ev is InputEventMouseButton:
			return {"mouse": int((ev as InputEventMouseButton).button_index)}
	return {}


func _set_binding(action: String, b: Dictionary) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	if b.has("key"):
		var ev := InputEventKey.new()
		ev.physical_keycode = int(b.key) as Key
		InputMap.action_add_event(action, ev)
		if action == "next_day" and int(b.key) == KEY_ENTER:
			var kp := InputEventKey.new()
			kp.physical_keycode = KEY_KP_ENTER
			InputMap.action_add_event(action, kp)
	elif b.has("mouse"):
		var mev := InputEventMouseButton.new()
		mev.button_index = int(b.mouse) as MouseButton
		InputMap.action_add_event(action, mev)


## Назначить событие действию. Если клавиша уже занята другим действием — они меняются местами.
func rebind(action: String, ev: InputEvent) -> void:
	var b := {}
	if ev is InputEventKey:
		var k := (ev as InputEventKey).physical_keycode
		if k == KEY_NONE:
			k = (ev as InputEventKey).keycode
		b = {"key": int(k)}
	elif ev is InputEventMouseButton:
		b = {"mouse": int((ev as InputEventMouseButton).button_index)}
	else:
		return
	var old := binding_of(action)
	for a in ACTIONS:
		if a[0] != action and binding_of(a[0]) == b:
			bindings[a[0]] = old
			_set_binding(a[0], old)
	bindings[action] = b
	_set_binding(action, b)
	save_settings()
	changed.emit()


func binding_of(action: String) -> Dictionary:
	return bindings.get(action, _current_binding(action))


func reset_bindings() -> void:
	bindings.clear()
	for a in ACTIONS:
		_set_binding(a[0], _defaults[a[0]])
	save_settings()
	changed.emit()


## Подпись клавиши для подсказок: «E», «ЛКМ» и т. п.
func key_name(action: String) -> String:
	var b := binding_of(action)
	if b.has("mouse"):
		match int(b.mouse):
			MOUSE_BUTTON_LEFT: return "ЛКМ"
			MOUSE_BUTTON_RIGHT: return "ПКМ"
			MOUSE_BUTTON_MIDDLE: return "СКМ"
			MOUSE_BUTTON_WHEEL_UP: return "Колесо вверх"
			MOUSE_BUTTON_WHEEL_DOWN: return "Колесо вниз"
			_: return "Мышь %d" % int(b.mouse)
	if b.has("key"):
		match int(b.key):
			KEY_SPACE: return "Пробел"
			KEY_ENTER: return "Enter"
			KEY_SHIFT: return "Shift"
			KEY_CTRL: return "Ctrl"
			KEY_ALT: return "Alt"
			KEY_TAB: return "Tab"
		return OS.get_keycode_string(int(b.key) as Key)
	return "—"


# --- Файл ---

func save_settings() -> void:
	var data := {
		"quality": Game.quality, "fullscreen": fullscreen, "vsync": vsync, "fov": fov,
		"render_scale": render_scale, "max_fps": max_fps, "volume": volume,
		"mouse_sens": mouse_sens, "invert_y": invert_y, "bindings": bindings,
	}
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  "))


func load_settings() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(d) != TYPE_DICTIONARY:
		return
	Game.quality = clampi(int(d.get("quality", Game.quality)), 0, 2)
	fullscreen = bool(d.get("fullscreen", fullscreen))
	vsync = bool(d.get("vsync", vsync))
	fov = clampf(float(d.get("fov", fov)), 55.0, 100.0)
	render_scale = clampf(float(d.get("render_scale", render_scale)), 0.5, 1.0)
	max_fps = int(d.get("max_fps", max_fps))
	var vol = d.get("volume", {})
	if typeof(vol) == TYPE_DICTIONARY:
		for k in vol:
			if volume.has(k):
				volume[k] = clampf(float(vol[k]), 0.0, 1.0)
	mouse_sens = clampf(float(d.get("mouse_sens", mouse_sens)), 0.2, 3.0)
	invert_y = bool(d.get("invert_y", invert_y))
	var bd = d.get("bindings", {})
	if typeof(bd) == TYPE_DICTIONARY:
		for k in bd:
			var b: Dictionary = bd[k]
			if b.has("key"):
				bindings[k] = {"key": int(b.key)}
			elif b.has("mouse"):
				bindings[k] = {"mouse": int(b.mouse)}
