extends Node3D
## Работник заправки. Заправщик обслуживает клиентов (пистолет, налив, услуги),
## управляющий сливает бензовоз и сам заказывает топливо.
## Работник поддерживает тот же интерфейс, что и игрок (held_nozzle, held_tool, hand, look_point),
## поэтому машины, пистолеты и инструменты работают с ним так же, как с игроком.

const B = preload("res://scripts/build.gd")
const PM = preload("res://scripts/person_model.gd")

var data: Dictionary = {}
var main: Node = null
var role := "attendant"

# Интерфейс «как у игрока».
var hand: Node3D
var held_nozzle: Node = null
var held_tool: Node = null
var look_point := Vector3.ZERO
var work_progress := -1.0

var job_car: Node = null
var steps: Array = []                 # план: список шагов
var home := Vector3.ZERO
var _path := PackedVector3Array()
var _path_i := 0
var _walk_target := Vector3.INF
var _anim_t := 0.0
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _label: Label3D
var _pour_target := 0.0
var _wait := 0.0
var _manager_timer := 3.0
var _last_prices := -1000.0
var _stuck := 0.0
var _rig: Node3D = null              # модель человека со скелетом (если есть)
var _move_amt := 0.0
var _job_active := false          # машина ещё ждёт нас (до момента, когда вынули пистолет)


func setup(main_node: Node, staff_data: Dictionary, home_pos: Vector3) -> void:
	main = main_node
	data = staff_data
	role = data.role
	home = home_pos
	add_to_group("people")
	main.tags.register(self, 2.05)
	global_position = home_pos + Vector3(randf_range(-1, 1), 0, randf_range(-0.5, 0.5))
	_build_body()


func _capsule(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = radius
	cm.height = height
	cm.radial_segments = 14
	cm.rings = 4
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material, squash := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 16
	sm.rings = 8
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	mi.scale = squash
	parent.add_child(mi)
	return mi


func _build_body() -> void:
	if PM.available():
		_build_rig()
		return
	_build_primitive_body()


func _build_rig() -> void:
	_rig = PM.new()
	add_child(_rig)
	_rig.setup(Game.staff_gender(data))
	hand = Node3D.new()
	hand.top_level = true        # кость кисти в масштабе 0.01 — держим предмет в своём узле
	add_child(hand)
	_label = B.label3d(self, "%s\n%s" % [data.name, Game.role_name(role).to_lower()], Vector3(0, 2.1, 0), 40, Color(0.85, 0.95, 1.0), 0.004)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.outline_size = 10
	_label.outline_modulate = Color(0, 0, 0, 0.7)
	_label.visibility_range_end = 14.0
	_label.layers = 0          # вместо 3D-надписи — плашка (world_tags)


func _build_primitive_body() -> void:
	var uniform := B.mat(Color(0.0, 0.45, 0.5) if role == "attendant" else Color(0.14, 0.18, 0.3), 0.75)
	var vest := B.mat(Color(1.0, 0.5, 0.05), 0.6, 0.0, Color(0.5, 0.25, 0.0), 0.25)
	var reflect := B.mat(Color(0.85, 0.85, 0.8), 0.3, 0.3, Color(0.4, 0.4, 0.35), 0.3)
	var trousers := B.mat(Color(0.13, 0.14, 0.18), 0.85)
	var skin := B.mat([Color(0.95, 0.78, 0.65), Color(0.85, 0.65, 0.5), Color(0.62, 0.45, 0.33)][randi() % 3], 0.65)
	var hair := B.mat([Color(0.12, 0.08, 0.05), Color(0.35, 0.22, 0.1), Color(0.6, 0.45, 0.25), Color(0.08, 0.08, 0.08)][randi() % 4], 0.8)
	var shoes := B.mat(Color(0.05, 0.05, 0.05), 0.5)
	var shirt := B.mat(Color(0.92, 0.93, 0.95), 0.7)
	for side in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(0, 0.92, side * 0.1)
		add_child(hip)
		_capsule(hip, 0.08, 0.9, Vector3(0, -0.44, 0), trousers)
		var shoe := _sphere(hip, 0.08, Vector3(0.05, -0.87, 0), shoes, Vector3(1.6, 0.6, 1.0))
		shoe.name = "Shoe"
		_legs.append(hip)
	var torso := _capsule(self, 0.2, 0.72, Vector3(0, 1.25, 0), uniform)
	torso.scale = Vector3(0.75, 1.0, 1.0)
	if role == "attendant":
		var v := _capsule(self, 0.205, 0.5, Vector3(0, 1.22, 0), vest)
		v.scale = Vector3(0.78, 1.0, 1.02)
		for yy in [1.12, 1.28]:
			var stripe := _capsule(self, 0.207, 0.07, Vector3(0, yy, 0), reflect)
			stripe.rotation.z = PI * 0.5
			stripe.scale = Vector3(1.0, 1.0, 1.0)
			stripe.rotation = Vector3.ZERO
			stripe.scale = Vector3(0.8, 0.12, 1.03)
	else:
		B.box(self, Vector3(0.02, 0.35, 0.14), Vector3(0.152, 1.32, 0), shirt)
		B.box(self, Vector3(0.025, 0.3, 0.04), Vector3(0.158, 1.3, 0), B.mat(Color(0.6, 0.1, 0.1), 0.6))
	for side in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.position = Vector3(0, 1.5, side * 0.235)
		add_child(shoulder)
		_capsule(shoulder, 0.055, 0.62, Vector3(0, -0.29, 0), uniform)
		_sphere(shoulder, 0.055, Vector3(0, -0.62, 0), skin)
		_arms.append(shoulder)
	_capsule(self, 0.06, 0.15, Vector3(0, 1.62, 0), skin)
	_sphere(self, 0.12, Vector3(0, 1.75, 0), skin, Vector3(1.0, 1.12, 0.92))
	_sphere(self, 0.125, Vector3(-0.02, 1.8, 0), hair, Vector3(1.02, 0.95, 0.95))
	_sphere(self, 0.022, Vector3(0.115, 1.73, 0), skin)   # нос
	for side in [-1.0, 1.0]:
		_sphere(self, 0.014, Vector3(0.105, 1.78, side * 0.042), B.mat(Color(0.05, 0.05, 0.05), 0.3))
	# Кепка с козырьком.
	var cap := _sphere(self, 0.128, Vector3(-0.01, 1.83, 0), uniform, Vector3(1.03, 0.6, 1.0))
	cap.name = "Cap"
	B.box(self, Vector3(0.13, 0.015, 0.2), Vector3(0.13, 1.83, 0), uniform)
	hand = Node3D.new()
	hand.position = Vector3(0.25, 0.92, 0.3)
	add_child(hand)
	_label = B.label3d(self, "%s\n%s" % [data.name, Game.role_name(role).to_lower()], Vector3(0, 2.2, 0), 40, Color(0.85, 0.95, 1.0), 0.004)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.outline_size = 10
	_label.outline_modulate = Color(0, 0, 0, 0.7)
	_label.visibility_range_end = 14.0
	_label.layers = 0          # вместо 3D-надписи — плашка (world_tags)

## Плашка над работником: имя, роль и чем занят (видна вблизи).
func tag_info() -> Dictionary:
	var accents := {"attendant": Color(0.3, 0.85, 0.85), "cashier": Color(0.55, 0.75, 1.0), "manager": Color(1.0, 0.75, 0.35)}
	var sub := Game.role_name(role)
	var bar := -1.0
	if role == "cashier" and _register != null and is_instance_valid(_register):
		sub += " · касса %d" % _register.number
		if work_progress >= 0.0:
			bar = work_progress
	elif job_car != null and is_instance_valid(job_car):
		sub += " · заправляет"
	elif held_tool != null:
		sub += " · " + String(held_tool.display_name()).to_lower()
	var info := {"title": String(data.name), "accent": accents.get(role, Color(0.6, 0.8, 1.0)), "sub": sub, "max_dist": 11.0}
	if bar >= 0.0:
		info.bar = bar
		info.bar_color = Color(0.45, 0.7, 1.0)
	return info


func display_name() -> String:
	return data.name


func walk_speed() -> float:
	return 2.0 + float(data.speed) * 1.6


# --- Кадр ---

func _process(delta: float) -> void:
	var moving := _step_walk(delta)
	_animate(delta, moving)
	if moving:
		return
	if steps.is_empty():
		match role:
			"attendant": _look_for_customer()
			"cashier": _cashier_tick(delta)
			_: _manager_tick(delta)
		return
	_run_step(delta)


func _animate(delta: float, moving: bool) -> void:
	if _rig != null:
		if moving:
			_anim_t += delta * walk_speed() * 3.0
		_move_amt = move_toward(_move_amt, 1.0 if moving else 0.0, delta * 4.0)
		_rig.animate(_anim_t, _move_amt, held_nozzle != null or held_tool != null)
		var hx: Transform3D = _rig.hand_attach.global_transform
		hand.global_transform = Transform3D(global_basis, hx.origin + global_basis * Vector3(0.06, -0.02, 0))
		return
	if moving:
		_anim_t += delta * walk_speed() * 3.2
	else:
		_anim_t = lerpf(_anim_t, roundf(_anim_t / PI) * PI, clampf(delta * 8.0, 0.0, 1.0))
	var swing := sin(_anim_t) * 0.55
	_legs[0].rotation.z = swing
	_legs[1].rotation.z = -swing
	_arms[0].rotation.z = -swing * 0.8
	_arms[1].rotation.z = swing * 0.8 if held_nozzle == null and held_tool == null else -1.1


# --- Ходьба по навигационной сетке ---

func walk_to(target: Vector3) -> void:
	target.y = 0.0
	_walk_target = target
	var map := get_world_3d().navigation_map
	_path = NavigationServer3D.map_get_path(map, global_position, target, true)
	if _path.size() < 2:
		_path = PackedVector3Array([global_position, target])
	_path_i = 1
	_stuck = 0.0


func _step_walk(delta: float) -> bool:
	if _walk_target == Vector3.INF:
		return false
	if _path_i >= _path.size():
		_walk_target = Vector3.INF
		return false
	var p := _path[_path_i]
	p.y = 0.0
	var pos := global_position
	pos.y = 0.0
	var d := p - pos
	var dist := d.length()
	var step := walk_speed() * delta
	if dist <= step:
		pos = Vector3(p.x, 0.0, p.z)
		_path_i += 1
	else:
		pos += d / dist * step
		var yaw := atan2(-d.z, d.x)
		rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 10.0, 0.0, 1.0))
	pos.y = main.floor_height(pos)     # в магазине пол выше земли
	global_position = pos
	_stuck += delta
	if _stuck > 25.0:   # что-то пошло не так — телепортируемся к цели
		global_position = _walk_target
		_walk_target = Vector3.INF
	return true


func _face(point: Vector3) -> void:
	var d := point - global_position
	d.y = 0.0
	if d.length() > 0.01:
		rotation.y = atan2(-d.z, d.x)


# --- Заправщик: поиск клиента и план работы ---

func _look_for_customer() -> void:
	if job_car != null:
		return
	var best: Node = null
	var best_d := INF
	for c in get_tree().get_nodes_in_group("cars"):
		if not c.has_method("make_request") or c.has_method("setup_delivery"):
			continue
		if c.state != c.State.WAITING or c.claimed_by != null:
			continue
		var d := global_position.distance_to(c.global_position)
		if d < best_d:
			best_d = d
			best = c
	if best == null:
		if global_position.distance_to(home) > 1.5 and _walk_target == Vector3.INF:
			walk_to(home)
		return
	job_car = best
	best.claimed_by = self
	_job_active = true
	_plan_fueling()


func _plan_fueling() -> void:
	var car := job_car
	var slot: Dictionary = car.slot
	var pump: Node = slot.pump
	# Выбор пистолета: с небольшой вероятностью неаккуратный работник ошибётся топливом.
	var fuel: String = car.request_fuel
	if randf() < (1.0 - float(data.accuracy)) * 0.12:
		var others := Game.fuel_order.filter(func(f: String) -> bool: return f != fuel)
		fuel = others[randi() % others.size()]
	var nozzle: Node = null
	for n in pump.nozzles:
		if n.fuel_id == fuel and n.side == slot.side:
			nozzle = n
	var err := randf_range(-1.0, 1.0) * (1.0 - float(data.accuracy)) * 2.5
	_pour_target = maxf(1.0, float(car.request_litres) + err)
	steps = [
		{"do": "walk", "to": _pump_stand(slot)},
		{"do": "take_nozzle", "nozzle": nozzle},
		{"do": "walk", "to": _cap_stand(car)},
		{"do": "insert"},
		{"do": "offer"},
		{"do": "pour"},
		{"do": "plan_services"},
	]


func _pump_stand(slot: Dictionary) -> Vector3:
	var pump: Node3D = slot.pump
	return pump.global_transform * Vector3(0, 0, 1.15 * slot.side)


func _cap_stand(car: Node) -> Vector3:
	var cap: Node3D = car._cap
	var p := cap.global_position
	var out: Vector3 = cap.global_position - car.global_position
	out.y = 0.0
	return p + out.normalized() * 0.35


func _rack_stand(slot: Dictionary) -> Vector3:
	var rack: Node3D = slot.rack
	return rack.global_transform * Vector3(0, 0, 0.8 * slot.side)


func _run_step(delta: float) -> void:
	var car := job_car
	if _job_active and (car == null or not is_instance_valid(car) or car.state == car.State.LEAVING or car.state == car.State.PASSING):
		_abort()
		return
	var s: Dictionary = steps[0]
	match String(s.do):
		"walk":
			steps.pop_front()
			walk_to(s.to)
		"walk_home":
			steps.pop_front()
			walk_to(home)
		"take_nozzle":
			var n: Node = s.nozzle
			if n == null or n.state != 0 or held_nozzle != null:
				_abort()
				return
			_face(n.global_position)
			n.pick_up(self)
			steps.pop_front()
		"insert":
			_face(car.global_position)
			car.interact(self)
			if car.state != car.State.FUELING or held_nozzle != null:
				_abort()
				return
			steps.pop_front()
			_wait = 0.4
		"offer":
			steps.pop_front()
			if randf() < 0.25 + float(data.sales) * 0.6:
				car.offer_service(self)
		"pour":
			if _wait > 0.0:
				_wait -= delta
				return
			var left: float = _pour_target - float(car.poured)
			if left <= 0.01:
				steps.pop_front()
				return
			var rate := (2.6 + float(data.speed) * 1.2) if left > 2.0 else 0.7
			if not car.pour(self, minf(left, rate * delta)):
				steps.pop_front()   # бак полон или топливо кончилось
		"plan_services":
			steps.pop_front()
			var extra: Array = []
			for sid in car.unfinished_services():
				if Game.can_do_service(sid) != "":
					continue
				var src := _tool_source(car, sid)
				if src.is_empty():
					continue
				extra.append({"do": "walk", "to": src.stand})
				extra.append({"do": "take_tool", "kind": sid, "tool": src.tool})
				for spot in _service_spots(car, sid):
					extra.append({"do": "walk", "to": spot.stand})
					extra.append({"do": "work", "kind": sid, "look": spot.look})
				extra.append({"do": "walk", "to": src.stand})
				extra.append({"do": "return_tool"})
			extra.append({"do": "walk", "to": _cap_stand(car)})
			extra.append({"do": "remove"})
			extra.append({"do": "walk", "to": _pump_stand(car.slot)})
			extra.append({"do": "hang"})
			extra.append({"do": "walk_home"})
			steps = extra + steps
		"take_tool":
			var tool: Node = s.get("tool")
			if tool != null and tool.holder != null:
				tool = null
			steps.pop_front()
			if tool == null:
				# Инструмент занят — пропускаем эту услугу.
				while not steps.is_empty() and String(steps[0].do) != "return_tool":
					steps.pop_front()
				if not steps.is_empty():
					steps.pop_front()
				return
			if held_nozzle != null:
				_abort()
				return
			tool.pick_up(self)
		"work":
			look_point = s.look
			_face(look_point)
			if held_tool == null:
				steps.pop_front()
				return
			var speed_k := 0.6 + float(data.speed) * 0.5
			if not car.use_tool(self, delta * speed_k):
				steps.pop_front()
				work_progress = -1.0
		"return_tool":
			steps.pop_front()
			if held_tool != null:
				held_tool.put_back()
		"remove":
			steps.pop_front()
			_face(car.global_position)
			car.interact(self)      # повторно, если машина предупредила о незаконченной услуге
			if held_nozzle == null and car.state == car.State.FUELING:
				car.interact(self)
			Game.stats.staff_served += 1
			_job_active = false
		"hang":
			steps.pop_front()
			if held_nozzle != null:
				held_nozzle.hang_on_pump()
			if job_car != null and is_instance_valid(job_car) and job_car.claimed_by == self:
				job_car.claimed_by = null
			job_car = null
		"start_unload":
			steps.pop_front()
			var truck: Node = s.truck
			if is_instance_valid(truck):
				_face(truck.global_position)
				truck.interact(self)
		_:
			steps.pop_front()


func _tool_source(car: Node, sid: String) -> Dictionary:
	## Где взять инструмент: тряпка и омывайка — на стойке у колонки, пистолет подкачки — на ближайшем аппарате.
	if sid == "tires":
		var best: Node = null
		var best_d := INF
		for a in main.air_stations:
			var d: float = (a as Node3D).global_position.distance_to(car.global_position)
			if d < best_d and a.tools[0].holder == null:
				best_d = d
				best = a
		if best == null:
			return {}
		return {"tool": best.tools[0], "stand": (best as Node3D).global_transform * best.stand_point}
	var rack: Node = car.slot.rack
	for t in rack.tools:
		if t.kind == sid and t.holder == null:
			return {"tool": t, "stand": _rack_stand(car.slot)}
	return {}


func _service_spots(car: Node, sid: String) -> Array:
	var L: float = car.length
	match sid:
		"lights":
			var spots := []
			for m in car._head_meshes:
				spots.append({"stand": car.to_global(Vector3(L * 0.5 + 0.7, 0, (m as Node3D).position.z)), "look": (m as Node3D).global_position})
			return spots
		"washer":
			return [{"stand": car.to_global(Vector3(L * 0.5 + 0.6, 0, 0.4)), "look": car.to_global(Vector3(car._hood_x + 0.3, car._top_y, 0.0))}]
		"tires":
			var spots := []
			for w in car._wheels:
				var wp: Vector3 = car.to_local((w as Node3D).global_position)
				spots.append({"stand": car.to_global(Vector3(wp.x, 0, wp.z + signf(wp.z) * 0.75)), "look": (w as Node3D).global_position})
			return spots
	return []


## --- Кассир: встаёт за свободную открытую кассу и обслуживает очередь ---

var _register: Node = null


func _cashier_tick(delta: float) -> void:
	if _register != null and (not is_instance_valid(_register) or not _register.is_open or not main.registers.has(_register)):
		_drop_register()
	if _register == null:
		for r in main.registers:
			if r.is_open and (r.operator == null or not is_instance_valid(r.operator)):
				_register = r
				r.operator = self
				walk_to(r.cashier_stand())
				return
		var h := global_position - home
		h.y = 0.0
		if h.length() > 1.5 and _walk_target == Vector3.INF:
			walk_to(home)
		return
	var stand: Vector3 = _register.cashier_stand()
	var off := global_position - stand
	off.y = 0.0
	if off.length() > 0.5:
		if _walk_target == Vector3.INF:
			walk_to(stand)
		return
	_face(stand + (_register as Node3D).global_basis.x)
	_register.auto_serve(delta, self)


func _drop_register() -> void:
	if _register != null and is_instance_valid(_register) and _register.operator == self:
		_register.operator = null
	_register = null
	work_progress = -1.0


func _abort() -> void:
	## Прервать работу: вернуть инструменты и пистолет, отпустить машину.
	_drop_register()
	steps.clear()
	_job_active = false
	work_progress = -1.0
	if held_tool != null:
		held_tool.put_back()
	if held_nozzle != null:
		held_nozzle.hang_on_pump()
	if job_car != null and is_instance_valid(job_car) and job_car.claimed_by == self:
		job_car.claimed_by = null
	job_car = null
	walk_to(home)


# --- Управляющий: бензовоз и автозаказ ---

func _manager_tick(delta: float) -> void:
	for c in get_tree().get_nodes_in_group("cars"):
		if c.has_method("setup_delivery") and c.state == c.State.WAITING and not c.unloading and c.claimed_by == null:
			c.claimed_by = self
			var stand: Vector3 = c.global_transform * Vector3(-2.5, 0, -2.0)
			steps = [{"do": "walk", "to": stand}, {"do": "start_unload", "truck": c}, {"do": "walk_home"}]
			return
	if global_position.distance_to(home) > 1.5 and _walk_target == Vector3.INF:
		walk_to(home)
	_manager_timer -= delta
	if _manager_timer > 0.0 or not Game.day_running:
		return
	_manager_timer = 6.0
	var cfg: Dictionary = Game.manager_cfg
	var reserve := float(cfg.reserve)
	var who := "Управляющий %s" % data.name
	# 1. Счета: сначала кредит и просроченные (их — даже из запаса), остальные — если хватает сверх запаса.
	if cfg.bills:
		var list: Array = Game.bills.duplicate()
		list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var pa := 0 if a.kind == "loan" else 1
			var pb := 0 if b.kind == "loan" else 1
			return pa < pb if pa != pb else int(a.due_day) < int(b.due_day))
		for b in list:
			var urgent: bool = b.kind == "loan" or int(b.due_day) <= Game.day
			if Game.money - float(b.amount) >= (0.0 if urgent else reserve):
				var title := String(b.title)
				if Game.pay_bill(b):
					Game.say("%s оплатил(а): %s" % [who, title], Game.COLOR_INFO)
	# 2. Цены — раз в игровой час.
	if cfg.prices and Game.abs_minutes() - _last_prices >= 60.0:
		_last_prices = Game.abs_minutes()
		var n := Game.manager_set_prices()
		if n > 0:
			Game.say("%s обновил(а) цены под рынок (%d)" % [who, n], Game.COLOR_INFO)
	# 3. Топливо.
	if cfg.fuel:
		for id in Game.fuel_order:
			var f: Dictionary = Game.fuels[id]
			if f.stock + Game.pending_litres(id) < float(cfg.fuel_below):
				var room: float = float(f.capacity) - float(f.stock) - Game.pending_litres(id)
				for litres in [float(cfg.fuel_order), 2000.0, 1000.0, 500.0]:
					if litres <= room and Game.can_order(id, litres) == "" and Game.money - Game.order_price(id, litres) >= reserve:
						Game.place_order(id, litres)
						Game.say("%s заказал(а) %s %d л" % [who, Game.fuel_name(id), int(litres)], Game.COLOR_INFO)
						break
	# 4. Товар на склад и омывайка.
	if cfg.goods:
		for gid in Game.goods_order:
			if int(Game.goods[gid].storage) < int(cfg.goods_below) and Game.money - Game.goods_pack_price(gid) >= reserve:
				Game.buy_goods(gid)
		if Game.washer_stock <= 2 and Game.money - Game.WASHER_PACK_PRICE >= reserve:
			Game.buy_washer_pack()


func release() -> void:
	_abort()
	queue_free()
