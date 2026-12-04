extends RefCounted
## Машины из «Generic passenger car pack» (Comrade1280, CC-BY-4.0, sketchfab.com).
## В исходной сцене несколько кузовов («... Body») стоят вразнобой, а колёса («Wheel_...») — отдельными узлами.
## Здесь сцена один раз разбирается на шаблоны: кузов + 4 ближайших колеса.

const PATH := "res://assets/car_pack/scene.gltf"

static var _templates: Array = []      # {name, body: Node3D, body_xf, wheels: [[Node3D, xf]]}
static var _loaded := false
static var _library: Node = null


static func available() -> bool:
	_load()
	return not _templates.is_empty()


static func names() -> Array:
	_load()
	return _templates.map(func(t: Dictionary) -> String: return t.name)


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	if not ResourceLoader.exists(PATH):
		return
	var scene: PackedScene = load(PATH)
	if scene == null:
		return
	_library = scene.instantiate()
	var bodies: Array = []
	var wheels: Array = []
	_collect(_library, Transform3D.IDENTITY, bodies, wheels)
	for b in bodies:
		var frame := _body_frame(b.node, b.xf)
		var center: Vector3 = frame.center
		var ax: Vector3 = frame.axis
		var side := Vector3(-ax.z, 0, ax.x)
		var near: Array = []
		for w in wheels:
			var rel: Vector3 = (w.xf.origin as Vector3) - center
			var along := rel.dot(ax)
			var lat := rel.dot(side)
			if absf(along) > frame.half_len + 0.1 or absf(lat) > frame.half_wid + 0.35:
				continue   # колесо другой машины
			near.append([Vector2(along * 0.3, lat).length(), w])
		near.sort_custom(func(a: Array, c: Array) -> bool: return a[0] < c[0])
		var picked: Array = []
		for k in range(mini(4, near.size())):
			picked.append(near[k][1])
		if picked.size() == 4:
			_templates.append({"name": String(b.node.name), "body": b.node, "body_xf": b.xf, "wheels": picked, "frame": frame})
	_validate()


static func _body_frame(body: Node, body_xf: Transform3D) -> Dictionary:
	## Главная горизонтальная ось кузова по его вершинам (метод главных компонент).
	var pts := PackedVector2Array()
	var stack: Array = [[body, body_xf]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var node: Node = item[0]
		var t: Transform3D = item[1]
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			var m := (node as MeshInstance3D).mesh
			for s in range(m.get_surface_count()):
				var verts: PackedVector3Array = m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
				var step := maxi(1, verts.size() / 4000)
				for k in range(0, verts.size(), step):
					var p := t * verts[k]
					pts.append(Vector2(p.x, p.z))
		for ch in node.get_children():
			var ct := t
			if ch is Node3D:
				ct = t * (ch as Node3D).transform
			stack.append([ch, ct])
	# Ось длины — направление, в котором кузов самый узкий поперёк (перебор угла по выпуклой оболочке).
	var hull := Geometry2D.convex_hull(pts)
	var best_w := INF
	var ang := 0.0
	for k in range(360):
		var a := k * PI / 360.0
		var sd := Vector2(-sin(a), cos(a))
		var lo := INF
		var hi := -INF
		for p in hull:
			var v := p.dot(sd)
			lo = minf(lo, v)
			hi = maxf(hi, v)
		if hi - lo < best_w:
			best_w = hi - lo
			ang = a
	var mean := Vector2.ZERO
	for p in hull:
		mean += p
	mean /= maxf(1.0, hull.size())
	var axis := Vector3(cos(ang), 0, sin(ang))
	var side := Vector3(-axis.z, 0, axis.x)
	var lo_a := INF
	var hi_a := -INF
	var lo_s := INF
	var hi_s := -INF
	for p in pts:
		var v := Vector3(p.x - mean.x, 0, p.y - mean.y)
		lo_a = minf(lo_a, v.dot(axis))
		hi_a = maxf(hi_a, v.dot(axis))
		lo_s = minf(lo_s, v.dot(side))
		hi_s = maxf(hi_s, v.dot(side))
	var center := Vector3(mean.x, 0, mean.y) + axis * (lo_a + hi_a) * 0.5 + side * (lo_s + hi_s) * 0.5
	return {"axis": axis, "center": center, "half_len": (hi_a - lo_a) * 0.5, "half_wid": (hi_s - lo_s) * 0.5}

static func _validate() -> void:
	## Отбрасываем кузова, которые не сходятся со своими колёсами (слишком широкие после сборки).
	var good: Array = []
	for i in range(_templates.size()):
		var made := _make(_templates[i])
		var box := _mesh_aabb(made.node, Transform3D.IDENTITY)
		(made.node as Node).free()
		if box.size.z < 2.35 and box.size.x > 3.0:
			good.append(_templates[i])
	_templates = good


static func _collect(n: Node, parent_xf: Transform3D, bodies: Array, wheels: Array) -> void:
	var xf := parent_xf
	if n is Node3D:
		xf = parent_xf * (n as Node3D).transform
	var nm := String(n.name).to_lower()
	if n is Node3D and nm.ends_with("body") and n.get_child_count() > 0:
		bodies.append({"node": n, "xf": xf})
		return
	if n is Node3D and nm.begins_with("wheel") and not (n.get_parent() != null and String(n.get_parent().name).to_lower().begins_with("wheel")):
		wheels.append({"node": n, "xf": xf})
		return
	for c in n.get_children():
		_collect(c, xf, bodies, wheels)


static func _mesh_aabb(n: Node, xf: Transform3D) -> AABB:
	## Габариты в системе координат, заданной xf для узла n.
	var out := AABB()
	var first := true
	var stack: Array = [[n, xf]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var node: Node = item[0]
		var t: Transform3D = item[1]
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			var b: AABB = t * (node as MeshInstance3D).get_aabb()
			if first:
				out = b
				first = false
			else:
				out = out.merge(b)
		for c in node.get_children():
			var ct := t
			if c is Node3D:
				ct = t * (c as Node3D).transform
			stack.append([c, ct])
	return out


## Собрать машину: Node3D, у которого перед смотрит в +X, низ на y = 0, центр в (0, 0).
## Возвращает {node, wheels}.
static func create(index := -1) -> Dictionary:
	_load()
	return _make(_templates[randi() % _templates.size()] if index < 0 else _templates[index % _templates.size()])


static func _make(t: Dictionary) -> Dictionary:
	var body: Node3D = t.body
	var body_xf: Transform3D = t.body_xf
	# Продольное направление — по мостам: пары ближайших колёс образуют передний и задний мосты.
	var wp: Array[Vector3] = []
	for w in t.wheels:
		wp.append(w.xf.origin)
	var partner := 1
	for k in range(2, 4):
		if wp[0].distance_to(wp[k]) < wp[0].distance_to(wp[partner]):
			partner = k
	var other: Array[Vector3] = []
	for k in range(1, 4):
		if k != partner:
			other.append(wp[k])
	var dir := (other[0] + other[1]) * 0.5 - (wp[0] + wp[partner]) * 0.5
	dir.y = 0.0
	dir = dir.normalized()
	# Перед — с той стороны, куда остекление смещено меньше (капот длиннее багажника).
	var body_world := _mesh_aabb(body, body_xf)
	var glass_world := body_world
	for c in body.get_children():
		if String(c.name).to_lower().contains("glass") and c is Node3D:
			glass_world = _mesh_aabb(c, body_xf * (c as Node3D).transform)
	var f := dir if (glass_world.get_center() - body_world.get_center()).dot(dir) < 0.0 else -dir
	var nm := String(t.name).to_lower()
	if nm.contains("pickup") or nm.contains("sport") or nm.contains("compact"):
		f = -f   # у пикапа кабина впереди, а не позади середины
	var theta := atan2(f.z, f.x)

	var root := Node3D.new()
	var inner := Node3D.new()
	root.add_child(inner)
	var b2: Node3D = body.duplicate()
	b2.transform = body_xf
	inner.add_child(b2)
	var wheel_nodes: Array[Node3D] = []
	for w in t.wheels:
		var wn: Node3D = (w.node as Node3D).duplicate()
		wn.transform = w.xf
		inner.add_child(wn)
		wheel_nodes.append(wn)
	var rot := Transform3D(Basis(Vector3.UP, theta), Vector3.ZERO)
	inner.transform = rot * Transform3D(Basis.IDENTITY, -body_xf.origin)
	var box := _mesh_aabb(inner, inner.transform)
	inner.transform = Transform3D(Basis.IDENTITY, Vector3(-box.get_center().x, -box.position.y, -box.get_center().z)) * inner.transform
	return {"node": root, "wheels": wheel_nodes, "name": t.name}


static func cleanup() -> void:
	if _library != null:
		_library.free()
		_library = null
	_templates.clear()
