extends RefCounted
## Машины из Kenney Car Kit (CC0, kenney.nl). Модели ищутся в res://assets/kenney_car_kit/.
## Если архива нет, игра использует собственные процедурные кузова.

const ROOT := "res://assets/kenney_car_kit"
## Гражданские модели и их вес при случайном выборе, целевая длина в метрах.
const MODELS := {
	"sedan": [5, 4.5], "sedan-sports": [3, 4.5], "suv": [4, 4.7], "suv-luxury": [3, 4.8],
	"hatchback-sports": [4, 4.0], "taxi": [2, 4.5], "van": [2, 5.0], "police": [1, 4.6], "delivery": [1, 5.4],
}

static var _paths := {}
static var _scanned := false
static var _scenes := {}


static func available() -> bool:
	_scan()
	return not _paths.is_empty()


static func _scan() -> void:
	if _scanned:
		return
	_scanned = true
	if not DirAccess.dir_exists_absolute(ROOT):
		return
	_walk(ROOT)


static func _walk(dir_path: String) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".glb"):
			var name := f.get_basename()
			if MODELS.has(name) and not _paths.has(name):
				_paths[name] = dir_path.path_join(f)
	for sub in d.get_directories():
		_walk(dir_path.path_join(sub))


static func pick() -> String:
	var total := 0
	for k in _paths:
		total += int(MODELS[k][0])
	var r := randi() % maxi(total, 1)
	for k in _paths:
		r -= int(MODELS[k][0])
		if r < 0:
			return k
	return _paths.keys()[0]


static func instantiate(model_name: String) -> Node3D:
	if not _scenes.has(model_name):
		_scenes[model_name] = load(_paths[model_name])
	return (_scenes[model_name] as PackedScene).instantiate()


static func target_length(model_name: String) -> float:
	return float(MODELS[model_name][1])


## Габариты всех мешей узла в системе координат ref.
static func aabb_in(node: Node, ref: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			var xf := ref.global_transform.affine_inverse() * mi.global_transform
			var b := xf * mi.get_aabb()
			if first:
				out = b
				first = false
			else:
				out = out.merge(b)
		for c in n.get_children():
			stack.append(c)
	return out


static func find_wheels(node: Node) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Node3D and n != node and String(n.name).to_lower().contains("wheel"):
			out.append(n as Node3D)
			continue   # колёса внутри колёс не ищем
		for c in n.get_children():
			stack.append(c)
	return out
