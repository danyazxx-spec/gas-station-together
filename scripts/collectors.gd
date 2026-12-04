extends Node3D
## Визит коллекторов за просроченный кредит: чёрный джип подъезжает к магазину, трое с битами
## бьют игрока и работников, забирают деньги в счёт долга (и сверху «за беспокойство») и уезжают.
## Игрок после трёх ударов теряет сознание и приходит в себя через два игровых часа у магазина.
## Побитые работники уходят на больничный на 1–2 дня. Репутация падает: клиенты всё видели.

const B = preload("res://scripts/build.gd")
const CP = preload("res://scripts/car_pack.gd")
const THUG = preload("res://scripts/collector_npc.gd")
const PLAYER_HITS := 3
const WORKER_HITS := 2
const MAX_ACTION := 75.0

enum Phase { ARRIVING, ACTION, KNOCKOUT, LEAVING }

var main: Node = null
var phase := Phase.ARRIVING
var jeep: Node3D
var thugs: Array = []
var taken := 0.0
var player_ko := false

var _path := PackedVector3Array()
var _cum := PackedFloat32Array()
var _dist := 0.0
var _speed := 9.0
var _back_t := 0.0
var _timer := 0.0
var _player_hits := 0
var _worker_hits := {}
var _down_workers: Array = []
var _stun := 0.0
var _shake := 0.0
var _money_taken := false
var _wait_thugs := 0.0

var _overlay: CanvasLayer
var _flash: ColorRect
var _black: ColorRect
var _msg: Label


func start(main_node: Node) -> void:
	main = main_node
	_build_overlay()
	_build_jeep()
	var park := _park_point()
	var gate := Vector3(-19.5, 0, 12)
	var pts: Array = [Vector3(-130, 0, main.ROAD_IN_Z), Vector3(-34, 0, main.ROAD_IN_Z), Vector3(-24, 0, 19.5), gate]
	var mid: Array = main.router().find(gate, park)
	if mid.size() > 2:
		pts.append_array(mid.slice(1))
	else:
		pts.append(park)
	_set_path(pts)
	Game.say("К заправке подъезжает чёрный джип…", Game.COLOR_BAD)


func _park_point() -> Vector3:
	var store: Node3D = main.store_root()
	if store == null:
		return Vector3(-6, 0, -8)
	var p := store.to_global(Vector3(-6.0, 0, 9.0))
	p.y = 0.0
	return p


# --- Джип ---

func _build_jeep() -> void:
	jeep = Node3D.new()
	jeep.name = "CollectorsJeep"
	add_child(jeep)
	var black := B.paint(Color(0.015, 0.015, 0.018))
	if CP.available():
		var names: Array = CP.names()
		var idx := -1
		for key in ["jeep", "suv", "pickup"]:
			for i in range(names.size()):
				if idx < 0 and String(names[i]).to_lower().contains(key):
					idx = i
		var made: Dictionary = CP.create(maxi(idx, 0))
		jeep.add_child(made.node)
		# Кузов — в чёрный, стёкла, фары и колёса оставляем как есть.
		for mi in (made.node as Node).find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			var under_wheel := false
			var n: Node = m
			while n != null and n != made.node:
				if String(n.name).to_lower().contains("wheel"):
					under_wheel = true
				n = n.get_parent()
			if under_wheel:
				continue
			for s in range(m.mesh.get_surface_count()):
				var mat := m.get_active_material(s)
				var mname := (String(mat.resource_name) if mat != null else "").to_lower() + String(m.name).to_lower()
				if mname.contains("glass") or mname.contains("window") or mname.contains("light") or mname.contains("lamp") \
						or mname.contains("tire") or mname.contains("tyre") or mname.contains("rubber") or mname.contains("chrome") or mname.contains("plate"):
					continue
				m.set_surface_override_material(s, black)
	else:
		B.box(jeep, Vector3(4.6, 1.5, 2.0), Vector3(0, 1.0, 0), black)
	var lbl := B.label3d(jeep, "", Vector3(0, 2.6, 0), 30, Color(1, 0.3, 0.25), 0.003)
	lbl.name = "Plate"


func _set_path(points: Array) -> void:
	_path = B.catmull_path(points, 1.0)
	_cum = PackedFloat32Array([0.0])
	for i in range(1, _path.size()):
		_cum.append(_cum[i - 1] + _path[i - 1].distance_to(_path[i]))
	_dist = 0.0
	jeep.global_position = _path[0]


func _drive(delta: float) -> bool:
	## Едет по пути, возвращает true, когда доехал.
	var total := _cum[_cum.size() - 1]
	var left := total - _dist
	var v := minf(_speed, left * 0.9 + 1.2) if phase == Phase.ARRIVING else _speed
	_dist = minf(total, _dist + v * delta)
	var i := _cum.bsearch(_dist)
	i = clampi(i, 1, _path.size() - 1)
	var seg := _cum[i] - _cum[i - 1]
	var t := (_dist - _cum[i - 1]) / seg if seg > 0.0 else 1.0
	var p := _path[i - 1].lerp(_path[i], t)
	var d := _path[i] - _path[i - 1]
	if d.length() > 0.05:
		jeep.rotation.y = lerp_angle(jeep.rotation.y, atan2(-d.z, d.x), clampf(delta * 5.0, 0.0, 1.0))
	jeep.global_position = Vector3(p.x, 0, p.z)
	return _dist >= total - 0.01


# --- Кадр ---

func _process(delta: float) -> void:
	match phase:
		Phase.ARRIVING:
			if _drive(delta):
				_unload()
		Phase.ACTION:
			_timer += delta
			var all_back := true
			for t in thugs:
				if t.state != "done":
					all_back = false
			if all_back or _timer > MAX_ACTION:
				_leave()
		Phase.LEAVING:
			if _wait_thugs > 0.0:
				# Ждём, пока коллекторы сядут в джип.
				_wait_thugs -= delta
				var seated := true
				for t in thugs:
					if is_instance_valid(t) and t.state != "done":
						seated = false
				if seated or _wait_thugs <= 0.0:
					_wait_thugs = 0.0
					for t in thugs:
						t.queue_free()
					thugs.clear()
					_back_t = 1.4
					Game.say("Чёрный джип уезжает", Game.COLOR_INFO)
			elif _back_t > 0.0:
				_back_t -= delta
				jeep.global_position -= jeep.global_basis.x * 3.0 * delta     # сдаёт назад от магазина
				if _back_t <= 0.0:
					_start_exit_path()
			elif _drive(delta):
				queue_free()
	_update_player(delta)


func _update_player(delta: float) -> void:
	var p: Node = main.player
	if _stun > 0.0 and not player_ko:
		_stun -= delta
		if _stun <= 0.0:
			p.controls_enabled = true
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 2.5)
		p.camera.h_offset = randf_range(-1.0, 1.0) * 0.08 * _shake
		p.camera.v_offset = randf_range(-1.0, 1.0) * 0.08 * _shake
	else:
		p.camera.h_offset = 0.0
		p.camera.v_offset = 0.0
	_flash.color.a = maxf(0.0, _flash.color.a - delta * 1.6)


# --- Коллекторы ---

func _unload() -> void:
	phase = Phase.ACTION
	var spots := [Vector3(0.4, 0, -1.5), Vector3(-0.9, 0, -1.5), Vector3(0.4, 0, 1.5)]
	for i in range(3):
		var t: Node3D = THUG.new()
		add_child(t)
		var start: Vector3 = jeep.to_global(spots[i])
		start.y = 0.0
		t.setup(self, main, start)
		thugs.append(t)
	Game.say("Коллекторы: «Где деньги за кредит?!»", Game.COLOR_BAD)
	Sfx.play_at(jeep.global_position, "door", 0.0, 0.9)
	var victims := _workers_alive()
	thugs[0].chase(main.player)
	for i in range(1, thugs.size()):
		if i - 1 < victims.size():
			thugs[i].chase(victims[i - 1])
		else:
			thugs[i].chase(main.player)


func _workers_alive() -> Array:
	var out: Array = []
	for w in main.workers.values():
		if is_instance_valid(w) and not _down_workers.has(w):
			out.append(w)
	return out


## Цель пропала или уже лежит — найти следующую или вернуться к джипу.
func target_lost(thug: Node) -> void:
	var free := _workers_alive().filter(func(w: Node) -> bool:
		for t in thugs:
			if t != thug and t.target == w:
				return false
		return true)
	if not free.is_empty():
		thug.chase(free[0])
	elif not player_ko and phase == Phase.ACTION:
		thug.chase(main.player)
	else:
		thug.go_home()


func on_hit(thug: Node, target: Node) -> void:
	Sfx.play_at((target as Node3D).global_position + Vector3.UP * 1.2, "thud", 2.0, randf_range(0.85, 1.1))
	if target == main.player:
		if player_ko:
			return
		_player_hits += 1
		_flash.color = Color(0.7, 0.0, 0.0, 0.55)
		_shake = 1.0
		_stun = 0.9
		_close_ui()
		main.player.controls_enabled = false
		Game.say("Удар битой! (%d/%d)" % [_player_hits, PLAYER_HITS], Game.COLOR_BAD)
		if _player_hits >= PLAYER_HITS:
			_knockout()
		return
	var n: int = int(_worker_hits.get(target, 0)) + 1
	_worker_hits[target] = n
	if n >= WORKER_HITS:
		_worker_down(target)
		target_lost(thug)


func _worker_down(w: Node) -> void:
	_down_workers.append(w)
	w._abort()
	w.set_process(false)
	(w as Node3D).rotate_object_local(Vector3.RIGHT, PI * 0.5)
	(w as Node3D).global_position.y += 0.2
	Game.say("Коллекторы избили работника: %s" % w.display_name(), Game.COLOR_BAD)


func thug_back(_thug: Node) -> void:
	pass


func _close_ui() -> void:
	if Game.ui_open:
		for ch in main.get_children():
			if ch.has_method("close_tablet"):
				ch.close_tablet()
	if main.build_mode != null and main.build_mode.active:
		main.build_mode.exit_mode()


func _take_money() -> void:
	if _money_taken:
		return
	_money_taken = true
	taken = Game.collectors_take()
	Game.change_reputation(-10.0)
	Game.say("Коллекторы забрали %s в счёт долга и «за беспокойство». Клиенты всё видели: репутация −10" % Game.money_text(taken), Game.COLOR_BAD)


func _knockout() -> void:
	player_ko = true
	phase = Phase.KNOCKOUT
	_take_money()
	var tw := create_tween()
	tw.tween_property(_black, "color:a", 1.0, 1.2)
	tw.tween_callback(func() -> void:
		_msg.text = "Вы потеряли сознание…"
		_msg.visible = true)
	tw.tween_interval(2.0)
	tw.tween_callback(_wake_up)
	tw.tween_property(_black, "color:a", 0.0, 1.5)
	tw.tween_callback(func() -> void:
		_msg.visible = false
		if is_instance_valid(main.player):
			main.player.controls_enabled = true
		queue_free())


func _wake_up() -> void:
	# Прошло два часа: коллекторов и джипа уже нет, работники на больничном, игрок у магазина.
	Game.time_minutes = minf(Game.time_minutes + 120.0, Game.DAY_END - 5.0)
	for t in thugs:
		t.queue_free()
	thugs.clear()
	jeep.visible = false
	_apply_sick_leave()
	var store: Node3D = main.store_root()
	var p: Node3D = main.player
	if store != null:
		p.global_position = store.to_global(Vector3(0, 0.1, 7.0))
		p.rotation.y = store.global_rotation.y
	main.player.camera.rotation.x = 0.0
	_msg.text = "Вы очнулись через два часа. Голова гудит…"
	Game.say("Вы очнулись у магазина. Коллекторы уехали", Game.COLOR_WARN)


func _apply_sick_leave() -> void:
	for w in _down_workers:
		if is_instance_valid(w):
			var days := randi_range(1, 2)
			Game.say("%s на больничном %d дн." % [w.display_name(), days], Game.COLOR_WARN)
			Game.send_on_sick_leave(w.data, days)       # main уберёт работника со сцены
	_down_workers.clear()


func _leave() -> void:
	## Игрок убежал (или некого бить): деньги всё равно забирают, потом уезжают.
	if phase == Phase.LEAVING:
		return
	_take_money()
	_apply_sick_leave()
	for t in thugs:
		t.go_home()
	phase = Phase.LEAVING
	_wait_thugs = 15.0
	Game.say("Коллекторы забрали деньги и возвращаются к джипу", Game.COLOR_INFO)


func _start_exit_path() -> void:
	var from := jeep.global_position
	from.y = 0.0
	var gate := Vector3(20, 0, 12)
	var pts: Array = [from]
	var mid: Array = main.router().find(from, gate)
	if mid.size() > 2:
		pts.append_array(mid.slice(1))
	else:
		pts.append(gate)
	pts.append_array([Vector3(24, 0, 19.5), Vector3(34, 0, main.ROAD_IN_Z), Vector3(130, 0, main.ROAD_IN_Z)])
	_set_path(pts)


func _exit_tree() -> void:
	if main != null and is_instance_valid(main.player):
		main.player.camera.h_offset = 0.0
		main.player.camera.v_offset = 0.0
		main.player.controls_enabled = true


# --- Экран: вспышка от удара и затемнение ---

func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 60
	add_child(_overlay)
	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(0.7, 0, 0, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_flash)
	_black = ColorRect.new()
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.color = Color(0, 0, 0, 0)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_black)
	_msg = Label.new()
	_msg.set_anchors_preset(Control.PRESET_CENTER)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.add_theme_font_override("font", Game.ui_font)
	_msg.add_theme_font_size_override("font_size", 34)
	_msg.add_theme_color_override("font_color", Color(0.9, 0.9, 0.95))
	_msg.offset_left = -500
	_msg.offset_right = 500
	_msg.offset_top = -30
	_msg.offset_bottom = 30
	_msg.visible = false
	_overlay.add_child(_msg)
