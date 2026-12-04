extends StaticBody3D
## Стойка сервиса на островке у колонки: на полке лежат три инструмента для доп. услуг.

const B = preload("res://scripts/build.gd")
const TOOL_SCRIPT = preload("res://scripts/service_tool.gd")

var tools: Array[Node] = []


func setup() -> void:
	collision_layer = 1
	var body := B.mat(Color(0.0, 0.45, 0.5), 0.4, 0.2)
	var shelf := B.mat(Color(0.85, 0.86, 0.88), 0.3, 0.6)
	var dark := B.mat(Color(0.12, 0.13, 0.15), 0.5)
	B.box(self, Vector3(0.5, 0.95, 0.5), Vector3(0, 0.475, 0), body)
	B.box(self, Vector3(0.62, 0.04, 0.62), Vector3(0, 0.97, 0), shelf)
	B.box(self, Vector3(0.06, 0.5, 0.06), Vector3(0, 1.24, 0), dark)
	var sign_panel := B.box(self, Vector3(0.6, 0.22, 0.04), Vector3(0, 1.55, 0), B.mat(Color(1, 1, 1), 0.3, 0.0, Color(0.0, 0.8, 0.85), 1.2))
	sign_panel.name = "Sign"
	for side in [1, -1]:
		var l := B.label3d(self, "СЕРВИС", Vector3(0, 1.55, side * 0.025), 48, Color(0.05, 0.1, 0.12), 0.0028)
		l.rotation.y = 0.0 if side == 1 else PI
	B.collider_box(self, Vector3(0.5, 1.0, 0.5), Vector3(0, 0.5, 0))
	var xs := [-0.13, 0.13]
	var kinds := ["lights", "washer"]
	for i in range(kinds.size()):
		var home := Node3D.new()
		home.position = Vector3(xs[i] * 1.0, 0.99, 0.0)
		home.rotation.y = PI * 0.5
		add_child(home)
		var t: Node = TOOL_SCRIPT.new()
		home.add_child(t)
		t.setup(self, kinds[i], home)
		tools.append(t)


func get_interaction_prompt(player: Node) -> String:
	if player.held_tool != null and player.held_tool.rack == self:
		return "[E] Положить %s на стойку" % player.held_tool.display_name().to_lower()
	return "Стойка сервиса: тряпка для фар, омывайка (подкачка шин — на аппарате подкачки)"


func interact(player: Node) -> void:
	if player.held_tool != null and player.held_tool.rack == self:
		player.held_tool.put_back()


func return_all() -> void:
	for t in tools:
		if t.holder != null:
			t.put_back()
