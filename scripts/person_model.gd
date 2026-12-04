extends Node3D
## Человек на модели со скелетом Mixamo. Женщина — «.Fuse Woman 1» (Leonardo Carvalho, sketchfab.com, CC-BY-4.0),
## мужчина — «Indian Man In Kurta» (Pixel_Monster, sketchfab.com, Sketchfab Standard).
## Анимаций в модели нет (только поза), поэтому ходьба делается процедурно: поворотами костей.
## Перед модели смотрит в +X (как у машин и работников), ноги на y = 0.

const MODELS := {
	"f": {"path": "res://assets/fuse_woman_1/scene.gltf", "height": 1.68},
	"m": {"path": "res://assets/indian_man/scene.gltf", "height": 1.76},
}

var skeleton: Skeleton3D
var hand_attach: BoneAttachment3D
var _bones := {}            # короткое имя (LeftArm, ...) -> индекс кости
var _fwd := Vector3.FORWARD # направления персонажа в системе координат скелета
var _lat := Vector3.RIGHT
var _up := Vector3.UP
var _ordered: Array[int] = []


## Есть ли модель: gender "f" / "m", пусто — любая.
static func available(gender := "") -> bool:
	if gender == "":
		return available("f") or available("m")
	return MODELS.has(gender) and ResourceLoader.exists(MODELS[gender].path)


## Какая модель будет у работника: нужная, а если её нет — другая.
static func resolve(gender: String) -> String:
	if available(gender):
		return gender
	return "m" if gender == "f" else "f"


func setup(gender := "f") -> void:
	var m: Dictionary = MODELS[resolve(gender)]
	var holder := Node3D.new()
	holder.rotation.y = PI * 0.5        # лицо модели смотрит в +Z — разворачиваем в +X
	add_child(holder)
	var inst: Node3D = (load(m.path) as PackedScene).instantiate()
	holder.add_child(inst)
	# Масштаб под нужный рост (модели бывают в сантиметрах и в метрах); ноги на y = 0.
	var top := -INF
	var bottom := INF
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (holder.global_transform.affine_inverse() * (mi as MeshInstance3D).global_transform) * (mi as MeshInstance3D).get_aabb()
		top = maxf(top, b.end.y)
		bottom = minf(bottom, b.position.y)
	if top > bottom:
		var k: float = float(m.height) / (top - bottom)
		holder.scale = Vector3.ONE * k
		holder.position.y = -bottom * k
	for ap in inst.find_children("*", "AnimationPlayer", true, false):
		ap.queue_free()                 # в модели только поза, анимация не нужна
	skeleton = inst.find_children("*", "Skeleton3D", true, false)[0]
	for i in range(skeleton.get_bone_count()):
		_bones[_short(skeleton.get_bone_name(i))] = i
	# Оси персонажа (вперёд = +Z модели, вбок = +X модели) в системе координат скелета.
	var skel_from_model := skeleton.global_transform.affine_inverse() * inst.global_transform
	_fwd = (skel_from_model.basis * Vector3(0, 0, 1)).normalized()
	_lat = (skel_from_model.basis * Vector3(1, 0, 0)).normalized()
	_up = (skel_from_model.basis * Vector3(0, 1, 0)).normalized()
	for nm in ["LeftArm", "LeftForeArm", "RightArm", "RightForeArm", "LeftUpLeg", "LeftLeg", "RightUpLeg", "RightLeg", "Spine1", "Head"]:
		if _bones.has(nm):
			_ordered.append(_bones[nm])
	_ordered.sort()      # у Mixamo родитель всегда идёт раньше потомка
	hand_attach = BoneAttachment3D.new()
	hand_attach.bone_name = skeleton.get_bone_name(_bones.get("RightHand", 0))
	skeleton.add_child(hand_attach)
	animate(0.0, 0.0, false)


static func _short(bone_name: String) -> String:
	var s := bone_name
	var p := s.rfind(":")
	if p >= 0:
		s = s.substr(p + 1)
	elif s.begins_with("mixamorig_"):
		s = s.substr(10)
	var re := RegEx.new()
	re.compile("_\\d+$")
	return re.sub(s, "")


## phase — фаза шага (радианы), moving 0..1 — насколько идёт, holding — держит предмет правой рукой.
func animate(phase: float, moving: float, holding: bool) -> void:
	if skeleton == null:
		return
	for b in _ordered:
		skeleton.set_bone_pose_rotation(b, skeleton.get_bone_rest(b).basis.get_rotation_quaternion())
	var s := sin(phase) * moving
	var breathe := sin(Time.get_ticks_msec() * 0.002) * 0.02
	var leg := 0.5 * s
	var arm := 0.45 * s
	_rot("Spine1", _lat, breathe)
	# Руки: опустить вдоль тела (как бы ни стояли в исходной позе), качать в противофазе с ногами.
	_arm("LeftArm", "LeftForeArm", arm)
	_rot("LeftForeArm", _lat, -0.25 - maxf(0.0, arm) * 0.4)
	if holding:
		_arm("RightArm", "RightForeArm", -0.9)
		_rot("RightForeArm", _lat, -0.6)
	else:
		_arm("RightArm", "RightForeArm", -arm)
		_rot("RightForeArm", _lat, -0.25 - maxf(0.0, -arm) * 0.4)
	# Ноги: шаг и сгиб колена (колено гнётся, когда нога идёт назад).
	_rot("LeftUpLeg", _lat, -leg)
	_rot("LeftLeg", _lat, maxf(0.0, leg) * 1.1 + 0.05 * moving)
	_rot("RightUpLeg", _lat, leg)
	_rot("RightLeg", _lat, maxf(0.0, -leg) * 1.1 + 0.05 * moving)


## Опустить руку вниз (чуть в сторону от тела) и качнуть вперёд-назад на swing.
func _arm(bone: String, child: String, swing: float) -> void:
	if not (_bones.has(bone) and _bones.has(child)):
		return
	var p := skeleton.get_bone_global_pose(_bones[bone]).origin
	var d := (skeleton.get_bone_global_pose(_bones[child]).origin - p).normalized()
	var side := _lat * signf(d.dot(_lat))
	var target := (-_up * cos(0.16) + side * sin(0.16)).normalized()
	_apply(bone, Quaternion(_lat, swing) * Quaternion(d, target))


## Повернуть кость в системе координат скелета: сначала вокруг axis1 на a1, затем вокруг axis2 на a2.
func _rot(bone: String, axis1: Vector3, a1: float, axis2 := Vector3.ZERO, a2 := 0.0) -> void:
	if not _bones.has(bone):
		return
	var q := Quaternion(axis1, a1)
	if axis2 != Vector3.ZERO:
		q = Quaternion(axis2, a2) * q
	_apply(bone, q)


## Применить поворот q (в системе координат скелета) к кости поверх её исходной позы.
func _apply(bone: String, q: Quaternion) -> void:
	var b: int = _bones[bone]
	var parent := skeleton.get_bone_parent(b)
	var parent_basis := Basis.IDENTITY
	if parent >= 0:
		parent_basis = skeleton.get_bone_global_pose(parent).basis
	var rest_global := parent_basis * skeleton.get_bone_rest(b).basis
	var new_global := Basis(q) * rest_global
	var local := parent_basis.inverse() * new_global
	skeleton.set_bone_pose_rotation(b, local.get_rotation_quaternion())
