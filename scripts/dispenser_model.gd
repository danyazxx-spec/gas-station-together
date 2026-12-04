extends RefCounted
## Модель топливораздаточной колонки: «PEMEX Gas Station» (Paul, sketchfab.com, CC-BY-4.0).
## Из меша вырезаются запечённые шланги и пистолеты (в игре свои — их можно снимать),
## фирменные цвета и логотипы чужой марки заменены на наши (текстура magistral_baseColor.png).
## Результат: меш в локальных координатах колонки — длинная сторона по X, пистолеты по ±Z, низ на y = 0.

const PATH := "res://assets/pemex_gas_station/scene.gltf"
const ALBEDO := "res://assets/pemex_gas_station/textures/magistral_baseColor.png"
const SCALE := 0.6
## Положение держателей пистолетов (x для каждого вида топлива, высота, отступ по Z) после масштаба.
const HOLSTER_X := [-0.40, 0.0, 0.40]
const HOLSTER_Y := 1.42
const FACE_Z := 0.29
const TOP_Y := 3.3

static var _mesh: ArrayMesh = null
static var nozzle_meshes := {}      # "black"/"red"/"green" -> ArrayMesh, центр в (0,0,0), масштаб SCALE
static var _tried := false


static func available() -> bool:
	_build()
	return _mesh != null


static func mesh() -> ArrayMesh:
	_build()
	return _mesh


static func _build() -> void:
	if _tried:
		return
	_tried = true
	if not ResourceLoader.exists(PATH):
		return
	var inst: Node = (load(PATH) as PackedScene).instantiate()
	var found := _find_mesh(inst, Transform3D.IDENTITY)
	if found.is_empty():
		inst.free()
		return
	var mi: MeshInstance3D = found.node
	var xf: Transform3D = found.xf
	var src := mi.mesh
	var arrays := src.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]

	# Связные части меша (вершины объединяем по позиции — швы развёртки их дублируют).
	var key_to_id := {}
	var vid := PackedInt32Array()
	vid.resize(verts.size())
	for i in range(verts.size()):
		var k := verts[i].snappedf(0.0005)
		if not key_to_id.has(k):
			key_to_id[k] = key_to_id.size()
		vid[i] = key_to_id[k]
	var parent := PackedInt32Array()
	parent.resize(key_to_id.size())
	for i in range(parent.size()):
		parent[i] = i
	for t in range(0, idx.size(), 3):
		var a := _find(parent, vid[idx[t]])
		for k in [1, 2]:
			var b := _find(parent, vid[idx[t + k]])
			if a != b:
				parent[b] = a
	var parts := {}
	for t in range(0, idx.size(), 3):
		var r := _find(parent, vid[idx[t]])
		if not parts.has(r):
			parts[r] = {"box": AABB(verts[idx[t]], Vector3.ZERO), "uv": Rect2(uvs[idx[t]], Vector2.ZERO)}
		for k in range(3):
			parts[r].box = (parts[r].box as AABB).expand(verts[idx[t + k]])
			parts[r].uv = (parts[r].uv as Rect2).expand(uvs[idx[t + k]])
	var drop := {}
	for r in parts:
		var b: AABB = parts[r].box
		var uv: Rect2 = parts[r].uv
		var hose := b.size.y > 5.0 and uv.position.x < 0.555
		var nozzle := b.size.y > 0.5 and b.size.y < 0.7 and b.size.x < 0.2
		var bit := b.size.x < 0.08 and b.size.y < 0.08 and b.position.y > 1.6 and b.position.y < 2.0
		if hose or nozzle or bit:
			drop[r] = true
		if nozzle:
			var color := "black" if uv.position.x < 0.4 else ("red" if uv.position.x < 0.65 else "green")
			if not nozzle_meshes.has(color):
				nozzle_meshes[color] = r

	# Нормализация: центр корпуса в (0, 0), низ на 0, масштаб.
	var kept := PackedInt32Array()
	var box := AABB()
	var first := true
	for t in range(0, idx.size(), 3):
		if drop.has(_find(parent, vid[idx[t]])):
			continue
		for k in range(3):
			kept.append(idx[t + k])
			var p := xf * verts[idx[t + k]]
			if first:
				box = AABB(p, Vector3.ZERO)
				first = false
			else:
				box = box.expand(p)
	var norm := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * SCALE), Vector3.ZERO) \
		* Transform3D(Basis.IDENTITY, Vector3(-box.get_center().x, -box.position.y, -box.get_center().z)) * xf
	var new_verts := PackedVector3Array()
	new_verts.resize(verts.size())
	for i in range(verts.size()):
		new_verts[i] = norm * verts[i]
	arrays[Mesh.ARRAY_VERTEX] = new_verts
	var normals = arrays[Mesh.ARRAY_NORMAL]
	if normals != null:
		var nb := norm.basis.inverse().transposed()
		var nn := PackedVector3Array()
		nn.resize(normals.size())
		for i in range(normals.size()):
			nn[i] = (nb * normals[i]).normalized()
		arrays[Mesh.ARRAY_NORMAL] = nn
	arrays[Mesh.ARRAY_TANGENT] = null
	arrays[Mesh.ARRAY_INDEX] = kept
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var st := SurfaceTool.new()
	st.create_from(out, 0)
	st.generate_tangents()
	out = st.commit()
	var mat: Material = src.surface_get_material(0)
	if mat is StandardMaterial3D:
		mat = (mat as StandardMaterial3D).duplicate()
		if ResourceLoader.exists(ALBEDO):
			(mat as StandardMaterial3D).albedo_texture = load(ALBEDO)
	out.surface_set_material(0, mat)
	_mesh = out
	# Пистолеты: по одному мешу каждого цвета, центр в нуле, тот же масштаб.
	for color in nozzle_meshes.keys():
		var root_id: int = nozzle_meshes[color]
		var nidx := PackedInt32Array()
		var nbox := AABB()
		var nfirst := true
		for t in range(0, idx.size(), 3):
			if _find(parent, vid[idx[t]]) != root_id:
				continue
			for k in range(3):
				nidx.append(idx[t + k])
				var p := xf * verts[idx[t + k]]
				if nfirst:
					nbox = AABB(p, Vector3.ZERO)
					nfirst = false
				else:
					nbox = nbox.expand(p)
		var nxf := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * SCALE), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -nbox.get_center()) * xf
		var na := src.surface_get_arrays(0)
		var nv := PackedVector3Array()
		nv.resize(verts.size())
		for i in range(verts.size()):
			nv[i] = nxf * verts[i]
		na[Mesh.ARRAY_VERTEX] = nv
		na[Mesh.ARRAY_TANGENT] = null
		na[Mesh.ARRAY_INDEX] = nidx
		var nm := ArrayMesh.new()
		nm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, na)
		nm.surface_set_material(0, mat)
		nozzle_meshes[color] = nm
	inst.free()


static func _find(p: PackedInt32Array, x: int) -> int:
	while p[x] != x:
		p[x] = p[p[x]]
		x = p[x]
	return x


static func _find_mesh(n: Node, parent_xf: Transform3D) -> Dictionary:
	var xf := parent_xf
	if n is Node3D:
		xf = parent_xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		return {"node": n, "xf": xf}
	for c in n.get_children():
		var r := _find_mesh(c, xf)
		if not r.is_empty():
			return r
	return {}
