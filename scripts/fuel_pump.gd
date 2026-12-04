extends StaticBody3D
## Топливораздаточная колонка: две стороны, на каждой по пистолету каждого вида топлива.

const B = preload("res://scripts/build.gd")
const NOZZLE_SCRIPT = preload("res://scripts/nozzle.gd")
const DM = preload("res://scripts/dispenser_model.gd")
const HOSE_SEGMENTS := 12

var pump_number := 1
var nozzles: Array[Node] = []
var _hoses := {}                 # nozzle -> [начало, конец] шланга при последней сборке меша
var _hose_mi: MeshInstance3D
var _displays := {}              # side -> Label3D
var _hose_mat: StandardMaterial3D
var HOSE_LENGTH := 4.5
# Геометрия стороны колонки (у модели и у самодельного корпуса разная).
var _model := false
var _xs := [-0.36, 0.0, 0.36]
var _holster_y := 0.98
var _holster_z := 0.34
var _origin_y := 1.8
var _origin_z := 0.3
var _screen_y := 1.55
var _face_z := 0.272
var _tag_y := 0.74


func setup(number: int) -> void:
	pump_number = number
	collision_layer = 1
	_hose_mat = B.mat(Color(0.05, 0.05, 0.055), 0.55)
	if DM.available():
		_build_model_body()
	else:
		_build_body()
	for side in [1, -1]:
		_build_side(side)


func _build_body() -> void:
	var white := B.mat(Color(0.95, 0.95, 0.96), 0.3, 0.15)
	white.clearcoat_enabled = true
	white.clearcoat = 0.5
	var steel := B.mat(Color(0.78, 0.79, 0.81), 0.28, 0.9)
	steel.anisotropy_enabled = true
	steel.anisotropy = 0.6
	var dark := B.mat(Color(0.1, 0.11, 0.13), 0.45, 0.4)
	var brand := B.mat(Color(0.0, 0.55, 0.6), 0.3, 0.2, Color(0.0, 0.8, 0.85), 2.2)
	# Цоколь, нижний шкаф, верхняя часть с экранами, стальные стойки, световой короб.
	B.box(self, Vector3(1.32, 0.14, 0.7), Vector3(0, 0.07, 0), steel)
	B.box(self, Vector3(1.16, 1.0, 0.58), Vector3(0, 0.64, 0), white)
	B.box(self, Vector3(1.1, 0.72, 0.5), Vector3(0, 1.5, 0), white)
	B.box(self, Vector3(1.12, 0.03, 0.59), Vector3(0, 1.14, 0), dark)
	for sx in [-1.0, 1.0]:
		B.box(self, Vector3(0.07, 2.05, 0.62), Vector3(sx * 0.62, 1.1, 0), steel)
	B.box(self, Vector3(1.34, 0.36, 0.64), Vector3(0, 2.05, 0), white)
	for side in [1.0, -1.0]:
		B.box(self, Vector3(1.35, 0.08, 0.02), Vector3(0, 1.92, side * 0.322), brand)
		B.box(self, Vector3(1.35, 0.03, 0.02), Vector3(0, 2.2, side * 0.322), brand)
		# Решётка вентиляции на шкафу.
		for k in range(5):
			B.box(self, Vector3(0.7, 0.015, 0.01), Vector3(0, 0.3 + k * 0.05, side * 0.292), dark)
	B.collider_box(self, Vector3(1.3, 2.25, 0.68), Vector3(0, 1.12, 0))
	for side in [1, -1]:
		var num := B.label3d(self, str(pump_number), Vector3(0, 2.07, side * 0.325), 90, Color(0.0, 0.45, 0.5), 0.0026)
		num.rotation.y = 0.0 if side == 1 else PI

func _build_model_body() -> void:
	## Колонка на модели (Paul, CC-BY-4.0): рама со шлангами сверху, корпус с нишами для пистолетов.
	_model = true
	HOSE_LENGTH = 5.4
	_xs = DM.HOLSTER_X
	_holster_y = DM.HOLSTER_Y
	_holster_z = DM.FACE_Z + 0.06
	_origin_y = DM.TOP_Y
	_origin_z = 0.18
	_screen_y = 1.98
	_face_z = DM.FACE_Z
	_tag_y = 1.74
	var mi := MeshInstance3D.new()
	mi.mesh = DM.mesh()
	add_child(mi)
	B.collider_box(self, Vector3(1.4, 2.35, 0.6), Vector3(0, 1.17, 0))
	B.collider_box(self, Vector3(1.6, 0.3, 0.6), Vector3(0, 3.35, 0))
	for side in [1, -1]:
		var rot := 0.0 if side == 1 else PI
		var brand := B.label3d(self, "МАГИСТРАЛЬ", Vector3(0, 0.62, side * (DM.FACE_Z + 0.004)), 64, Color(1, 1, 1), 0.0026)
		brand.rotation.y = rot
		preload("res://scripts/station_sign.gd").register(brand, "pump", 1.1)
		var num := B.label3d(self, "КОЛОНКА %d" % pump_number, Vector3(0, 0.42, side * (DM.FACE_Z + 0.004)), 40, Color(0.85, 0.97, 1.0), 0.002)
		num.rotation.y = rot


func _build_side(side: int) -> void:
	if _model:
		_build_model_side(side)
		return
	var screen_mat := B.mat(Color(0.02, 0.04, 0.05), 0.2, 0.0, Color(0.0, 0.25, 0.2), 0.6)
	B.box(self, Vector3(0.86, 0.4, 0.015), Vector3(0, 1.55, side * 0.255), B.mat(Color(0.05, 0.05, 0.06), 0.3, 0.5))
	var screen := B.box(self, Vector3(0.78, 0.32, 0.02), Vector3(0, 1.55, side * 0.26), screen_mat)
	screen.name = "Screen%d" % side
	var display := B.label3d(self, "", Vector3(0, 1.55, side * 0.272), 40, Color(0.4, 1.0, 0.7), 0.0016)
	display.rotation.y = 0.0 if side == 1 else PI
	display.outline_size = 0
	_displays[side] = display
	set_idle_display(side)

	var xs := [-0.36, 0.0, 0.36]
	for i in range(Game.fuel_order.size()):
		var fuel_id: String = Game.fuel_order[i]
		var x: float = xs[i] * side
		# Держатель пистолета.
		var holder_mat := B.mat(Game.fuel_color(fuel_id), 0.4)
		B.box(self, Vector3(0.2, 0.2, 0.08), Vector3(x, 0.9, side * 0.32), B.mat(Color(0.12, 0.12, 0.13), 0.5))
		B.box(self, Vector3(0.2, 0.05, 0.085), Vector3(x, 1.02, side * 0.32), holder_mat)
		var tag := B.label3d(self, Game.fuel_name(fuel_id), Vector3(x, 0.74, side * 0.292), 32, Color(0.1, 0.1, 0.12), 0.0016)
		tag.rotation.y = 0.0 if side == 1 else PI

		var holster := Node3D.new()
		holster.position = Vector3(x, 0.98, side * 0.34)
		holster.rotation.y = 0.0 if side == 1 else PI
		add_child(holster)
		var origin := Node3D.new()
		origin.position = Vector3(x, 1.8, side * 0.3)
		add_child(origin)

		var nozzle: Node = NOZZLE_SCRIPT.new()
		holster.add_child(nozzle)
		nozzle.setup(self, fuel_id, side, holster, origin)
		nozzles.append(nozzle)

		_add_hose(nozzle)


func _build_model_side(side: int) -> void:
	var rot := 0.0 if side == 1 else PI
	var display := B.label3d(self, "", Vector3(0, _screen_y, side * (_face_z + 0.006)), 40, Color(0.4, 1.0, 0.7), 0.0016)
	display.rotation.y = rot
	_displays[side] = display
	set_idle_display(side)
	for i in range(Game.fuel_order.size()):
		var fuel_id: String = Game.fuel_order[i]
		var x: float = _xs[i] * side
		var tag := B.label3d(self, Game.fuel_name(fuel_id), Vector3(x, _tag_y, side * (_face_z + 0.006)), 40, Game.fuel_color(fuel_id).lightened(0.35), 0.0018)
		tag.rotation.y = rot
		var holster := Node3D.new()
		holster.position = Vector3(x, _holster_y, side * _holster_z)
		holster.rotation.y = rot
		add_child(holster)
		var origin := Node3D.new()
		origin.position = Vector3(x, _origin_y, side * _origin_z)
		add_child(origin)
		var nozzle: Node = NOZZLE_SCRIPT.new()
		holster.add_child(nozzle)
		nozzle.setup(self, fuel_id, side, holster, origin)
		nozzles.append(nozzle)
		_add_hose(nozzle)


## Все шланги колонки — один меш в мировых координатах. Пересобирается, только когда
## какой-нибудь пистолет сдвинулся (обычно они висят на месте, и пересчёта нет вовсе).
func _add_hose(nozzle: Node) -> void:
	if _hose_mi == null:
		_hose_mi = MeshInstance3D.new()
		_hose_mi.mesh = ArrayMesh.new()
		_hose_mi.material_override = _hose_mat
		_hose_mi.top_level = true
		add_child(_hose_mi)
		_hose_mi.global_transform = Transform3D.IDENTITY
	_hoses[nozzle] = [Vector3.INF, Vector3.INF]


func _process(_delta: float) -> void:
	var changed := false
	for nozzle in nozzles:
		var ends: Array = _hoses[nozzle]
		var a: Vector3 = nozzle.get_hose_origin()
		var b: Vector3 = nozzle.hose_point.global_position
		if not (a.is_equal_approx(ends[0]) and b.is_equal_approx(ends[1])):
			ends[0] = a
			ends[1] = b
			changed = true
	if changed:
		var paths := []
		for nozzle in nozzles:
			paths.append(_hose_points(_hoses[nozzle][0], _hoses[nozzle][1]))
		B.tube_mesh(_hose_mi.mesh, paths, 0.022, 8)


func _hose_points(a: Vector3, b: Vector3) -> PackedVector3Array:
	var dist := a.distance_to(b)
	var slack := maxf(0.0, HOSE_LENGTH - dist)
	var sag := clampf(slack * 0.3, 0.05, 1.1)
	var pts := PackedVector3Array([a])
	for k in range(HOSE_SEGMENTS):
		var t := float(k + 1) / HOSE_SEGMENTS
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t)
		p.y = maxf(p.y, 0.04)
		pts.append(p)
	return pts


# --- Табло ---

func set_idle_display(side: int) -> void:
	var d: Label3D = _displays[side]
	d.text = "КОЛОНКА %d\nготова" % pump_number
	d.modulate = Color(0.45, 0.9, 1.0)


func show_fueling(side: int, fuel_id: String, litres: float) -> void:
	var d: Label3D = _displays[side]
	var sum := litres * Game.fuel_price(fuel_id)
	d.text = "%s   %.2f л\n%s" % [Game.fuel_name(fuel_id), litres, Game.money_text(sum)]
	d.modulate = Color(0.4, 1.0, 0.6)


# --- Взаимодействие с корпусом колонки ---

func get_interaction_prompt(player: Node) -> String:
	if player.held_nozzle != null:
		if player.held_nozzle.pump == self:
			return "[E] Повесить пистолет %s на место" % player.held_nozzle.fuel_name()
		return "Это пистолет другой колонки"
	return "Колонка №%d" % pump_number


func interact(player: Node) -> void:
	if player.held_nozzle != null and player.held_nozzle.pump == self:
		player.held_nozzle.hang_on_pump()


func return_all_nozzles() -> void:
	for nozzle in nozzles:
		if nozzle.state != NOZZLE_SCRIPT.State.ON_PUMP:
			nozzle.hang_on_pump()
	for side in [1, -1]:
		set_idle_display(side)
