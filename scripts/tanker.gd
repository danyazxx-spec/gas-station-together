extends "res://scripts/car.gd"
## Бензовоз: приезжает по заказу, встаёт у точки слива, игрок запускает слив (E), топливо
## постепенно переливается в резервуар, потом бензовоз уезжает.

const UNLOAD_SECONDS := 25.0
const AUTO_UNLOAD_SECONDS := 60.0
## Модель бензовоза: «Fuel Truck» (simonthedigger, sketchfab.com, CC-BY-4.0), перекрашена в цвета «Магистрали».
const TRUCK_PATH := "res://assets/fuel_truck/scene.gltf"
const TRUCK_SCALE := 0.88

var order: Dictionary = {}
var fill_point := Vector3.ZERO     # куда тянуть шланг (люк резервуара)
var exit_points: Array = []
var unloading := false
var _auto_timer := AUTO_UNLOAD_SECONDS
var _hose: Array[MeshInstance3D] = []
var _hose_start: Node3D
var _status_label: Label3D


func build(_kind := -1) -> void:
	add_to_group("cars")
	collision_layer = 1
	collision_mask = 0
	sync_to_physics = false
	var height := 3.0
	if ResourceLoader.exists(TRUCK_PATH):
		height = _build_truck_model()
	else:
		_build_box_truck()

	_add_engine_fx("truck", -6.0, Vector3(-length * 0.5, 0.6, -1.0))

	_hose_start = Node3D.new()
	_hose_start.position = Vector3(-length * 0.5 + 2.0, 0.9, -width * 0.5 - 0.05)
	add_child(_hose_start)
	_build_hose_and_label(height)


func _build_truck_model() -> float:
	var holder := Node3D.new()
	add_child(holder)
	var inst: Node3D = (load(TRUCK_PATH) as PackedScene).instantiate()
	holder.add_child(inst)
	holder.rotation.y = PI * 0.5          # перед модели смотрит в +Z — разворачиваем в +X
	holder.scale = Vector3.ONE * TRUCK_SCALE
	var box := KC.aabb_in(holder, self)
	holder.position -= Vector3(box.get_center().x, box.position.y, box.get_center().z)
	box = KC.aabb_in(holder, self)
	length = box.size.x
	width = box.size.z
	# Колёса — небольшие узлы Circle_* размером с колесо. Вложенные друг в друга считаем одним
	# колесом, и каждое вращаем вокруг его центра (иначе колесо улетает по кругу).
	var found: Array[Node3D] = []
	for n in inst.find_children("Circle*", "Node3D", true, false):
		if n is MeshInstance3D:
			continue
		var wb := KC.aabb_in(n, self)
		if wb.size.y > 0.6 and wb.size.y < 1.2 and maxf(wb.size.x, wb.size.z) < 1.25:
			found.append(n)
	for n in found:
		var nested := false
		for other in found:
			if other != n and other.is_ancestor_of(n):
				nested = true
		if not nested:
			_wheels.append(_pivot_wheel(n))
	B.collider_box(self, Vector3(length, box.size.y, width), Vector3(0, box.size.y * 0.5, 0))
	_headlight = SpotLight3D.new()
	_headlight.position = Vector3(length * 0.5 + 0.1, 1.1, 0)
	_headlight.rotation = Vector3(0, -PI * 0.5, 0)
	_headlight.spot_range = 24.0
	_headlight.light_energy = 0.0
	add_child(_headlight)
	return box.size.y


func _build_box_truck() -> void:
	length = 9.0
	width = 2.5
	var cab_paint := B.paint(Color(0.85, 0.85, 0.87))
	var tank_mat := B.mat(Color(0.78, 0.8, 0.82), 0.22, 0.85)
	var dark := B.mat(Color(0.07, 0.07, 0.08), 0.6)
	var orange := B.mat(Color(1.0, 0.45, 0.0), 0.5)
	var stripe := B.mat(Color(0.0, 0.5, 0.55), 0.35, 0.2, Color(0.0, 0.7, 0.75), 1.0)
	# Рама.
	B.box(self, Vector3(8.8, 0.3, 1.0), Vector3(0, 0.75, 0), dark)
	# Кабина (спереди, +X).
	B.box(self, Vector3(2.0, 2.0, 2.4), Vector3(3.4, 1.85, 0), cab_paint)
	B.box(self, Vector3(0.05, 0.8, 2.1), Vector3(4.42, 2.25, 0), B.glass())
	for zs in [-1, 1]:
		B.box(self, Vector3(1.0, 0.7, 0.04), Vector3(3.6, 2.25, zs * 1.21), B.glass())
	B.box(self, Vector3(0.1, 0.3, 2.42), Vector3(4.42, 1.1, 0), dark)
	var head := B.mat(Color(1, 1, 0.95), 0.1, 0.0, Color(1.0, 0.95, 0.85), 3.0)
	var tail := B.mat(Color(0.6, 0, 0), 0.2, 0.0, Color(1.0, 0.05, 0.02), 2.5)
	for zs in [-1, 1]:
		B.box(self, Vector3(0.05, 0.2, 0.35), Vector3(4.46, 1.15, zs * 0.9), head)
		B.box(self, Vector3(0.05, 0.2, 0.35), Vector3(-4.46, 0.85, zs * 0.95), tail)
	# Цистерна (цилиндр вдоль X).
	var tank := B.cylinder(self, 1.05, 5.8, Vector3(-0.9, 2.0, 0), tank_mat, 28)
	tank.rotation.z = PI * 0.5
	B.box(self, Vector3(5.6, 0.25, 0.04), Vector3(-0.9, 2.0, 1.06), stripe)
	B.box(self, Vector3(5.6, 0.25, 0.04), Vector3(-0.9, 2.0, -1.06), stripe)
	for zs in [-1, 1]:
		var t := B.label3d(self, "ТОПЛИВО · ОГНЕОПАСНО", Vector3(-0.9, 2.45, zs * 1.0), 64, Color(0.15, 0.15, 0.17), 0.006)
		t.rotation.y = 0.0 if zs == 1 else PI
	B.box(self, Vector3(0.05, 0.4, 0.5), Vector3(-3.85, 1.4, 0), orange)
	# Колёса.
	var tire := B.mat(Color(0.03, 0.03, 0.03), 0.9)
	for x in [3.1, -1.8, -3.0]:
		for zs in [-1, 1]:
			var pivot := Node3D.new()
			pivot.position = Vector3(x, 0.5, zs * 1.0)
			add_child(pivot)
			var w := B.cylinder(pivot, 0.5, 0.4, Vector3.ZERO, tire, 18)
			w.rotation.x = PI * 0.5
			_wheels.append(pivot)
	B.collider_box(self, Vector3(9.0, 3.0, 2.5), Vector3(0, 1.6, 0))

	_headlight = SpotLight3D.new()
	_headlight.position = Vector3(4.6, 1.2, 0)
	_headlight.rotation = Vector3(0, -PI * 0.5, 0)
	_headlight.spot_range = 24.0
	_headlight.light_energy = 0.0
	add_child(_headlight)


func _build_hose_and_label(height: float) -> void:
	var hose_mat := B.mat(Color(0.08, 0.08, 0.08), 0.6)
	for i in range(10):
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 0.06
		cm.height = 1.0
		cm.radial_segments = 8
		mi.mesh = cm
		mi.material_override = hose_mat
		mi.top_level = true
		mi.visible = false
		add_child(mi)
		_hose.append(mi)

	_status_label = B.label3d(self, "", Vector3(0, height + 0.8, 0), 56, Color(1, 0.85, 0.4), 0.005)
	_status_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_status_label.outline_size = 18
	_status_label.outline_modulate = Color(0, 0, 0, 0.85)
	_status_label.no_depth_test = true
	_status_label.visible = false
	_status_label.layers = 0       # вместо 3D-надписи — плашка (world_tags)


func tag_info() -> Dictionary:
	if not _status_label.visible or order.is_empty():
		return {}
	var title := "Бензовоз · %s" % Game.fuel_name(order.fuel)
	if unloading:
		var pct: float = 1.0 - float(order.litres_left) / maxf(1.0, float(order.litres))
		return {"title": title, "value": "%d л" % int(order.litres), "accent": Game.fuel_color(order.fuel),
			"sub": "идёт слив в резервуар", "bar": pct, "bar_color": Game.fuel_color(order.fuel).lightened(0.2), "max_dist": 45.0}
	return {"title": title, "value": "%d л" % int(order.litres_left), "accent": Game.fuel_color(order.fuel),
		"sub": "ждёт слива — подойдите и нажмите E", "bar": clampf(_auto_timer / AUTO_UNLOAD_SECONDS, 0.0, 1.0),
		"bar_color": Color(1.0, 0.8, 0.3), "max_dist": 45.0}


func setup_delivery(order_info: Dictionary, entry: Array, exit: Array, fill: Vector3) -> void:
	order = order_info
	exit_points = exit
	fill_point = fill
	var m := get_parent()
	if m != null and m.get("tags") != null:
		m.tags.register(self, _status_label.position.y - 0.3)
	state = State.DRIVING_IN
	max_speed = 7.0
	speed = max_speed
	_set_path(entry)


func _on_path_end() -> void:
	if state == State.DRIVING_IN:
		state = State.WAITING
		speed = 0.0
		_status_label.visible = true
		Game.say("Бензовоз с %s прибыл к точке слива. Подойдите и нажмите E" % Game.fuel_name(order.fuel), Game.COLOR_INFO)
	else:
		queue_free()


func _wait(delta: float) -> void:
	if not unloading:
		_auto_timer -= delta
		_status_label.text = "%s · %d л\nждёт слива [E]" % [Game.fuel_name(order.fuel), int(order.litres_left)]
		if _auto_timer <= 0.0:
			Game.say("Водитель бензовоза начал слив сам", Game.COLOR_INFO)
			_start_unload()
		return
	var rate: float = order.litres / UNLOAD_SECONDS
	var amount: float = minf(rate * delta, order.litres_left)
	Game.add_stock(order.fuel, amount, order.unit_cost)
	order.litres_left -= amount
	var pct: float = 100.0 * (1.0 - order.litres_left / order.litres)
	_status_label.text = "%s · слив %d%%" % [Game.fuel_name(order.fuel), int(pct)]
	_update_hose()
	if order.litres_left <= 0.01:
		Game.finish_order(order)
		Game.say("Слив завершён: +%d л %s" % [int(order.litres), Game.fuel_name(order.fuel)], Game.COLOR_GOOD)
		for h in _hose:
			h.visible = false
		_status_label.visible = false
		state = State.LEAVING
		max_speed = 7.0
		var pts := exit_points.duplicate()
		pts[0] = global_position
		_set_path(pts)


func _update_label() -> void:
	pass


func _start_unload() -> void:
	unloading = true
	order.status = "unloading"


func _update_hose() -> void:
	var a := _hose_start.global_position
	var b := fill_point + Vector3(0, 0.1, 0)
	var prev := a
	for i in range(_hose.size()):
		var t := float(i + 1) / _hose.size()
		var p := a.lerp(b, t)
		p.y = maxf(0.07, p.y - 0.6 * 4.0 * t * (1.0 - t))
		B.orient_segment(_hose[i], prev, p)
		prev = p


func get_interaction_prompt(_player: Node) -> String:
	if state != State.WAITING:
		return ""
	if unloading:
		return "Идёт слив %s в резервуар..." % Game.fuel_name(order.fuel)
	return "[E] Подключить шланг и начать слив: %s, %d л" % [Game.fuel_name(order.fuel), int(order.litres_left)]


func interact(_player: Node) -> void:
	if state == State.WAITING and not unloading:
		_start_unload()


func pour(_player: Node, _litres: float) -> bool:
	return false
