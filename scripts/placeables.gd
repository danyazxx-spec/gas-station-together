extends RefCounted
## Каталог построек и их сборка. Каждая постройка — Node3D с метой "ptype", собранная в локальных
## координатах, поэтому её можно двигать и поворачивать целиком.

const SIGN = preload("res://scripts/station_sign.gd")
const B = preload("res://scripts/build.gd")
const PUMP_SCRIPT = preload("res://scripts/fuel_pump.gd")
const RACK_SCRIPT = preload("res://scripts/service_rack.gd")
const AIR_SCRIPT = preload("res://scripts/air_station.gd")
const TANK_PATH := "res://assets/gas_tank/scene.gltf"

## size — площадь на земле (по X и Z), overhead — над головой (не мешает другим постройкам),
## unique — единственная, её можно только передвигать, comfort — очки уюта.
const CATALOG := {
	"pump": {"name": "Колонка", "price": 90000.0, "size": Vector2(5.0, 1.4), "buy": true, "comfort": 0.0},
	"canopy": {"name": "Навес", "price": 60000.0, "size": Vector2(30.0, 14.0), "buy": true, "overhead": true, "comfort": 0.0},
	"coffee": {"name": "Кофейная тележка", "price": 25000.0, "size": Vector2(2.2, 1.1), "buy": true, "comfort": 3.0},
	"bench": {"name": "Уличные сиденья", "price": 3000.0, "size": Vector2(3.3, 0.65), "buy": true, "comfort": 2.0},
	"planter": {"name": "Клумба", "price": 2000.0, "size": Vector2(1.9, 0.9), "buy": true, "comfort": 1.5},
	"tree": {"name": "Растение в кадке", "price": 2500.0, "size": Vector2(0.9, 0.9), "buy": true, "comfort": 1.5},
	"lamp": {"name": "Фонарь", "price": 6000.0, "size": Vector2(0.7, 0.5), "buy": true, "comfort": 1.0},
	"trash": {"name": "Урны", "price": 800.0, "size": Vector2(1.9, 0.6), "buy": true, "comfort": 1.0},
	"barrier": {"name": "Бетонный блок", "price": 1500.0, "size": Vector2(1.6, 0.7), "buy": true, "comfort": 0.0},
	"tyres": {"name": "Покрышки и бочка", "price": 600.0, "size": Vector2(1.6, 0.8), "buy": true, "comfort": 0.5},
	"air": {"name": "Аппарат подкачки шин", "price": 35000.0, "size": Vector2(1.5, 0.85), "buy": true, "comfort": 0.0},
	"store": {"name": "Магазин", "price": 0.0, "size": Vector2(22.0, 11.6), "unique": true, "comfort": 0.0},
	"register": {"name": "Касса", "price": 15000.0, "size": Vector2(2.2, 2.0), "buy": true, "interior": true, "comfort": 0.0},
	"shelf": {"name": "Стеллаж со снеками", "price": 8000.0, "size": Vector2(3.4, 1.0), "buy": true, "interior": true, "comfort": 0.0},
	"fridge": {"name": "Холодильник с напитками", "price": 12000.0, "size": Vector2(2.5, 0.8), "buy": true, "interior": true, "comfort": 0.0},
	"hotdog": {"name": "Стенд с хот-догами", "price": 15000.0, "size": Vector2(1.9, 0.9), "buy": true, "interior": true, "comfort": 0.0},
	"pylon": {"name": "Стела с ценами", "price": 0.0, "size": Vector2(2.6, 0.6), "unique": true, "comfort": 0.0},
	"fill": {"name": "Точка слива и резервуар", "price": 0.0, "size": Vector2(6.6, 7.5), "unique": true, "comfort": 0.0},
}
## Клавиши 1–0 — первые десять, Shift+1… — остальные.
const BUY_ORDER: Array[String] = ["pump", "canopy", "register", "shelf", "fridge", "hotdog", "air", "coffee", "bench", "lamp",
	"planter", "tree", "trash", "barrier"]
## Магазин: высота пола внутри, длина пандуса ко входу, ширина (растёт с расширениями)
## и где внутри ничего ставить нельзя — проход от двери (в координатах магазина).
const STORE_FLOOR := 0.35
const STORE_RAMP := 2.2
const STORE_BASE_W := 22.0
const STORE_EXT_W := 4.0
const STORE_BLOCKED := [Rect2(-1.4, 1.4, 2.8, 2.0)]
const SHOP_TYPES := ["shelf", "fridge", "hotdog"]

const DEFAULT_LAYOUT := [
	{"type": "store", "x": 0.0, "z": -17.0, "rot": 0.0},
	{"type": "canopy", "x": 0.0, "z": 0.0, "rot": 0.0},
	{"type": "pump", "x": -6.0, "z": 0.0, "rot": 0.0},
	{"type": "pump", "x": 6.0, "z": 0.0, "rot": 0.0},
	{"type": "pylon", "x": -37.0, "z": 15.0, "rot": 25.0},
	{"type": "fill", "x": -27.8, "z": -3.5, "rot": 0.0},
	{"type": "air", "x": 1.9, "z": 0.0, "rot": 0.0},
	{"type": "trash", "x": -11.5, "z": -1.0, "rot": 0.0},
	{"type": "register", "x": 5.0, "z": -1.6, "rot": 0.0, "in": "store"},
]

## Торговое оборудование, которое стоит в магазине с самого начала (полное).
const DEFAULT_SHOP := [
	{"type": "shelf", "x": -8.0, "z": -0.6, "rot": 0.0, "in": "store", "stock": 999},
	{"type": "shelf", "x": -3.8, "z": -0.6, "rot": 0.0, "in": "store", "stock": 999},
	{"type": "fridge", "x": -8.9, "z": -2.65, "rot": 0.0, "in": "store", "stock": 999},
	{"type": "fridge", "x": -6.3, "z": -2.65, "rot": 0.0, "in": "store", "stock": 999},
	{"type": "hotdog", "x": -2.6, "z": -2.6, "rot": 0.0, "in": "store", "stock": 4},
]


static func create(main: Node, ptype: String) -> Node3D:
	var root := Node3D.new()
	root.set_meta("ptype", ptype)
	root.name = ptype.capitalize()
	main.add_child(root)
	match ptype:
		"pump": _pump(main, root)
		"canopy": _canopy(main, root)
		"store": _store(main, root)
		"pylon": _pylon(main, root)
		"fill": _fill(root)
		"trash": _trash(root)
		"coffee": _coffee(root)
		"bench": _bench(root)
		"planter": _planter(root)
		"tree": _tree(root)
		"lamp": _lamp(main, root)
		"barrier": _barrier(root)
		"tyres": _tyres(root)
		"air": _air(root)
		"register": _register(main, root)
		"shelf", "fridge", "hotdog": _shop_unit(main, root, ptype)
	B.merge_static(root)   # сотни мелких коробок постройки → по одному мешу на материал
	return root


static func _light(main: Node, parent: Node3D, pos: Vector3, energy: float, rng: float, color: Color, min_level := 0.0) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.omni_range = rng
	l.light_energy = energy
	l.light_color = color
	l.shadow_enabled = false
	l.set_meta("energy", energy)
	l.set_meta("min", min_level)
	parent.add_child(l)
	main.night_lights.append(l)
	return l


static func _rain_blocker(root: Node3D, size: Vector3, pos: Vector3) -> void:
	## Капли дождя исчезают при касании крыши.
	var b := GPUParticlesCollisionBox3D.new()
	b.size = size
	b.position = pos
	root.add_child(b)


static func _metal(tint := Color(0.9, 0.9, 0.92)) -> StandardMaterial3D:
	## Окрашенная металлическая панель.
	var m := B.mat(tint, 0.32, 0.15)
	m.clearcoat_enabled = true
	m.clearcoat = 0.4
	return m


static func _steel() -> StandardMaterial3D:
	## Шлифованная нержавейка.
	var m := B.mat(Color(0.78, 0.79, 0.81), 0.28, 0.9)
	m.anisotropy_enabled = true
	m.anisotropy = 0.6
	return m


static func _pump(main: Node, root: Node3D) -> void:
	var island := B.tex_mat("dashed_anti_skid_tiles", 0.8, Color(1.25, 1.25, 1.22))
	var curb := B.tex_mat("concrete_floor_02", 0.6, Color(0.95, 0.95, 0.93))
	var yellow := B.mat(Color(0.95, 0.72, 0.05), 0.5)
	var black := B.mat(Color(0.05, 0.05, 0.05), 0.6)
	B.solid_box(root, Vector3(5.0, 0.18, 1.3), Vector3(0, 0.09, 0), curb)
	B.box(root, Vector3(4.9, 0.01, 1.2), Vector3(0, 0.185, 0), island)
	# Жёлто-чёрные отбойники на торцах островка.
	for ex in [-2.5, 2.5]:
		for k in range(5):
			B.box(root, Vector3(0.04, 0.17, 0.26), Vector3(ex + signf(ex) * 0.02, 0.09, -0.52 + k * 0.26), yellow if k % 2 == 0 else black)
	# Защитные столбики: сталь с жёлтой краской и чёрными полосами.
	for ex in [-2.25, 2.25]:
		var post := B.cylinder(root, 0.1, 1.0, Vector3(ex, 0.68, 0), yellow, 16)
		post.name = "Bollard"
		for h in [0.45, 0.85]:
			B.cylinder(root, 0.103, 0.08, Vector3(ex, 0.18 + h, 0), black, 16)
		B.cylinder(root, 0.11, 0.03, Vector3(ex, 1.19, 0), _steel(), 16)
	var pump: StaticBody3D = PUMP_SCRIPT.new()
	pump.position = Vector3(0, 0.18, 0)
	root.add_child(pump)
	pump.setup(main.next_pump_number())
	var rack: StaticBody3D = RACK_SCRIPT.new()
	rack.position = Vector3(-1.6, 0.18, 0)
	root.add_child(rack)
	rack.setup()
	root.set_meta("pump", pump)
	root.set_meta("rack", rack)


static func _canopy(main: Node, root: Node3D) -> void:
	var brand := B.mat(Color(0.0, 0.5, 0.55), 0.35, 0.2, Color(0.0, 0.8, 0.85), 2.5)
	var concrete: Material = main.concrete_material
	var y := 5.6
	B.box(root, Vector3(30, 0.1, 13), Vector3(0, -0.04, 0), concrete)
	var paint := B.mat(Color(0.92, 0.92, 0.88), 0.6)
	var yellow := B.mat(Color(0.95, 0.75, 0.1), 0.6)
	for z in [6.2, 0.0, -6.2]:
		B.box(root, Vector3(24, 0.012, 0.12), Vector3(0, 0.014, z), yellow if z == 0.0 else paint)
	# Крыша: металлический потолок, облицовка по периметру, светящиеся полосы.
	B.box(root, Vector3(30, 0.6, 14), Vector3(0, y, 0), _metal(Color(0.95, 0.95, 0.96)))
	# Потолок из белых панелей со швами.
	var seam := B.mat(Color(0.55, 0.56, 0.58), 0.5, 0.3)
	for i in range(1, 15):
		B.box(root, Vector3(0.03, 0.01, 13.8), Vector3(-15.0 + i * 2.0, y - 0.305, 0), seam)
	for k in range(1, 7):
		B.box(root, Vector3(29.8, 0.01, 0.03), Vector3(0, y - 0.305, -7.0 + k * 2.0), seam)
	_rain_blocker(root, Vector3(30.4, 0.8, 14.4), Vector3(0, y, 0))
	var fascia := _metal(Color(0.97, 0.97, 0.98))
	for side in [1.0, -1.0]:
		B.box(root, Vector3(30.3, 1.1, 0.12), Vector3(0, y + 0.05, side * 7.06), fascia)
		B.box(root, Vector3(0.12, 1.1, 14.3), Vector3(side * 15.06, y + 0.05, 0), fascia)
		for yy in [y - 0.42, y + 0.52]:
			B.box(root, Vector3(30.32, 0.09, 0.13), Vector3(0, yy, side * 7.07), brand)
			B.box(root, Vector3(0.13, 0.09, 14.32), Vector3(side * 15.07, yy, 0), brand)
		var sign_label := B.label3d(root, "МАГИСТРАЛЬ", Vector3(0, y + 0.05, side * 7.13), 180, Color(0.0, 0.45, 0.5), 0.006)
		sign_label.rotation.y = 0.0 if side == 1.0 else PI
		SIGN.register(sign_label, "canopy", SIGN.CANOPY_HALF * 2.0, side)
	# Квадратные колонны в стальной облицовке.
	for x in [-13.0, 0.0, 13.0]:
		B.solid_box(root, Vector3(1.2, 0.18, 1.2), Vector3(x, 0.09, 0), B.tex_mat("concrete_floor_02", 0.6, Color(0.95, 0.95, 0.93)))
		B.solid_box(root, Vector3(0.6, 5.3, 0.6), Vector3(x, 2.8, 0), _steel())
		B.box(root, Vector3(0.7, 0.25, 0.7), Vector3(x, 0.3, 0), B.mat(Color(0.95, 0.72, 0.05), 0.5))
	var panel := B.mat(Color(1, 1, 1), 0.2, 0.0, Color(1.0, 0.97, 0.92), 2.6)
	for x in [-10.0, -3.5, 3.5, 10.0]:
		for z in [-3.5, 3.5]:
			B.box(root, Vector3(2.4, 0.04, 0.5), Vector3(x, y - 0.31, z), panel)
			var l := _light(main, root, Vector3(x, y - 0.6, z), 1.0, 10.0, Color(1.0, 0.96, 0.9), 0.3)
			l.omni_attenuation = 0.8


static func _store(main: Node, root: Node3D) -> void:
	var facade := B.tex_mat("rectangular_facade_tiles_02", 0.35, Color(0.92, 0.92, 0.9))
	var plinth := B.tex_mat("concrete_tile_facade", 0.6, Color(0.55, 0.56, 0.58))
	var alu := _steel()
	var brand := B.mat(Color(0.0, 0.5, 0.55), 0.35, 0.2, Color(0.0, 0.8, 0.85), 2.2)
	var dark := B.mat(Color(0.12, 0.13, 0.15), 0.5, 0.4)
	var store_glass := StandardMaterial3D.new()
	store_glass.albedo_color = Color(0.55, 0.65, 0.7, 0.18)
	store_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	store_glass.metallic = 0.4
	store_glass.roughness = 0.03
	# Корпус: задняя и боковые стены, крыша с парапетом. Внутрь можно зайти: пол на высоте
	# STORE_FLOOR, ко входу ведёт пандус, в витрине проём с раздвижными дверями.
	# Ширина W растёт на 4 м с каждым расширением (поровну в обе стороны, дверь остаётся в центре).
	var W := store_width()
	var hw := W * 0.5
	var pane := hw - 0.3 - 1.25                 # ширина стекла от двери до стены
	var pane_x := 1.25 + pane * 0.5
	root.set_meta("size", Vector2(W, 11.6))
	var body := StaticBody3D.new()
	body.name = "StoreBody"
	root.add_child(body)
	B.collider_box(body, Vector3(W, STORE_FLOOR, 7.2), Vector3(0, STORE_FLOOR * 0.5, 0))           # пол
	B.collider_box(body, Vector3(W, 4.2, 0.3), Vector3(0, 2.1, -3.35))                             # задняя стена
	for sx in [-1.0, 1.0]:
		B.collider_box(body, Vector3(0.3, 4.2, 7), Vector3(sx * (hw - 0.15), 2.1, 0))               # боковые
		B.collider_box(body, Vector3(pane, 3.3, 0.2), Vector3(sx * pane_x, 2.0, 3.45))              # витрина
	B.collider_box(body, Vector3(W, 0.45, 7), Vector3(0, 4.4, 0))                                  # крыша
	_rain_blocker(root, Vector3(W + 0.4, 4.8, 7.4), Vector3(0, 2.4, 0))
	B.box(body, Vector3(W, 4.2, 0.3), Vector3(0, 2.1, -3.35), facade)
	for sx in [-1.0, 1.0]:
		B.box(body, Vector3(0.3, 4.2, 7), Vector3(sx * (hw - 0.15), 2.1, 0), facade)
	B.box(body, Vector3(W + 0.2, 0.35, 7.2), Vector3(0, 0.175, 0), plinth)
	B.box(body, Vector3(W + 0.4, 0.45, 7.1), Vector3(0, 4.4, -0.05), dark)   # чуть утоплена, чтобы не мерцала с фризом
	B.box(body, Vector3(W + 0.5, 0.9, 0.2), Vector3(0, 4.15, 3.6), _metal(Color(0.97, 0.97, 0.98)))
	B.box(body, Vector3(W + 0.52, 0.1, 0.22), Vector3(0, 3.72, 3.61), brand)
	B.box(body, Vector3(W + 0.52, 0.1, 0.22), Vector3(0, 4.58, 3.61), brand)
	var sign_label := B.label3d(body, "МАГАЗИН  ·  КАФЕ  24", Vector3(0, 4.15, 3.72), 110, Color(0.0, 0.45, 0.5), 0.0055)
	sign_label.double_sided = false
	# Витрина: стекло и алюминиевые стойки, посередине проём со входом.
	for sx in [-1.0, 1.0]:
		B.box(body, Vector3(pane, 3.3, 0.04), Vector3(sx * pane_x, 2.0, 3.45), store_glass)
		for yy in [0.38, 2.7]:
			B.box(body, Vector3(pane, 0.1, 0.14), Vector3(sx * pane_x, yy, 3.45), alu)
		B.box(body, Vector3(0.14, 3.3, 0.16), Vector3(sx * 1.25, 2.0, 3.45), alu)   # дверная коробка
	var posts := int(round((W - 1.0) / 1.9))
	for i in range(posts + 1):
		var x := -(hw - 0.5) + i * ((W - 1.0) / posts)
		if absf(x) > 1.4:
			B.box(body, Vector3(0.1, 3.3, 0.14), Vector3(x, 2.0, 3.45), alu)
	B.box(body, Vector3(W - 0.6, 0.1, 0.14), Vector3(0, 3.62, 3.45), alu)
	B.box(body, Vector3(2.5, 0.12, 0.16), Vector3(0, STORE_FLOOR + 2.3, 3.45), alu)
	B.box(body, Vector3(2.4, 0.9, 0.04), Vector3(0, 3.15, 3.45), store_glass)
	var door := Node3D.new()
	door.set_script(preload("res://scripts/store_door.gd"))
	door.name = "Door"
	door.position = Vector3(0, STORE_FLOOR, 3.52)
	body.add_child(door)
	door.build(store_glass, alu)
	var open_sign := B.label3d(body, "ВХОД  ·  24 ЧАСА", Vector3(0, STORE_FLOOR + 2.48, 3.56), 40, Color(0.1, 0.8, 0.4), 0.004)
	open_sign.outline_size = 0
	# Интерьер: пол, потолок со светом. Стеллажи, холодильники, стенд с хот-догами и кассы —
	# отдельные постройки внутри магазина (их покупают и переставляют в режиме строительства).
	B.box(body, Vector3(W - 0.7, 0.02, 6.6), Vector3(0, 0.36, 0), B.tex_mat("large_grey_tiles", 0.5, Color(0.95, 0.95, 0.95)))
	B.box(body, Vector3(W - 0.7, 0.05, 6.6), Vector3(0, 3.65, 0), B.mat(Color(0.95, 0.95, 0.94), 0.8))
	var lamps := int(floor((W - 2.0) / 5.0))
	for i in range(lamps):
		var x := -(lamps - 1) * 2.5 + i * 5.0
		B.box(body, Vector3(3.0, 0.04, 0.5), Vector3(x, 3.6, 0.5), B.mat(Color(1, 1, 1), 0.2, 0.0, Color(1.0, 0.97, 0.9), 3.0))
	B.box(body, Vector3(W - 0.7, 3.2, 0.05), Vector3(0, 2.0, -3.15), B.mat(Color(0.93, 0.92, 0.88), 0.85))
	for x in [-W * 0.25, W * 0.25]:
		_light(main, root, Vector3(x, 3.0, 0), 1.2, 9.0 + store_ext() * 1.0, Color(1.0, 0.95, 0.85), 0.6)
	# Пандус ко входу во всю ширину и козырёк над дверью.
	var ramp_len := Vector2(STORE_RAMP, STORE_FLOOR).length()
	var ang := atan2(STORE_FLOOR, STORE_RAMP)
	var ramp := B.solid_box(root, Vector3(W, 0.2, ramp_len), Vector3.ZERO, B.tex_mat("large_grey_tiles", 0.5, Color(0.8, 0.8, 0.8)))
	ramp.rotation.x = ang
	ramp.position = Vector3(0, STORE_FLOOR * 0.5, 3.6 + STORE_RAMP * 0.5) - Vector3(0, cos(ang), sin(ang)) * 0.1
	B.box(root, Vector3(6.0, 0.12, 2.0), Vector3(0, 3.3, 4.5), _metal())
	_light(main, root, Vector3(0, 3.0, 5.0), 1.5, 9.0, Color(1.0, 0.85, 0.6))
	var paint := B.mat(Color(0.92, 0.92, 0.88), 0.6)
	var lines := int(floor((hw + 5.0) / 4.0))
	for i in range(-lines, lines + 1):
		var x := i * 4.0
		if absf(x) < 3.0:
			continue
		B.box(root, Vector3(0.12, 0.012, 4.0), Vector3(x, 0.006, 8.0), paint)


## Магазин: ширина с учётом расширений, его размер на земле и прямоугольник, где внутри можно ставить
## оборудование (в координатах магазина).
static func store_ext() -> int:
	return Game.store_ext


static func store_width() -> float:
	return STORE_BASE_W + STORE_EXT_W * Game.store_ext


static func store_inside() -> Rect2:
	var hw := store_width() * 0.5
	return Rect2(-hw + 0.4, -3.1, store_width() - 0.8, 6.45)


## Размер постройки на земле: у магазина — с учётом расширений.
static func size_of(root: Node3D) -> Vector2:
	if root.has_meta("size"):
		return root.get_meta("size")
	return CATALOG[root.get_meta("ptype")].size

static func _pylon(main: Node, root: Node3D) -> void:
	var frame := B.mat(Color(0.18, 0.2, 0.22), 0.4, 0.6)
	var brand := B.mat(Color(0.0, 0.5, 0.55), 0.35, 0.2, Color(0.0, 0.75, 0.8), 2.0)
	var screen := B.mat(Color(0.02, 0.02, 0.03), 0.3)
	B.box(root, Vector3(2.6, 7.5, 0.5), Vector3(0, 3.75, 0), frame)
	B.box(root, Vector3(2.5, 1.2, 0.56), Vector3(0, 6.7, 0), brand)
	B.box(root, Vector3(2.3, 3.4, 0.54), Vector3(0, 4.1, 0), screen)
	var title := B.label3d(root, "МАГИСТРАЛЬ", Vector3(0, 6.7, 0.29), 110, Color(1.6, 1.6, 1.6), 0.005)
	title.modulate = Color(1.6, 1.6, 1.6)
	SIGN.register(title, "pylon", 2.2)
	var board := B.label3d(root, "", Vector3(0, 4.1, 0.28), 110, Color(1.8, 1.3, 0.3), 0.0055)
	board.line_spacing = 18.0
	main.price_board = board
	var col := StaticBody3D.new()
	root.add_child(col)
	B.collider_box(col, Vector3(2.6, 7.5, 0.5), Vector3(0, 3.75, 0))


## Люки резервуаров: локальная позиция люка для топлива i (вдоль оси Z).
static func fill_cap_local(i: int) -> Vector3:
	return Vector3(0, 0, 2.0 - i * 2.0)


static func _fill(root: Node3D) -> void:
	var steel := B.mat(Color(0.45, 0.46, 0.48), 0.35, 0.8)
	var pad := StaticBody3D.new()
	root.add_child(pad)
	B.box(pad, Vector3(2.2, 0.02, 7.5), Vector3(0, 0.012, 0), B.mat(Color(0.75, 0.6, 0.1), 0.7))
	B.collider_box(pad, Vector3(2.2, 0.03, 7.5), Vector3(0, 0.0, 0))
	for i in range(Game.fuel_order.size()):
		var id: String = Game.fuel_order[i]
		var p := fill_cap_local(i)
		B.cylinder(root, 0.45, 0.06, p + Vector3(0, 0.03, 0), steel, 20)
		B.cylinder(root, 0.3, 0.07, p + Vector3(0, 0.035, 0), B.mat(Game.fuel_color(id), 0.5), 20)
		var l := B.label3d(root, Game.fuel_name(id), p + Vector3(0, 0.08, 0.7), 64, Color(1, 1, 1), 0.004)
		l.rotation.x = -PI * 0.5
	var sign_label := B.label3d(root, "СЛИВ ТОПЛИВА", Vector3(0, 0.02, -4.3), 64, Color(0.1, 0.1, 0.1), 0.005)
	sign_label.rotation.x = -PI * 0.5
	_tank(root)


static func _deco_body(root: Node3D, size: Vector3, y: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	root.add_child(body)
	B.collider_box(body, size, Vector3(0, y, 0))
	return body


static func _shop_unit(main: Node, root: Node3D, ptype: String) -> void:
	var u: Node3D = preload("res://scripts/store_goods.gd").new()
	u.name = "Unit"
	root.add_child(u)
	u.build(main, ptype)
	root.set_meta("unit", u)


static func _register(main: Node, root: Node3D) -> void:
	var reg: Node3D = preload("res://scripts/cash_register.gd").new()
	reg.name = "Register"
	root.add_child(reg)
	reg.build(main)
	root.set_meta("register", reg)


static func _air(root: Node3D) -> void:
	if not AIR_SCRIPT.available():
		B.solid_box(root, Vector3(1.2, 1.6, 0.6), Vector3(0, 0.8, 0), B.mat(Color(0.75, 0.1, 0.1), 0.5))
		return
	var st: StaticBody3D = AIR_SCRIPT.new()
	root.add_child(st)
	st.setup()
	root.set_meta("air", st)


static func _tank(root: Node3D) -> void:
	## Наземный резервуар топлива (Herr Wolf, sketchfab.com, CC-BY-4.0): длиной вдоль площадки слива.
	if not ResourceLoader.exists(TANK_PATH):
		return
	var holder := StaticBody3D.new()
	root.add_child(holder)
	var inst: Node3D = (load(TANK_PATH) as PackedScene).instantiate()
	holder.add_child(inst)
	inst.scale = Vector3.ONE * 0.01
	inst.rotation.y = PI * 0.5
	var box := AABB()
	var first := true
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = holder.global_transform.affine_inverse() * (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	var target := Vector3(-2.25, 0, 0)
	inst.position += target - Vector3(box.get_center().x, box.position.y, box.get_center().z)
	B.collider_box(holder, Vector3(box.size.x, box.size.y, box.size.z), target + Vector3(0, box.size.y * 0.5, 0))


static func _trash(root: Node3D) -> void:
	B.model(_deco_body(root, Vector3(1.85, 0.9, 0.56), 0.45), "metal_trash_can", Vector3(0.09, 0, 0))


static func _coffee(root: Node3D) -> void:
	B.model(_deco_body(root, Vector3(2.1, 1.7, 1.05), 0.85), "CoffeeCart_01", Vector3(0.31, 0, 0.0))


static func _bench(root: Node3D) -> void:
	var m := B.model(_deco_body(root, Vector3(3.25, 0.72, 0.58), 0.36), "modular_street_seating", Vector3(0.15, 0, 0.03), 0.0, 0.75)
	# В модели (модульный набор) лежат запасные соединительные пластины — они висели в воздухе.
	for n in m.find_children("connector*", "Node3D", true, false):
		(n as Node3D).visible = false


static func _planter(root: Node3D) -> void:
	var body := _deco_body(root, Vector3(1.85, 0.85, 0.85), 0.42)
	B.model(body, "planter_box_01", Vector3(0, 0, 0), 0.0, 2.05)
	# Земля, кусты и цветы внутри ящика.
	B.box(body, Vector3(1.7, 0.05, 0.7), Vector3(0, 0.78, 0), B.mat(Color(0.2, 0.13, 0.07), 0.95))
	var leaves := [B.mat(Color(0.16, 0.38, 0.12), 0.8), B.mat(Color(0.22, 0.45, 0.15), 0.8)]
	var flowers := [Color(0.95, 0.2, 0.35), Color(1.0, 0.85, 0.15), Color(0.75, 0.35, 0.95), Color(1, 1, 1)]
	for i in range(9):
		var bush := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = randf_range(0.16, 0.24)
		sm.height = sm.radius * 1.6
		sm.radial_segments = 10
		sm.rings = 6
		bush.mesh = sm
		bush.material_override = leaves[i % 2]
		bush.position = Vector3(-0.7 + i * 0.175, 0.86 + randf() * 0.05, randf_range(-0.15, 0.15))
		body.add_child(bush)
	for i in range(18):
		B.box(body, Vector3(0.06, 0.05, 0.06), Vector3(randf_range(-0.78, 0.78), randf_range(0.98, 1.08), randf_range(-0.25, 0.25)), B.mat(flowers[i % flowers.size()], 0.6))


static func _tree(root: Node3D) -> void:
	B.model(_deco_body(root, Vector3(0.8, 1.0, 0.8), 0.5), "potted_plant_01", Vector3(0.05, 0, 0.05), 0.0, 1.5)


static func _lamp(main: Node, root: Node3D) -> void:
	B.model(_deco_body(root, Vector3(0.3, 4.4, 0.3), 2.2), "street_lamp_01", Vector3.ZERO, 0.0, 1.15)
	_light(main, root, Vector3(0, 4.0, 0.15), 1.4, 10.0, Color(1.0, 0.85, 0.6))


static func _barrier(root: Node3D) -> void:
	B.model(_deco_body(root, Vector3(1.55, 0.83, 0.6), 0.41), "concrete_road_barrier", Vector3(0.0, 0.01, 0.0))


static func _tyres(root: Node3D) -> void:
	var body := _deco_body(root, Vector3(1.5, 0.9, 0.7), 0.45)
	for i in range(3):
		var t := B.model(body, "old_tyre", Vector3(-0.35, 0.09 + i * 0.165, 0), randf() * TAU)
		t.rotation.x = PI * 0.5
	B.model(body, "Barrel_01", Vector3(0.45, 0.0, 0.0), randf() * TAU)