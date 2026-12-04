extends Node3D
## Коллектор с бейсбольной битой: догоняет цель (игрока или работника), бьёт и возвращается к джипу.
## Модель пока та же, что у мужчин-работников (временно, потом заменим).

const B = preload("res://scripts/build.gd")
const PM = preload("res://scripts/person_model.gd")
const HIT_DIST := 1.3
const SWING_TIME := 0.45
const HIT_EVERY := 0.85

var event: Node = null
var main: Node = null
var target: Node3D = null
var state := "idle"            # chase, hit, return, done
var home := Vector3.ZERO

var _rig: Node3D = null
var _bat: MeshInstance3D
var _label: Label3D
var _speed := 4.7
var _anim_t := 0.0
var _move_amt := 0.0
var _path := PackedVector3Array()
var _path_i := 0
var _target_pos := Vector3.INF
var _repath := 0.0
var _swing := 0.0              # 1 → 0 за время удара
var _hit_done := false
var _cd := 0.0


func setup(ev: Node, main_node: Node, start: Vector3) -> void:
	event = ev
	main = main_node
	add_to_group("people")
	global_position = start
	home = start
	_speed = randf_range(4.4, 4.9)
	if PM.available("m") or PM.available():
		_rig = PM.new()
		add_child(_rig)
		_rig.setup("m")
	var wood := B.mat(Color(0.55, 0.36, 0.18), 0.55)
	_bat = MeshInstance3D.new()
	_bat.name = "Bat"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.036
	cm.bottom_radius = 0.016
	cm.height = 0.85
	cm.radial_segments = 10
	_bat.mesh = cm
	_bat.material_override = wood
	_bat.top_level = true
	add_child(_bat)
	_label = B.label3d(self, "КОЛЛЕКТОР", Vector3(0, 2.0, 0), 30, Color(1.0, 0.3, 0.25), 0.0025)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.outline_size = 10
	_label.outline_modulate = Color(0, 0, 0, 0.85)
	_label.visibility_range_end = 25.0
	_label.layers = 0          # вместо 3D-надписи — плашка (world_tags)
	main.tags.register(self, 2.05)


func tag_info() -> Dictionary:
	if state == "done":
		return {}
	var sub := "идёт к джипу" if state == "return" else ("бьёт битой!" if state == "hit" else "ищет должника")
	return {"title": "КОЛЛЕКТОР", "accent": Color(1.0, 0.25, 0.2), "sub": sub, "max_dist": 40.0}


func chase(t: Node3D) -> void:
	target = t
	state = "chase"
	_repath = 0.0


func go_home() -> void:
	target = null
	state = "return"
	walk_to(home)


func _process(delta: float) -> void:
	var moving := _step_walk(delta)
	match state:
		"chase":
			if target == null or not is_instance_valid(target):
				event.target_lost(self)
				return
			_repath -= delta
			if _repath <= 0.0:
				_repath = 0.35
				walk_to(target.global_position)
			if _flat_dist(target) < HIT_DIST:
				state = "hit"
				_target_pos = Vector3.INF
				_cd = 0.15
		"hit":
			if target == null or not is_instance_valid(target):
				event.target_lost(self)
				return
			_face(target.global_position)
			if _flat_dist(target) > HIT_DIST + 0.6 and _swing <= 0.0:
				state = "chase"
				return
			_cd -= delta
			if _cd <= 0.0 and _swing <= 0.0:
				_cd = HIT_EVERY
				_swing = 1.0
				_hit_done = false
		"return":
			if not moving:
				state = "done"
				visible = false
				event.thug_back(self)
	if _swing > 0.0:
		_swing = maxf(0.0, _swing - delta / SWING_TIME)
		if not _hit_done and _swing < 0.45:
			_hit_done = true
			if target != null and is_instance_valid(target) and _flat_dist(target) < HIT_DIST + 0.7:
				event.on_hit(self, target)
	_animate(delta, moving)


func _flat_dist(n: Node3D) -> float:
	var d := n.global_position - global_position
	d.y = 0.0
	return d.length()


func _animate(delta: float, moving: bool) -> void:
	if moving:
		_anim_t += delta * _speed * 2.6
	_move_amt = move_toward(_move_amt, 1.0 if moving else 0.0, delta * 4.0)
	var hand := global_position + global_basis * Vector3(0.25, 1.05, 0.22)
	if _rig != null:
		_rig.animate(_anim_t, _move_amt, true)
		hand = _rig.hand_attach.global_transform.origin
	# Бита: в покое над плечом, при ударе описывает дугу сверху вниз перед собой.
	var a := -0.5
	if _swing > 0.0:
		var t := 1.0 - _swing
		a = lerpf(-1.2, 1.7, smoothstep(0.0, 1.0, t)) if t > 0.2 else lerpf(-0.5, -1.2, t / 0.2)
	var up := Vector3.UP
	var fwd := global_basis.x.normalized()
	var dir := (up * cos(a) + fwd * sin(a)).normalized()
	var side := fwd.cross(dir).normalized()
	_bat.global_transform = Transform3D(Basis(side, dir, side.cross(dir)), hand + dir * 0.38)


# --- Ходьба ---

func walk_to(p: Vector3) -> void:
	_target_pos = p
	_path = NavigationServer3D.map_get_path(get_world_3d().navigation_map, global_position, p, true)
	if _path.size() < 2:
		_path = PackedVector3Array([global_position, p])
	_path[_path.size() - 1] = p
	_path_i = 1


func _step_walk(delta: float) -> bool:
	if _target_pos == Vector3.INF:
		return false
	if _path_i >= _path.size():
		_target_pos = Vector3.INF
		return false
	var p := _path[_path_i]
	var pos := global_position
	var d := Vector3(p.x - pos.x, 0, p.z - pos.z)
	var dist := d.length()
	var step := _speed * delta * (0.55 if state == "return" else 1.0)
	if dist <= step:
		pos = Vector3(p.x, 0, p.z)
		_path_i += 1
	else:
		pos += d / dist * step
		rotation.y = lerp_angle(rotation.y, atan2(-d.z, d.x), clampf(delta * 10.0, 0.0, 1.0))
	pos.y = main.floor_height(pos)
	global_position = pos
	return true


func _face(point: Vector3) -> void:
	var d := point - global_position
	d.y = 0.0
	if d.length() > 0.01:
		rotation.y = lerp_angle(rotation.y, atan2(-d.z, d.x), 0.3)
