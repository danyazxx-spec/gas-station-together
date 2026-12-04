extends AnimatableBody3D
## Машина: проезжающая по трассе или клиент, который заезжает на колонку, ждёт заправки, платит и уезжает.

const B = preload("res://scripts/build.gd")
const KC = preload("res://scripts/kenney_cars.gd")
const CP = preload("res://scripts/car_pack.gd")

enum State { PASSING, DRIVING_IN, WAITING, FUELING, LEAVING, PAYING }

const COLORS := [
	Color(0.75, 0.05, 0.05), Color(0.9, 0.9, 0.92), Color(0.05, 0.05, 0.06), Color(0.55, 0.57, 0.6),
	Color(0.08, 0.2, 0.55), Color(0.1, 0.35, 0.2), Color(0.95, 0.75, 0.1), Color(0.45, 0.28, 0.16),
	Color(0.3, 0.6, 0.85), Color(0.6, 0.1, 0.35),
]
const MAX_PATIENCE := 75.0   # секунд ожидания до начала заправки

var state := State.PASSING
var speed := 0.0
var max_speed := 11.0
var path := PackedVector3Array()
var path_i := 0
var _cum := PackedFloat32Array()

var slot: Dictionary = {}           # слот у колонки (задаёт main)
var main: Node = null
var request_fuel := "95"
var request_litres := 30.0
var request_money := 0.0            # если клиент просит «на сумму»
var poured := 0.0
var poured_fuel := ""
var patience := MAX_PATIENCE
var nozzle: Node = null
var has_request := false
var claimed_by: Node = null          # работник, который обслуживает машину

var length := 4.5
var width := 1.8
var _wheels: Array[Node3D] = []
var _cap: Node3D
var _label: Label3D
var _headlight: SpotLight3D
var _engine: AudioStreamPlayer3D
var _exhaust: CPUParticles3D
var _blocked_time := 0.0
var _ghost_time := 0.0
var _capacity_extra := 0.0
var _full_warned := false

# Доп. услуги.
var wishes: Array[String] = []      # что клиент хочет (сам попросил или согласился)
var done := {}                      # sid -> true
var offered := {}                   # sid -> true (уже предлагали)
var needs := {}                     # sid -> true, если машине это действительно нужно
var _work := {}                     # sid -> прогресс 0..1
var _tire_progress: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _tire_done: Array[bool] = [false, false, false, false]
var _head_meshes: Array[Node3D] = []      # фары (у моделей — декали грязи на передке)
var _head_clean: Material
var _top_y := 0.9
var _hood_x := 0.9
var _attention := 0.0
var _unfinished_warned := false
var bill := {}                      # счёт, который водитель оплачивает на кассе
var _service_lines: Array = []      # выполненные услуги: [название, цена]
var driver: Node = null
var _kenney := false                # модель из Kenney Car Kit


## Профили кузовов (вид сбоку, от низа задка через крышу к низу передка) и остекления.
const PROFILES := {
	0: {  # седан
		"length": 4.5, "width": 1.8, "wheel_r": 0.34, "hood_x": 1.1, "hood_y": 0.88,
		"body": [Vector2(-2.25, 0.32), Vector2(-2.3, 0.55), Vector2(-2.27, 0.78), Vector2(-2.05, 0.88), Vector2(-1.25, 0.92),
			Vector2(1.05, 0.9), Vector2(2.05, 0.82), Vector2(2.28, 0.7), Vector2(2.3, 0.5), Vector2(2.25, 0.32)],
		"glass": [Vector2(-1.45, 0.88), Vector2(-0.85, 1.38), Vector2(0.2, 1.4), Vector2(1.15, 0.87)],
	},
	1: {  # хэтчбек
		"length": 3.9, "width": 1.75, "wheel_r": 0.33, "hood_x": 0.85, "hood_y": 0.9,
		"body": [Vector2(-1.95, 0.32), Vector2(-2.0, 0.55), Vector2(-1.98, 0.85), Vector2(-1.85, 0.96), Vector2(0.8, 0.94),
			Vector2(1.75, 0.82), Vector2(1.98, 0.7), Vector2(2.0, 0.5), Vector2(1.95, 0.32)],
		"glass": [Vector2(-1.88, 0.93), Vector2(-1.72, 1.45), Vector2(-0.1, 1.48), Vector2(0.88, 0.91)],
	},
	2: {  # внедорожник
		"length": 4.75, "width": 1.95, "wheel_r": 0.41, "hood_x": 1.25, "hood_y": 1.08,
		"body": [Vector2(-2.37, 0.4), Vector2(-2.42, 0.62), Vector2(-2.4, 1.02), Vector2(-2.25, 1.12), Vector2(1.2, 1.12),
			Vector2(2.2, 1.02), Vector2(2.4, 0.9), Vector2(2.42, 0.62), Vector2(2.37, 0.4)],
		"glass": [Vector2(-2.27, 1.1), Vector2(-2.15, 1.75), Vector2(0.5, 1.78), Vector2(1.28, 1.1)],
	},
}


func build(kind := -1) -> void:
	add_to_group("cars")
	collision_layer = 1
	collision_mask = 0
	sync_to_physics = false
	if kind < 0 and CP.available():
		_build_pack()
		return
	if kind < 0 and KC.available():
		_build_kenney()
		return
	if kind < 0:
		kind = randi() % 3
	var prof: Dictionary = PROFILES[kind]
	length = prof.length
	width = prof.width
	var wheel_r: float = prof.wheel_r
	var wheel_x := length * 0.5 - 0.8
	_capacity_extra = randf_range(4.0, 20.0)

	var color: Color = COLORS[randi() % COLORS.size()]
	var paint := B.paint(color)
	var dark := B.mat(Color(0.05, 0.05, 0.06), 0.7)
	var chrome := B.mat(Color(0.8, 0.8, 0.82), 0.15, 1.0)
	var trim := B.mat(Color(0.08, 0.08, 0.09), 0.45, 0.2)

	# Кузов: профиль сверху + низ с вырезами колёсных арок.
	var top: Array = prof.body
	var bottom_y: float = top[0].y
	var outline := PackedVector2Array()
	for p in top:
		outline.append(p)
	var arch_r := wheel_r + 0.07
	for wx in [wheel_x, -wheel_x]:
		var a0 := asin(clampf((bottom_y - wheel_r) / arch_r, -1.0, 1.0))
		for s in range(9):
			var a := lerpf(a0, PI - a0, float(s) / 8.0)
			outline.append(Vector2(wx + arch_r * cos(a), wheel_r + arch_r * sin(a)))
	var body := B.extrude_profile(outline, width, 0.07, paint)
	add_child(body)
	# Днище (видно сквозь арки) и остекление.
	B.box(self, Vector3(length - 0.4, 0.3, width - 0.5), Vector3(0, bottom_y + 0.12, 0), dark)
	var glass_pts := PackedVector2Array(prof.glass)
	var glass := B.extrude_profile(glass_pts, width - 0.14, 0.06, B.glass())
	add_child(glass)
	# Крыша и стойки.
	var g: Array = prof.glass
	var roof_len: float = g[2].x - g[1].x
	B.box(self, Vector3(roof_len + 0.05, 0.05, width - 0.16), Vector3((g[1].x + g[2].x) * 0.5, g[2].y + 0.01, 0), paint)
	for zs in [-1.0, 1.0]:
		var z: float = zs * (width * 0.5 - 0.1)
		for pair in [[g[0], g[1]], [g[2], g[3]]]:
			var pillar := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(0.07, 1.0, 0.05)
			pillar.mesh = pm
			pillar.material_override = paint
			add_child(pillar)
			var a3 := Vector3(pair[0].x, pair[0].y, z)
			var b3 := Vector3(pair[1].x, pair[1].y, z)
			pillar.transform = _segment_transform(a3, b3)
		# Средняя стойка и молдинг двери.
		var mid_x: float = lerpf(g[0].x, g[3].x, 0.48)
		B.box(self, Vector3(0.08, g[1].y - g[0].y, 0.05), Vector3(mid_x, (g[0].y + g[1].y) * 0.5, z), trim)
		B.box(self, Vector3(length * 0.55, 0.025, 0.02), Vector3(0.1, bottom_y + 0.28, zs * (width * 0.5 + 0.002)), trim)
		B.box(self, Vector3(0.012, 0.5, 0.02), Vector3(mid_x, (bottom_y + prof.hood_y) * 0.5, zs * (width * 0.5 + 0.002)), trim)
		B.box(self, Vector3(0.12, 0.03, 0.03), Vector3(mid_x + 0.35, prof.hood_y - 0.12, zs * (width * 0.5 + 0.01)), chrome)
		B.box(self, Vector3(0.12, 0.03, 0.03), Vector3(mid_x - 0.75, prof.hood_y - 0.12, zs * (width * 0.5 + 0.01)), chrome)
		# Зеркала.
		B.box(self, Vector3(0.14, 0.11, 0.16), Vector3(g[3].x - 0.25, prof.hood_y + 0.12, zs * (width * 0.5 + 0.06)), paint)

	# Фары, фонари, решётка, номера.
	var head := B.mat(Color(1, 1, 0.95), 0.1, 0.0, Color(1.0, 0.95, 0.85), 3.0)
	var tail := B.mat(Color(0.6, 0.0, 0.0), 0.2, 0.0, Color(1.0, 0.05, 0.02), 2.5)
	_head_clean = head
	_top_y = prof.hood_y
	_hood_x = prof.hood_x
	var light_y: float = bottom_y + (float(prof.hood_y) - bottom_y) * 0.62
	var front_x := length * 0.5 + 0.04
	for zs in [-1, 1]:
		_head_meshes.append(B.box(self, Vector3(0.05, 0.11, 0.36), Vector3(front_x, light_y, zs * (width * 0.5 - 0.3)), head))
		B.box(self, Vector3(0.05, 0.1, 0.4), Vector3(-front_x, light_y + 0.04, zs * (width * 0.5 - 0.28)), tail)
	B.box(self, Vector3(0.04, 0.14, width * 0.36), Vector3(front_x, light_y - 0.02, 0), dark)
	B.box(self, Vector3(0.05, 0.12, 0.5), Vector3(front_x - 0.01, bottom_y + 0.12, 0), B.mat(Color(0.95, 0.95, 0.95), 0.5))
	B.box(self, Vector3(0.05, 0.12, 0.5), Vector3(-front_x + 0.01, bottom_y + 0.2, 0), B.mat(Color(0.95, 0.95, 0.95), 0.5))

	# Колёса: шина, диск, спицы, колпак.
	var tire := B.mat(Color(0.035, 0.035, 0.035), 0.85)
	for xs in [-1, 1]:
		for zs in [-1, 1]:
			var pivot := Node3D.new()
			pivot.position = Vector3(xs * wheel_x, wheel_r, zs * (width * 0.5 - 0.17))
			add_child(pivot)
			var t := B.cylinder(pivot, wheel_r, 0.24, Vector3.ZERO, tire, 24)
			t.rotation.x = PI * 0.5
			var rim := B.cylinder(pivot, wheel_r * 0.62, 0.245, Vector3.ZERO, B.mat(Color(0.25, 0.25, 0.27), 0.4, 0.8), 20)
			rim.rotation.x = PI * 0.5
			for k in range(5):
				var spoke := B.box(pivot, Vector3(wheel_r * 1.1, 0.05, 0.02), Vector3(0, 0, zs * 0.125), chrome)
				spoke.rotation.z = k * TAU / 5.0
			var hub := B.cylinder(pivot, 0.06, 0.03, Vector3(0, 0, zs * 0.13), chrome, 12)
			hub.rotation.x = PI * 0.5
			_wheels.append(pivot)
	var top_y: float = g[2].y
	B.collider_box(self, Vector3(length, top_y - bottom_y, width), Vector3(0, (top_y + bottom_y) * 0.5, 0))

	_headlight = SpotLight3D.new()
	_headlight.position = Vector3(length * 0.5 + 0.1, light_y, 0)
	_headlight.rotation = Vector3(0, -PI * 0.5, 0)
	_headlight.rotate_object_local(Vector3.RIGHT, -0.12)
	_headlight.spot_range = 22.0
	_headlight.spot_angle = 32.0
	_headlight.light_color = Color(1.0, 0.95, 0.85)
	_headlight.light_energy = 0.0
	add_child(_headlight)

	# Лючок бензобака (сторону выставим при назначении колонки).
	_cap = Node3D.new()
	add_child(_cap)
	_cap.set_meta("top_y", prof.hood_y)
	_cap.set_meta("body_y", light_y)
	_cap.set_meta("x", -wheel_x + arch_r + 0.2)
	_add_engine_fx("engine", -12.0, Vector3(-length * 0.5 - 0.05, bottom_y + 0.08, width * 0.3))


func _add_engine_fx(sound: String, volume: float, exhaust_pos: Vector3) -> void:
	_engine = Sfx.make_3d(self, sound, volume, 5.0)
	_engine.position = Vector3(length * 0.3, 0.6, 0)
	_exhaust = CPUParticles3D.new()
	_exhaust.position = exhaust_pos
	_exhaust.amount = 14
	_exhaust.lifetime = 1.4
	_exhaust.direction = Vector3(-1, 0.4, 0)
	_exhaust.spread = 20.0
	_exhaust.initial_velocity_min = 0.4
	_exhaust.initial_velocity_max = 0.9
	_exhaust.gravity = Vector3(0, 0.35, 0)
	_exhaust.scale_amount_min = 0.12
	_exhaust.scale_amount_max = 0.25
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 1.6))
	_exhaust.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.55, 0.55, 0.55, 0.35))
	ramp.set_color(1, Color(0.7, 0.7, 0.7, 0.0))
	_exhaust.color_ramp = ramp
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 8
	sm.rings = 4
	var pm := StandardMaterial3D.new()
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.vertex_color_use_as_albedo = true
	sm.material = pm
	_exhaust.mesh = sm
	_exhaust.local_coords = false
	_exhaust.emitting = false
	add_child(_exhaust)


func _build_pack(index := -1) -> void:
	## Машина из пака Comrade1280 (CC-BY-4.0).
	_kenney = true
	_capacity_extra = randf_range(4.0, 20.0)
	var made := CP.create(index)
	var holder: Node3D = made.node
	add_child(holder)
	var wheels: Array[Node3D] = made.wheels
	var box := KC.aabb_in(holder, self)
	_finish_model(box, wheels)


## Колесо модели вращается вокруг своего центра: у некоторых моделей точка узла колеса стоит
## не в центре, и при вращении колесо «улетает» по кругу. Вставляем опору ровно в центр колеса.
func _pivot_wheel(w: Node3D) -> Node3D:
	var bb: AABB = KC.aabb_in(w, self)
	var pivot := Node3D.new()
	pivot.name = "WheelPivot"
	w.get_parent().add_child(pivot)
	pivot.global_transform = Transform3D(global_basis.orthonormalized(), to_global(bb.get_center()))
	w.reparent(pivot, true)
	pivot.set_meta("k", true)
	return pivot


func _finish_model(box: AABB, wheels: Array[Node3D]) -> void:
	## Общая часть для готовых моделей: габариты, колёса, фары, лючок, коллизия, звук.
	length = box.size.x
	width = box.size.z
	var height := box.size.y
	for w in wheels:
		_wheels.append(_pivot_wheel(w))
	var rear_x := -length * 0.3
	for w in _wheels:
		rear_x = minf(rear_x, to_local(w.global_position).x)
	_top_y = height * 0.62
	_hood_x = length * 0.18
	var light_y := height * 0.42
	_head_clean = B.mat(Color(1, 1, 0.95), 0.1, 0.0, Color(1.0, 0.95, 0.85), 2.0)
	for zs in [-1, 1]:
		_head_meshes.append(_dirt_decal(Vector3(length * 0.5 - 0.15, height * 0.5, zs * (width * 0.5 - 0.35))))
	B.collider_box(self, Vector3(length, height * 0.92, width), Vector3(0, height * 0.46, 0))
	_headlight = SpotLight3D.new()
	_headlight.position = Vector3(length * 0.5 + 0.1, light_y, 0)
	_headlight.rotation = Vector3(0, -PI * 0.5, 0)
	_headlight.rotate_object_local(Vector3.RIGHT, -0.12)
	_headlight.spot_range = 22.0
	_headlight.spot_angle = 32.0
	_headlight.light_color = Color(1.0, 0.95, 0.85)
	_headlight.light_energy = 0.0
	add_child(_headlight)
	_cap = Node3D.new()
	add_child(_cap)
	_cap.set_meta("top_y", _top_y)
	_cap.set_meta("body_y", height * 0.5)
	_cap.set_meta("x", rear_x + 0.2)
	_add_engine_fx("engine", -12.0, Vector3(-length * 0.5 - 0.05, 0.3, width * 0.3))


func _build_kenney() -> void:
	_kenney = true
	_capacity_extra = randf_range(4.0, 20.0)
	var model_name := KC.pick()
	var holder := Node3D.new()
	add_child(holder)
	var inst := KC.instantiate(model_name)
	holder.add_child(inst)
	# Разворачиваем модель передом к +X (по передним колёсам).
	var box := KC.aabb_in(inst, self)
	var along_x := box.size.x >= box.size.z
	var wheels := KC.find_wheels(inst)
	var front_sign := 1.0
	var center := box.get_center()
	for w in wheels:
		if String(w.name).to_lower().contains("front"):
			var fp := to_local(w.global_position)
			var d := (fp.x - center.x) if along_x else (fp.z - center.z)
			if absf(d) > 0.01:
				front_sign = signf(d)
			break
	if along_x:
		holder.rotation.y = 0.0 if front_sign > 0.0 else PI
	else:
		holder.rotation.y = PI * 0.5 if front_sign > 0.0 else -PI * 0.5
	var len0 := maxf(box.size.x, box.size.z)
	holder.scale = Vector3.ONE * (KC.target_length(model_name) * randf_range(0.96, 1.04) / maxf(len0, 0.01))
	box = KC.aabb_in(inst, self)
	holder.position -= Vector3(box.get_center().x, box.position.y, box.get_center().z)
	box = KC.aabb_in(inst, self)
	length = box.size.x
	width = box.size.z
	var height := box.size.y
	for w in wheels:
		w.set_meta("k", true)
		_wheels.append(w)
	var rear_x := -length * 0.3
	for w in wheels:
		rear_x = minf(rear_x, to_local(w.global_position).x)
	_top_y = height * 0.62
	_hood_x = length * 0.18
	var light_y := height * 0.42
	# Накладки фар видны, только когда фары грязные.
	_head_clean = B.mat(Color(1, 1, 0.95), 0.1, 0.0, Color(1.0, 0.95, 0.85), 2.0)
	for zs in [-1, 1]:
		_head_meshes.append(_dirt_decal(Vector3(length * 0.5 - 0.15, height * 0.5, zs * (width * 0.5 - 0.35))))
	B.collider_box(self, Vector3(length, height * 0.92, width), Vector3(0, height * 0.46, 0))
	_headlight = SpotLight3D.new()
	_headlight.position = Vector3(length * 0.5 + 0.1, light_y, 0)
	_headlight.rotation = Vector3(0, -PI * 0.5, 0)
	_headlight.rotate_object_local(Vector3.RIGHT, -0.12)
	_headlight.spot_range = 22.0
	_headlight.spot_angle = 32.0
	_headlight.light_color = Color(1.0, 0.95, 0.85)
	_headlight.light_energy = 0.0
	add_child(_headlight)
	_cap = Node3D.new()
	add_child(_cap)
	_cap.set_meta("top_y", _top_y)
	_cap.set_meta("body_y", height * 0.5)
	_cap.set_meta("x", rear_x + 0.2)
	_add_engine_fx("engine", -12.0, Vector3(-length * 0.5 - 0.05, 0.3, width * 0.3))


static var _dirt_tex: Texture2D = null


func _dirt_decal(pos: Vector3) -> Decal:
	## Пятно грязи на фаре: декаль проецируется на передок модели снаружи внутрь (по -X).
	if _dirt_tex == null:
		var n := FastNoiseLite.new()
		n.frequency = 0.08
		n.fractal_octaves = 4
		var g := Gradient.new()
		g.set_color(0, Color(0.28, 0.2, 0.11, 0.35))
		g.set_color(1, Color(0.22, 0.16, 0.08, 1.0))
		g.add_point(0.4, Color(0.26, 0.19, 0.1, 0.85))
		var t := NoiseTexture2D.new()
		t.width = 128
		t.height = 128
		t.noise = n
		t.color_ramp = g
		_dirt_tex = t
	var d := Decal.new()
	d.texture_albedo = _dirt_tex
	d.size = Vector3(0.34, 0.7, 0.55)       # высота пятна, глубина проекции, ширина
	d.position = pos
	d.rotation.z = -PI * 0.5               # проекция вдоль -X (в передок)
	d.upper_fade = 0.0
	d.lower_fade = 0.0
	d.visible = false
	add_child(d)
	return d


func _segment_transform(a: Vector3, b: Vector3) -> Transform3D:
	var d := b - a
	var y := d.normalized()
	var x := Vector3.BACK.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Transform3D(Basis(x, y * d.length(), z), (a + b) * 0.5)

func _place_cap(side_sign: int) -> void:
	var x: float = _cap.get_meta("x")
	var y: float = _cap.get_meta("body_y") + 0.05
	var flap := B.cylinder(self, 0.08, 0.02, Vector3(x, y, side_sign * (width * 0.5 + 0.005)), B.mat(Color(0.1, 0.1, 0.1), 0.5))
	flap.rotation.x = PI * 0.5
	_cap.position = Vector3(x, y + 0.02, side_sign * (width * 0.5 + 0.2))
	_cap.basis = Basis.from_euler(Vector3(-0.35, 0.0 if side_sign > 0 else PI, 0))


# --- Настройка маршрута ---

func setup_traffic(points: Array) -> void:
	state = State.PASSING
	max_speed = randf_range(11.0, 16.0)
	speed = max_speed
	_set_path(points)


func setup_customer(main_node: Node, slot_info: Dictionary, points: Array) -> void:
	main = main_node
	slot = slot_info
	state = State.DRIVING_IN
	max_speed = 10.0
	speed = max_speed
	_place_cap(-int(slot.side))
	if not has_request:
		make_request()
	_set_path(points)
	_label = B.label3d(self, "", Vector3(0, 2.6, 0), 56, Color.WHITE, 0.005)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.outline_size = 18
	_label.outline_modulate = Color(0, 0, 0, 0.85)
	_label.no_depth_test = true
	_label.visible = false
	_label.layers = 0          # сама надпись не рисуется: вместо неё плашка (world_tags), visible — «показывать ли»
	if main.get("tags") != null:
		main.tags.register(self, _tag_height())


func _tag_height() -> float:
	return clampf(_top_y / 0.62 + 0.55, 1.9, 4.2)


## Плашка над машиной клиента (см. world_tags.gd).
func tag_info() -> Dictionary:
	if _label == null or not _label.visible or state == State.LEAVING or state == State.PASSING:
		return {}
	if state == State.PAYING:
		return {"title": "Водитель на кассе", "value": Game.money_text(bill.get("total", 0.0)), "accent": Color(0.55, 0.75, 1.0),
			"sub": "машина ждёт оплаты", "max_dist": 28.0}
	var chips: Array = []
	for sid in wishes:
		var txt: String = Game.services[sid].short
		if sid == "tires" and not done.get(sid, false):
			txt += " %d/4" % _tire_done.count(true)
		chips.append([txt, done.get(sid, false)])
	var sub := "ждёт заправщика"
	if _claimed_by_other(null):
		sub = "обслуживает %s" % claimed_by.display_name()
	elif state == State.WAITING:
		sub = "колонка %d · ждёт заправку" % slot.pump.pump_number
	if state == State.FUELING:
		sub = "залито %.1f из %.0f л" % [poured, request_litres]
	return {"title": request_text(), "accent": Game.fuel_color(request_fuel), "sub": sub, "chips": chips,
		"bar": clampf(patience / MAX_PATIENCE, 0.0, 1.0), "max_dist": 32.0}


func make_request() -> void:
	has_request = true
	var roll := randf()
	if length > 4.6:
		request_fuel = "dt" if roll < 0.55 else "95"
	else:
		request_fuel = "92" if roll < 0.45 else ("95" if roll < 0.9 else "dt")
	if randf() < 0.35:
		request_money = [500.0, 1000.0, 1000.0, 1500.0, 2000.0][randi() % 5]
		request_litres = request_money / Game.fuel_price(request_fuel)
	else:
		request_money = 0.0
		request_litres = float(randi_range(2, 10) * 5)
	# Доп. услуги: что нужно машине и что клиент попросит сам.
	for sid in Game.service_order:
		var chance: float = Game.services[sid].chance
		if randf() < chance * minf(1.0, Game.service_appeal(sid)):
			wishes.append(sid)
			needs[sid] = true
		elif randf() < 0.35:
			needs[sid] = true
	_apply_need_visuals()


func _apply_need_visuals() -> void:
	# Грязные фары визуально не показываем (по просьбе игрока) — только просьба клиента.
	if needs.get("tires", false):
		# Одно колесо заметно приспущено — подсказка, что стоит предложить подкачку.
		var w: Node3D = _wheels[randi() % _wheels.size()]
		w.global_position.y -= 0.04   # масштаб колеса не трогаем: у моделей из пака он не равен 1
		w.set_meta("flat", true)


func services_text() -> String:
	if wishes.is_empty():
		return ""
	var parts := PackedStringArray()
	for sid in wishes:
		var s: String = Game.services[sid].short
		if done.get(sid, false):
			s += " (готово)"
		elif sid == "tires":
			s += " %d/4" % _tire_done.count(true)
		parts.append(s)
	return "+ " + ", ".join(parts)


func unfinished_services() -> Array[String]:
	var out: Array[String] = []
	for sid in wishes:
		if not done.get(sid, false):
			out.append(sid)
	return out


func request_text() -> String:
	if request_money > 0.0:
		return "%s на %s" % [Game.fuel_name(request_fuel), Game.money_text(request_money)]
	return "%s, %d л" % [Game.fuel_name(request_fuel), int(request_litres)]


func _set_path(points: Array) -> void:
	path = B.catmull_path(points, 1.0)
	path_i = 1
	global_position = path[0]
	_cum = PackedFloat32Array()
	var total := 0.0
	_cum.append(0.0)
	for i in range(1, path.size()):
		total += path[i - 1].distance_to(path[i])
		_cum.append(total)
	if path.size() > 1:
		var d := path[1] - path[0]
		rotation.y = atan2(-d.z, d.x)


# --- Движение ---

func _physics_process(delta: float) -> void:
	match state:
		State.PASSING, State.DRIVING_IN, State.LEAVING:
			_drive(delta)
		State.WAITING, State.FUELING:
			_wait(delta)
	_update_label()


func _process(_delta: float) -> void:
	if _engine != null:
		var running := state == State.PASSING or state == State.DRIVING_IN or state == State.LEAVING
		if running != _engine.playing:
			if running:
				_engine.play(randf() * 0.9)
			else:
				_engine.stop()
		_engine.pitch_scale = clampf(0.75 + speed / 14.0, 0.7, 1.6)
		_exhaust.emitting = running
	if Engine.get_process_frames() % 30 == 0:
		var h := Game.time_minutes / 60.0
		var night := h < 7.5 or h > 19.5
		_headlight.light_energy = 2.5 if (night and state != State.WAITING and state != State.FUELING and state != State.PAYING) else 0.0
		_headlight.visible = _headlight.light_energy > 0.0   # выключенный свет не тратит время рендера


func _remaining() -> float:
	if path_i >= path.size():
		return 0.0
	return global_position.distance_to(path[path_i]) + _cum[_cum.size() - 1] - _cum[path_i]


func _drive(delta: float) -> void:
	if path_i >= path.size():
		_on_path_end()
		return
	var desired := max_speed
	if state == State.DRIVING_IN:
		desired = minf(max_speed, _remaining() * 0.8 + 0.6)
	if _blocked_by_player():
		desired = 0.0          # перед игроком стоим всегда, без обхода
		_blocked_time = 0.0
	elif _ghost_time > 0.0:
		_ghost_time -= delta
	elif _blocked_by_car():
		desired = 0.0
		_blocked_time += delta
		if _blocked_time > 5.0:
			_ghost_time = 2.0   # защита от взаимной блокировки
			_blocked_time = 0.0
	else:
		_blocked_time = 0.0
	var accel := 3.5 if desired > speed else 9.0
	speed = move_toward(speed, desired, accel * delta)

	var step := speed * delta
	while step > 0.0 and path_i < path.size():
		var target := path[path_i]
		var d := target - global_position
		d.y = 0.0
		var l := d.length()
		if l <= step:
			global_position = Vector3(target.x, 0.0, target.z)
			step -= l
			path_i += 1
		else:
			global_position += d / l * step
			step = 0.0
	if path_i < path.size():
		var ahead := path[mini(path_i + 1, path.size() - 1)] - global_position
		ahead.y = 0.0
		if ahead.length() > 0.2:
			var target_yaw := atan2(-ahead.z, ahead.x)
			rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * 5.0, 0.0, 1.0))
	elif state == State.DRIVING_IN and slot.has("dir"):
		rotation.y = atan2(-slot.dir.z, slot.dir.x)
	for w in _wheels:
		if w.has_meta("k"):
			w.global_rotate(global_basis.z.normalized(), -speed * delta / 0.36)
		else:
			w.rotate_z(-speed * delta / 0.36)


func _is_blocked() -> bool:
	return _blocked_by_car() or _blocked_by_player()


func _blocked_by_player() -> bool:
	## Игрок впереди с учётом тормозного пути на текущей скорости.
	var fwd := Vector3(cos(rotation.y), 0.0, -sin(rotation.y))
	var reach := length * 0.5 + 2.0 + speed * speed / 14.0
	for p in get_tree().get_nodes_in_group("player"):
		var to: Vector3 = p.global_position - global_position
		to.y = 0.0
		var along := fwd.dot(to)
		var lateral := (to - fwd * along).length()
		if along > length * 0.15 and along < reach and lateral < width * 0.5 + 0.6:
			return true
	return false


func _blocked_by_car() -> bool:
	var fwd := Vector3(cos(rotation.y), 0.0, -sin(rotation.y))
	for c in get_tree().get_nodes_in_group("cars"):
		if c == self:
			continue
		var to: Vector3 = c.global_position - global_position
		to.y = 0.0
		if to.length() > maxf(8.0, length * 0.5 + 3.0 + speed * speed / 14.0):
			continue
		var along := fwd.dot(to)
		var lateral := (to - fwd * along).length()
		if along > 0.5 and lateral < 2.2:
			return true
	return false


func _on_path_end() -> void:
	match state:
		State.DRIVING_IN:
			state = State.WAITING
			speed = 0.0
			patience = MAX_PATIENCE
			_label.visible = true
		_:
			queue_free()


# --- Ожидание и заправка ---

func _wait(delta: float) -> void:
	_attention = maxf(0.0, _attention - delta)
	var drain := 0.3 if (state == State.FUELING or _attention > 0.0) else 1.0
	patience -= delta * drain
	if patience <= 0.0:
		_give_up()


func _update_label() -> void:
	if _label == null or not _label.visible:
		return
	if state == State.PAYING:
		_label.text = "Водитель на кассе\n%s" % Game.money_text(bill.get("total", 0.0))
		_label.modulate = Color(0.85, 0.9, 1.0)
		return
	var ratio := clampf(patience / MAX_PATIENCE, 0.0, 1.0)
	var bars := int(ceil(ratio * 10.0))
	var bar := "■".repeat(bars) + "□".repeat(10 - bars)
	var text := request_text()
	var st := services_text()
	if st != "":
		text += "\n" + st
	text += "\n" + bar
	if state == State.FUELING:
		text += "\nзалито %.1f л" % poured
	_label.text = text
	_label.modulate = Color(1.0, 0.35, 0.3).lerp(Color(0.55, 1.0, 0.6), ratio)


func _claimed_by_other(who: Node) -> bool:
	return claimed_by != null and is_instance_valid(claimed_by) and claimed_by != who


func get_interaction_prompt(player: Node) -> String:
	if _claimed_by_other(player) and (state == State.WAITING or state == State.FUELING):
		return "Клиента обслуживает %s" % claimed_by.display_name()
	if player.held_tool != null and (state == State.WAITING or state == State.FUELING):
		return _tool_prompt(player)
	match state:
		State.PAYING:
			return "Водитель ушёл платить на кассу (%s)" % Game.money_text(bill.get("total", 0.0))
		State.WAITING:
			var held: Node = player.held_nozzle
			if held == null:
				var extra := ""
				if not wishes.is_empty():
					extra = "   Услуги: " + services_text().trim_prefix("+ ")
				return "Клиент просит: %s — возьмите пистолет на колонке %d%s   [F] Предложить услугу" % [request_text(), slot.pump.pump_number, extra]
			if held.pump != slot.pump or held.side != slot.side:
				return "Шланг этого пистолета сюда не дотянется"
			return "[E] Вставить пистолет %s в бак   (клиент просит: %s)" % [held.fuel_name(), request_text()]
		State.FUELING:
			if player.held_nozzle != null:
				return "Руки заняты другим пистолетом"
			return "[ЛКМ] Лить   [ПКМ] Лить медленно   [E] Вынуть пистолет   [F] Предложить услугу      %.1f / %.1f л" % [poured, request_litres]
	return ""


# --- Доп. услуги: работа инструментом ---

func _tool_prompt(player: Node) -> String:
	var sid: String = player.held_tool.kind
	var sname := Game.service_name(sid)
	if not wishes.has(sid):
		if offered.get(sid, false):
			return "Клиент отказался от услуги «%s»" % sname
		return "[F] Предложить: «%s» за %s" % [sname, Game.money_text(Game.service_price(sid))]
	if done.get(sid, false):
		return "«%s» уже сделано" % sname
	var why := Game.can_do_service(sid)
	if why != "":
		return "Нельзя: " + why
	var zone := _zone_at(sid, player.look_point)
	if zone < 0:
		match sid:
			"lights":
				return "Наведитесь на фары (перед машины)"
			"washer":
				return "Наведитесь на капот, чтобы залить омывайку"
			"tires":
				return "Наведитесь на колесо (готово %d из 4)" % _tire_done.count(true)
	var pct := 0.0
	if sid == "tires":
		if _tire_done[zone]:
			return "Это колесо уже подкачано (готово %d из 4)" % _tire_done.count(true)
		pct = _tire_progress[zone]
	else:
		pct = float(_work.get(sid, 0.0))
	var action := {"lights": "Протирать фары", "washer": "Заливать омывайку", "tires": "Подкачивать колесо"}
	return "[ЛКМ] %s   %d%%" % [action[sid], int(pct * 100.0)]


## Какая зона машины под прицелом для этой услуги: -1 — не та, 0 — подходит, для шин — номер колеса.
func _zone_at(sid: String, world_point: Vector3) -> int:
	var p := to_local(world_point)
	match sid:
		"lights":
			return 0 if p.x > length * 0.5 - 0.3 else -1
		"washer":
			return 0 if (p.x > _hood_x - 0.1 and p.y > _top_y - 0.2) else -1
		"tires":
			var best := -1
			var best_d := 0.7
			for i in range(_wheels.size()):
				var d := p.distance_to(to_local(_wheels[i].global_position))
				if d < best_d:
					best_d = d
					best = i
			return best
	return -1


func use_tool(player: Node, delta: float) -> bool:
	if _claimed_by_other(player):
		return false
	if state != State.WAITING and state != State.FUELING:
		return false
	var sid: String = player.held_tool.kind
	if not wishes.has(sid) or done.get(sid, false) or Game.can_do_service(sid) != "":
		return false
	var zone := _zone_at(sid, player.look_point)
	if zone < 0:
		return false
	_attention = 1.0
	var seconds: float = Game.services[sid].seconds
	if sid == "tires":
		if _tire_done[zone]:
			return false
		_tire_progress[zone] = minf(1.0, _tire_progress[zone] + delta / seconds)
		player.work_progress = _tire_progress[zone]
		if _tire_progress[zone] >= 1.0:
			_tire_done[zone] = true
			var w: Node3D = _wheels[zone]
			if w.has_meta("flat"):
				w.global_position.y += 0.04
				w.remove_meta("flat")
			if _tire_done.count(true) == 4:
				_complete_service(sid)
			else:
				Game.say("Колесо подкачано (%d из 4)" % _tire_done.count(true), Game.COLOR_INFO)
		return true
	var prog: float = minf(1.0, float(_work.get(sid, 0.0)) + delta / seconds)
	_work[sid] = prog
	player.work_progress = prog
	if prog >= 1.0:
		_complete_service(sid)
	return true


func _complete_service(sid: String) -> void:
	done[sid] = true
	if sid == "lights":
		for m in _head_meshes:
			if m is MeshInstance3D:
				(m as MeshInstance3D).material_override = _head_clean
			if _kenney:
				m.visible = false
	var price := Game.register_service(sid)
	_service_lines.append([String(Game.services[sid].short).capitalize(), price])
	Game.change_reputation(0.5)
	Game.say("Услуга «%s» выполнена: %s к оплате на кассе" % [Game.service_name(sid), Game.money_text(price)], Game.COLOR_GOOD)


## Предложить клиенту услугу [F]: инструмент в руке — эту услугу, иначе следующую по списку.
func offer_service(player: Node) -> void:
	if _claimed_by_other(player):
		return
	if state != State.WAITING and state != State.FUELING:
		return
	var sid := ""
	if player.held_tool != null:
		sid = player.held_tool.kind
		if wishes.has(sid) or offered.get(sid, false):
			return
	else:
		for s in Game.service_order:
			if not wishes.has(s) and not offered.get(s, false):
				sid = s
				break
	if sid == "":
		Game.say("Этому клиенту больше нечего предложить", Game.COLOR_INFO)
		return
	offered[sid] = true
	var base := 0.75 if needs.get(sid, false) else 0.15
	var chance := base * Game.service_appeal(sid) * (0.7 + Game.reputation / 170.0)
	var sname := Game.service_name(sid)
	if randf() < chance:
		wishes.append(sid)
		patience = minf(MAX_PATIENCE, patience + 8.0)
		Game.say("Клиент: «Да, давайте!» — %s за %s" % [sname.to_lower(), Game.money_text(Game.service_price(sid))], Game.COLOR_GOOD)
	else:
		patience -= 4.0
		var reply := "«Дорого, не надо»" if Game.service_appeal(sid) < 0.7 else "«Нет, спасибо»"
		Game.say("Предложили «%s». Клиент: %s" % [sname.to_lower(), reply], Game.COLOR_WARN)


func interact(player: Node) -> void:
	if _claimed_by_other(player):
		return
	match state:
		State.WAITING:
			var held: Node = player.held_nozzle
			if held != null and held.pump == slot.pump and held.side == slot.side:
				nozzle = held
				poured_fuel = held.fuel_id
				state = State.FUELING
				held.insert_into(self, _cap)
				slot.pump.show_fueling(slot.side, poured_fuel, poured)
		State.FUELING:
			if player.held_tool != null:
				Game.say("Сначала положите инструмент [Q]", Game.COLOR_WARN)
				return
			if player.held_nozzle == null and nozzle != null:
				var left := unfinished_services()
				if poured > 0.05 and not left.is_empty() and not _unfinished_warned:
					_unfinished_warned = true
					var names := PackedStringArray()
					for sid in left:
						names.append(Game.services[sid].short)
					Game.say("Клиент ещё ждёт: %s. Нажмите E ещё раз, чтобы отпустить его без этого" % ", ".join(names), Game.COLOR_WARN)
					return
				nozzle.pick_up(player)


func pour(_player: Node, litres: float) -> bool:
	if _claimed_by_other(_player):
		return false
	if state != State.FUELING or nozzle == null:
		return false
	var room := request_litres + _capacity_extra - poured
	if room <= 0.0:
		if not _full_warned:
			_full_warned = true
			Game.say("Бак полон, пистолет отсёк подачу", Game.COLOR_WARN)
		return false
	var got := Game.take_fuel(poured_fuel, minf(litres, room))
	if got <= 0.0:
		return false
	poured += got
	slot.pump.show_fueling(slot.side, poured_fuel, poured)
	return true


func on_nozzle_removed(_n: Node) -> void:
	nozzle = null
	if state != State.FUELING:
		return
	if poured < 0.05:
		state = State.WAITING
		return
	_settle()


func _settle() -> void:
	var price := Game.fuel_price(poured_fuel)
	if poured_fuel != request_fuel:
		Game.change_reputation(-8.0)
		Game.register_lost_customer()
		Game.say("Залили %s вместо %s! Клиент в ярости и уехал без оплаты" % [Game.fuel_name(poured_fuel), Game.fuel_name(request_fuel)], Game.COLOR_BAD)
		_leave()
		return
	var paid_litres := minf(poured, request_litres)
	var revenue := paid_litres * price
	var tip := 0.0
	var diff := poured - request_litres
	if diff > 0.5:
		Game.change_reputation(-1.0)
		Game.say("Перелив %.1f л: за лишнее клиент не платит. +%s" % [diff, Game.money_text(revenue)], Game.COLOR_WARN)
	elif diff < -0.5:
		Game.change_reputation(-1.5)
		Game.say("Недолив %.1f л, клиент недоволен. +%s" % [-diff, Game.money_text(revenue)], Game.COLOR_WARN)
	else:
		var ratio := clampf(patience / MAX_PATIENCE, 0.0, 1.0)
		tip = roundf(revenue * (0.01 + 0.04 * ratio))
		Game.change_reputation(1.0 + 2.0 * ratio)
		Game.say("Точно! Клиент доволен и идёт на кассу: %s" % Game.money_text(revenue), Game.COLOR_GOOD)
	var ratio_to_market: float = price / float(Game.fuels[poured_fuel].market)
	if ratio_to_market > 1.08:
		Game.change_reputation(-0.7)
		Game.say("Клиент ворчит: «Дороговато у вас»", Game.COLOR_WARN)
	elif ratio_to_market < 0.97:
		Game.change_reputation(0.4)
	var left := unfinished_services()
	if not left.is_empty():
		Game.change_reputation(-1.5 * left.size())
		Game.say("Клиент недоволен: обещанные услуги не сделаны", Game.COLOR_BAD)
	elif not wishes.is_empty():
		tip += 40.0 * wishes.size()   # благодарность за полный сервис
	_start_payment(paid_litres, revenue, tip)


## Заправка закончена: водитель идёт платить на кассу, машина ждёт его на месте.
func _start_payment(litres: float, fuel_sum: float, tip: float) -> void:
	var services_sum := 0.0
	for s in _service_lines:
		services_sum += float(s[1])
	bill = {"fuel": poured_fuel, "litres": litres, "fuel_sum": roundf(fuel_sum), "services": _service_lines.duplicate(),
		"services_sum": services_sum, "tip": roundf(tip), "total": roundf(fuel_sum) + services_sum}
	state = State.PAYING
	speed = 0.0
	if main != null and main.has_method("spawn_driver"):
		driver = main.spawn_driver(self, bill)
	else:
		Game.register_payment(bill, float(bill.total))
		_leave()


## Водитель вернулся из магазина — уезжаем.
func driver_back() -> void:
	driver = null
	if state == State.PAYING:
		_leave()


func _give_up() -> void:
	var was_fueling := state == State.FUELING
	state = State.LEAVING   # чтобы снятие пистолета не запустило расчёт повторно
	if nozzle != null:
		var n := nozzle
		nozzle = null
		n.hang_on_pump()
	Game.change_reputation(-4.0)
	if was_fueling and poured > 0.05 and poured_fuel == request_fuel:
		Game.say("Клиент устал ждать: заплатит за %.1f л на кассе и уедет" % poured, Game.COLOR_WARN)
		_start_payment(poured, poured * Game.fuel_price(poured_fuel), 0.0)
		return
	else:
		Game.register_lost_customer()
		Game.say("Клиент не дождался обслуживания и уехал", Game.COLOR_BAD)
	_leave()


func _leave() -> void:
	state = State.LEAVING
	if _label != null:
		_label.visible = false
	max_speed = 9.0
	speed = 0.0
	if main != null:
		var exit_points: Array = main.exit_points_for(slot)
		main.release_slot(slot)
		exit_points[0] = global_position
		_set_path(exit_points)
		_ghost_time = 0.0
