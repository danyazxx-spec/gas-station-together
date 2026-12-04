extends Node3D
## Автоматические раздвижные двери магазина: створки разъезжаются, когда рядом игрок или человек.

const B = preload("res://scripts/build.gd")
const OPEN_DIST := 2.6
const SLIDE := 1.15

var _left: Node3D
var _right: Node3D
var _open := 0.0
var _timer := 0.0
var _want := false


func build(glass: Material, frame: Material) -> void:
	_left = _leaf(-1.0, glass, frame)
	_right = _leaf(1.0, glass, frame)


func _leaf(side: float, glass: Material, frame: Material) -> Node3D:
	var n := Node3D.new()
	n.name = "LeafL" if side < 0.0 else "LeafR"
	n.position = Vector3(side * 0.6, 0, 0)
	add_child(n)
	var g := B.box(n, Vector3(1.16, 2.2, 0.03), Vector3(0, 1.12, 0), glass)
	g.name = "Glass"
	for e in [-0.57, 0.57]:
		var post := B.box(n, Vector3(0.05, 2.25, 0.05), Vector3(e, 1.12, 0), frame)
		post.name = "Post%d" % int(e * 100)
	var bar := B.box(n, Vector3(1.16, 0.06, 0.05), Vector3(0, 0.05, 0), frame)
	bar.name = "Bar"
	return n


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.15
		_want = false
		for group in ["player", "people"]:
			for p in get_tree().get_nodes_in_group(group):
				if (p as Node3D).global_position.distance_to(global_position) < OPEN_DIST:
					_want = true
					break
	var target := 1.0 if _want else 0.0
	if not is_equal_approx(_open, target):
		_open = move_toward(_open, target, delta * 2.2)
		var k := smoothstep(0.0, 1.0, _open)
		_left.position.x = -0.6 - SLIDE * k
		_right.position.x = 0.6 + SLIDE * k
