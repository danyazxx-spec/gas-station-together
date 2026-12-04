extends StaticBody3D
## Аппарат подкачки шин. Модель: «Gas Station» (26d63, sketchfab.com, CC-BY-4.0).
## Запечённые шланги и пистолеты убраны; один пистолет из модели стал инструментом «пистолет подкачки»,
## шланг от аппарата к нему тянется за игроком (до HOSE_LENGTH метров).

const B = preload("res://scripts/build.gd")
const TOOL_SCRIPT = preload("res://scripts/service_tool.gd")
const PATH := "res://assets/air/scene.gltf"
const HOSE_LENGTH := 11.0

var tools: Array[Node] = []
var stand_point := Vector3.ZERO        # где встать работнику (локально)


static func available() -> bool:
	return ResourceLoader.exists(PATH)


func setup() -> void:
	collision_layer = 1
	var inst: Node3D = (load(PATH) as PackedScene).instantiate()
	add_child(inst)
	# Находим пистолет (его меш станет инструментом), убираем шланги и пистолеты.
	var gun: MeshInstance3D = null
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var nm := String(mi.name).to_lower()
		if nm.begins_with("leftgun"):
			gun = mi
		if nm.begins_with("wire") or nm.contains("gun"):
			mi.visible = false
	# Нормализация: низ на 0, центр в (0, 0).
	var box := _aabb(inst)
	inst.position -= Vector3(box.get_center().x, box.position.y, box.get_center().z)
	box = _aabb(inst)
	B.collider_box(self, Vector3(box.size.x - 0.1, 2.0, box.size.z - 0.1), Vector3(0, 1.0, 0))
	# Пистолет подкачки: копия меша из модели, висит на своём месте.
	var gun_center := Vector3(0.0, 1.16, -0.25)
	var visual := Node3D.new()
	if gun != null:
		var gcopy := MeshInstance3D.new()
		gcopy.mesh = gun.mesh
		var gxf := global_transform.affine_inverse() * gun.global_transform
		gun_center = (gxf * gun.get_aabb()).get_center()
		gcopy.transform = Transform3D(Basis.IDENTITY, -gun_center) * gxf
		visual.add_child(gcopy)
	var home := Node3D.new()
	home.position = gun_center
	add_child(home)
	var t: Node = TOOL_SCRIPT.new()
	home.add_child(t)
	t.setup(self, "tires", home, visual)
	# Пистолет в руке: рукоятка вниз, наконечник вперёд.
	t.hand_xf = Transform3D(Basis.from_euler(Vector3(0.0, 0.0, 0.9)), Vector3(0.0, 0.0, -0.1))
	var origin := Node3D.new()
	origin.position = gun_center + Vector3(0, 0.35, signf(gun_center.z) * 0.05)
	add_child(origin)
	t.attach_hose(origin, Vector3(0, -0.1, 0), HOSE_LENGTH)
	tools.append(t)
	stand_point = Vector3(gun_center.x, 0, gun_center.z + signf(gun_center.z) * 0.7)


func _aabb(n: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		if not (mi as Node3D).visible:
			continue
		var b: AABB = global_transform.affine_inverse() * (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
		if first:
			out = b
			first = false
		else:
			out = out.merge(b)
	return out


func get_interaction_prompt(player: Node) -> String:
	if player.held_tool != null and player.held_tool.rack == self:
		return "[E] Повесить пистолет подкачки на аппарат"
	var t: Node = tools[0]
	if t.holder == null and player.held_tool == null and player.held_nozzle == null:
		return "[E] Взять пистолет подкачки"
	return "Аппарат подкачки шин"


func interact(player: Node) -> void:
	if player.held_tool != null and player.held_tool.rack == self:
		player.held_tool.put_back()
		return
	var t: Node = tools[0]
	if t.holder == null and player.held_tool == null and player.held_nozzle == null:
		t.pick_up(player)


func return_all() -> void:
	for t in tools:
		if t.holder != null:
			t.put_back()
