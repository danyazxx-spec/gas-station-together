extends Node3D
## Касса в магазине. Водители после заправки встают сюда в очередь и платят за топливо и услуги.
## Наличные: клиент кладёт купюры, сдачу набирают из денежного лотка (ЛКМ по отделению) и нажимают «Выдать».
## Карта: сумму набирают на терминале и нажимают OK (списание). Табличка на стойке открывает и закрывает кассу.
## Кассир-работник (operator) обслуживает очередь сам, но медленнее игрока и иногда ошибается со сдачей.
## Координаты: стойка вдоль оси Z, кассир стоит со стороны -X, покупатели — со стороны +X.

const B = preload("res://scripts/build.gd")
const BTN = preload("res://scripts/register_button.gd")
const SIGN = preload("res://scripts/station_sign.gd")

const DENOMS := [2000, 1000, 500, 200, 100, 50, 10, 5, 2, 1]
const TENDER_DENOMS := [5000, 2000, 1000, 500, 200, 100, 50, 10, 5, 2, 1]
const MONEY_COLORS := {
	5000: Color(0.8, 0.4, 0.3), 2000: Color(0.3, 0.5, 0.85), 1000: Color(0.35, 0.68, 0.58), 500: Color(0.6, 0.42, 0.75),
	200: Color(0.45, 0.7, 0.4), 100: Color(0.78, 0.62, 0.42), 50: Color(0.58, 0.62, 0.72),
	10: Color(0.85, 0.65, 0.3), 5: Color(0.75, 0.76, 0.78), 2: Color(0.75, 0.76, 0.78), 1: Color(0.75, 0.76, 0.78),
}
const MAX_QUEUE := 5
const CASHIER_STAND := Vector3(-1.0, 0, 0.25)
const PAY_SPOT := Vector3(0.78, 0, 0.1)
const QUEUE_STEP := 0.95
const CARD_SECONDS := 1.2

var main: Node = null
var number := 1
var is_open := true
var queue: Array = []             # покупатели; первый стоит у кассы
var operator: Node = null         # кассир-работник за этой кассой
var session := {}                 # текущая оплата

var _screen: Label3D
var _screen_r: Label3D
var _cust_screen: Label3D
var _term_screen: Label3D
var _sign_labels: Array[Label3D] = []
var _sign_plate: MeshInstance3D
var _change_root: Node3D
var _tender_root: Node3D
var _mat_open: Material
var _mat_closed: Material
var _auto_t := 0.0
var _card_t := -1.0
var _screen_t := 0.0


func build(main_node: Node) -> void:
	main = main_node
	var body := StaticBody3D.new()
	body.name = "Counter"
	add_child(body)
	B.collider_box(body, Vector3(0.64, 0.95, 1.86), Vector3(-0.1, 0.475, 0))
	var front := B.mat(Color(0.0, 0.42, 0.46), 0.4, 0.3)
	var top := B.mat(Color(0.13, 0.13, 0.14), 0.35, 0.2)
	var metal := B.mat(Color(0.6, 0.62, 0.65), 0.35, 0.8)
	var dark := B.mat(Color(0.07, 0.07, 0.08), 0.4, 0.3)
	B.box(body, Vector3(0.6, 0.9, 1.8), Vector3(-0.1, 0.45, 0), front)
	B.box(body, Vector3(0.66, 0.04, 1.86), Vector3(-0.1, 0.92, 0), top)
	B.box(body, Vector3(0.02, 0.12, 1.8), Vector3(0.205, 0.75, 0), B.mat(Color(1, 1, 1), 0.3, 0.0, Color(0.0, 0.8, 0.85), 1.5))
	# Кассовый аппарат: монитор к кассиру и табло к покупателю.
	B.box(body, Vector3(0.3, 0.1, 0.36), Vector3(-0.22, 0.99, 0.45), dark)
	B.cylinder(body, 0.025, 0.2, Vector3(-0.15, 1.1, 0.45), metal, 10)
	B.box(body, Vector3(0.04, 0.3, 0.46), Vector3(-0.15, 1.3, 0.45), dark)
	var glow := B.mat(Color(0.02, 0.05, 0.08), 0.2, 0.0, Color(0.02, 0.1, 0.16), 0.8)
	var s1 := B.box(body, Vector3(0.005, 0.26, 0.42), Vector3(-0.172, 1.3, 0.45), glow)
	s1.name = "ScreenGlass"
	var s2 := B.box(body, Vector3(0.005, 0.26, 0.42), Vector3(-0.128, 1.3, 0.45), glow)
	s2.name = "CustGlass"
	# Экран кассира: слева названия строк, справа суммы (две надписи, чтобы суммы стояли ровно).
	# Выравнивание у Label3D привязывает край текста к точке: левая колонка — от левого края экрана,
	# правая — до правого (для кассира правая сторона — это +Z).
	_screen = _text(body, Vector3(-0.176, 1.42, 0.26), -PI * 0.5, 32, Color(0.55, 1.0, 0.8), 0.0006)
	_screen.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_screen_r = _text(body, Vector3(-0.1765, 1.42, 0.64), -PI * 0.5, 32, Color(0.85, 1.0, 0.9), 0.0006)
	_screen_r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for l in [_screen, _screen_r]:
		l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_cust_screen = _text(body, Vector3(-0.124, 1.3, 0.45), PI * 0.5, 32, Color(0.55, 1.0, 0.8), 0.0009)
	_cust_screen.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER   # иначе текст уезжает за правый край экрана
	# Денежный лоток (выдвинут к кассиру): сверху купюры, ближе к кассиру — мелочь.
	B.box(body, Vector3(0.36, 0.05, 0.7), Vector3(-0.56, 0.86, 0.45), dark)
	for i in range(DENOMS.size()):
		var v: int = DENOMS[i]
		var row := 0 if i < 5 else 1
		var col := i % 5
		var pos := Vector3(-0.49 if row == 0 else -0.63, 0.895, 0.2 + col * 0.125)
		var btn := _button("d:%d" % v, pos, Vector3(0.13, 0.05, 0.115))
		if v >= 50:
			var bill := B.box(btn, Vector3(0.11, 0.022, 0.1), Vector3.ZERO, B.mat(MONEY_COLORS[v], 0.7))
			bill.name = "Stack"
		else:
			for k in range(3):
				var coin := B.cylinder(btn, 0.022, 0.006, Vector3(-0.02 + k * 0.02, -0.004 + k * 0.006, -0.015 + k * 0.015), B.mat(MONEY_COLORS[v], 0.45, 0.6), 14)
				coin.name = "Coin%d" % k
		var l := _flat_text(btn, str(v), Vector3(0, 0.02, 0), 44, Color(1, 1, 1))
		l.outline_size = 10
	# Кнопки «Выдать сдачу» и «Сброс».
	_round_button("give", Vector3(-0.3, 0.945, -0.14), Color(0.15, 0.75, 0.3), "ВЫДАТЬ")
	_round_button("reset", Vector3(-0.3, 0.945, -0.3), Color(0.85, 0.2, 0.15), "СБРОС")
	# Лоток для сдачи и место, куда покупатель кладёт деньги (на его стороне).
	_change_root = Node3D.new()
	_change_root.name = "ChangeTray"
	_change_root.position = Vector3(0.05, 0.945, 0.0)
	add_child(_change_root)
	_tender_root = Node3D.new()
	_tender_root.name = "Tendered"
	_tender_root.position = Vector3(0.05, 0.945, 0.3)
	add_child(_tender_root)
	_build_terminal()
	_build_sign()
	_update_screens()


func _text(parent: Node3D, pos: Vector3, rot_y: float, size: int, color: Color, pixel: float) -> Label3D:
	var l := Label3D.new()
	l.position = pos
	l.rotation.y = rot_y
	l.font = SIGN.font(5)
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = color
	l.outline_size = 0
	l.double_sided = false
	l.shaded = false
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	parent.add_child(l)
	return l


## Надпись, лежащая на поверхности и читаемая кассиром (верх надписи — от кассира, по +X).
func _flat_text(parent: Node3D, text: String, pos: Vector3, size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = Game.ui_font
	l.font_size = size
	l.pixel_size = 0.0007
	l.modulate = color
	l.transform = Transform3D(Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)), pos)
	l.double_sided = false
	parent.add_child(l)
	return l


func _button(act: String, pos: Vector3, size: Vector3, parent: Node3D = null) -> StaticBody3D:
	var b: StaticBody3D = BTN.new()
	b.name = "Btn_" + act.replace(":", "_")
	b.position = pos
	(parent if parent != null else self).add_child(b)
	b.setup(self, act, size)
	return b


func _round_button(act: String, pos: Vector3, color: Color, caption: String) -> void:
	var b := _button(act, pos, Vector3(0.11, 0.05, 0.11))
	var cap := B.cylinder(b, 0.045, 0.03, Vector3.ZERO, B.mat(color, 0.35, 0.0, color, 0.4), 18)
	cap.name = "Cap"
	_flat_text(b, caption, Vector3(0, 0.017, 0), 30, Color(1, 1, 1)).outline_size = 8


func _build_terminal() -> void:
	var t := Node3D.new()
	t.name = "Terminal"
	t.position = Vector3(-0.3, 1.02, -0.62)
	t.rotation.z = 0.45          # наклонён к кассиру
	add_child(t)
	B.box(self, Vector3(0.14, 0.08, 0.12), Vector3(-0.3, 0.98, -0.62), B.mat(Color(0.1, 0.1, 0.11), 0.4, 0.2))   # подставка
	B.box(t, Vector3(0.26, 0.035, 0.17), Vector3(0.01, 0, 0), B.mat(Color(0.1, 0.1, 0.11), 0.4, 0.2))
	var scr := B.box(t, Vector3(0.06, 0.005, 0.14), Vector3(0.095, 0.019, 0), B.mat(Color(0.05, 0.12, 0.1), 0.2, 0.0, Color(0.05, 0.2, 0.15), 0.6))
	scr.name = "TermGlass"
	_term_screen = _flat_text(t, "", Vector3(0.095, 0.023, 0), 40, Color(0.6, 1.0, 0.75))
	_term_screen.font = SIGN.font(5)
	var keys := [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["C", "0", "OK"]]
	for r in range(4):
		for c in range(3):
			var k: String = keys[r][c]
			var pos := Vector3(0.04 - r * 0.04, 0.022, -0.045 + c * 0.045)
			var b := _button("k:" + k, pos, Vector3(0.036, 0.02, 0.04), t)
			var col := Color(0.82, 0.82, 0.85)
			if k == "C":
				col = Color(0.85, 0.25, 0.2)
			elif k == "OK":
				col = Color(0.2, 0.75, 0.35)
			var cap := B.box(b, Vector3(0.032, 0.01, 0.034), Vector3.ZERO, B.mat(col, 0.5))
			cap.name = "Cap"
			_flat_text(b, k, Vector3(0, 0.006, 0), 34 if k.length() > 1 else 44, Color(0.05, 0.05, 0.05))


func _build_sign() -> void:
	_mat_open = B.mat(Color(0.1, 0.55, 0.25), 0.4, 0.0, Color(0.1, 0.6, 0.25), 0.6)
	_mat_closed = B.mat(Color(0.6, 0.1, 0.08), 0.4, 0.0, Color(0.6, 0.1, 0.08), 0.6)
	var b := _button("sign", Vector3(0.12, 1.06, -0.78), Vector3(0.06, 0.22, 0.42))
	_sign_plate = MeshInstance3D.new()
	_sign_plate.name = "Plate"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 0.18, 0.38)
	_sign_plate.mesh = bm
	b.add_child(_sign_plate)
	for side in [1.0, -1.0]:
		var l := Label3D.new()
		l.font = Game.ui_font
		l.font_size = 40
		l.pixel_size = 0.0009
		l.outline_size = 0
		l.position = Vector3(side * 0.014, 0, 0)
		l.rotation.y = PI * 0.5 * side
		l.double_sided = false
		b.add_child(l)
		_sign_labels.append(l)
	_update_sign()


func _update_sign() -> void:
	_sign_plate.material_override = _mat_open if is_open else _mat_closed
	for l in _sign_labels:
		l.text = "КАССА %d\n%s" % [number, "ОТКРЫТА" if is_open else "ЗАКРЫТА"]


func set_number(n: int) -> void:
	number = n
	_update_sign()
	_update_screens()


# --- Очередь ---

func spot(i: int) -> Vector3:
	return to_global(PAY_SPOT + Vector3(0, 0, i * QUEUE_STEP))


func spot_facing(i: int) -> Vector3:
	## Куда смотрит покупатель на месте i: первый — на кассу, остальные — в спину впереди стоящему.
	return to_global(Vector3(-0.5, 0, 0.1)) if i == 0 else spot(i - 1)


func cashier_stand() -> Vector3:
	return to_global(CASHIER_STAND)


func load_level() -> int:
	return queue.size()


func accepts() -> bool:
	return is_open and queue.size() < MAX_QUEUE


func join(c: Node) -> void:
	if queue.has(c):
		c.assign(self, queue.find(c))
		return
	queue.append(c)
	c.assign(self, queue.size() - 1)


func drop(c: Node) -> void:
	## Покупатель ушёл из очереди (не дождался или касса закрылась).
	if not session.is_empty() and session.customer == c:
		_clear_session()
	queue.erase(c)
	_reflow()


func _reflow() -> void:
	for i in range(queue.size()):
		queue[i].assign(self, i)


func toggle_open() -> void:
	is_open = not is_open
	Sfx.play_at(global_position + Vector3.UP, "select", -4.0)
	_update_sign()
	_update_screens()
	if not is_open:
		# Очередь (кроме того, кто уже платит) уходит к другим кассам.
		var keep: Node = session.customer if not session.is_empty() else null
		for c in queue.duplicate():
			if c != keep:
				queue.erase(c)
				c.reroute()
		_reflow()
	Game.say("Касса %d %s" % [number, "открыта" if is_open else "закрыта"], Game.COLOR_INFO)


# --- Оплата ---

func _process(delta: float) -> void:
	if session.is_empty():
		if not queue.is_empty() and is_instance_valid(queue[0]) and queue[0].at_counter():
			_begin(queue[0])
	elif _card_t >= 0.0:
		_card_t -= delta
		if _card_t < 0.0:
			_card_done()
	_screen_t -= delta
	if _screen_t <= 0.0:
		_screen_t = 0.5
		_update_screens()


func _begin(c: Node) -> void:
	var bill: Dictionary = c.bill
	var total := int(round(float(bill.total)))
	session = {"customer": c, "bill": bill, "total": total, "method": "card" if randf() < 0.5 else "cash",
		"tendered": 0, "given": 0, "given_list": [], "typed": "", "change": 0}
	if session.method == "cash":
		session.tendered = _choose_tender(total)
		session.change = session.tendered - total
		_show_money(_tender_root, _split(session.tendered, TENDER_DENOMS), 0.07)
		c.speak("Наличными: %s" % Game.money_text(session.tendered))
	else:
		c.speak("Картой, пожалуйста")
	Sfx.play_at(global_position + Vector3.UP, "beep", -10.0)
	_update_screens()


func _choose_tender(total: int) -> int:
	if randf() < 0.12:
		return total                           # без сдачи
	var opts: Array[int] = []
	for step in [50, 100, 500, 1000, 5000]:
		var t := int(ceil(float(total) / step) * step)
		if t > total and not opts.has(t):
			opts.append(t)
	if opts.is_empty():
		return total
	return opts[randi() % opts.size()]


func _split(amount: int, denoms: Array) -> Array:
	var out: Array = []
	var left := amount
	for d in denoms:
		while left >= d and out.size() < 40:
			out.append(d)
			left -= d
	return out


func _show_money(root: Node3D, items: Array, spread: float) -> void:
	for ch in root.get_children():
		ch.queue_free()
	var n := 0
	for v in items:
		if n >= 14:
			break
		var col := n % 2
		var row := n / 2
		var p := Vector3(col * spread - spread * 0.5, 0.004 + row * 0.006, (row % 3) * 0.02 - 0.02)
		var mi: MeshInstance3D
		if v >= 50:
			mi = B.box(root, Vector3(0.065, 0.004, 0.13), p, B.mat(MONEY_COLORS[v], 0.7))
			mi.rotation.y = randf_range(-0.2, 0.2)
		else:
			mi = B.cylinder(root, 0.012, 0.004, p, B.mat(MONEY_COLORS[v], 0.3, 0.9), 10)
		mi.name = "Money%d" % n
		n += 1


func _clear_session() -> void:
	session = {}
	_card_t = -1.0
	_auto_t = 0.0
	_show_money(_tender_root, [], 0.0)
	_show_money(_change_root, [], 0.0)
	_update_screens()


func _blocked_for(who: Node) -> bool:
	return operator != null and is_instance_valid(operator) and who != operator


func press(action: String, who: Node) -> void:
	if action == "sign":
		toggle_open()
		return
	if _blocked_for(who):
		Game.say("За кассой %d работает кассир %s" % [number, operator.display_name()], Game.COLOR_INFO)
		return
	var at := global_position + Vector3.UP
	if action.begins_with("k:"):
		Sfx.play_at(at, "keypad", -6.0, 1.0 + randf_range(-0.05, 0.05))
	elif not action.begins_with("d:"):
		Sfx.play_at(at, "click", -4.0)
	if session.is_empty() or _card_t >= 0.0:
		return
	if action.begins_with("d:"):
		if session.method != "cash":
			session.customer.speak("Я же картой плачу!")
			return
		var v := int(action.substr(2))
		Sfx.play_at(at, "coins" if v < 50 else "click", -8.0 if v < 50 else -2.0, randf_range(1.0, 1.25))
		session.given += v
		session.given_list.append(v)
		_show_money(_change_root, session.given_list, 0.07)
	elif action == "reset":
		session.given = 0
		session.given_list = []
		_show_money(_change_root, [], 0.0)
	elif action == "give":
		_give_change(who)
	elif action.begins_with("k:"):
		var k := action.substr(2)
		if session.method != "card":
			return
		if k == "C":
			session.typed = ""
		elif k == "OK":
			_charge(who)
		elif String(session.typed).length() < 7:
			session.typed = String(session.typed) + k
			if String(session.typed) == "0":
				session.typed = ""
	_update_screens()


func _give_change(who: Node) -> void:
	if session.method != "cash":
		session.customer.speak("Мне сдача не нужна, я картой")
		return
	var change := int(session.change)
	var given := int(session.given)
	if given < change:
		session.customer.speak("Не хватает %s!" % Game.money_text(change - given))
		Game.change_reputation(-0.3)
		Sfx.play_at(global_position + Vector3.UP, "error", -4.0)
		return
	var received := int(session.tendered) - given
	if given > change:
		Game.say("Лишняя сдача: клиент ушёл с %s сверху" % Game.money_text(given - change), Game.COLOR_BAD)
	_complete(received, who)


func _charge(_who: Node) -> void:
	var typed := int(session.typed) if String(session.typed) != "" else 0
	if typed <= 0:
		return
	var total := int(session.total)
	if typed > total:
		session.customer.speak("Это больше, чем я должен!")
		Game.change_reputation(-0.5)
		Sfx.play_at(global_position + Vector3.UP, "error", -4.0)
		session.typed = ""
		return
	session.charged = typed
	_card_t = CARD_SECONDS           # «связь с банком»
	Sfx.play_at(global_position + Vector3.UP, "beep", -10.0, 1.2)


func _card_done() -> void:
	var charged := int(session.get("charged", session.total))
	if charged < int(session.total):
		Game.say("Списано меньше, чем нужно: недостача %s" % Game.money_text(int(session.total) - charged), Game.COLOR_BAD)
	Sfx.play_at(global_position + Vector3.UP, "confirm", -6.0)
	_complete(charged, operator if operator != null else null)


func _complete(received: int, by: Node) -> void:
	var c: Node = session.customer
	var bill: Dictionary = session.bill
	Game.register_payment(bill, float(received))
	if by == null or not by.has_method("release"):
		Game.change_reputation(0.2 + 0.6 * c.patience_ratio())   # игрок обслужил сам и быстро — клиент доволен
	var extra := ""
	if float(bill.get("tip", 0.0)) > 0.0:
		extra = ", чаевые %s" % Game.money_text(bill.tip)
	Game.say("Касса %d: оплачено %s%s" % [number, Game.money_text(received), extra], Game.COLOR_GOOD if received >= int(session.total) else Game.COLOR_WARN)
	queue.erase(c)
	_clear_session()
	c.on_paid()
	_reflow()


## Кассир-работник обслуживает текущего покупателя (вызывается каждый кадр, пока он стоит за кассой).
func auto_serve(delta: float, worker: Node) -> void:
	if session.is_empty():
		_auto_t = 0.0
		worker.work_progress = -1.0
		return
	var need := lerpf(9.0, 4.0, float(worker.data.speed))
	_auto_t += delta
	worker.work_progress = clampf(_auto_t / need, 0.0, 1.0)
	if _auto_t < need:
		return
	var total := int(session.total)
	var received := total
	if randf() < (1.0 - float(worker.data.accuracy)) * 0.15:
		var err: int = [10, 50, 100, 200][randi() % 4]
		received -= err
		Game.say("Кассир %s ошибся со сдачей: −%s" % [worker.display_name(), Game.money_text(err)], Game.COLOR_WARN)
	worker.work_progress = -1.0
	Game.stats.staff_served += 1
	_complete(received, worker)


# --- Экраны и подсказки ---

func _update_screens() -> void:
	if _screen == null:
		return
	var left := PackedStringArray(["КАССА %d · %s" % [number, "ОТКРЫТА" if is_open else "ЗАКРЫТА"], ""])
	var right := PackedStringArray(["", ""])
	var row := func(a: String, b: String) -> void:
		left.append(a)
		right.append(b)
	if session.is_empty():
		row.call(("Очередь: %d" % queue.size()) if not queue.is_empty() else "Нет покупателей", "")
		_cust_screen.text = "КАССА %d\n%s" % [number, "Добро пожаловать!" if is_open else "Закрыто"]
		_term_screen.text = ""
	else:
		var bill: Dictionary = session.bill
		if float(bill.get("litres", 0.0)) > 0.0:
			row.call("%s  %.1f л" % [Game.fuel_name(bill.fuel), float(bill.litres)], Game.money_text(bill.fuel_sum))
		for s in bill.get("services", []):
			row.call(String(s[0]), Game.money_text(s[1]))
		for s in bill.get("goods", []):
			row.call(String(s[0]), Game.money_text(s[1]))
		row.call("ИТОГО", Game.money_text(session.total))
		row.call("", "")
		if session.method == "cash":
			row.call("НАЛИЧНЫЕ", Game.money_text(session.tendered))
			row.call("СДАЧА", Game.money_text(session.change))
			row.call("ВЫДАНО", Game.money_text(session.given))
			_term_screen.text = ""
		else:
			row.call("ОПЛАТА КАРТОЙ", "")
			row.call("наберите сумму на терминале", "")
			_term_screen.text = ("ОБРАБОТКА…" if _card_t >= 0.0 else (String(session.typed) if String(session.typed) != "" else "0")) + " ₽"
		_cust_screen.text = "К ОПЛАТЕ\n%s" % Game.money_text(session.total)
	_screen.text = "\n".join(left)
	_screen_r.text = "\n".join(right)


func button_prompt(action: String, who: Node) -> String:
	if action == "sign":
		return "[E] %s кассу %d" % ["Закрыть" if is_open else "Открыть", number]
	if _blocked_for(who):
		return "За кассой %d работает кассир %s" % [number, operator.display_name()]
	if session.is_empty():
		return "Касса %d: %s" % [number, "покупателей нет" if is_open else "закрыта — откройте табличкой на стойке"]
	var cash: bool = session.method == "cash"
	if _card_t >= 0.0:
		return "Терминал связывается с банком…"
	if action.begins_with("d:"):
		if not cash:
			return "Клиент платит картой — наберите сумму на терминале"
		return "[ЛКМ] Сдача +%s ₽     нужно %s, выдано %s" % [action.substr(2), Game.money_text(session.change), Game.money_text(session.given)]
	if action == "give":
		return ("[ЛКМ] Выдать сдачу: %s из %s" % [Game.money_text(session.given), Game.money_text(session.change)]) if cash else "Клиент платит картой"
	if action == "reset":
		return "[ЛКМ] Забрать сдачу обратно" if cash else "Клиент платит картой"
	if action.begins_with("k:"):
		if cash:
			return "Терминал для карт — клиент платит наличными"
		var k := action.substr(2)
		var what := "Списать" if k == "OK" else ("Стереть" if k == "C" else k)
		return "[ЛКМ] %s     на терминале %s ₽, к оплате %s" % [what, String(session.typed) if String(session.typed) != "" else "0", Game.money_text(session.total)]
	return ""
