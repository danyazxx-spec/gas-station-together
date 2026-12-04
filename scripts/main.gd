extends Node3D
## Главная сцена: строит заправку, свет и небо, управляет потоком машин и сменой дня и ночи.

const B = preload("res://scripts/build.gd")
const PLAYER_SCRIPT = preload("res://scripts/player.gd")
const CAR_SCRIPT = preload("res://scripts/car.gd")
const HUD_SCRIPT = preload("res://scripts/hud.gd")
const TANKER_SCRIPT = preload("res://scripts/tanker.gd")
const TABLET_SCRIPT = preload("res://scripts/tablet.gd")
const P = preload("res://scripts/placeables.gd")
const BUILD_SCRIPT = preload("res://scripts/build_mode.gd")
const WORKER_SCRIPT = preload("res://scripts/npc_worker.gd")
const PAUSE_SCRIPT = preload("res://scripts/pause_menu.gd")
const ROUTER_SCRIPT = preload("res://scripts/car_router.gd")
const CUSTOMER_SCRIPT = preload("res://scripts/customer_npc.gd")
const COLLECTORS_SCRIPT = preload("res://scripts/collectors.gd")
const TAGS_SCRIPT = preload("res://scripts/world_tags.gd")

const ROAD_IN_Z := 22.0      # полоса к заправке (на восток, +X)
const ROAD_OUT_Z := 26.0     # встречная полоса (на запад)

var player: CharacterBody3D
var hud: CanvasLayer
var pumps: Array[Node] = []
var racks: Array[Node] = []
var air_stations: Array[Node] = []
var registers: Array[Node] = []      # кассы в магазине
var shop_units: Array[Node] = []     # стеллажи, холодильники, стенды с хот-догами
var slots: Array[Dictionary] = []
var placeables: Array[Node3D] = []
var fill_root: Node3D
var concrete_material: Material
var asphalt_material: StandardMaterial3D
var build_mode: Node
var nav_region: NavigationRegion3D
var workers := {}                 # id сотрудника -> NPC
var _rebake_timer := -1.0
var _router: RefCounted = null      # маршруты машин в объезд построек
var _router_dirty := true
var _baking := false

var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var night_lights: Array[Light3D] = []
var price_board: Label3D

var _customer_timer := 4.0
var _collectors_at := -1.0           # игровые минуты, когда приедут коллекторы (-1 — не сегодня)
var collectors: Node = null
var tags: CanvasLayer = null         # плашки над машинами и людьми
var _traffic_timer := 1.0
var _args := {}
var rain := 0.0
var _rain_fx: GPUParticles3D
var _amb_wind: AudioStreamPlayer
var _amb_crickets: AudioStreamPlayer
var _amb_rain: AudioStreamPlayer
var _bird_timer := 5.0
var _night := 0.0


func _ready() -> void:
	randomize()
	_parse_args()
	tags = TAGS_SCRIPT.new()
	add_child(tags)
	_build_environment()
	_build_ground()
	_load_layout()
	_build_street_lights()
	_build_weather()
	_build_ambient()
	apply_quality()
	_build_trees()
	B.merge_static(self, 48.0)   # лес, разметка, фонари — по одному мешу на материал и участок
	player = PLAYER_SCRIPT.new()
	player.position = Vector3(0, 0.1, 9.0)
	add_child(player)

	hud = HUD_SCRIPT.new()
	add_child(hud)
	hud.player = player

	var tablet: CanvasLayer = TABLET_SCRIPT.new()
	add_child(tablet)
	tablet.player = player

	_build_navigation()
	Game.staff_changed.connect(_sync_workers)
	_sync_workers()

	build_mode = BUILD_SCRIPT.new()
	add_child(build_mode)
	build_mode.setup(self, player)

	var pause: CanvasLayer = PAUSE_SCRIPT.new()
	add_child(pause)
	pause.player = player
	pause.build_mode = build_mode

	_reset_delivering_orders()

	Game.in_game = true
	Settings.changed.connect(apply_quality)
	Game.sign_changed.connect(func() -> void: preload("res://scripts/station_sign.gd").apply_all(get_tree()))
	Game.day_started.connect(_on_day_started)
	Game.say("День %d. Смена открыта! [Tab] — планшет: цены и заказ топлива." % Game.day, Game.COLOR_INFO)
	_warmup_shaders()
	_schedule_collectors()
	_apply_debug_args()


# --- Прогрев шейдеров ---

## Модели, которые появляются не сразу (машины, бензовоз, люди, декор из режима строительства).
## Пока виден экран загрузки, их показывают перед камерой на несколько кадров, чтобы видеокарта
## скомпилировала шейдеры заранее, а не рывком при первом появлении в игре.
const WARMUP_MODELS := [
	"res://assets/fuel_truck/scene.gltf",
	"res://assets/fuse_woman_1/scene.gltf",
	"res://assets/indian_man/scene.gltf",
]
var is_warm := false
signal warmed_up


func _warmup_shaders() -> void:
	var t0 := Time.get_ticks_msec()
	var holder := Node3D.new()
	holder.name = "ShaderWarmup"
	add_child(holder)
	holder.global_transform = player.camera.global_transform.translated_local(Vector3(0, -0.2, -3.5))
	var items: Array[Node3D] = []
	var cp = preload("res://scripts/car_pack.gd")
	if cp.available():
		for i in range(cp.names().size()):
			items.append(cp.create(i).node)
	var paths: Array = WARMUP_MODELS.duplicate()
	for m in DirAccess.get_directories_at("res://assets/models"):
		paths.append("res://assets/models/%s/%s.gltf" % [m, m])
	for p in paths:
		if ResourceLoader.exists(p):
			items.append((load(p) as PackedScene).instantiate())
	# Сеткой перед камерой, каждая модель ужата примерно до 0,5 м.
	var cols := 6
	var kc = preload("res://scripts/kenney_cars.gd")
	for i in range(items.size()):
		var it := items[i]
		holder.add_child(it)
		var bb: AABB = kc.aabb_in(it, holder)
		var k := 0.5 / maxf(0.01, maxf(bb.size.x, maxf(bb.size.y, bb.size.z)))
		it.scale *= k
		bb = kc.aabb_in(it, holder)
		var cell := Vector3((i % cols - (cols - 1) * 0.5) * 0.55, (i / cols) * 0.55 - 0.6, 0)
		it.position += cell - bb.get_center()
	# Капли дождя тоже на пару кадров, чтобы их шейдер был готов к первому дождю.
	var was_emitting := _rain_fx.emitting
	_rain_fx.emitting = true
	for f in range(4):
		await RenderingServer.frame_post_draw
	_rain_fx.emitting = was_emitting
	holder.queue_free()
	await get_tree().process_frame
	is_warm = true
	warmed_up.emit()
	print_verbose("Прогрев шейдеров: %d моделей, %d мс" % [items.size(), Time.get_ticks_msec() - t0])


# --- Поток машин ---

func _exit_tree() -> void:
	Game.in_game = false
	preload("res://scripts/car_pack.gd").cleanup()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("quality"):
		Game.set_quality((Game.quality + 1) % 3)
		apply_quality()
		Game.say("Качество графики: %s" % ["низкое", "среднее", "высокое"][Game.quality], Game.COLOR_INFO)


func _process(delta: float) -> void:
	if _rebake_timer > 0.0:
		_rebake_timer -= delta
		if _rebake_timer <= 0.0:
			_bake_nav()
	_update_weather(delta)
	_update_daylight()
	_update_price_board()

	_traffic_timer -= delta
	if _traffic_timer <= 0.0:
		_traffic_timer = randf_range(2.5, 7.0)
		_spawn_traffic()

	_customer_timer -= delta
	if _customer_timer <= 0.0:
		_customer_timer = _next_customer_interval()
		if Game.is_open_for_customers():
			_try_spawn_customer()

	if Game.day_running and Engine.get_process_frames() % 20 == 0:
		_check_tanker()
	if _collectors_at > 0.0 and Game.day_running and Game.time_minutes >= _collectors_at and not is_instance_valid(collectors):
		_collectors_at = -1.0
		if Game.collectors_due():
			spawn_collectors()


## Две просрочки по кредиту — сегодня днём приедут коллекторы.
func _schedule_collectors() -> void:
	_collectors_at = -1.0
	if Game.collectors_due() and Game.time_minutes < 17.0 * 60.0:
		_collectors_at = randf_range(maxf(Game.time_minutes + 20.0, 9.0 * 60.0), 17.0 * 60.0)


func spawn_collectors() -> void:
	collectors = COLLECTORS_SCRIPT.new()
	add_child(collectors)
	collectors.start(self)


func _next_customer_interval() -> float:
	var h := Game.time_minutes / 60.0
	var rush := 1.0
	if (h > 8.0 and h < 10.0) or (h > 17.0 and h < 19.5):
		rush = 1.6
	var rep_factor := 0.5 + Game.reputation / 100.0
	# Дешевле конкурентов — машины заезжают чаще.
	var appeal := 0.0
	for id in Game.fuel_order:
		appeal += Game.price_appeal(id)
	appeal = clampf(appeal / Game.fuel_order.size(), 0.7, 1.4)
	return randf_range(12.0, 22.0) * (1.0 + 0.3 * rain) / (rep_factor * rush * appeal)


# --- Бензовоз ---

func _check_tanker() -> void:
	for c in get_tree().get_nodes_in_group("cars"):
		if c.has_method("setup_delivery"):
			return   # один бензовоз за раз
	var order := Game.next_arrived_order()
	if order.is_empty():
		return
	var park := tanker_park()
	var fb := fill_root.global_basis
	var entry := [Vector3(-130, 0, ROAD_IN_Z), Vector3(-36, 0, ROAD_IN_Z), Vector3(-27, 0, 18),
		park + fb * Vector3(0, 0, 12), park + fb * Vector3(0, 0, 4), park]
	if not _spawn_point_clear(entry[0]):
		return
	var exit := [park, park + fb * Vector3(0, 0, -2), park + fb * Vector3(4, 0, -4.5), Vector3(16, 0, -8.5),
		Vector3(22, 0, -5), Vector3(23, 0, 8), Vector3(25, 0, 18), Vector3(34, 0, ROAD_IN_Z), Vector3(130, 0, ROAD_IN_Z)]
	order.status = "delivering"
	var truck: AnimatableBody3D = TANKER_SCRIPT.new()
	add_child(truck)
	truck.build()
	truck.setup_delivery(order, entry, exit, fill_cap_pos(order.fuel))


func tanker_park() -> Vector3:
	var p := fill_root.global_transform * Vector3(5.0, 0, -0.5)
	p.y = 0.0
	return p


func fill_cap_pos(fuel_id: String) -> Vector3:
	return fill_root.global_transform * P.fill_cap_local(Game.fuel_order.find(fuel_id))


func tanker_present() -> bool:
	for c in get_tree().get_nodes_in_group("cars"):
		if c.has_method("setup_delivery"):
			return true
	return false


func _reset_delivering_orders() -> void:
	for o in Game.orders:
		if o.status == "delivering" or o.status == "unloading":
			o.status = "arrived"


func _spawn_point_clear(p: Vector3) -> bool:
	for c in get_tree().get_nodes_in_group("cars"):
		if (c as Node3D).global_position.distance_to(p) < 14.0:
			return false
	return true


func _spawn_traffic() -> void:
	var eastbound := randf() < 0.5
	var pts: Array
	if eastbound:
		pts = [Vector3(-130, 0, ROAD_IN_Z), Vector3(130, 0, ROAD_IN_Z)]
	else:
		pts = [Vector3(130, 0, ROAD_OUT_Z), Vector3(-130, 0, ROAD_OUT_Z)]
	if not _spawn_point_clear(pts[0]):
		return
	var car: AnimatableBody3D = CAR_SCRIPT.new()
	add_child(car)
	car.build()
	car.setup_traffic(pts)


func _try_spawn_customer(instant := false) -> void:
	# Сначала дальние по ходу движения места, чтобы машины не запирали друг друга.
	var choice: Dictionary = {}
	var best := -INF
	for s in slots:
		if s.car == null:
			var score: float = (s.stop as Vector3).dot(s.dir) + randf() * 2.0
			if score > best:
				best = score
				choice = s
	if choice.is_empty():
		return
	var pts := entry_points_for(choice)
	if instant:
		var stop: Vector3 = pts[pts.size() - 1]
		pts = [stop - (choice.dir as Vector3) * 2.0, stop]
	elif not _spawn_point_clear(pts[0]):
		return
	var car: AnimatableBody3D = CAR_SCRIPT.new()
	add_child(car)
	car.build()
	car.make_request()
	if not instant:
		var fuel: String = car.request_fuel
		var reason := ""
		if Game.fuels[fuel].stock < car.request_litres:
			reason = "нет топлива"
			Game.say("Клиенту нужен %s, а резервуар почти пуст — проехал мимо" % Game.fuel_name(fuel), Game.COLOR_BAD)
		elif randf() > Game.price_appeal(fuel):
			reason = "дорого"
		if reason != "":
			Game.register_passed_by(reason)
			car.setup_traffic([Vector3(-130, 0, ROAD_IN_Z), Vector3(130, 0, ROAD_IN_Z)])
			return
	choice.car = car
	car.setup_customer(self, choice, pts)


func router() -> RefCounted:
	if _router == null or _router_dirty:
		_router = ROUTER_SCRIPT.new()
		_router.build(placeables)
		_router_dirty = false
	return _router


## Путь к месту у колонки: с дороги на въезд, оттуда в объезд построек, и заранее выровнявшись — к колонке.
func entry_points_for(slot: Dictionary) -> Array:
	var stop: Vector3 = slot.stop
	var dir: Vector3 = slot.dir
	var pts: Array = [Vector3(-130, 0, ROAD_IN_Z), Vector3(-34, 0, ROAD_IN_Z), Vector3(-24, 0, 19.5)]
	var gate := Vector3(-19.5, 0, 12)
	var r := router()
	var lane_in: Vector3 = r.free_along(stop, -dir, 9.0, 24.0)
	var mid: Array = r.find(gate, lane_in)
	if mid.is_empty():
		pts.append_array([gate, stop - dir * 10.0, stop - dir * 4.0, stop])
	else:
		pts.append_array(mid)
		pts.append_array([stop - dir * 4.5, stop])
	return pts


func exit_points_for(slot: Dictionary) -> Array:
	var stop: Vector3 = slot.stop
	var dir: Vector3 = slot.dir
	var gate := Vector3(20, 0, 12)
	var r := router()
	var lane_out: Vector3 = r.free_along(stop, dir, 7.0, 24.0)
	var mid: Array = r.find(lane_out, gate)
	var pts: Array = [stop, stop + dir * 3.0]
	if mid.is_empty():
		pts.append_array([stop + dir * 10.0, gate])
	else:
		pts.append_array(mid)
	pts.append_array([Vector3(24, 0, 19.5), Vector3(34, 0, ROAD_IN_Z), Vector3(130, 0, ROAD_IN_Z)])
	return pts


# --- Навигация и работники ---

func _build_navigation() -> void:
	# Пол для навигации (только для запекания, с игроком не сталкивается).
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 128
	floor_body.collision_mask = 0
	floor_body.add_to_group("nav")
	B.collider_box(floor_body, Vector3(100, 1, 52), Vector3(0, -0.5, -5))
	add_child(floor_body)
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1 | 128
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nm.geometry_source_group_name = "nav"
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_radius = 0.25
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.25
	nm.filter_baking_aabb = AABB(Vector3(-50, -1, -31), Vector3(100, 8, 52))
	nav_region = NavigationRegion3D.new()
	nav_region.navigation_mesh = nm
	nav_region.bake_finished.connect(func() -> void:
		_baking = false)
	add_child(nav_region)
	for r in placeables:
		r.add_to_group("nav")
	_bake_nav()


func _bake_nav() -> void:
	if _baking:
		_rebake_timer = 0.5
		return
	for r in placeables:
		if is_instance_valid(r) and not r.is_in_group("nav"):
			r.add_to_group("nav")
	_baking = true
	nav_region.bake_navigation_mesh(true)


func staff_home(role: String) -> Vector3:
	var store := store_root()
	if store != null:
		var local := Vector3(-3.0, 0, 6.6)
		match role:
			"manager": local = Vector3(2.5, 0, 6.6)
			"cashier": local = Vector3(3.0, P.STORE_FLOOR, 2.4)
		return store.global_transform * local
	return Vector3(0, 0, -10)


# --- Магазин, кассы и покупатели ---

func store_root() -> Node3D:
	for r in placeables:
		if is_instance_valid(r) and r.get_meta("ptype") == "store":
			return r
	return null


## Высота пола под точкой: внутри магазина — его пол, на пандусе — плавно, снаружи — земля.
func floor_height(p: Vector3) -> float:
	var store := store_root()
	if store == null:
		return 0.0
	var l := store.to_local(Vector3(p.x, 0, p.z))
	if absf(l.x) > P.store_width() * 0.5 or l.z < -3.5 or l.z > 3.6 + P.STORE_RAMP:
		return 0.0
	if l.z <= 3.6:
		return P.STORE_FLOOR
	return P.STORE_FLOOR * (1.0 - (l.z - 3.6) / P.STORE_RAMP)


## Где ждут покупатели, если все кассы закрыты или заняты: сразу за дверью.
func store_lobby() -> Vector3:
	var store := store_root()
	if store == null:
		return Vector3(0, 0, -10)
	return store.global_transform * Vector3(randf_range(1.6, 3.2), P.STORE_FLOOR, randf_range(1.8, 2.8))


## Открытая касса с самой короткой очередью (при равенстве — ближайшая).
func best_register(from: Vector3) -> Node:
	var best: Node = null
	var best_score := INF
	for r in registers:
		if not is_instance_valid(r) or not r.accepts():
			continue
		var score: float = r.load_level() * 100.0 + (r as Node3D).global_position.distance_to(from)
		if score < best_score:
			best_score = score
			best = r
	return best


func spawn_driver(car: Node, bill: Dictionary) -> Node:
	var c: Node3D = CUSTOMER_SCRIPT.new()
	add_child(c)
	var start: Vector3 = car.to_global(Vector3(0.2, 0, -(float(car.width) * 0.5 + 0.55)))
	start.y = 0.0
	c.setup(self, car, bill, start)
	return c


func _sync_workers() -> void:
	var ids := {}
	for s in Game.staff:
		if not Game.staff_available(s):
			continue          # на больничном
		ids[int(s.id)] = true
		if not workers.has(int(s.id)):
			var w: Node3D = WORKER_SCRIPT.new()
			add_child(w)
			w.setup(self, s, staff_home(s.role) + Vector3(randf_range(-1.5, 1.5), 0, 0))
			workers[int(s.id)] = w
	for id in workers.keys():
		if not ids.has(id):
			workers[id].release()
			workers.erase(id)


# --- Планировка: постройки, колонки и места для машин ---

func _load_layout() -> void:
	var layout: Array = Game.layout.duplicate(true) if not Game.layout.is_empty() else P.DEFAULT_LAYOUT.duplicate(true)
	# Старые сохранения: добавить аппарат подкачки и сдвинуть точку слива, чтобы резервуар не стоял на бордюре.
	var has_air := false
	for item in layout:
		if item.type == "air":
			has_air = true
		if item.type == "fill" and absf(float(item.x) + 29.3) < 0.01 and absf(float(item.z) + 3.5) < 0.01:
			item.x = -27.8
	if not has_air:
		layout.append({"type": "air", "x": 1.9, "z": 0.0, "rot": 0.0})
	# Старые сохранения без касс и торгового оборудования: одна касса, стеллажи, холодильники, хот-доги.
	if not layout.any(func(it: Dictionary) -> bool: return it.type == "register"):
		layout.append({"type": "register", "x": 5.0, "z": -1.6, "rot": 0.0, "in": "store"})
	if not layout.any(func(it: Dictionary) -> bool: return String(it.type) in P.SHOP_TYPES):
		layout.append_array(P.DEFAULT_SHOP.duplicate(true))
	# Сначала постройки снаружи, потом то, что стоит внутри магазина (координаты — относительно него).
	for inside in [false, true]:
		for item in layout:
			if (String(item.get("in", "")) == "store") != inside:
				continue
			var root := add_placeable(String(item.type))
			if inside:
				root.position = Vector3(float(item.x), P.STORE_FLOOR, float(item.z))
				if root.has_meta("unit"):
					root.get_meta("unit").set_stock(int(item.get("stock", 0)))
			else:
				root.position = Vector3(float(item.x), 0, float(item.z))
			root.rotation.y = deg_to_rad(float(item.rot))
			on_placeable_moved(root)
	sync_layout()


func add_placeable(ptype: String) -> Node3D:
	var root := P.create(self, ptype)
	placeables.append(root)
	if ptype == "pump":
		pumps.append(root.get_meta("pump"))
		racks.append(root.get_meta("rack"))
	elif ptype == "fill":
		fill_root = root
	elif ptype == "air" and root.has_meta("air"):
		air_stations.append(root.get_meta("air"))
	elif ptype == "register":
		registers.append(root.get_meta("register"))
	elif root.has_meta("unit"):
		shop_units.append(root.get_meta("unit"))
	if P.CATALOG[ptype].get("interior", false):
		# Внутренние постройки — дети магазина и переезжают вместе с ним.
		var store := store_root()
		if store != null:
			root.reparent(store, false)
			root.position.y = P.STORE_FLOOR
	return root


func remove_placeable(root: Node3D) -> void:
	placeables.erase(root)
	if root.has_meta("air"):
		air_stations.erase(root.get_meta("air"))
	if root.has_meta("unit"):
		shop_units.erase(root.get_meta("unit"))
	if root.has_meta("register"):
		var reg: Node = root.get_meta("register")
		registers.erase(reg)
		for c in reg.queue.duplicate():
			reg.queue.erase(c)
			c.reroute()
	if root.get_meta("ptype") == "pump":
		var pump: Node = root.get_meta("pump")
		pumps.erase(pump)
		racks.erase(root.get_meta("rack"))
		for s in slots.duplicate():
			if s.pump == pump:
				slots.erase(s)
	root.queue_free()
	sync_layout()


func next_pump_number() -> int:
	var n := 0
	for p in pumps:
		n = maxi(n, p.pump_number)
	return n + 1


## Пересчитать места для машин у колонки после её перемещения.
func on_placeable_moved(root: Node3D) -> void:
	_router_dirty = true
	if root.get_meta("ptype") != "pump":
		return
	var pump: Node = root.get_meta("pump")
	var rb := root.global_basis.orthonormalized()
	var dir := rb * Vector3.RIGHT
	dir.y = 0.0
	dir = dir.normalized()
	var existing: Array[Dictionary] = []
	for s in slots:
		if s.pump == pump:
			existing.append(s)
	for side in [1, -1]:
		var stop := root.global_position + rb * Vector3(1.4, 0, 3.0 * side)
		stop.y = 0.0
		var slot: Dictionary = {}
		for s in existing:
			if s.side == side:
				slot = s
		if slot.is_empty():
			slot = {"pump": pump, "rack": root.get_meta("rack"), "side": side, "car": null}
			slots.append(slot)
		slot.stop = stop
		slot.dir = dir


## Можно ли сейчас трогать постройку (нет машин у колонки, пистолеты на месте, бензовоз не сливает).
func placeable_busy_reason(root: Node3D) -> String:
	match String(root.get_meta("ptype")):
		"pump":
			var pump: Node = root.get_meta("pump")
			for s in slots:
				if s.pump == pump and s.car != null:
					return "у колонки клиент"
			for n in pump.nozzles:
				if n.state != 0:
					return "пистолет не на колонке"
			for t in root.get_meta("rack").tools:
				if t.holder != null:
					return "инструмент со стойки в руке"
		"air":
			if root.has_meta("air"):
				for t in root.get_meta("air").tools:
					if t.holder != null:
						return "пистолет подкачки в руке"
		"fill":
			if tanker_present():
				return "бензовоз на территории"
		"register":
			var reg: Node = root.get_meta("register")
			if not reg.queue.is_empty():
				return "у кассы покупатели"
			if reg.operator != null:
				return "за кассой кассир"
		"store":
			if not get_tree().get_nodes_in_group("customers").is_empty():
				return "в магазине покупатели"
	return ""


func _layout_item(r: Node3D) -> Dictionary:
	var t := String(r.get_meta("ptype"))
	var item := {"type": t, "x": snappedf(r.position.x, 0.01), "z": snappedf(r.position.z, 0.01), "rot": snappedf(rad_to_deg(r.rotation.y), 0.1)}
	if P.CATALOG[t].get("interior", false):
		item["in"] = "store"     # координаты относительно магазина
	if r.has_meta("unit"):
		item["stock"] = int(r.get_meta("unit").stock)
	return item


## Перед сохранением: обновить в планировке запасы товара (без пересчёта навигации).
func refresh_layout_stock() -> void:
	var out: Array = []
	for r in placeables:
		if is_instance_valid(r):
			out.append(_layout_item(r))
	Game.layout = out


## Что лежит на стеллажах этого вида (для покупателей): оборудование с товаром.
func goods_units(gid: String) -> Array:
	return shop_units.filter(func(u: Node) -> bool: return is_instance_valid(u) and u.gid == gid and u.stock > 0)


## Расширить магазин на 4 м (по 2 м в каждую сторону). Пустая строка — получилось, иначе причина.
func expand_store() -> String:
	var store := store_root()
	if store == null:
		return "нет магазина"
	if Game.store_ext >= Game.STORE_EXT_MAX:
		return "магазин уже максимального размера"
	var price: float = Game.STORE_EXT_PRICE[Game.store_ext]
	if Game.money < price:
		return "не хватает денег (%s)" % Game.money_text(price)
	var old_size: Vector2 = P.size_of(store)
	store.set_meta("size", Vector2(old_size.x + P.STORE_EXT_W, old_size.y))
	var why: String = build_mode.check_placement(store)
	if why != "":
		store.set_meta("size", old_size)
		return "%s — освободите место по бокам магазина" % why
	Game.add_money(-price)
	Game.stats.builds += price
	Game.store_ext += 1
	# Пересобрать коробку магазина; оборудование внутри (кассы, стеллажи) остаётся на месте.
	for ch in store.get_children():
		if not ch.has_meta("ptype"):
			store.remove_child(ch)
			ch.queue_free()
	P._store(self, store)
	B.merge_static(store)
	sync_layout()
	Game.say("Магазин расширен до %d м за %s" % [int(P.store_width()), Game.money_text(price)], Game.COLOR_GOOD)
	return ""


func sync_layout() -> void:
	var out: Array = []
	var comfort := 0.0
	var coffee := 0
	for r in placeables:
		if not is_instance_valid(r):
			continue
		var t := String(r.get_meta("ptype"))
		out.append(_layout_item(r))
		comfort += float(P.CATALOG[t].comfort)
		if t == "coffee":
			coffee += 1
	Game.layout = out
	_router_dirty = true
	_rebake_timer = 0.6     # планировка поменялась — пересчитать навигацию
	Game.comfort = comfort
	Game.coffee_machines = coffee
	Game.air_stations = air_stations.size()
	Game.power_units = pumps.size() + registers.size() + shop_units.filter(func(u: Node) -> bool: return u.kind != "shelf").size()
	for i in range(registers.size()):
		registers[i].set_number(i + 1)

func release_slot(slot: Dictionary) -> void:
	slot.car = null
	get_tree().create_timer(2.5).timeout.connect(func() -> void:
		if slot.car == null:
			slot.pump.set_idle_display(slot.side))


func _on_day_started(_day: int) -> void:
	for c in get_tree().get_nodes_in_group("cars"):
		c.queue_free()
	for c in get_tree().get_nodes_in_group("customers"):
		c.queue_free()
	for r in registers:
		r.queue.clear()
		r._clear_session()
	for s in slots:
		s.car = null
	for p in pumps:
		p.return_all_nozzles()
	for r in racks:
		r.return_all()
	for a in air_stations:
		a.return_all()
	_reset_delivering_orders()
	for w in workers.values():
		w._abort()
	_customer_timer = 3.0
	Game.say("День %d. Смена открыта!" % Game.day, Game.COLOR_INFO)
	_schedule_collectors()


# --- Окружение ---

# --- Погода, фоновые звуки, качество графики ---

func _build_weather() -> void:
	_rain_fx = GPUParticles3D.new()
	_rain_fx.amount = 3500
	_rain_fx.lifetime = 1.1
	_rain_fx.preprocess = 1.0
	_rain_fx.visibility_aabb = AABB(Vector3(-30, -20, -30), Vector3(60, 40, 60))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(24, 0.5, 24)
	pm.direction = Vector3(0.05, -1, 0)
	pm.spread = 2.0
	pm.initial_velocity_min = 17.0
	pm.initial_velocity_max = 21.0
	pm.gravity = Vector3.ZERO
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	_rain_fx.process_material = pm
	_rain_fx.collision_base_size = 0.05
	var q := QuadMesh.new()
	q.size = Vector2(0.018, 0.55)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.8, 0.85, 0.95, 0.32)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.billboard_keep_scale = true
	q.material = m
	_rain_fx.draw_pass_1 = q
	_rain_fx.emitting = false
	add_child(_rain_fx)
	var ground := GPUParticlesCollisionBox3D.new()
	ground.size = Vector3(400, 1, 400)
	ground.position = Vector3(0, -0.5, 0)
	add_child(ground)


func _build_ambient() -> void:
	_amb_wind = Sfx.make_2d(self, "wind", -20.0)
	_amb_wind.play()
	_amb_crickets = Sfx.make_2d(self, "crickets", -80.0)
	_amb_crickets.play()
	_amb_rain = Sfx.make_2d(self, "rain", -80.0)
	_amb_rain.play()


func _update_weather(delta: float) -> void:
	var target := 1.0 if Game.is_raining() else 0.0
	rain = move_toward(rain, target, delta * 0.05)
	_rain_fx.emitting = rain > 0.02
	_rain_fx.amount_ratio = rain
	if player != null:
		_rain_fx.global_position = player.global_position + Vector3(0, 14, 0)
	# Мокрый асфальт блестит и темнеет.
	asphalt_material.roughness = lerpf(1.0, 0.22, rain)
	asphalt_material.albedo_color = Color(0.85, 0.85, 0.85).lerp(Color(0.5, 0.5, 0.52), rain)
	var cm := concrete_material as StandardMaterial3D
	cm.roughness = lerpf(1.0, 0.35, rain)
	cm.albedo_color = Color(1, 1, 1).lerp(Color(0.7, 0.7, 0.72), rain)
	_amb_rain.volume_db = linear_to_db(maxf(0.0001, rain * 1.8))
	_amb_crickets.volume_db = linear_to_db(maxf(0.0001, smoothstep(0.5, 0.9, _night) * (1.0 - rain) * 0.7))
	_amb_wind.volume_db = -14.0 + 6.0 * rain
	_bird_timer -= delta
	if _bird_timer <= 0.0:
		_bird_timer = randf_range(4.0, 12.0)
		if _night < 0.3 and rain < 0.2:
			Sfx.play("bird", -10.0, randf_range(0.92, 1.08))


func apply_quality() -> void:
	var q := Game.quality
	env.ssao_enabled = q >= 1
	env.ssr_enabled = q >= 1
	env.ssil_enabled = q >= 2
	env.volumetric_fog_enabled = q >= 2
	env.volumetric_fog_density = 0.005
	env.volumetric_fog_albedo = Color(0.9, 0.9, 0.95)
	env.volumetric_fog_length = 48.0
	env.sdfgi_enabled = q >= 2
	sun.directional_shadow_max_distance = [60.0, 110.0, 160.0][q]
	# Карта теней солнца и их сглаживание — главные расходы видеопамяти и времени на тени.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if q == 0 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	RenderingServer.directional_shadow_atlas_set_size([2048, 4096, 8192][q], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][q])
	RenderingServer.positional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][q])
	get_viewport().msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][q]
	_rain_fx.amount = [1500, 3500, 6000][q]


func _build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sun_angle_max = 25.0
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.55, 0.53, 0.5)
	env.ambient_light_sky_contribution = 0.45
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	env.ssr_enabled = true
	env.fog_enabled = true
	env.fog_density = 0.0015
	env.fog_aerial_perspective = 0.15
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 110.0
	sun.shadow_blur = 1.2
	add_child(sun)

	moon = DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.65, 1.0)
	moon.rotation = Vector3(deg_to_rad(-50), deg_to_rad(150), 0)
	moon.shadow_enabled = false
	add_child(moon)


func _update_daylight() -> void:
	var h := Game.time_minutes / 60.0
	var t := (h - 5.5) / (21.0 - 5.5)
	var s := sin(clampf(t, 0.0, 1.0) * PI)
	if t <= 0.0 or t >= 1.0:
		s = 0.0
	var day := smoothstep(0.0, 0.3, s)
	var warm := clampf(1.0 - s / 0.45, 0.0, 1.0) * smoothstep(0.0, 0.08, s)

	sun.rotation = Vector3(-deg_to_rad(maxf(2.0, s * 62.0)), deg_to_rad(lerpf(-75.0, 75.0, clampf(t, 0.0, 1.0))), 0)
	sun.light_energy = 1.5 * day * (1.0 - 0.7 * rain)
	sun.light_color = Color(1.0, 0.97, 0.92).lerp(Color(1.0, 0.55, 0.3), warm)
	moon.light_energy = 0.3 * (1.0 - day)
	# Ночью солнце не светит — не тратим кадр на его карту теней (и луну днём тоже убираем).
	sun.visible = sun.light_energy > 0.001
	moon.visible = moon.light_energy > 0.001

	var top := Color(0.012, 0.016, 0.045).lerp(Color(0.2, 0.4, 0.78), day)
	var horizon := Color(0.04, 0.05, 0.1).lerp(Color(0.65, 0.75, 0.88), day)
	horizon = horizon.lerp(Color(0.98, 0.55, 0.3), warm * 0.8 * (1.0 - rain))
	var overcast := Color(0.42, 0.45, 0.5) * lerpf(0.15, 1.0, day)
	top = top.lerp(overcast * 0.8, rain * 0.85)
	horizon = horizon.lerp(overcast, rain * 0.85)
	env.fog_density = 0.0015 + 0.006 * rain
	_night = 1.0 - day
	sky_mat.sky_top_color = top
	sky_mat.sky_horizon_color = horizon
	sky_mat.ground_horizon_color = horizon.darkened(0.2)
	sky_mat.ground_bottom_color = Color(0.03, 0.03, 0.03).lerp(Color(0.18, 0.2, 0.16), day)
	env.ambient_light_energy = lerpf(0.6, 1.0, day)
	env.fog_light_color = horizon
	env.glow_intensity = lerpf(1.1, 0.6, day)

	var lamp := smoothstep(0.5, 0.95, 1.0 - day)
	for l in night_lights:
		if not is_instance_valid(l):
			continue
		l.light_energy = l.get_meta("energy") * lerpf(l.get_meta("min", 0.0), 1.0, lamp)
		l.visible = l.light_energy > 0.01   # днём погасшие фонари вовсе не участвуют в освещении


func _update_price_board() -> void:
	if Engine.get_process_frames() % 30 != 0:
		return
	var lines := PackedStringArray()
	for id in Game.fuel_order:
		lines.append("%s   %.2f" % [Game.fuel_name(id), Game.fuel_price(id)])
	if is_instance_valid(price_board):
		price_board.text = "\n".join(lines)


func _ground_material(base: Color, ramp_from: float, ramp_to: float, scale: float, roughness: float, seed_value: int) -> StandardMaterial3D:
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.frequency = 0.02
	n.fractal_octaves = 6
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.noise = n
	var g := Gradient.new()
	g.set_color(0, Color(ramp_from, ramp_from, ramp_from))
	g.set_color(1, Color(ramp_to, ramp_to, ramp_to))
	tex.color_ramp = g
	var nrm := NoiseTexture2D.new()
	nrm.width = 512
	nrm.height = 512
	nrm.seamless = true
	nrm.noise = n
	nrm.as_normal_map = true
	nrm.bump_strength = 3.0
	var m := StandardMaterial3D.new()
	m.albedo_color = base
	m.albedo_texture = tex
	m.normal_enabled = true
	m.normal_texture = nrm
	m.normal_scale = 0.5
	m.roughness = roughness
	m.metallic_specular = 0.25
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	return m


func _textured_material(tex_name: String, scale: float, tint: Color, roughness: float) -> StandardMaterial3D:
	## Материал с текстурами Poly Haven (CC0): цвет, рельеф, шероховатость. Наложение по мировым координатам.
	var base := "res://assets/textures/%s_%s_1k.jpg"
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = load(base % [tex_name, "diff"])
	m.normal_enabled = true
	m.normal_texture = load(base % [tex_name, "nor_gl"])
	m.normal_scale = 1.0
	m.roughness = roughness
	m.roughness_texture = load(base % [tex_name, "rough"])
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _build_stains() -> void:
	## Пятна масла и следы шин на асфальте (декали).
	var g := Gradient.new()
	g.set_color(0, Color(0.02, 0.02, 0.02, 0.75))
	g.set_color(1, Color(0.02, 0.02, 0.02, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	var spots: Array[Vector3] = []
	for x in [-4.0, 8.0]:
		for z in [3.0, -3.0]:
			spots.append(Vector3(x + randf_range(-0.5, 0.5), 0, z + randf_range(-0.3, 0.3)))
	for i in range(14):
		spots.append(Vector3(randf_range(-26, 26), 0, randf_range(-9, 17)))
	for p in spots:
		var d := Decal.new()
		d.texture_albedo = tex
		var s := randf_range(0.8, 2.2)
		d.size = Vector3(s * randf_range(0.8, 1.6), 0.2, s)
		d.position = p
		d.rotation.y = randf() * TAU
		d.modulate = Color(1, 1, 1, randf_range(0.35, 0.8))
		d.cull_mask = 1
		add_child(d)


func _build_ground() -> void:
	# Единая плоскость коллизии на уровне y = 0.
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(cs)
	add_child(floor_body)

	var grass := _textured_material("sparse_grass", 0.25, Color(0.72, 0.95, 0.55), 1.0)
	var asphalt := _textured_material("asphalt_02", 0.22, Color(0.85, 0.85, 0.85), 1.0)
	var concrete := _textured_material("concrete_floor_02", 0.3, Color(1.0, 1.0, 1.0), 1.0)
	asphalt_material = asphalt
	_build_stains()
	B.box(self, Vector3(700, 0.1, 700), Vector3(0, -0.07, 0), grass)
	B.box(self, Vector3(62, 0.1, 42), Vector3(0, -0.045, -2), asphalt)             # площадка АЗС
	B.box(self, Vector3(320, 0.1, 10), Vector3(0, -0.044, 24), asphalt)            # трасса
	concrete_material = concrete

	var paint := B.mat(Color(0.92, 0.92, 0.88), 0.6)
	var yellow := B.mat(Color(0.95, 0.75, 0.1), 0.6)
	for x in range(-160, 160, 8):
		B.box(self, Vector3(4, 0.012, 0.15), Vector3(x, 0.006, 24), paint)        # разметка по центру
	B.box(self, Vector3(320, 0.012, 0.15), Vector3(0, 0.006, 28.6), paint)
	for seg in [[-160.0, -27.0], [-16.0, 17.0], [31.0, 160.0]]:
		var a: float = seg[0]
		var b: float = seg[1]
		B.box(self, Vector3(b - a, 0.012, 0.15), Vector3((a + b) * 0.5, 0.006, 19.4), paint)
	# Бордюры по бокам площадки.
	var curb := B.mat(Color(0.7, 0.7, 0.68), 0.8)
	B.solid_box(self, Vector3(0.3, 0.18, 42), Vector3(-31, 0.09, -2), curb)
	B.solid_box(self, Vector3(0.3, 0.18, 42), Vector3(31, 0.09, -2), curb)
	B.solid_box(self, Vector3(62, 0.18, 0.3), Vector3(0, 0.09, -23), curb)


func _build_street_lights() -> void:
	var pole := B.mat(Color(0.3, 0.32, 0.34), 0.4, 0.7)
	var head := B.mat(Color(1, 1, 1), 0.2, 0.0, Color(1.0, 0.8, 0.5), 5.0)
	var spots: Array[Vector3] = []
	for x in range(-100, 101, 28):
		spots.append(Vector3(x, 0, 30.5))
	spots.append(Vector3(-29.5, 0, -21.5))
	spots.append(Vector3(29.5, 0, -21.5))
	spots.append(Vector3(29.5, 0, 17.5))
	for p in spots:
		B.cylinder(self, 0.1, 8.0, p + Vector3(0, 4, 0), pole, 10)
		var dir := -1.0 if p.z > 25.0 else 1.0
		if p.z < 0.0:
			dir = 1.0
		B.box(self, Vector3(0.7, 0.15, 0.35), p + Vector3(0, 8.0, dir * 0.6), head)
		var l := OmniLight3D.new()
		l.position = p + Vector3(0, 7.6, dir * 0.8)
		l.omni_range = 16.0
		l.light_energy = 1.6
		l.light_color = Color(1.0, 0.78, 0.5)
		l.set_meta("energy", 1.6)
		add_child(l)
		night_lights.append(l)


func _build_trees() -> void:
	## Лес вокруг: ели из нескольких ярусов и лиственные деревья из шаров листвы.
	var trunk := B.mat(Color(0.28, 0.2, 0.13), 0.9)
	var birch := B.mat(Color(0.85, 0.84, 0.8), 0.8)
	var fir_mats := [B.mat(Color(0.1, 0.24, 0.12), 0.85), B.mat(Color(0.13, 0.28, 0.13), 0.85), B.mat(Color(0.08, 0.2, 0.1), 0.85)]
	var leaf_mats := [B.mat(Color(0.25, 0.45, 0.15), 0.85), B.mat(Color(0.32, 0.5, 0.18), 0.85), B.mat(Color(0.4, 0.5, 0.15), 0.85)]
	var placed := 0
	var attempts := 0
	while placed < 220 and attempts < 4000:
		attempts += 1
		var p := Vector3(randf_range(-170, 170), 0, randf_range(-130, 120))
		if absf(p.x) < 44.0 and p.z > -30.0 and p.z < 20.0:
			continue
		if p.z > 16.0 and p.z < 34.0:
			continue
		var s := randf_range(0.8, 1.6)
		if randf() < 0.6:
			B.cylinder(self, 0.16 * s, 1.6 * s, p + Vector3(0, 0.8 * s, 0), trunk, 8)
			var m: Material = fir_mats[randi() % fir_mats.size()]
			var tiers := 5
			for t in range(tiers):
				var k := float(t) / tiers
				var r := lerpf(2.0, 0.55, k) * s
				var h := lerpf(2.2, 1.4, k) * s
				var cone := B.cone(self, r, h, p + Vector3(randf_range(-0.05, 0.05), (1.4 + t * 1.25) * s, 0), m, 12)
				cone.rotation.y = randf() * TAU
		else:
			var tall := randf_range(2.6, 3.6) * s
			B.cylinder(self, 0.13 * s, tall, p + Vector3(0, tall * 0.5, 0), birch if randf() < 0.4 else trunk, 8)
			var m2: Material = leaf_mats[randi() % leaf_mats.size()]
			for b in range(6):
				var crown := MeshInstance3D.new()
				var sm := SphereMesh.new()
				sm.radius = randf_range(0.9, 1.4) * s
				sm.height = sm.radius * 1.7
				sm.radial_segments = 12
				sm.rings = 7
				crown.mesh = sm
				crown.material_override = m2
				crown.position = p + Vector3(randf_range(-1, 1) * s, tall + randf_range(-0.3, 1.4) * s, randf_range(-1, 1) * s)
				add_child(crown)
		placed += 1
	# Кусты вдоль границы участка.
	var bush_mat := B.mat(Color(0.2, 0.38, 0.13), 0.9)
	for i in range(40):
		var side := -1.0 if i % 2 == 0 else 1.0
		var pos := Vector3(side * randf_range(32.5, 34.0), 0, randf_range(-26, 14))
		if i >= 30:
			pos = Vector3(randf_range(-30, 30), 0, randf_range(-26.5, -24.5))
		var bush := MeshInstance3D.new()
		var bm := SphereMesh.new()
		bm.radius = randf_range(0.5, 0.9)
		bm.height = bm.radius * 1.5
		bm.radial_segments = 10
		bm.rings = 6
		bush.mesh = bm
		bush.material_override = bush_mat
		bush.position = pos + Vector3(0, bm.radius * 0.5, 0)
		add_child(bush)

## Тест магазина: оборудование, пополнение, гриль, покупки в чеке, закупка, расширение.
func _shop_test() -> void:
	await get_tree().create_timer(1.5).timeout
	var ok := true
	var kinds := {}
	for u in shop_units:
		kinds[u.kind] = int(kinds.get(u.kind, 0)) + 1
	print("TEST: оборудование ", kinds, ", запасы ", shop_units.map(func(u): return u.stock))
	ok = ok and kinds.get("shelf", 0) == 2 and kinds.get("fridge", 0) == 2 and kinds.get("hotdog", 0) == 1
	# Пополнение стеллажа со склада.
	var shelf: Node = shop_units.filter(func(u): return u.kind == "shelf")[0]
	shelf.set_stock(10)
	var st0: int = Game.goods.snacks.storage
	shelf.interact(player)
	print("TEST: разложить снеки: на стеллаже 10 -> ", shelf.stock, ", склад ", st0, " -> ", Game.goods.snacks.storage)
	ok = ok and shelf.stock == 10 + shelf.RESTOCK_STEP and Game.goods.snacks.storage == st0 - shelf.RESTOCK_STEP
	# Гриль: сосиска жарится, готовая уходит в мармит, сгоревшая — в мусор.
	var hd: Node = shop_units.filter(func(u): return u.kind == "hotdog")[0]
	var ready0: int = hd.stock
	var sausages0: int = Game.goods.hotdog.storage
	hd.press("slot:0", player)
	hd.press("slot:1", player)
	hd.press("slot:0", player)          # ещё сырая — ничего не происходит
	var raw_ok: bool = hd.grill[0] >= 0.0
	hd.grill[0] = hd.COOK_TIME + 1.0
	hd.grill[1] = hd.BURN_TIME + 1.0
	hd.press("slot:0", player)
	hd.press("slot:1", player)
	print("TEST: гриль: сырая осталась=", raw_ok, ", в мармите ", ready0, " -> ", hd.stock, ", сосисок на складе ", sausages0, " -> ", Game.goods.hotdog.storage, ", сгорело ", Game.stats.hotdogs_burnt)
	ok = ok and raw_ok and hd.stock == ready0 + 1 and Game.goods.hotdog.storage == sausages0 - 2 and Game.stats.hotdogs_burnt == 1
	# Покупатель берёт напиток, снек и хот-дог — всё попадает в чек.
	_try_spawn_customer(true)
	_customer_timer = 999.0
	var car: Node = null
	for s in slots:
		if s.car != null:
			car = s.car
	car.poured_fuel = car.request_fuel
	car.poured = car.request_litres
	car._start_payment(car.poured, car.poured * Game.fuel_price(car.poured_fuel), 0.0)
	var drv: Node = car.driver
	drv._shop = ["drinks", "snacks", "hotdog"]
	drv._next_item()
	var pay := await _test_checkout(registers[0], "card")
	var goods_in_bill: int = (car.bill.get("goods", []) as Array).size() if is_instance_valid(car) else -1
	print("TEST: покупатель взял товаров ", goods_in_bill, ", в чеке ", pay.get("total"), " ₽, оплачено=", pay.get("done", false), ", выручка магазина ", Game.stats.goods_revenue, ", продано ", Game.stats.goods_sold)
	ok = ok and goods_in_bill == 3 and pay.get("done", false) and Game.stats.goods_sold == 3 and Game.stats.goods_revenue > 0.0
	# Закупка на склад.
	Game.money = 300000.0
	var dr0: int = Game.goods.drinks.storage
	Game.buy_goods("drinks")
	print("TEST: закупка напитков: склад ", dr0, " -> ", Game.goods.drinks.storage)
	ok = ok and Game.goods.drinks.storage == dr0 + int(Game.goods.drinks.pack)
	# Расширение магазина: шире на 4 м, кассы и оборудование на месте.
	var store := store_root()
	var reg_pos: Vector3 = (registers[0] as Node3D).global_position
	var why := expand_store()
	print("TEST: расширение: '", why, "', ширина ", P.store_width(), ", размер ", P.size_of(store), ", касса на месте=", (registers[0] as Node3D).global_position.is_equal_approx(reg_pos), ", оборудования ", shop_units.size())
	ok = ok and why == "" and is_equal_approx(P.store_width(), 26.0) and (registers[0] as Node3D).global_position.is_equal_approx(reg_pos) and shop_units.size() == 5
	refresh_layout_stock()
	var saved_units: Array = Game.layout.filter(func(it): return String(it.type) in P.SHOP_TYPES and it.has("stock"))
	print("TEST: запасы в планировке: ", saved_units.map(func(it): return it.stock))
	ok = ok and saved_units.size() == 5
	print("TEST RESULT: ", "OK" if ok else "FAIL")


## Тест коллекторов: приезд, удары, нокаут, деньги в счёт долга, больничный, отъезд.
func _collector_test() -> void:
	await get_tree().create_timer(1.5).timeout
	var ok := true
	var money0 := Game.money
	var rep0 := Game.reputation
	var late0 := Game.overdue_loan_payments()
	var t0 := Game.time_minutes
	var att: Dictionary = Game.staff[0]
	print("TEST: кредит ", Game.loan.amount, ", просрочено платежей ", late0, ", коллекторы положены=", Game.collectors_due())
	ok = ok and late0 == 2 and Game.collectors_due()
	spawn_collectors()
	var ev := collectors
	Engine.time_scale = 2.0
	var t := 0.0
	var ko_seen := false
	while t < 90.0 and is_instance_valid(ev):
		await get_tree().create_timer(0.25).timeout
		t += 0.25
		if is_instance_valid(ev) and ev.player_ko:
			ko_seen = true
	Engine.time_scale = 1.0
	print("TEST: нокаут=", ko_seen, ", событие закончилось=", not is_instance_valid(ev), " за ", t, " c, деньги ", money0, " -> ", Game.money, ", репутация ", rep0, " -> ", Game.reputation)
	print("TEST: просрочено платежей ", late0, " -> ", Game.overdue_loan_payments(), ", заправщик на больничном=", not Game.staff_available(att), ", на сцене работников ", workers.size(), ", время +", Game.time_minutes - t0, " мин, управление=", player.controls_enabled)
	ok = ok and ko_seen and not is_instance_valid(ev) and Game.money < money0 and Game.reputation < rep0 \
		and Game.overdue_loan_payments() == 0 and not Game.staff_available(att) and workers.is_empty() and player.controls_enabled and Game.time_minutes - t0 >= 110.0
	# Кредит: оплата очередного платежа и досрочное погашение.
	Game.money = 100000.0
	var left := Game.loan_left()
	var repaid := Game.repay_loan()
	print("TEST: досрочное погашение ", left, " =", repaid, ", кредит закрыт=", Game.loan.is_empty(), ", счетов по кредиту ", Game.bills.filter(func(b): return b.kind == "loan").size())
	ok = ok and repaid and Game.loan.is_empty()
	var o := Game.loan_offer(20000.0, 30)
	var o2 := Game.loan_offer(20000.0, 5)
	print("TEST: переплата за 30 дн. ", o.total - 20000.0, ", за 5 дн. ", o2.total - 20000.0)
	ok = ok and o.total > o2.total
	print("TEST RESULT: ", "OK" if ok else "FAIL")


## Тест: игрок обслуживает покупателя на кассе. method — "cash" или "card" (выбор клиента подменяется).
func _test_checkout(reg: Node, method: String) -> Dictionary:
	Engine.time_scale = 3.0
	for i in range(400):
		if not reg.session.is_empty():
			break
		await get_tree().create_timer(0.25).timeout
	Engine.time_scale = 1.0
	if reg.session.is_empty():
		print("TEST: покупатель не дошёл до кассы")
		for c in get_tree().get_nodes_in_group("customers"):
			print("TEST DETAIL: покупатель state=", c.state, " pos=", c.global_position.snappedf(0.01), " цель=", c._target, " путь ", c._path_i, "/", c._path.size(), " касса=", c.register != null, " место=", c.spot_i, " shop=", c._shop, " unit=", c._shop_unit)
		return {}
	var s: Dictionary = reg.session
	s.method = method
	var info := {"total": int(s.total), "tip": float(s.bill.get("tip", 0.0))}
	if method == "cash":
		s.tendered = int(ceil(float(s.total) / 1000.0) * 1000.0) + 1000
		s.change = int(s.tendered) - int(s.total)
		info.tendered = s.tendered
		reg.press("give", player)                     # сдачу не дали — клиент не уходит
		info.held = not reg.session.is_empty()
		for v in reg._split(int(s.change), reg.DENOMS):
			reg.press("d:%d" % v, player)
		reg.press("give", player)
	else:
		reg.press("k:9", player)
		for ch in str(int(s.total) + 1):              # больше, чем нужно — клиент отказывается
			reg.press("k:" + ch, player)
		reg.press("k:OK", player)
		info.refused = String(reg.session.get("typed", "x")) == ""
		for ch in str(int(s.total)):
			reg.press("k:" + ch, player)
		reg.press("k:OK", player)
		await get_tree().create_timer(reg.CARD_SECONDS + 0.4).timeout
	info.done = reg.session.is_empty()
	return info


func _self_test() -> void:
	## Автопроверка основного цикла: взять пистолет, вставить, налить, вынуть, оплата на кассе.
	Game.money = 100000.0         # для заказа бензовоза
	await get_tree().create_timer(1.0).timeout
	var slot: Dictionary = {}
	for _w in range(60):
		var waiting := 0
		for s in slots:
			if s.car != null and s.car.state == CAR_SCRIPT.State.WAITING:
				waiting += 1
				if slot.is_empty():
					slot = s
		if waiting >= 2 or (_w >= 40 and not slot.is_empty()):
			break
		slot = {}
		_customer_timer = minf(_customer_timer, 1.0)   # не ждать случайного интервала между клиентами
		await get_tree().create_timer(0.5).timeout
	if slot.is_empty():
		print("TEST RESULT: FAIL (машина не подъехала)")
		return
	var car: Node = slot.car
	car.wishes.clear()
	print("TEST: клиент просит ", car.request_text(), " (", car.request_litres, " л)")
	var nozzle: Node = null
	for n in slot.pump.nozzles:
		if n.fuel_id == car.request_fuel and n.side == slot.side:
			nozzle = n
	var money_before := Game.money
	nozzle.pick_up(player)
	print("TEST: в руке ", player.held_nozzle != null, ", подсказка у машины: ", car.get_interaction_prompt(player))
	car.interact(player)
	print("TEST: состояние машины FUELING=", car.state == car.State.FUELING, ", рука пуста=", player.held_nozzle == null)
	var left: float = car.request_litres
	while left > 0.001:
		var step := minf(0.5, left)
		car.pour(player, step)
		left -= step
	print("TEST: залито ", car.poured)
	car.interact(player)   # вынуть пистолет -> водитель идёт на кассу
	print("TEST: машина ждёт оплаты=", car.state == car.State.PAYING, ", водитель вышел=", car.driver != null, ", деньги пока ", Game.money)
	player.held_nozzle.hang_on_pump()
	var ok: bool = car.state == car.State.PAYING and car.driver != null and nozzle.state == 0
	# --- Касса: наличные со сдачей ---
	var pay := await _test_checkout(registers[0], "cash")
	var t_leave := 0.0
	while t_leave < 30.0 and is_instance_valid(car) and car.state != car.State.LEAVING:
		await get_tree().create_timer(0.25).timeout
		t_leave += 0.25
	var expect_cash: float = float(pay.get("total", 0)) + float(pay.get("tip", 0.0))
	print("TEST: касса (наличные): к оплате ", pay.get("total"), ", дали ", pay.get("tendered"), ", без сдачи не отпустил=", pay.get("held", false), ", деньги ", money_before, " -> ", Game.money, ", машина уезжает=", is_instance_valid(car) and car.state == car.State.LEAVING)
	ok = ok and not pay.is_empty() and pay.get("held", false) and absf(Game.money - money_before - expect_cash) < 1.0
	print("TEST: пистолет на месте=", nozzle.state == nozzle.State.ON_PUMP, ", обслужено=", Game.stats.customers_served)
	ok = ok and Game.stats.customers_served == 1

	# --- Доп. услуги ---
	var car2: Node = null
	var rack2: Node = null
	for _w in range(80):
		for s in slots:
			if s.car != null and s.car != car and s.car.state == CAR_SCRIPT.State.WAITING:
				car2 = s.car
				rack2 = racks[pumps.find(s.pump)]
				break
		if car2 != null:
			break
		_customer_timer = minf(_customer_timer, 1.0)
		await get_tree().create_timer(0.5).timeout
	if car2 == null:
		print("TEST: нет второй машины для проверки услуг")
		ok = false
	else:
		car2.wishes.assign(["lights", "washer", "tires"])
		var m0 := Game.money
		var washer0 := Game.washer_stock
		var spots := {
			"lights": [car2.to_global(Vector3(car2.length * 0.5, 0.7, 0.3))],
			"washer": [car2.to_global(Vector3(car2.length * 0.5 - 0.4, car2._top_y, 0.0))],
			"tires": [],
		}
		for w in car2._wheels:
			spots.tires.append(w.global_position)
		var all_tools: Array = rack2.tools.duplicate() + air_stations[0].tools
		for tool in all_tools:
			tool.pick_up(player)
			for p in spots[tool.kind]:
				player.look_point = p
				var guard := 0
				while guard < 200 and car2.use_tool(player, 0.25):
					guard += 1
			print("TEST: услуга ", tool.kind, " готова=", car2.done.get(tool.kind, false), "; подсказка: ", car2.get_interaction_prompt(player))
			tool.put_back()
		var expected := Game.service_price("lights") + Game.service_price("washer") + Game.service_price("tires")
		var in_bill := 0.0
		for line in car2._service_lines:
			in_bill += float(line[1])
		print("TEST: услуги в счёте ", in_bill, " (ожидалось ", expected, "), деньги до оплаты не менялись=", Game.money == m0, ", омывайка ", washer0, " -> ", Game.washer_stock)
		ok = ok and absf(in_bill - expected) < 1.0 and Game.money == m0 and Game.washer_stock == washer0 - 1
		# Предложение услуги клавишей F.
		car2.wishes.clear()
		car2.done.clear()
		car2.offer_service(player)
		print("TEST: предложено ", car2.offered.keys(), ", клиент согласился на ", car2.wishes)
		ok = ok and car2.offered.size() == 1
		car2.wishes.clear()
		# Заправить вторую машину и принять оплату картой (топливо + три услуги).
		var n2: Node = null
		for n in car2.slot.pump.nozzles:
			if n.fuel_id == car2.request_fuel and n.side == car2.slot.side:
				n2 = n
		n2.pick_up(player)
		car2.interact(player)
		car2.pour(player, car2.request_litres)
		car2.interact(player)
		player.held_nozzle.hang_on_pump()
		var m1 := Game.money
		var pay2 := await _test_checkout(registers[0], "card")
		var tip2: float = float(pay2.get("tip", 0.0))
		print("TEST: касса (карта): к оплате ", pay2.get("total"), ", лишнюю сумму клиент отклонил=", pay2.get("refused", false), ", оплачено=", pay2.get("done", false), ", деньги +", Game.money - m1)
		ok = ok and pay2.get("refused", false) and pay2.get("done", false) and absf(Game.money - m1 - float(pay2.get("total", 0)) - tip2) < 1.0

	# --- Экономика: цена, заказ, бензовоз, слив ---
	var price0 := Game.fuel_price("95")
	Game.change_price("95", 2.0)
	print("TEST: цена АИ-95 ", price0, " -> ", Game.fuel_price("95"), ", спрос: ", Game.demand_text("95"), ", привлекательность ", snappedf(Game.price_appeal("95"), 0.01))
	Game.change_price("95", -2.0)
	var stock0: float = Game.fuels["95"].stock
	var money0 := Game.money
	var placed := Game.place_order("95", 1000.0)
	print("TEST: заказ размещён=", placed, ", списано ", money0 - Game.money, ", в пути ", Game.pending_litres("95"))
	print("TEST: заказ сверх ёмкости: '", Game.can_order("95", 99999.0), "'")
	Game.time_minutes += Game.DELIVERY_MINUTES + 1.0
	var truck: Node = null
	for attempt in range(40):
		await get_tree().create_timer(0.25).timeout
		for c in get_tree().get_nodes_in_group("cars"):
			if c.has_method("setup_delivery"):
				truck = c
		if truck != null:
			break
	print("TEST: бензовоз появился=", truck != null)
	if truck != null:
		truck._set_path([tanker_park() + fill_root.global_basis * Vector3(0, 0, 3), tanker_park()])
		await get_tree().create_timer(1.5).timeout
		print("TEST: бензовоз ждёт слива=", truck.state == truck.State.WAITING, ", подсказка: ", truck.get_interaction_prompt(player))
		truck.interact(player)
		Engine.time_scale = 8.0
		await get_tree().create_timer(30.0 * 8.0 / 8.0).timeout
		Engine.time_scale = 1.0
		print("TEST: запас АИ-95 ", int(stock0), " -> ", int(Game.fuels["95"].stock), ", заказов осталось ", Game.orders.size(), ", бензовоз уезжает=", truck.state == truck.State.LEAVING)
		ok = ok and placed and Game.orders.is_empty() and Game.fuels["95"].stock > stock0 + 990.0
	else:
		ok = false
	# --- Конец дня: списание расходов ---
	var before_end := Game.money
	Game.time_minutes = Game.DAY_END - 0.1
	await get_tree().create_timer(0.3).timeout
	var bills_total := Game.unpaid_total()
	print("TEST: день закончился=", not Game.day_running, ", сразу списано ", before_end - Game.money, ", пришло счетов ", Game.bills.size(), " на ", bills_total)
	ok = ok and not Game.day_running and absf(before_end - Game.money) < 1.0 and Game.bills.size() == 2
	var before_pay := Game.money
	for b in Game.bills.duplicate():
		Game.pay_bill(b)
	print("TEST: счета оплачены, списано ", before_pay - Game.money, ", осталось счетов ", Game.bills.size())
	ok = ok and Game.bills.is_empty() and absf(before_pay - Game.money - bills_total) < 1.0
	print("TEST RESULT: ", "OK" if ok else "FAIL")
	if not ok:
		print("TEST DETAIL: nozzle=%s car2=%s orders=%d day_running=%s" % [nozzle.state, car2 != null, Game.orders.size(), Game.day_running])


func _staff_test() -> void:
	## Автопроверка персонала: заправщик сам обслуживает клиента с услугой, управляющий заказывает и сливает топливо.
	await get_tree().create_timer(1.5).timeout   # навигация запекается
	var ok := true
	var att: Dictionary = {}
	var man: Dictionary = {}
	for c in Game.candidates:
		if c.role == "attendant" and att.is_empty():
			att = c
		elif c.role == "manager":
			man = c
	att.accuracy = 1.0
	att.speed = 1.0
	att.sales = 0.0
	Game.money = 100000.0
	var cas: Dictionary = {}
	for c in Game.candidates:
		if c.role == "cashier":
			cas = c
	cas.accuracy = 1.0
	cas.speed = 1.0
	print("TEST: нанять заправщика=", Game.hire(att), ", кассира=", Game.hire(cas), ", работников на сцене ", workers.size())
	var money0 := Game.money
	_try_spawn_customer(true)
	var car: Node = null
	for s in slots:
		if s.car != null:
			car = s.car
	var wish: String = _args.get("staffwish", "lights")
	car.wishes.assign([wish])
	car.needs[wish] = true
	print("TEST: клиент просит ", car.request_text(), " + фары")
	Engine.time_scale = 4.0
	var t := 0.0
	while t < 120.0 and is_instance_valid(car) and car.state != car.State.LEAVING:
		await get_tree().create_timer(0.5).timeout
		t += 0.5
	var served: bool = is_instance_valid(car) and car.state == car.State.LEAVING   # заправлен и оплатил у кассира
	var wish_done: bool = is_instance_valid(car) and car.done.get(wish, false)
	var worker: Node = workers[int(att.id)]
	# Дождаться, пока работник повесит пистолет и вернётся.
	var t2 := 0.0
	while t2 < 60.0 and (not worker.steps.is_empty() or worker.held_nozzle != null):
		await get_tree().create_timer(0.5).timeout
		t2 += 0.5
	Engine.time_scale = 1.0
	var all_home := true
	for p in pumps:
		for n in p.nozzles:
			if n.state != 0:
				all_home = false
	for r in racks:
		for tl in r.tools:
			if tl.holder != null:
				all_home = false
	print("TEST: клиент обслужен и оплатил у кассира=", served, " за ", t, " c, услуга=", wish_done, ", деньги +", Game.money - money0, ", пистолеты и инструменты на месте=", all_home, ", обслужил персонал (заправка + касса)=", Game.stats.staff_served)
	ok = ok and served and wish_done and all_home and Game.money > money0 and Game.stats.staff_served >= 2
	# Управляющий: автозаказ и слив.
	print("TEST: нанять управляющего=", Game.hire(man), ", зарплата ", man.wage)
	Game.fuels["92"].stock = 300.0
	Game.fuels["95"].price = 80.0
	Game.goods.drinks.storage = 0
	Game.add_bill("rent", "Тестовый счёт", 1000.0)
	var orders_before := Game.orders.size()
	await get_tree().create_timer(8.0).timeout
	print("TEST: управляющий: заказов топлива ", orders_before, " -> ", Game.orders.size(), ", цена АИ-95 80 -> ", Game.fuels["95"].price, " (рынок ", Game.fuels["95"].market, "), напитков на складе ", Game.goods.drinks.storage, ", неоплаченных счетов ", Game.bills.size())
	ok = ok and Game.orders.size() > orders_before and Game.fuels["95"].price < 70.0 and Game.goods.drinks.storage > 0 and Game.bills.is_empty() and float(man.wage) >= 6500.0
	var stock_before: float = Game.fuels["92"].stock
	Game.time_minutes += Game.DELIVERY_MINUTES + 1.0
	var truck: Node = null
	for i in range(40):
		await get_tree().create_timer(0.25).timeout
		for c in get_tree().get_nodes_in_group("cars"):
			if c.has_method("setup_delivery"):
				truck = c
		if truck != null:
			break
	if truck != null:
		truck._set_path([tanker_park() + fill_root.global_basis * Vector3(0, 0, 3), tanker_park()])
		Engine.time_scale = 4.0
		var t3 := 0.0
		while t3 < 30.0 and not truck.unloading:
			await get_tree().create_timer(0.5).timeout
			t3 += 0.5
		Engine.time_scale = 1.0
		print("TEST: управляющий начал слив=", truck.unloading, " через ", t3, " c (сам водитель начал бы через 60)")
		ok = ok and truck.unloading and t3 < 30.0
	else:
		ok = false
	# Зарплаты в конце дня.
	var before_end := Game.money
	Game.time_minutes = Game.DAY_END - 0.1
	await get_tree().create_timer(0.3).timeout
	var expected := float(att.wage) + float(man.wage) + float(cas.wage)
	print("TEST: в конце дня списаны зарплаты ", before_end - Game.money, " (ожидалось около ", expected, "), счетов пришло ", Game.bills.size())
	ok = ok and absf(before_end - Game.money - expected) < 400.0 and Game.bills.size() == 2
	print("TEST RESULT: ", "OK" if ok else "FAIL")


func look_at_point(target: Vector3, dist: float, angle_deg: float, height := 0.6) -> void:
	var ang := deg_to_rad(angle_deg)
	var feet := target + Vector3(sin(ang) * dist, 0, cos(ang) * dist)
	feet.y = maxf(0.05, target.y + dist * height - 1.65)
	player.global_position = feet
	var eye := feet + Vector3(0, 1.65, 0)
	var d := target - eye
	player.rotation = Vector3(0, atan2(-d.x, -d.z), 0)
	player.camera.rotation = Vector3(atan2(d.y, Vector2(d.x, d.z).length()), 0, 0)


func _build_test() -> void:
	## Автопроверка строительства: покупка, пересечения, перенос и поворот колонки, продажа.
	await get_tree().create_timer(0.5).timeout
	var bm := build_mode
	var ok := true
	Game.money = 100000.0
	bm.enter_mode()
	# 0. Вторая касса: только внутри магазина, не на стеллажах.
	var store := store_root()
	bm._start_new("register")
	var reg_root: Node3D = bm.holding
	reg_root.global_position = Vector3(-14, 0, -9)
	var why_out: String = bm.check_placement(reg_root)
	reg_root.global_position = store.to_global(Vector3(-8.0, P.STORE_FLOOR, -0.6))
	var why_shelf: String = bm.check_placement(reg_root)
	reg_root.global_position = store.to_global(Vector3(8.0, P.STORE_FLOOR, -1.6))
	bm._reason = bm.check_placement(reg_root)
	var why_in: String = bm._reason
	bm._place()
	print("TEST: касса снаружи: '", why_out, "', на стеллаже: '", why_shelf, "', внутри: '", why_in, "', касс ", registers.size(), ", в магазине=", reg_root.get_parent() == store)
	ok = ok and why_out != "" and why_shelf != "" and why_in == "" and registers.size() == 2 and reg_root.get_parent() == store
	var saved_reg: Array = Game.layout.filter(func(it: Dictionary) -> bool: return it.type == "register")
	print("TEST: кассы в планировке: ", saved_reg)
	ok = ok and saved_reg.size() == 2 and saved_reg.all(func(it: Dictionary) -> bool: return it.get("in", "") == "store")
	# 1. Купить скамейку.
	var m0 := Game.money
	bm._start_new("bench")
	bm.holding.global_position = Vector3(-14, 0, -9)
	bm._reason = bm.check_placement(bm.holding)
	var bench: Node3D = bm.holding
	bm._place()
	print("TEST: скамейка куплена, списано ", m0 - Game.money, ", уют ", Game.comfort)
	ok = ok and absf(m0 - Game.money - 3000.0) < 1.0 and bm.holding == null
	# 2. Клумба поверх колонки — нельзя.
	bm._start_new("planter")
	bm.holding.global_position = Vector3(-6, 0, 0)
	var why: String = bm.check_placement(bm.holding)
	print("TEST: клумба на колонке: '", why, "'")
	ok = ok and why != ""
	bm._cancel()
	# 3. Перенести и повернуть вторую колонку.
	var pump_root: Node3D = null
	for r in placeables:
		if r.get_meta("ptype") == "pump" and r.position.x > 0.0:
			pump_root = r
	bm._hover = pump_root
	bm._primary()
	print("TEST: колонка взята=", bm.holding == pump_root)
	bm.holding.global_position = Vector3(18, 0, -4)
	bm.holding.rotation.y = deg_to_rad(90)
	bm._reason = bm.check_placement(bm.holding)
	print("TEST: проверка места для колонки: '", bm._reason, "'")
	bm._place()
	var moved_slot: Dictionary = {}
	for s in slots:
		if s.pump == pump_root.get_meta("pump") and s.side == 1:
			moved_slot = s
	print("TEST: новое место машины ", moved_slot.stop, ", направление ", moved_slot.dir)
	ok = ok and (moved_slot.dir as Vector3).distance_to(Vector3(0, 0, -1)) < 0.01
	# Клиент подъезжает к перенесённой колонке.
	var car: AnimatableBody3D = CAR_SCRIPT.new()
	add_child(car)
	car.build()
	moved_slot.car = car
	var pts := entry_points_for(moved_slot)
	car.setup_customer(self, moved_slot, [pts[pts.size() - 2], pts[pts.size() - 1]])
	await get_tree().create_timer(3.0).timeout
	var heading := Vector3(cos(car.rotation.y), 0, -sin(car.rotation.y))
	print("TEST: машина у новой колонки ждёт=", car.state == car.State.WAITING, ", смотрит по направлению=", heading.distance_to(moved_slot.dir) < 0.05)
	ok = ok and car.state == car.State.WAITING and heading.distance_to(moved_slot.dir) < 0.05
	# 4. Продать скамейку.
	var m1 := Game.money
	bm._hover = bench
	bm._sell()
	print("TEST: скамейка продана, возврат ", Game.money - m1, ", построек в планировке ", Game.layout.size())
	ok = ok and absf(Game.money - m1 - 1500.0) < 1.0 and Game.layout.size() == P.DEFAULT_LAYOUT.size() + P.DEFAULT_SHOP.size() + 1   # + вторая касса
	# 5. Магазин продать нельзя.
	var m2 := Game.money
	bm._hover = store
	bm._sell()
	ok = ok and Game.money == m2 and placeables.has(store)
	bm.exit_mode()
	print("TEST RESULT: ", "OK" if ok else "FAIL")


# --- Отладка и снимки экрана: godot --path . -- --hour=21 --demo --shot=путь.png ---

## Замер производительности: --perf[=секунды]. Без вертикальной синхронизации и лимита кадров
## печатает средний FPS, худшие кадры, вызовы отрисовки и компиляции шейдеров по ходу игры.
func _perf_test(seconds: float) -> void:
	while not is_warm:
		await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var pc := func() -> int:
		return int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH) + Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE) \
			+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW) + Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION) \
			+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS))
	var comp0: int = pc.call()
	var times: Array[float] = []
	var draws := 0.0
	var objs := 0.0
	var prims := 0.0
	var proc := 0.0
	var phys := 0.0
	var spikes := 0
	var t0 := Time.get_ticks_usec()
	var last := t0
	while float(Time.get_ticks_usec() - t0) / 1e6 < seconds:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var dt := float(now - last) / 1000.0
		last = now
		times.append(dt)
		if dt > 33.0:
			spikes += 1
			print("PERF spike %.0fms at %.1fs cars=%d" % [dt, float(now - t0) / 1e6, get_tree().get_nodes_in_group("cars").size()])
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		objs += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
		prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var n := float(times.size())
	var sorted := times.duplicate()
	sorted.sort()
	var avg := 0.0
	for t in times:
		avg += t
	avg /= n
	print("PERF q=%d frames=%d avg=%.2fms fps=%.0f p99=%.1fms max=%.1fms spikes>33ms=%d" % [Game.quality, n, avg, 1000.0 / avg, sorted[int(n * 0.99)], sorted[-1], spikes])
	print("PERF draws=%.0f objects=%.0f prims=%.0fk script=%.2fms physics=%.2fms cars=%d nodes=%d" % [draws / n, objs / n, prims / n / 1000.0, proc / n, phys / n, get_tree().get_nodes_in_group("cars").size(), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	print("PERF shader_pipelines_compiled_during_play=%d vram=%.0fMB" % [pc.call() - comp0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	if _args.has("meshstats"):
		var stats := {}
		for mi in find_children("*", "GeometryInstance3D", true, false):
			var top: Node = mi
			while top.get_parent() != self:
				top = top.get_parent()
			var key := String(top.get_meta("ptype", top.name.rstrip("0123456789@")))
			var surf := 1
			if mi is MeshInstance3D and (mi as MeshInstance3D).mesh:
				surf = (mi as MeshInstance3D).mesh.get_surface_count()
			var e: Array = stats.get(key, [0, 0])
			stats[key] = [e[0] + 1, e[1] + surf]
		var keys := stats.keys()
		keys.sort_custom(func(a, b): return stats[a][1] > stats[b][1])
		for k in keys.slice(0, 25):
			print("MESH %-28s instances=%d surfaces=%d" % [k, stats[k][0], stats[k][1]])


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var parts := a.trim_prefix("--").split("=", true, 1)
		_args[parts[0]] = parts[1] if parts.size() > 1 else "1"


func _apply_debug_args() -> void:
	if _args.has("hour"):
		Game.time_minutes = float(_args.hour) * 60.0
	if _args.has("look"):
		# --look=x,y,z,дистанция,угол: камера смотрит на точку с заданного ракурса
		var lv: PackedFloat64Array = _args.look.split_floats(",")
		look_at_point(Vector3(lv[0], lv[1], lv[2]), lv[3], lv[4])
	if _args.has("person"):
		var pm = preload("res://scripts/person_model.gd")
		var poses := [[0.0, 0.0, false], [PI * 0.5, 1.0, false], [0.0, 0.0, true], [-PI * 0.5, 1.0, false]]
		for i in range(poses.size()):
			var rig: Node3D = pm.new()
			add_child(rig)
			rig.position = Vector3(-2.4 + i * 1.6, 0, 12)
			rig.rotation.y = -PI * 0.5
			rig.setup(_args.person if _args.person != "1" else "f")
			rig.animate(poses[i][0], poses[i][1], poses[i][2])
	if _args.has("model"):
		# Предпросмотр произвольной модели: --model=res://путь.gltf
		var inst: Node3D = (load(_args.model) as PackedScene).instantiate()
		add_child(inst)
		var kc = preload("res://scripts/kenney_cars.gd")
		var bb: AABB = kc.aabb_in(inst, self)
		inst.position += Vector3(0, 0, 12) - Vector3(bb.get_center().x, bb.position.y, bb.get_center().z)
		bb = kc.aabb_in(inst, self)
		print("MODEL size=", bb.size, " center=", bb.get_center())
		if _args.has("mscale"):
			inst.scale = Vector3.ONE * float(_args.mscale)
			bb = kc.aabb_in(inst, self)
			inst.position += Vector3(0, 0, 12) - Vector3(bb.get_center().x, bb.position.y, bb.get_center().z)
			bb = kc.aabb_in(inst, self)
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			print("MI ", mi.name, " gpos=", (mi as Node3D).global_position.snappedf(0.01), " rot=", (mi as Node3D).global_rotation_degrees.snappedf(1), " aabb=", ((mi as Node3D).global_transform * (mi as MeshInstance3D).get_aabb()).size.snappedf(0.01))
		# Камера сама смотрит на модель: --view=угол_в_градусах (если не задан --look)
		if not _args.has("look"):
			look_at_point(bb.get_center(), maxf(bb.size.length() * 1.1, 1.5), float(_args.get("view", "35")), 0.25)

	if _args.has("nozzleview"):
		var dm = preload("res://scripts/dispenser_model.gd")
		dm.available()
		var i := 0
		for color in dm.nozzle_meshes:
			var mi := MeshInstance3D.new()
			mi.mesh = dm.nozzle_meshes[color]
			mi.position = Vector3(-0.5 + i * 0.5, 1.5, 8)
			add_child(mi)
			# Оси: X красная, Y зелёная, Z синяя.
			B.box(self, Vector3(0.3, 0.01, 0.01), mi.position + Vector3(0.15, 0, 0), B.mat(Color(1, 0, 0), 0.5, 0, Color(1, 0, 0), 2))
			B.box(self, Vector3(0.01, 0.3, 0.01), mi.position + Vector3(0, 0.15, 0), B.mat(Color(0, 1, 0), 0.5, 0, Color(0, 1, 0), 2))
			B.box(self, Vector3(0.01, 0.01, 0.3), mi.position + Vector3(0, 0, 0.15), B.mat(Color(0, 0, 1), 0.5, 0, Color(0, 0, 1), 2))
			i += 1
	if _args.has("lineup"):
		# Все машины пака в ряд (для проверки разворота и колёс).
		var cp = preload("res://scripts/car_pack.gd")
		print("CARS: ", cp.names())
		for i in range(cp.names().size()):
			if _args.has("only") and int(_args.only) != i:
				continue
			var car: AnimatableBody3D = CAR_SCRIPT.new()
			add_child(car)
			car.sync_to_physics = false
			car._build_pack(i)
			car.global_position = Vector3(-14 + i * 3.2, 0, 13)
			car.rotation.y = PI * 0.5
			car.set_physics_process(false)
			print("CAR ", cp.names()[i], " length=", snappedf(car.length, 0.01), " width=", snappedf(car.width, 0.01), " wheels=", car._wheels.size(), " wheel_x=", car._wheels.map(func(w): return snappedf(car.to_local(w.global_position).x, 0.01)))
	if _args.has("sign"):
		# --sign=название|шрифт|размер|выравнивание|сдвиг|высота|цвет
		var parts: PackedStringArray = String(_args.sign).split("|")
		var keys := ["name", "font", "size", "align", "offset", "height", "color"]
		for k in range(mini(parts.size(), keys.size())):
			Game.sign[keys[k]] = parts[k] if k == 0 else float(parts[k])
		Game.sign_changed.emit()
	if _args.has("routes"):
		for r in placeables:
			if r.get_meta("ptype") == "canopy":
				for mi in r.find_children("*", "MeshInstance3D", true, false):
					if (mi as Node3D).position.y > 4.0:
						(mi as Node3D).visible = false
		# Нарисовать маршруты въезда (зелёные) и выезда (красные) для всех мест у колонок.
		for s in slots:
			for pair in [[entry_points_for(s), Color(0.1, 1, 0.3)], [exit_points_for(s), Color(1, 0.2, 0.2)]]:
				var line: PackedVector3Array = B.catmull_path(pair[0], 1.0)
				var m := B.mat(pair[1], 0.5, 0.0, pair[1], 2.0)
				for k in range(1, line.size()):
					if line[k].distance_to(Vector3(0, 0, 12)) > 45.0:
						continue
					var seg := MeshInstance3D.new()
					var bm := BoxMesh.new()
					bm.size = Vector3(0.25, 0.25, 1.0)
					seg.mesh = bm
					seg.material_override = m
					add_child(seg)
					var a3: Vector3 = line[k - 1] + Vector3(0, 0.4, 0)
					var b3: Vector3 = line[k] + Vector3(0, 0.4, 0)
					if a3.distance_to(b3) > 0.01:
						seg.global_transform = Transform3D(Basis.looking_at(b3 - a3, Vector3.UP).scaled(Vector3(1, 1, a3.distance_to(b3))), (a3 + b3) * 0.5)
	if _args.has("pause"):
		for ch in get_children():
			if ch.has_method("resume"):
				ch.open()
	if _args.has("nohud"):
		hud.visible = false
	if _args.has("rain"):
		Game.rain_start = Game.time_minutes - 1.0
		Game.rain_end = Game.time_minutes + 600.0
		rain = 1.0
	if _args.has("quality"):
		Game.quality = int(_args.quality)
		apply_quality()
	if _args.has("demo") or _args.has("paydemo"):
		for i in range(3):
			_try_spawn_customer(true)
		_customer_timer = 999.0
	if _args.has("paydemo"):
		# Все клиенты уже заправлены и идут на кассу; игрок стоит за кассой и смотрит на лоток.
		for s in slots:
			if s.car != null:
				var c: Node = s.car
				c.poured_fuel = c.request_fuel
				c.poured = c.request_litres
				c._start_payment(c.poured, c.poured * Game.fuel_price(c.poured_fuel), 0.0)
		var reg: Node3D = registers[0]
		var stand: Vector3 = reg.cashier_stand()
		player.global_position = stand + Vector3(0, 0.05, 0)
		var fwd: Vector3 = reg.global_basis.x
		player.rotation = Vector3(0, atan2(-fwd.x, -fwd.z) + deg_to_rad(float(_args.get("payyaw", "0"))), 0)
		player.camera.rotation.x = deg_to_rad(float(_args.get("paypitch", "-42")))
		if _args.has("aim"):
			# Навести прицел на кнопки кассы и нажать их как игрок (ЛКМ) — проверка попадания луча.
			await get_tree().create_timer(14.0).timeout
			for btn_name in String(_args.aim).split(","):
				var btn: Node3D = reg.find_child(btn_name, true, false)
				var eye: Vector3 = player.camera.global_position
				var d: Vector3 = btn.global_position - eye
				player.rotation.y = atan2(-d.x, -d.z)
				player.camera.rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
				await get_tree().physics_frame
				await get_tree().physics_frame
				var ev := InputEventMouseButton.new()
				ev.button_index = MOUSE_BUTTON_LEFT
				ev.pressed = true
				print("AIM ", btn_name, " -> ", player.look_target.name if player.look_target else "null", " | ", player.get_prompt())
				player._unhandled_input(ev)
	if _args.has("shot"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE   # движение мыши не сбивает камеру при съёмке
		player.set_process_unhandled_input(false)
	if _args.has("cam"):
		var v: PackedFloat64Array = _args.cam.split_floats(",")
		player.position = Vector3(v[0], v[1], v[2])
		player.rotation.y = deg_to_rad(v[3])
		player.camera.rotation.x = deg_to_rad(v[4])
	if _args.has("pick"):
		# Взять пистолет первой колонки, сторона +Z (для проверки шланга).
		var n: Node = pumps[0].nozzles[1]
		n.pick_up(player)
	if _args.has("wish"):
		for s in slots:
			if s.car != null:
				s.car.wishes.assign(["lights", "washer", "tires"])
				s.car.needs = {"lights": true, "tires": true}
				s.car._apply_need_visuals()
	if _args.has("dirtdebug"):
		for s in slots:
			if s.car != null:
				for m in s.car._head_meshes:
					print("HEAD ", m.get_class(), " visible=", m.visible, " pos=", m.position, " len=", s.car.length)
	if _args.has("tool"):
		if _args.tool == "air":
			air_stations[0].tools[0].pick_up(player)
		else:
			racks[0].tools[int(_args.tool)].pick_up(player)
	if _args.has("tankerdrive"):
		# Бензовоз едет с трассы своим ходом (для проверки колёс).
		Game.money = 100000.0
		Game.place_order("dt", 1000.0)
		Game.orders[0].status = "arrived"
	if _args.has("tanker"):
		Game.money = maxf(Game.money, 100000.0)
		Game.place_order("dt", 1000.0)
		Game.orders[0].status = "arrived"
		_check_tanker()
		for c in get_tree().get_nodes_in_group("cars"):
			if c.has_method("setup_delivery"):
				c._set_path([tanker_park() + fill_root.global_basis * Vector3(0, 0, 2), tanker_park()])
				get_tree().create_timer(1.5).timeout.connect(c.interact.bind(player))
	if _args.has("collectors") or _args.has("collectortest"):
		# Кредит с двумя просроченными платежами и заправщик, чтобы было кого бить.
		Game.money = 30000.0
		Game.take_loan(20000.0, 10)
		Game._issue_loan_payment()
		Game._issue_loan_payment()
		for b in Game.bills:
			b.due_day = Game.day - 1
		for c in Game.candidates:
			if c.role == "attendant":
				Game.hire(c)
				break
	if _args.has("collectors"):
		await get_tree().create_timer(1.0).timeout
		spawn_collectors()
	if _args.has("collectortest"):
		await _collector_test()
	if _args.has("shoptest"):
		await _shop_test()
	if _args.has("savetest"):
		# Сохранить всё новое в слот 5, загрузить обратно и сравнить; слот удалить.
		Game.money = 500000.0
		Game.take_loan(50000.0, 12)
		Game._issue_loan_payment()
		Game.goods.drinks.storage = 77
		Game.goods.snacks.price = 110.0
		expand_store()
		shop_units[0].set_stock(13)
		Game.staff.append({"id": 99, "name": "Тест Т.", "role": "cashier", "speed": 0.5, "accuracy": 0.5, "sales": 0.5, "wage": 1600.0, "gender": "m", "sick_until": Game.day + 2})
		Game.current_slot = 5
		Game.save_game()
		var expect := [Game.loan.total, Game.bills.size(), Game.store_ext]
		Game.load_slot(5)
		var units_stock: Array = Game.layout.filter(func(it): return String(it.type) in P.SHOP_TYPES).map(func(it): return int(it.get("stock", -1)))
		var got := [Game.loan.get("total"), Game.bills.size(), Game.store_ext]
		print("SAVETEST кредит/счета/расширение: ", expect, " -> ", got, ", склад напитков ", Game.goods.drinks.storage, ", цена снеков ", Game.goods.snacks.price, ", запасы ", units_stock, ", больничный до ", Game.staff[-1].get("sick_until"))
		var ok: bool = expect == got and Game.goods.drinks.storage == 77 and is_equal_approx(Game.goods.snacks.price, 110.0) and units_stock.has(13) and int(Game.staff[-1].get("sick_until", 0)) == Game.day + 2
		print("SAVETEST RESULT: ", "OK" if ok else "FAIL")
		Game.delete_slot(5)
		Game.current_slot = 0
	if _args.has("expand"):
		Game.money = 1000000.0
		for i in range(int(_args.expand)):
			print("EXPAND ", expand_store())
	if _args.has("grill"):
		for u in shop_units:
			if u.kind == "hotdog":
				u.grill.assign([3.0, 10.0, 20.0, 40.0])
				u.set_stock(6)
	if _args.has("bills"):
		Game.day = 3
		Game.add_bill("rent", "Аренда участка за день 1", Game.RENT_PER_DAY)
		Game.add_bill("power", "Электричество за день 1", 1500.0)
		Game.add_bill("rent", "Аренда участка за день 2", Game.RENT_PER_DAY)
		Game.bills[0].due_day = 2
		Game.bills[1].due_day = 2
	if _args.has("tablet"):
		var tab: CanvasLayer = null
		for ch in get_children():
			if ch.has_method("open_tablet"):
				tab = ch
		tab.open_tablet()
		tab._tabs.current_tab = int(_args.tablet)
	if _args.has("selftest"):
		await _self_test()
	if _args.has("decor"):
		# Немного декора для скриншотов.
		for d in [["coffee", -3.0, -11.5, 0.0], ["bench", 3.0, -11.6, 0.0], ["planter", 7.0, -11.6, 0.0], ["tree", -7.0, -11.6, 0.0], ["lamp", -16.0, 8.0, 0.0], ["planter", 16.0, 9.0, 0.0]]:
			var r := add_placeable(d[0])
			r.position = Vector3(d[1], 0, d[2])
			r.rotation.y = deg_to_rad(d[3])
		sync_layout()
	if _args.has("build"):
		build_mode.enter_mode()
		if _args.build != "1":
			build_mode._start_new(_args.build)
	if _args.has("stafftest"):
		await _staff_test()
	if _args.has("hire"):
		for c in Game.candidates.duplicate():
			Game.hire(c)
	if _args.has("pushtest"):
		# Игрок стоит на пути машины дольше 5 секунд.
		await get_tree().create_timer(1.0).timeout
		player.global_position = Vector3(0, 0, 3)
		var car: AnimatableBody3D = CAR_SCRIPT.new()
		add_child(car)
		car.build()
		car.setup_traffic([Vector3(-20, 0, 3), Vector3(30, 0, 3)])
		for k in range(24):
			await get_tree().create_timer(0.5).timeout
			print("PUSH t=", k * 0.5, " player=", player.global_position.snappedf(0.01), " car_x=", snappedf(car.global_position.x, 0.01) if is_instance_valid(car) else 0.0)
	if _args.has("airtest"):
		await get_tree().create_timer(1.0).timeout
		var st: Node3D = air_stations[0]
		player.global_position = st.global_transform * Vector3(0, 0, -1.2)
		await get_tree().create_timer(0.5).timeout
		print("AIR before pick: player=", player.global_position.snappedf(0.01))
		st.tools[0].pick_up(player)
		for k in range(6):
			await get_tree().create_timer(0.25).timeout
			print("AIR holding: player=", player.global_position.snappedf(0.01), " vel=", player.velocity.snappedf(0.01))
		player.rotation.y = PI * 0.5
		Input.action_press("move_forward")
		for k in range(16):
			await get_tree().create_timer(0.25).timeout
			print("AIR walking: player=", player.global_position.snappedf(0.01), " held=", player.held_tool != null)
		Input.action_release("move_forward")
		st.tools[0].pick_up(player)
		Input.action_press("move_back")
		for k in range(8):
			await get_tree().create_timer(0.25).timeout
			print("AIR back: player=", player.global_position.snappedf(0.01), " held=", player.held_tool != null)
		Input.action_release("move_back")
		st.interact(player)
		for k in range(8):
			await get_tree().create_timer(0.25).timeout
			print("AIR after put_back: player=", player.global_position.snappedf(0.01), " vel=", player.velocity.snappedf(0.01), " cam=", player.camera.global_position.snappedf(0.01))
	if _args.has("buildtest"):
		await _build_test()
	if _args.has("perf"):
		await _perf_test(float(_args.perf) if _args.perf != "1" else 12.0)
	if _args.has("shot"):
		await get_tree().create_timer(float(_args.get("delay", "3.0"))).timeout
		await RenderingServer.frame_post_draw
		print("SHOT player=", player.global_position.snappedf(0.01), " yaw=", snappedf(rad_to_deg(player.rotation.y), 1), " pitch=", snappedf(rad_to_deg(player.camera.rotation.x), 1), " cam=", player.camera.global_position.snappedf(0.01))
		var img := get_viewport().get_texture().get_image()
		img.save_png(_args.shot)
		get_tree().quit()
