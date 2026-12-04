extends StaticBody3D
## Топливный пистолет. Висит на колонке, переносится игроком или вставлен в бак машины.

enum State { ON_PUMP, IN_HAND, IN_CAR }

const B = preload("res://scripts/build.gd")

var fuel_id := "95"
var pump: Node = null          # FuelPump
var side := 1                  # сторона колонки: +1 или -1 (по оси Z)
var holster: Node3D            # место на колонке
var hose_origin: Node3D        # откуда выходит шланг на колонке
var hose_point: Node3D         # куда крепится шланг на пистолете
var state := State.ON_PUMP
var holder: Node = null        # игрок, если в руке
var car: Node = null           # машина, если в баке


func setup(p: Node, id: String, s: int, holster_node: Node3D, origin_node: Node3D) -> void:
	pump = p
	fuel_id = id
	side = s
	holster = holster_node
	hose_origin = origin_node
	collision_layer = 4
	collision_mask = 0
	_build()


func _build() -> void:
	## Пистолет: цветной корпус с рукояткой (по профилю), металлический носик, скоба, курок, муфта шланга.
	## Носик смотрит вперёд (-Z), рукоятка вниз.
	var color := Game.fuel_color(fuel_id)
	var cover := B.mat(color, 0.4, 0.05)
	cover.clearcoat_enabled = true
	cover.clearcoat = 0.5
	var metal := B.mat(Color(0.78, 0.79, 0.81), 0.22, 0.95)
	var dark := B.mat(Color(0.07, 0.07, 0.08), 0.6)
	var body := Node3D.new()
	body.rotation.y = PI * 0.5          # профиль строится по X — разворачиваем в -Z
	add_child(body)
	var profile := PackedVector2Array([
		Vector2(-0.13, 0.01), Vector2(-0.11, 0.05), Vector2(0.05, 0.055), Vector2(0.10, 0.035),
		Vector2(0.105, 0.0), Vector2(0.04, -0.015), Vector2(-0.02, -0.02), Vector2(-0.035, -0.12),
		Vector2(-0.075, -0.13), Vector2(-0.088, -0.09), Vector2(-0.075, -0.01), Vector2(-0.13, -0.015),
	])
	body.add_child(B.extrude_profile(profile, 0.046, 0.012, cover))
	# Металлическая накладка сверху и номерная вставка.
	B.box(body, Vector3(0.13, 0.008, 0.03), Vector3(-0.02, 0.057, 0), metal)
	# Носик: прямой участок и наклонный конец.
	var s1 := MeshInstance3D.new()
	s1.mesh = _tube(0.012)
	body.add_child(s1)
	s1.transform = _seg(Vector3(0.09, 0.02, 0), Vector3(0.2, 0.01, 0))
	var s2 := MeshInstance3D.new()
	s2.mesh = _tube(0.0105)
	body.add_child(s2)
	s2.transform = _seg(Vector3(0.2, 0.01, 0), Vector3(0.27, -0.025, 0))
	s1.material_override = metal
	s2.material_override = metal
	# Скоба и курок под корпусом.
	for pair in [[Vector3(0.045, -0.015, 0), Vector3(0.03, -0.085, 0)], [Vector3(0.03, -0.085, 0), Vector3(-0.03, -0.095, 0)]]:
		var g := MeshInstance3D.new()
		g.mesh = _tube(0.005)
		g.material_override = metal
		body.add_child(g)
		g.transform = _seg(pair[0], pair[1])
	B.box(body, Vector3(0.06, 0.012, 0.03), Vector3(0.0, -0.045, 0), dark)
	# Муфта шланга внизу рукоятки.
	var collar := MeshInstance3D.new()
	collar.mesh = _tube(0.022)
	collar.material_override = dark
	body.add_child(collar)
	collar.transform = _seg(Vector3(-0.06, -0.125, 0), Vector3(-0.065, -0.17, 0))
	hose_point = Node3D.new()
	hose_point.position = Vector3(0, -0.17, 0.065)
	add_child(hose_point)
	B.collider_box(self, Vector3(0.12, 0.24, 0.42), Vector3(0, -0.04, -0.04))


func _tube(radius: float) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 1.0
	cm.radial_segments = 12
	cm.rings = 1
	return cm


func _seg(a: Vector3, b: Vector3) -> Transform3D:
	## Цилиндр высотой 1 между точками a и b (в локальных координатах родителя).
	var d := b - a
	var y := d.normalized()
	var ref := Vector3.BACK if absf(y.dot(Vector3.BACK)) < 0.95 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Transform3D(Basis(x, y * d.length(), z), (a + b) * 0.5)

func get_hose_origin() -> Vector3:
	return hose_origin.global_position


func fuel_name() -> String:
	return Game.fuel_name(fuel_id)


# --- Взаимодействие ---

func get_interaction_prompt(player: Node) -> String:
	match state:
		State.ON_PUMP:
			if player.held_tool != null:
				return "Руки заняты: %s  [Q] — положить на место" % player.held_tool.display_name().to_lower()
			if player.held_nozzle == null:
				return "[E] Взять пистолет %s" % fuel_name()
			if player.held_nozzle.pump == pump:
				return "[E] Повесить пистолет %s на место" % player.held_nozzle.fuel_name()
			return "Это пистолет другой колонки"
		State.IN_CAR:
			if car != null:
				return car.get_interaction_prompt(player)
	return ""


func interact(player: Node) -> void:
	match state:
		State.ON_PUMP:
			if player.held_tool != null:
				return
			if player.held_nozzle == null:
				pick_up(player)
			elif player.held_nozzle.pump == pump:
				player.held_nozzle.hang_on_pump()
		State.IN_CAR:
			if car != null:
				car.interact(player)


func use_tool(player: Node, delta: float) -> bool:
	if state == State.IN_CAR and car != null:
		return car.use_tool(player, delta)
	return false


func offer_service(player: Node) -> void:
	if state == State.IN_CAR and car != null:
		car.offer_service(player)


func pour(player: Node, litres: float) -> bool:
	if state == State.IN_CAR and car != null:
		return car.pour(player, litres)
	return false


# --- Перемещения ---

func pick_up(player: Node) -> void:
	if state == State.IN_CAR and car != null:
		car.on_nozzle_removed(self)
	car = null
	state = State.IN_HAND
	holder = player
	player.held_nozzle = self
	reparent(player.hand, false)
	transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-8), deg_to_rad(8), 0)), Vector3.ZERO)
	collision_layer = 0
	Sfx.play_at(global_position, "click", -2.0)


func hang_on_pump() -> void:
	if holder != null:
		holder.held_nozzle = null
	holder = null
	if state == State.IN_CAR and car != null:
		car.on_nozzle_removed(self)
	car = null
	state = State.ON_PUMP
	reparent(holster, false)
	transform = Transform3D.IDENTITY
	collision_layer = 4
	Sfx.play_at(global_position, "drop", -2.0, 0.8)


func insert_into(target_car: Node, cap: Node3D) -> void:
	if holder != null:
		holder.held_nozzle = null
	holder = null
	car = target_car
	state = State.IN_CAR
	reparent(cap, false)
	transform = Transform3D.IDENTITY
	collision_layer = 4
	Sfx.play_at(global_position, "drop", -2.0, 1.15)
