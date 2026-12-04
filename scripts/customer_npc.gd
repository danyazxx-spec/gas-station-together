extends Node3D
## Водитель-покупатель: после заправки выходит из машины, идёт в магазин, встаёт в очередь в кассу,
## платит и возвращается к машине. Если ждёт слишком долго — уезжает, не заплатив.

const B = preload("res://scripts/build.gd")
const PM = preload("res://scripts/person_model.gd")
const MAX_WAIT := 110.0         # секунд терпения в магазине

enum S { QUEUE, LOBBY, TO_CAR, SHOP }

var car: Node = null
var main: Node = null
var bill: Dictionary = {}
var register: Node = null
var spot_i := -1
var state := S.LOBBY
var patience := MAX_WAIT

var _rig: Node3D = null
var _label: Label3D
var _speech := ""
var _speech_t := 0.0
var _retry := 0.0
var _speed := 1.5
var _anim_t := 0.0
var _move_amt := 0.0
var _path := PackedVector3Array()
var _path_i := 0
var _target := Vector3.INF
var _stuck := 0.0
var _shop: Array = []           # что ещё хочет купить в магазине
var _shop_unit: Node = null
var _shop_gid := ""
var _shop_wait := 0.0


func setup(main_node: Node, car_node: Node, bill_data: Dictionary, start: Vector3) -> void:
	main = main_node
	car = car_node
	bill = bill_data
	add_to_group("people")
	add_to_group("customers")
	global_position = start
	_speed = randf_range(1.35, 1.75)
	if PM.available():
		_rig = PM.new()
		add_child(_rig)
		_rig.setup("f" if randf() < 0.5 else "m")
	else:
		var mi := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.25
		cm.height = 1.7
		mi.mesh = cm
		mi.position.y = 0.85
		mi.material_override = B.mat(Color(0.3, 0.35, 0.5), 0.7)
		add_child(mi)
	_label = B.label3d(self, "", Vector3(0, 2.0, 0), 30, Color.WHITE, 0.0022)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.outline_size = 10
	_label.outline_modulate = Color(0, 0, 0, 0.8)
	_label.visibility_range_end = 16.0
	_label.layers = 0          # вместо 3D-надписи — плашка (world_tags)
	main.tags.register(self, 2.0)
	Sfx.play_at(start + Vector3.UP, "door", -4.0, randf_range(0.95, 1.05))
	_plan_shopping()
	_next_item()


# --- Покупки в магазине ---

func _plan_shopping() -> void:
	for gid in Game.goods_order:
		var g: Dictionary = Game.goods[gid]
		if randf() < float(g.chance) * Game.goods_appeal(gid) * (0.6 + Game.reputation / 125.0):
			_shop.append(gid)


func _next_item() -> void:
	if register != null and not _shop.is_empty():
		_leave_queue()        # вспомнил, что хочет что-то купить, — выходит из очереди
	while not _shop.is_empty():
		var gid: String = _shop.pop_front()
		var units: Array = main.goods_units(gid)
		if units.is_empty():
			speak("А %s нет?" % String(Game.goods[gid].name).to_lower())
			Game.change_reputation(-0.2)
			continue
		var best: Node = units[0]
		for u in units:
			if (u as Node3D).global_position.distance_to(global_position) < (best as Node3D).global_position.distance_to(global_position):
				best = u
		_shop_unit = best
		_shop_gid = gid
		_shop_wait = 1.2
		state = S.SHOP
		walk_to(best.customer_spot(global_position))
		return
	_shop_unit = null
	_pick_register()


func _take_item() -> void:
	if is_instance_valid(_shop_unit) and _shop_unit.take():
		var g: Dictionary = Game.goods[_shop_gid]
		var price := float(g.price)
		if not bill.has("goods"):
			bill.goods = []
			bill.goods_sum = 0.0
		bill.goods.append([String(g.item), price])
		bill.goods_sum = float(bill.goods_sum) + price
		bill.total = float(bill.total) + price
	else:
		speak("Закончилось…")
	_next_item()


func _pick_register() -> void:
	_leave_queue()            # на случай, если уже стоял в какой-то очереди
	var r: Node = main.best_register(global_position)
	if r != null:
		r.join(self)
	else:
		register = null
		spot_i = -1
		state = S.LOBBY
		_retry = 1.0
		walk_to(main.store_lobby())


# --- Вызовы кассы ---

func assign(reg: Node, i: int) -> void:
	register = reg
	spot_i = i
	state = S.QUEUE
	walk_to(reg.spot(i))


func reroute() -> void:
	register = null
	spot_i = -1
	_pick_register()


func at_counter() -> bool:
	return state == S.QUEUE and spot_i == 0 and _target == Vector3.INF


func on_paid() -> void:
	register = null
	state = S.TO_CAR
	speak("Спасибо!")
	walk_to(_car_door())


func speak(text: String) -> void:
	_speech = text
	_speech_t = 3.5


func patience_ratio() -> float:
	return clampf(patience / MAX_WAIT, 0.0, 1.0)


func _car_door() -> Vector3:
	return car.to_global(Vector3(0.2, 0, -(float(car.width) * 0.5 + 0.55)))


# --- Кадр ---

func _process(delta: float) -> void:
	if car == null or not is_instance_valid(car):
		_leave_queue()
		queue_free()
		return
	var moving := _step_walk(delta)
	_animate(delta, moving)
	match state:
		S.SHOP:
			if not moving:
				if is_instance_valid(_shop_unit):
					_face((_shop_unit as Node3D).global_position)
				_shop_wait -= delta
				if _shop_wait <= 0.0:
					_take_item()
		S.LOBBY:
			patience -= delta
			_retry -= delta
			if _retry <= 0.0:
				_retry = 1.0
				var r: Node = main.best_register(global_position)
				if r != null:
					r.join(self)
		S.QUEUE:
			var serving: bool = register != null and not register.session.is_empty() and register.session.customer == self
			patience -= delta * (0.25 if serving else 1.0)
			if not moving and register != null:
				_face(register.spot_facing(spot_i))
		S.TO_CAR:
			if not moving:
				Sfx.play_at(global_position + Vector3.UP, "door", -4.0, randf_range(0.95, 1.05))
				car.driver_back()
				queue_free()
				return
	if patience <= 0.0 and state != S.TO_CAR:
		_give_up()
	_speech_t -= delta
	_update_label()


func _give_up() -> void:
	_leave_queue()
	Game.register_unpaid(bill)
	Game.change_reputation(-3.0)
	Game.say("Клиент не дождался кассы и уехал, не заплатив %s" % Game.money_text(bill.total), Game.COLOR_BAD)
	speak("Сколько можно ждать!")
	state = S.TO_CAR
	walk_to(_car_door())


func _leave_queue() -> void:
	if register != null and is_instance_valid(register):
		register.drop(self)
	register = null


## Плашка над покупателем: сумма чека, что делает, шкала терпения, реплика.
func tag_info() -> Dictionary:
	var speech := _speech if _speech_t > 0.0 else ""
	if state == S.TO_CAR:
		return {"speech": speech, "max_dist": 20.0} if speech != "" else {}
	var sub := ""
	match state:
		S.SHOP:
			sub = "берёт: %s" % String(Game.goods[_shop_gid].item).to_lower() if _shop_gid != "" else "выбирает товар"
		S.LOBBY:
			sub = "ждёт, пока откроют кассу"
		S.QUEUE:
			if register != null and not register.session.is_empty() and register.session.customer == self:
				sub = "оплачивает · %s" % ("картой" if register.session.method == "card" else "наличными")
			elif register != null:
				sub = "касса %d · %s" % [register.number, "у кассы" if spot_i == 0 else "в очереди %d-й" % (spot_i + 1)]
	var chips: Array = []
	for g in bill.get("goods", []):
		chips.append([String(g[0]), true])
	return {"title": "К оплате", "value": Game.money_text(bill.total), "accent": Color(1.0, 0.78, 0.3), "sub": sub,
		"chips": chips, "bar": patience_ratio(), "speech": speech, "max_dist": 22.0}


func _update_label() -> void:
	if state == S.TO_CAR:
		_label.text = _speech if _speech_t > 0.0 else ""
		return
	var bars := int(ceil(patience_ratio() * 8.0))
	var text := "%s\n%s" % [Game.money_text(bill.total), "■".repeat(bars) + "□".repeat(8 - bars)]
	if _speech_t > 0.0:
		text = "«%s»\n" % _speech + text
	_label.text = text
	_label.modulate = Color(1.0, 0.35, 0.3).lerp(Color(0.6, 1.0, 0.65), patience_ratio())


# --- Ходьба ---

func walk_to(target: Vector3) -> void:
	_target = target
	var map := get_world_3d().navigation_map
	_path = NavigationServer3D.map_get_path(map, global_position, target, true)
	if _path.size() < 2:
		_path = PackedVector3Array([global_position, target])
	_path[_path.size() - 1] = target
	_path_i = 1
	_stuck = 0.0


func _step_walk(delta: float) -> bool:
	if _target == Vector3.INF:
		return false
	if _path_i >= _path.size():
		_target = Vector3.INF
		return false
	var p := _path[_path_i]
	var pos := global_position
	var d := Vector3(p.x - pos.x, 0, p.z - pos.z)
	var dist := d.length()
	var step := _speed * delta
	if dist <= step:
		pos = Vector3(p.x, 0, p.z)
		_path_i += 1
	else:
		pos += d / dist * step
		rotation.y = lerp_angle(rotation.y, atan2(-d.z, d.x), clampf(delta * 10.0, 0.0, 1.0))
	pos.y = main.floor_height(pos)
	global_position = pos
	_stuck += delta
	if _stuck > 40.0:
		global_position = _target
		_target = Vector3.INF
	return true


func _face(point: Vector3) -> void:
	var d := point - global_position
	d.y = 0.0
	if d.length() > 0.01:
		rotation.y = lerp_angle(rotation.y, atan2(-d.z, d.x), 0.2)


func _animate(delta: float, moving: bool) -> void:
	if _rig == null:
		return
	if moving:
		_anim_t += delta * _speed * 3.6
	_move_amt = move_toward(_move_amt, 1.0 if moving else 0.0, delta * 4.0)
	_rig.animate(_anim_t, _move_amt, false)
