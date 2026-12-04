extends CanvasLayer
## Загрузочный экран (автозагрузка «Loading»). Переживает смену сцены: показывается поверх всего,
## пока грузится игра, и плавно исчезает, когда она готова.

const UI = preload("res://scripts/ui_theme.gd")
const MAIN_SCENE := "res://scenes/main.tscn"
const MENU_SCENE := "res://scenes/menu.tscn"
## Тяжёлые ресурсы, которые грузим заранее, в фоне, пока виден заставочный экран.
const WARMUP := [
	"res://scenes/main.tscn",
	"res://assets/car_pack/scene.gltf",
	"res://assets/pemex_gas_station/scene.gltf",
	"res://assets/air/scene.gltf",
	"res://assets/gas_tank/scene.gltf",
	"res://assets/fuel_truck/scene.gltf",
	"res://assets/fuse_woman_1/scene.gltf",
	"res://assets/indian_man/scene.gltf",
	"res://assets/models/CoffeeCart_01/CoffeeCart_01.gltf",
	"res://assets/models/modular_street_seating/modular_street_seating.gltf",
	"res://assets/models/street_lamp_01/street_lamp_01.gltf",
	"res://assets/models/planter_box_01/planter_box_01.gltf",
]
const TIPS := [
	"Совет: держите ПКМ, чтобы долить последние литры точно — за перелив клиент не платит.",
	"Совет: заказывайте бензовоз заранее — он едет полтора игровых часа.",
	"Совет: клиенты охотнее берут доп. услуги, если цена не выше обычной.",
	"Совет: в режиме строительства [B] можно переставить колонки, навес и даже магазин.",
	"Совет: управляющий сам закажет топливо и встретит бензовоз.",
	"Совет: уют на заправке (скамейки, клумбы, кофе) понемногу поднимает репутацию.",
	"Совет: в дождь клиенты чаще просят протереть фары.",
]

var _root: Control
var _bar: ProgressBar
var _status: Label
var _tip: Label
var _cache: Array = []         # держим загруженное, чтобы не грузить второй раз
var busy := false


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = UI.make()
	add_child(_root)
	UI.background(_root)
	var dark := ColorRect.new()
	dark.color = Color(0, 0, 0, 0.35)
	dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dark)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 22)
	center.add_child(v)
	var t := UI.title_block(v, 96)
	t.alignment = BoxContainer.ALIGNMENT_CENTER
	for ch in t.get_children():
		if ch is Label:
			(ch as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		else:
			(ch as Control).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UI.label(v, "симулятор автозаправки", 24, UI.TEXT_DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 40)
	v.add_child(spacer)

	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(620, 12)
	_bar.show_percentage = false
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.1)
	bg.set_corner_radius_all(6)
	var fg := StyleBoxFlat.new()
	fg.bg_color = UI.ACCENT
	fg.set_corner_radius_all(6)
	_bar.add_theme_stylebox_override("background", bg)
	_bar.add_theme_stylebox_override("fill", fg)
	v.add_child(_bar)
	_status = UI.label(v, "Загрузка…", 18, UI.TEXT_DIM)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_tip = UI.label(_root, "", 18, Color(0.85, 0.9, 1.0, 0.8))
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip.anchor_left = 0.0
	_tip.anchor_right = 1.0
	_tip.anchor_top = 1.0
	_tip.anchor_bottom = 1.0
	_tip.offset_top = -80
	_tip.offset_bottom = -40
	_root.visible = false


func _set_progress(v: float, text: String) -> void:
	_bar.value = v * 100.0
	_status.text = text


func _show() -> void:
	busy = true
	_root.modulate.a = 1.0
	_root.visible = true
	_tip.text = TIPS[randi() % TIPS.size()]
	_set_progress(0.0, "Загрузка…")


func _fade_out() -> void:
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, 0.45)
	await tw.finished
	_root.visible = false
	busy = false


## Заставка при запуске игры: грузим тяжёлые ресурсы в фоне и показываем прогресс.
func splash() -> void:
	_show()
	_tip.text = ""
	var t0 := Time.get_ticks_msec()
	for p in WARMUP:
		if ResourceLoader.exists(p):
			ResourceLoader.load_threaded_request(p, "", true)
	var pending: Array = WARMUP.filter(func(p: String) -> bool: return ResourceLoader.exists(p))
	var total := pending.size()
	while true:
		var sum := 0.0
		var done := true
		for p in pending:
			var prog := []
			var st := ResourceLoader.load_threaded_get_status(p, prog)
			if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				done = false
				sum += float(prog[0]) if prog.size() > 0 else 0.0
			else:
				sum += 1.0
		var shown := minf(sum / maxf(1.0, total), float(Time.get_ticks_msec() - t0) / 1800.0)
		_set_progress(shown, "Загрузка моделей и текстур…  %d%%" % int(shown * 100.0))
		if done and shown >= 0.999:
			break
		await get_tree().process_frame
	for p in pending:
		var r := ResourceLoader.load_threaded_get(p)
		if r != null:
			_cache.append(r)
	_set_progress(1.0, "Готово")
	await get_tree().create_timer(0.25).timeout
	await _fade_out()


## Перейти в игру (Game уже подготовлен: новая игра или загрузка слота).
func start_game() -> void:
	_show()
	_set_progress(0.1, "Открываем смену…")
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().paused = false
	var packed: PackedScene = load(MAIN_SCENE)
	_set_progress(0.4, "Строим заправку…")
	await get_tree().process_frame
	get_tree().change_scene_to_packed(packed)
	# Сцена строится в _ready; ждём, пока всё появится, запечётся навигация
	# и прогреются шейдеры (машины, люди, декор показываются под экраном загрузки).
	for i in range(3):
		await get_tree().process_frame
	_set_progress(0.7, "Подготовка шейдеров…")
	var scene := get_tree().current_scene
	var t0 := Time.get_ticks_msec()
	while scene != null and "is_warm" in scene and not scene.is_warm and Time.get_ticks_msec() - t0 < 8000:
		await get_tree().process_frame
	_set_progress(0.9, "Почти готово…")
	await get_tree().create_timer(0.3).timeout
	_set_progress(1.0, "Готово")
	await _fade_out()


## Выйти в главное меню.
func to_menu() -> void:
	_show()
	_tip.text = ""
	_set_progress(0.5, "Сохранение…")
	await get_tree().process_frame
	get_tree().paused = false
	get_tree().change_scene_to_file(MENU_SCENE)
	await get_tree().process_frame
	_set_progress(1.0, "")
	await _fade_out()
