extends RefCounted
## Маршруты машин по заправке в объезд построек (колонки, колонны навеса, магазин…).
## Сетка 0,5 м, препятствия расширены на полкорпуса машины; поиск пути — AStarGrid2D,
## затем путь спрямляется (точки, между которыми видно напрямую, соединяются отрезком).

const CELL := 0.5
const AREA := Rect2(-46.0, -26.0, 92.0, 52.0)   # x, z, ширина, глубина
const INFLATE := 1.35                             # полширины машины + запас

var _grid := AStarGrid2D.new()
var _size := Vector2i.ZERO


func build(placeables: Array) -> void:
	_size = Vector2i(int(AREA.size.x / CELL), int(AREA.size.y / CELL))
	_grid.region = Rect2i(Vector2i.ZERO, _size)
	_grid.cell_size = Vector2.ONE
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_grid.update()
	for root in placeables:
		if not is_instance_valid(root):
			continue
		for r in _rects(root):
			_block(root, r)


## Прямоугольники препятствий в локальных координатах постройки: [центр Vector2, размер Vector2].
func _rects(root: Node3D) -> Array:
	var t := String(root.get_meta("ptype", ""))
	match t:
		"canopy":
			# Под навесом ездят — мешают только колонны.
			return [[Vector2(-13, 0), Vector2(1.2, 1.2)], [Vector2(0, 0), Vector2(1.2, 1.2)], [Vector2(13, 0), Vector2(1.2, 1.2)]]
		"fill":
			return [[Vector2(0, 0), Vector2(6.6, 7.5)]]
	var cat: Dictionary = preload("res://scripts/placeables.gd").CATALOG.get(t, {})
	if cat.is_empty() or cat.get("overhead", false) or cat.get("interior", false):
		return []
	return [[Vector2.ZERO, preload("res://scripts/placeables.gd").size_of(root)]]


func _block(root: Node3D, r: Array) -> void:
	var xf := root.global_transform
	var c: Vector2 = r[0]
	var half: Vector2 = r[1] * 0.5 + Vector2(INFLATE, INFLATE)
	var center := xf * Vector3(c.x, 0, c.y)
	var ax := (xf.basis * Vector3.RIGHT)
	ax.y = 0
	ax = ax.normalized()
	var az := (xf.basis * Vector3.BACK)
	az.y = 0
	az = az.normalized()
	var reach := half.length()
	var lo := _cell(Vector3(center.x - reach, 0, center.z - reach))
	var hi := _cell(Vector3(center.x + reach, 0, center.z + reach))
	for x in range(maxi(lo.x, 0), mini(hi.x, _size.x - 1) + 1):
		for y in range(maxi(lo.y, 0), mini(hi.y, _size.y - 1) + 1):
			var p := _world(Vector2i(x, y)) - center
			if absf(p.dot(ax)) <= half.x and absf(p.dot(az)) <= half.y:
				_grid.set_point_solid(Vector2i(x, y), true)


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(int(floor((p.x - AREA.position.x) / CELL)), int(floor((p.z - AREA.position.y) / CELL)))


func _world(c: Vector2i) -> Vector3:
	return Vector3(AREA.position.x + (c.x + 0.5) * CELL, 0, AREA.position.y + (c.y + 0.5) * CELL)


func is_free(p: Vector3) -> bool:
	var c := _cell(p)
	return _grid.is_in_boundsv(c) and not _grid.is_point_solid(c)


## Свободен ли отрезок (проверка с шагом в треть клетки).
func segment_free(a: Vector3, b: Vector3) -> bool:
	var d := b - a
	d.y = 0
	var n := maxi(1, int(d.length() / (CELL / 3.0)))
	for i in range(n + 1):
		if not is_free(a + d * (float(i) / n)):
			return false
	return true


## Путь от a до b (обе точки на земле). Пустой массив — пути нет.
func find(a: Vector3, b: Vector3) -> Array:
	var ca := _cell(a)
	var cb := _cell(b)
	if not (_grid.is_in_boundsv(ca) and _grid.is_in_boundsv(cb)):
		return []
	if _grid.is_point_solid(ca) or _grid.is_point_solid(cb):
		return []
	var cells := _grid.get_id_path(ca, cb)
	if cells.is_empty():
		return []
	var raw: Array = [a]
	for i in range(1, cells.size() - 1):
		raw.append(_world(cells[i]))
	raw.append(b)
	# Спрямление: из текущей точки тянемся к самой дальней видимой.
	var out: Array = [a]
	var i := 0
	while i < raw.size() - 1:
		var j := raw.size() - 1
		while j > i + 1 and not segment_free(raw[i], raw[j]):
			j -= 1
		out.append(raw[j])
		i = j
	return out


## Ближайшая свободная точка на луче from + dir * t, t от t0 до t1.
func free_along(from: Vector3, dir: Vector3, t0: float, t1: float) -> Vector3:
	var t := t0
	while t <= t1:
		var p := from + dir * t
		if is_free(p):
			return p
		t += CELL
	return from + dir * t0
