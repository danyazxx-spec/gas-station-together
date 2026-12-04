extends StaticBody3D
## Инструмент для доп. услуг: лежит на стойке сервиса (или висит на аппарате подкачки), игрок берёт его в руку.
## kind: "lights" — тряпка для фар, "washer" — канистра омывайки, "tires" — пистолет подкачки (со шлангом от аппарата).

const B = preload("res://scripts/build.gd")
const HOSE_SEGMENTS := 16

var kind := "lights"
var rack: Node = null           # стойка или аппарат, к которому инструмент относится
var home: Node3D
var holder: Node = null
var hose_origin: Node3D = null  # откуда выходит шланг (только у пистолета подкачки)
var hose_length := 10.0
var hand_xf := Transform3D(Basis.from_euler(Vector3(0.2, 0.3, 0)).scaled(Vector3.ONE * 0.6), Vector3(0.02, -0.02, -0.12))
var _anim_t := 0.0
var _visual: Node3D
var _hose_point: Node3D
var _hose: MeshInstance3D
var _hose_ends := [Vector3.INF, Vector3.INF]


func setup(rack_node: Node, tool_kind: String, home_node: Node3D, custom_visual: Node3D = null) -> void:
	rack = rack_node
	kind = tool_kind
	home = home_node
	collision_layer = 4
	collision_mask = 0
	_visual = Node3D.new()
	add_child(_visual)
	if custom_visual != null:
		_visual.add_child(custom_visual)
	else:
		match kind:
			"lights":
				var cloth := B.mat(Color(0.15, 0.45, 0.95), 0.95)
				B.box(_visual, Vector3(0.22, 0.04, 0.16), Vector3(0, 0.02, 0), cloth)
				B.box(_visual, Vector3(0.1, 0.05, 0.12), Vector3(0.05, 0.05, 0.01), cloth)
				var spray := B.cylinder(_visual, 0.035, 0.16, Vector3(-0.07, 0.1, 0.0), B.mat(Color(0.9, 0.9, 0.95), 0.3), 12)
				spray.name = "Spray"
				B.box(_visual, Vector3(0.05, 0.04, 0.03), Vector3(-0.07, 0.2, 0.0), B.mat(Color(0.95, 0.3, 0.1), 0.5))
			"washer":
				B.model(_visual, "metal_jerrycan", Vector3.ZERO, PI * 0.5, 0.62)
	B.collider_box(self, Vector3(0.26, 0.3, 0.26), Vector3(0, 0.0 if custom_visual != null else 0.13, 0))


## Шланг от аппарата к инструменту.
func attach_hose(origin: Node3D, point_local: Vector3, length: float) -> void:
	hose_origin = origin
	hose_length = length
	_hose_point = Node3D.new()
	_hose_point.position = point_local
	_visual.add_child(_hose_point)
	_hose = MeshInstance3D.new()
	_hose.mesh = ArrayMesh.new()
	_hose.material_override = B.mat(Color(0.06, 0.06, 0.07), 0.6)
	_hose.top_level = true
	add_child(_hose)
	_hose.global_transform = Transform3D.IDENTITY


func _process(_delta: float) -> void:
	if hose_origin == null:
		return
	var a := hose_origin.global_position
	var b := _hose_point.global_position
	if a.is_equal_approx(_hose_ends[0]) and b.is_equal_approx(_hose_ends[1]):
		return   # шланг не сдвинулся — меш не пересобираем
	_hose_ends = [a, b]
	var slack := maxf(0.0, hose_length * 0.45 - a.distance_to(b))
	var sag := clampf(slack * 0.35, 0.05, 1.2)
	var pts := PackedVector3Array([a])
	for k in range(HOSE_SEGMENTS):
		var t := float(k + 1) / HOSE_SEGMENTS
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t)
		p.y = maxf(p.y, 0.03)
		pts.append(p)
	B.tube_mesh(_hose.mesh, [pts], 0.014, 8)


func hose_too_far() -> bool:
	return hose_origin != null and holder != null and hose_origin.global_position.distance_to(global_position) > hose_length


func display_name() -> String:
	return Game.services[kind].tool


func get_interaction_prompt(player: Node) -> String:
	if holder != null:
		return ""
	if player.held_tool != null:
		if player.held_tool.rack == rack:
			return "[E] Вернуть %s на место" % player.held_tool.display_name().to_lower()
		return "Это инструмент с другого места"
	if player.held_nozzle != null:
		return "Руки заняты пистолетом"
	return "[E] Взять: %s  (для услуги «%s»)" % [display_name().to_lower(), Game.service_name(kind)]


func interact(player: Node) -> void:
	if player.held_tool != null:
		if player.held_tool.rack == rack:
			player.held_tool.put_back()
		return
	if player.held_nozzle == null and holder == null:
		pick_up(player)


func pick_up(player: Node) -> void:
	holder = player
	player.held_tool = self
	reparent(player.hand, false)
	transform = hand_xf
	collision_layer = 0
	Sfx.play_at(global_position, "click", -2.0)


func put_back() -> void:
	if holder != null:
		holder.held_tool = null
	holder = null
	reparent(home, false)
	transform = Transform3D.IDENTITY
	collision_layer = 4
	_visual.position = Vector3.ZERO
	_visual.rotation = Vector3.ZERO
	Sfx.play_at(global_position, "drop", -4.0, 0.9)


## Анимация «работы» инструментом в руке.
func animate_work(delta: float, working: bool) -> void:
	if not working:
		_visual.position = _visual.position.lerp(Vector3.ZERO, clampf(delta * 10.0, 0.0, 1.0))
		_visual.rotation = _visual.rotation.lerp(Vector3.ZERO, clampf(delta * 10.0, 0.0, 1.0))
		return
	_anim_t += delta
	match kind:
		"lights":
			_visual.position = Vector3(sin(_anim_t * 14.0) * 0.06, cos(_anim_t * 14.0) * 0.03, -0.05)
		"washer":
			_visual.rotation = Vector3(-0.9, 0, 0)
			_visual.position = Vector3(0, 0.05, -0.08)
		"tires":
			_visual.position = Vector3(0, sin(_anim_t * 30.0) * 0.008, -0.04)
