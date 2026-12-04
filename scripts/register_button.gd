extends StaticBody3D
## Кнопка или отделение кассы: на неё наводятся прицелом и нажимают ЛКМ или E.

var register: Node = null
var action := ""          # "d:500" — купюра/монета, "k:7" — цифра терминала, "k:C", "k:OK", "give", "reset", "sign", "screen"
var _press_t := 0.0
var _base_y := 0.0


func setup(reg: Node, act: String, size: Vector3) -> void:
	register = reg
	action = act
	collision_layer = 4
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	add_child(cs)
	_base_y = position.y


func get_interaction_prompt(who: Node) -> String:
	return register.button_prompt(action, who)


func interact(who: Node) -> void:
	click(who)


func click(who: Node) -> void:
	register.press(action, who)
	# Кнопка чуть утапливается.
	_press_t = 0.12
	position.y = _base_y - 0.006
	set_process(true)


func _process(delta: float) -> void:
	_press_t -= delta
	if _press_t <= 0.0:
		position.y = _base_y
		set_process(false)
