extends RefCounted
## Маленькие помощники для процедурной сборки 3D-объектов из примитивов.
## Использование: const B = preload("res://scripts/build.gd")

static var _mat_cache := {}


static func mat(color: Color, roughness := 0.6, metallic := 0.0, emission := Color.BLACK, emission_energy := 1.0) -> StandardMaterial3D:
	var key := "%s|%s|%s|%s|%s" % [color, roughness, metallic, emission, emission_energy]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if emission != Color.BLACK:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	_mat_cache[key] = m
	return m


static func paint(color: Color) -> StandardMaterial3D:
	## Автомобильная краска: металлик с лаком.
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = 0.55
	m.roughness = 0.28
	m.clearcoat_enabled = true
	m.clearcoat = 1.0
	m.clearcoat_roughness = 0.08
	return m


static func glass() -> StandardMaterial3D:
	var key := "__glass"
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.05, 0.08, 0.12, 0.85)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.metallic = 0.9
	m.roughness = 0.05
	_mat_cache[key] = m
	return m


static func box(parent: Node, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi


static func cylinder(parent: Node, radius: float, height: float, pos: Vector3, material: Material, segments := 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = segments
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi


static func cone(parent: Node, radius: float, height: float, pos: Vector3, material: Material, segments := 8) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = segments
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi


static func collider_box(body: CollisionObject3D, size: Vector3, pos: Vector3) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = pos
	body.add_child(cs)
	return cs


static func solid_box(parent: Node, size: Vector3, pos: Vector3, material: Material) -> StaticBody3D:
	## Коробка с коллизией (стены, бордюры, колонны).
	var body := StaticBody3D.new()
	body.position = pos
	parent.add_child(body)
	box(body, size, Vector3.ZERO, material)
	collider_box(body, size, Vector3.ZERO)
	return body


static func label3d(parent: Node, text: String, pos: Vector3, font_size := 64, color := Color.WHITE, pixel := 0.004) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.font_size = font_size
	l.pixel_size = pixel
	l.modulate = color
	l.outline_size = 0
	l.font = Game.ui_font
	l.double_sided = false
	parent.add_child(l)
	return l


static func noise_texture(freq: float, size := 512, normal := false, seed_value := 1) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.frequency = freq
	n.fractal_octaves = 5
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.noise = n
	if normal:
		t.as_normal_map = true
		t.bump_strength = 6.0
	return t


static func orient_segment(mi: Node3D, a: Vector3, b: Vector3) -> void:
	## Ставит цилиндр высотой 1 между точками a и b (в глобальных координатах).
	var d := b - a
	var length := d.length()
	if length < 0.0001:
		mi.visible = false
		return
	mi.visible = true
	var y := d / length
	var ref := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	mi.global_transform = Transform3D(Basis(x, y * length, z), (a + b) * 0.5)


static func catmull_path(points: Array, step := 1.0) -> PackedVector3Array:
	## Сглаживает ломаную кривой Катмулла–Рома (для плавных поворотов машин).
	var out := PackedVector3Array()
	var n := points.size()
	if n < 2:
		for p in points:
			out.append(p)
		return out
	for i in range(n - 1):
		var p0: Vector3 = points[maxi(i - 1, 0)]
		var p1: Vector3 = points[i]
		var p2: Vector3 = points[i + 1]
		var p3: Vector3 = points[mini(i + 2, n - 1)]
		var steps := maxi(1, int(ceil(p1.distance_to(p2) / step)))
		for s in range(steps):
			var t := float(s) / steps
			var t2 := t * t
			var t3 := t2 * t
			var p := 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
			out.append(p)
	out.append(points[n - 1])
	return out


static func extrude_profile(points: PackedVector2Array, width: float, bevel: float, material: Material) -> MeshInstance3D:
	## Вытягивает боковой профиль (x — вперёд, y — вверх) на ширину width по оси Z,
	## со скошенными кромками bevel. Плоское затенение (low-poly).
	var pts := points.duplicate()
	var area := 0.0
	for i in range(pts.size()):
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		area += a.x * b.y - b.x * a.y
	if area < 0.0:
		pts.reverse()          # теперь против часовой (обход с внешней нормалью справа)
	var n := pts.size()
	var edge_n: Array[Vector2] = []
	for i in range(n):
		var d := (pts[(i + 1) % n] - pts[i]).normalized()
		edge_n.append(Vector2(d.y, -d.x))
	var inset := PackedVector2Array()
	for i in range(n):
		var n1: Vector2 = edge_n[(i - 1 + n) % n]
		var n2: Vector2 = edge_n[i]
		var nv := (n1 + n2).normalized()
		var k := maxf(0.35, nv.dot(n2))
		inset.append(pts[i] - nv * bevel / k)
	var hw := width * 0.5
	var zo := hw - bevel
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(n):
		var j := (i + 1) % n
		var en: Vector2 = edge_n[i]
		var out := Vector3(en.x, en.y, 0)
		var a := Vector3(pts[i].x, pts[i].y, -zo)
		var b := Vector3(pts[j].x, pts[j].y, -zo)
		var c := Vector3(pts[j].x, pts[j].y, zo)
		var d := Vector3(pts[i].x, pts[i].y, zo)
		_quad(st, a, b, c, d, out)
		for side in [1.0, -1.0]:
			var p1 := Vector3(pts[i].x, pts[i].y, zo * side)
			var p2 := Vector3(pts[j].x, pts[j].y, zo * side)
			var q2 := Vector3(inset[j].x, inset[j].y, hw * side)
			var q1 := Vector3(inset[i].x, inset[i].y, hw * side)
			_quad(st, p1, p2, q2, q1, (out + Vector3(0, 0, side)).normalized())
	var tris := Geometry2D.triangulate_polygon(inset)
	for side in [1.0, -1.0]:
		for t in range(0, tris.size(), 3):
			var a := Vector3(inset[tris[t]].x, inset[tris[t]].y, hw * side)
			var b := Vector3(inset[tris[t + 1]].x, inset[tris[t + 1]].y, hw * side)
			var c := Vector3(inset[tris[t + 2]].x, inset[tris[t + 2]].y, hw * side)
			_tri(st, a, b, c, Vector3(0, 0, side))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = material
	return mi


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, expected: Vector3) -> void:
	_tri(st, a, b, c, expected)
	_tri(st, a, c, d, expected)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, expected: Vector3) -> void:
	# В Godot лицевая сторона — обход по часовой стрелке; нормаль направляем наружу.
	var nrm := (c - a).cross(b - a)
	if nrm.length_squared() < 1e-12:
		return
	if nrm.dot(expected) < 0.0:
		var tmp := b
		b = c
		c = tmp
		nrm = -nrm
	nrm = nrm.normalized()
	for v in [a, b, c]:
		st.set_normal(nrm)
		st.add_vertex(v)

## Склеивает простые неподвижные меши (безымянные box/cylinder/cone/sphere без скриптов и детей)
## у каждого родителя в один меш на материал: сотни вызовов отрисовки превращаются в десяток.
## Именованные меши (на них ссылается код) не трогаются. Склеенный меш остаётся у того же
## родителя, поэтому всё, что двигается вместе с родителем, двигается и дальше.
## chunk > 0 — меши прямо у root дополнительно делятся на участки chunk×chunk м,
## чтобы камера отсекала то, что вне кадра.
static func merge_static(root: Node, chunk := 0.0) -> int:
	var groups := {}
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		if not _mergeable(mi):
			continue
		var parent: Node = mi.get_parent()
		var cell := Vector2i.ZERO
		if chunk > 0.0 and parent == root:
			cell = Vector2i(floori(mi.position.x / chunk), floori(mi.position.z / chunk))
		for s in range(mi.mesh.get_surface_count()):
			var m: Material = mi.get_active_material(s)
			var key := "%d|%d|%d|%d|%d|%d" % [parent.get_instance_id(), m.get_instance_id() if m else 0, mi.cast_shadow, mi.layers, cell.x, cell.y]
			if not groups.has(key):
				groups[key] = {"parent": parent, "mat": m, "shadow": mi.cast_shadow, "layers": mi.layers, "items": [], "nodes": []}
			groups[key].items.append([mi.mesh, s, mi.transform])
			groups[key].nodes.append(mi)
	var removed := {}
	var merged := 0
	for key in groups:
		var g: Dictionary = groups[key]
		if g.items.size() < 2:
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for it in g.items:
			st.append_from(it[0], it[1], it[2])
		var out := MeshInstance3D.new()
		out.mesh = st.commit()
		out.material_override = g.mat
		out.cast_shadow = g.shadow
		out.layers = g.layers
		(g.parent as Node).add_child(out)
		out.name = "Merged"
		for n in g.nodes:
			removed[n] = true
		merged += g.items.size()
	# Меш с несколькими поверхностями убираем, только если склеены все его поверхности.
	for n in removed:
		var all_in := true
		for key in groups:
			if groups[key].items.size() < 2 and groups[key].nodes.has(n):
				all_in = false
		if all_in:
			(n as Node).get_parent().remove_child(n)
			(n as Node).free()
	return merged


static func _mergeable(mi: MeshInstance3D) -> bool:
	return mi.mesh is PrimitiveMesh and mi.get_script() == null and mi.get_child_count() == 0 \
		and not mi.top_level and mi.visible and mi.material_overlay == null \
		and mi.visibility_range_end == 0.0 and String(mi.name).begins_with("@") \
		and mi.get_parent() is Node3D


## Перестраивает mesh в набор трубок (шлангов) вдоль ломаных paths (глобальные или локальные точки).
static func tube_mesh(mesh: ArrayMesh, paths: Array, radius: float, sides := 8) -> void:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for path in paths:
		var pts: PackedVector3Array = path
		var n := pts.size()
		if n < 2:
			continue
		var prev_x := Vector3.ZERO
		for i in range(n):
			var dir := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)])
			if dir.length_squared() < 1e-10:
				dir = Vector3.DOWN
			dir = dir.normalized()
			# Опорная ось без перекручивания: переносим предыдущую, иначе берём «вверх».
			var x := prev_x - dir * prev_x.dot(dir) if prev_x != Vector3.ZERO else Vector3.ZERO
			if x.length_squared() < 1e-6:
				var ref := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
				x = ref.cross(dir)
			x = x.normalized()
			prev_x = x
			var y := dir.cross(x)
			var base := verts.size()
			for k in range(sides):
				var ang := TAU * k / sides
				var nrm := x * cos(ang) + y * sin(ang)
				verts.append(pts[i] + nrm * radius)
				norms.append(nrm)
			if i > 0:
				var pb := base - sides
				for k in range(sides):
					var k2 := (k + 1) % sides
					idx.append_array([pb + k, base + k, base + k2, pb + k, base + k2, pb + k2])
	mesh.clear_surfaces()
	if idx.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)


static var _scene_cache := {}
static var _tex_cache := {}


static func model(parent: Node, model_name: String, pos := Vector3.ZERO, rot_y := 0.0, scale := 1.0) -> Node3D:
	## Модель Poly Haven (CC0) из res://assets/models/<имя>/<имя>.gltf.
	if not _scene_cache.has(model_name):
		_scene_cache[model_name] = load("res://assets/models/%s/%s.gltf" % [model_name, model_name])
	var scene: PackedScene = _scene_cache[model_name]
	var inst: Node3D = scene.instantiate()
	inst.position = pos
	inst.rotation.y = rot_y
	inst.scale = Vector3.ONE * scale
	parent.add_child(inst)
	return inst


static func tex_mat(tex_name: String, uv_scale := 0.5, tint := Color.WHITE, metallic := 0.0, roughness := 1.0, world := true) -> StandardMaterial3D:
	## PBR-материал из текстур Poly Haven (цвет, рельеф, шероховатость), наложение по мировым координатам.
	var key := "%s|%s|%s|%s|%s|%s" % [tex_name, uv_scale, tint, metallic, roughness, world]
	if _tex_cache.has(key):
		return _tex_cache[key]
	var base := "res://assets/textures/%s_%s_1k.jpg"
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = load(base % [tex_name, "diff"])
	m.normal_enabled = true
	m.normal_texture = load(base % [tex_name, "nor_gl"])
	m.roughness = roughness
	m.roughness_texture = load(base % [tex_name, "rough"])
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.metallic = metallic
	m.uv1_triplanar = true
	m.uv1_world_triplanar = world
	m.uv1_scale = Vector3.ONE * uv_scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_tex_cache[key] = m
	return m