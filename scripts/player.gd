extends CharacterBody3D
## Игрок от первого лица: ходьба, обзор мышью, взаимодействие (E) и налив топлива (ЛКМ/ПКМ).

const WALK_SPEED := 4.2
const SPRINT_SPEED := 7.0
const JUMP_VELOCITY := 4.3
const REACH := 3.2
const POUR_FAST := 3.5   # литров в секунду
const POUR_SLOW := 0.6

var camera: Camera3D
var hand: Node3D
var held_nozzle: Node = null
var held_tool: Node = null         # инструмент для доп. услуг
var look_point := Vector3.ZERO      # куда смотрит игрок (точка попадания луча)
var work_progress := -1.0           # прогресс текущей услуги 0..1, -1 — не работаем
var is_working := false
var look_target: Node = null
var is_pouring := false
var controls_enabled := true
var build_mode := false            # в режиме строительства нет взаимодействий

var _gravity := 9.8
var _bob_time := 0.0
var _cam_base_y := 1.65
var _pour_snd: AudioStreamPlayer
var _tool_snd: AudioStreamPlayer
var _spray: CPUParticles3D


func _ready() -> void:
	add_to_group("player")
	collision_layer = 2
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	cs.shape = capsule
	cs.position.y = 0.9
	add_child(cs)

	camera = Camera3D.new()
	camera.position.y = _cam_base_y
	camera.fov = Settings.fov
	Settings.changed.connect(func() -> void: camera.fov = Settings.fov)
	camera.near = 0.03
	add_child(camera)
	camera.current = true

	hand = Node3D.new()
	hand.position = Vector3(0.3, -0.3, -0.5)
	camera.add_child(hand)

	if not Game.background_run:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED   # в фоновом запуске (--bg) мышь не трогаем

	_pour_snd = Sfx.make_2d(self, "pump", -9.0)
	_tool_snd = Sfx.make_2d(self, "spray", -10.0)
	_spray = CPUParticles3D.new()
	_spray.top_level = true
	_spray.amount = 40
	_spray.lifetime = 0.5
	_spray.direction = Vector3(0, 1, 0)
	_spray.spread = 60.0
	_spray.initial_velocity_min = 0.8
	_spray.initial_velocity_max = 2.0
	_spray.gravity = Vector3(0, -6, 0)
	_spray.scale_amount_min = 0.015
	_spray.scale_amount_max = 0.035
	var dm := SphereMesh.new()
	dm.radius = 1.0
	dm.height = 2.0
	dm.radial_segments = 6
	dm.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.6, 0.85, 1.0, 0.7)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.metallic = 0.3
	mat.roughness = 0.05
	dm.material = mat
	_spray.mesh = dm
	_spray.emitting = false
	add_child(_spray)


func _process(_delta: float) -> void:
	# Звуки налива и инструментов, брызги.
	if is_pouring != _pour_snd.playing:
		if is_pouring:
			_pour_snd.play()
		else:
			_pour_snd.stop()
	var tool_kind: String = held_tool.kind if held_tool != null else ""
	if is_working:
		var want: AudioStream = Sfx.streams.hiss if tool_kind == "tires" else Sfx.streams.spray
		if _tool_snd.stream != want:
			_tool_snd.stream = want
		if not _tool_snd.playing:
			_tool_snd.play()
	elif _tool_snd.playing:
		_tool_snd.stop()
	_spray.emitting = is_working and tool_kind != "tires"
	if _spray.emitting:
		_spray.global_position = look_point
		var c: Color = Color(0.6, 0.85, 1.0, 0.7) if tool_kind == "washer" else Color(0.9, 0.95, 1.0, 0.5)
		((_spray.mesh as SphereMesh).material as StandardMaterial3D).albedo_color = c


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Time.get_ticks_msec() < 1500:
		return   # первый рывок мыши при захвате окна не должен разворачивать камеру
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		var k := Settings.mouse_factor()
		rotate_y(-mm.relative.x * k)
		camera.rotate_x(-mm.relative.y * k * (-1.0 if Settings.invert_y else 1.0))
		camera.rotation.x = clampf(camera.rotation.x, -1.45, 1.45)
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if controls_enabled:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
	elif build_mode:
		return
	elif event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
			and controls_enabled and look_target != null and look_target.has_method("click"):
		look_target.click(self)          # кнопки кассы, купюры в лотке, терминал
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("offer") and controls_enabled:
		if look_target != null and look_target.has_method("offer_service"):
			look_target.offer_service(self)
	elif event.is_action_pressed("drop") and controls_enabled:
		if held_tool != null:
			held_tool.put_back()
		elif held_nozzle != null:
			held_nozzle.hang_on_pump()
	elif event.is_action_pressed("interact") and controls_enabled:
		if look_target != null and look_target.has_method("interact"):
			look_target.interact(self)


func _physics_process(delta: float) -> void:
	_move(delta)
	# Страховка: если игрока вытолкнуло за карту или под землю — вернуть на заправку.
	if global_position.y < -3.0 or Vector2(global_position.x, global_position.z).length() > 170.0:
		global_position = Vector3(0, 0.1, 9.0)
		velocity = Vector3.ZERO
		Game.say("Вас вернуло на заправку", Game.COLOR_WARN)
	if build_mode:
		look_target = null
		work_progress = -1.0
		return
	_update_look()
	_handle_pouring(delta)
	_check_hose_length()


func _move(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	var input := Vector2.ZERO
	if controls_enabled:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if Input.is_action_just_pressed("jump") and is_on_floor():
			velocity.y = JUMP_VELOCITY
	var speed := SPRINT_SPEED if Input.is_action_pressed("sprint") else WALK_SPEED
	var dir := (transform.basis * Vector3(input.x, 0.0, input.y)).normalized()
	var accel := 12.0 if is_on_floor() else 3.0
	velocity.x = move_toward(velocity.x, dir.x * speed, accel * speed * delta)
	velocity.z = move_toward(velocity.z, dir.z * speed, accel * speed * delta)
	move_and_slide()

	# Лёгкое покачивание камеры при ходьбе.
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and flat_speed > 0.5:
		_bob_time += delta * flat_speed * 1.9
	else:
		_bob_time = lerpf(_bob_time, roundf(_bob_time / PI) * PI, delta * 6.0)
	camera.position.y = _cam_base_y + sin(_bob_time) * 0.035


func _update_look() -> void:
	look_target = null
	var space := get_world_3d().direct_space_state
	var from := camera.global_position
	var to := from - camera.global_basis.z * REACH
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 4, [get_rid()])
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return
	var n: Node = hit.collider
	while n != null and not n.has_method("get_interaction_prompt"):
		n = n.get_parent()
	look_target = n
	look_point = hit.position


func get_prompt() -> String:
	if look_target == null:
		return ""
	return look_target.get_interaction_prompt(self)


func hands_free() -> bool:
	return held_nozzle == null and held_tool == null


func _handle_pouring(delta: float) -> void:
	is_pouring = false
	var was_working := is_working
	is_working = false
	if held_tool != null:
		if controls_enabled and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_action_pressed("pour_fast") \
				and look_target != null and look_target.has_method("use_tool"):
			is_working = look_target.use_tool(self, delta)
		held_tool.animate_work(delta, is_working)
		if not is_working and was_working:
			work_progress = -1.0
		return
	work_progress = -1.0
	if not controls_enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if look_target == null or not look_target.has_method("pour"):
		return
	var rate := 0.0
	if Input.is_action_pressed("pour_fast"):
		rate = POUR_FAST
	elif Input.is_action_pressed("pour_slow"):
		rate = POUR_SLOW
	if rate > 0.0:
		is_pouring = look_target.pour(self, rate * delta)


func _check_hose_length() -> void:
	if held_tool != null and held_tool.hose_too_far():
		Game.say("Шланг подкачки натянулся — пистолет вернулся на аппарат", Game.COLOR_WARN)
		held_tool.put_back()
		return
	if held_nozzle == null:
		return
	var limit: float = held_nozzle.pump.HOSE_LENGTH
	if hand.global_position.distance_to(held_nozzle.get_hose_origin()) > limit + 0.6:
		Game.say("Шланг натянулся — пистолет вернулся на колонку", Game.COLOR_WARN)
		held_nozzle.hang_on_pump()
