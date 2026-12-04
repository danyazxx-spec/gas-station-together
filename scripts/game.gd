extends Node
## Глобальное состояние игры (автозагрузка «Game»): деньги, топливо и рынок, заказы,
## репутация, время суток, сохранение.

signal money_changed(value: float)
signal stock_changed
signal prices_changed
signal orders_changed
signal reputation_changed(value: float)
signal notify(text: String, color: Color)
signal day_ended(stats: Dictionary)
signal day_started(day: int)
signal staff_changed

const DAY_START := 7.0 * 60.0
const DAY_END := 23.0 * 60.0
const LAST_CUSTOMER := 22.5 * 60.0
## Игровых минут в одной реальной секунде: 16 игровых часов ≈ 8 реальных минут.
const MINUTES_PER_SECOND := 2.0

const OLD_SAVE_PATH := "user://save.json"   # сохранение старых версий (один слот)
const SAVE_DIR := "user://saves/"
const SLOT_COUNT := 5
const AUTOSAVE_SECONDS := 120.0
const START_MONEY := 500.0
const START_FUEL_SHARE := 0.5         # резервуары на старте заполнены наполовину
const DELIVERY_FEE := 1200.0          # за рейс бензовоза
const DELIVERY_MINUTES := 90.0        # игровых минут от заказа до приезда
const ORDER_SIZES: Array[float] = [500.0, 1000.0, 2000.0, 4000.0]
const RENT_PER_DAY := 3000.0
const UTILITIES_PER_DAY := 700.0      # электричество: база + за каждую колонку и кассу
const POWER_PER_UNIT := 200.0
const BILL_DAYS := 2                  # сколько дней на оплату счёта
const BILL_PENALTY := 0.1             # пеня за каждый день просрочки
const MAX_CASHIERS := 4
const PRICE_STEP := 0.5
const WASHER_PACK := 10              # канистр омывайки в упаковке
const WASHER_PACK_PRICE := 1500.0

const COLOR_GOOD := Color(0.45, 1.0, 0.55)
const COLOR_BAD := Color(1.0, 0.42, 0.38)
const COLOR_INFO := Color(0.85, 0.9, 1.0)
const COLOR_WARN := Color(1.0, 0.8, 0.3)

var fuel_order: Array[String] = ["92", "95", "dt"]
var fuels := {}
var services := {}
var service_order: Array[String] = ["lights", "washer", "tires"]
var washer_stock := 12
var layout: Array = []          # постройки: {type, x, z, rot}; пусто — стандартная планировка
var comfort := 0.0              # очки уюта от декора (считает main)
var coffee_machines := 0
var air_stations := 0
var rain_start := -1.0           # минуты суток, когда начнётся дождь (-1 — сухо)
var rain_end := -1.0
var quality := 1                # 0 — низкое, 1 — среднее, 2 — высокое качество графики
var staff: Array = []           # нанятые: {id, name, role, speed, accuracy, sales, wage}
var candidates: Array = []      # кандидаты на сегодня
var _next_staff_id := 1
const MAX_ATTENDANTS := 4
const MAX_MANAGERS := 1
const AUTO_ORDER_BELOW := 1200.0
const AUTO_ORDER_LITRES := 2000.0
const MALE_NAMES := ["Иван", "Олег", "Сергей", "Дмитрий", "Павел", "Артём", "Кирилл", "Никита", "Роман", "Андрей", "Михаил", "Алексей", "Виктор", "Руслан"]
const FEMALE_NAMES := ["Мария", "Анна", "Елена", "Ольга", "Наталья", "Светлана", "Юлия", "Ирина", "Татьяна", "Дарья", "Алина", "Ксения", "Вера", "Полина"]
const SURNAMES := ["К.", "П.", "С.", "М.", "Л.", "В.", "Д.", "Н.", "Р.", "Т."]
const COFFEE_PRICE := 120.0
const COFFEE_COST := 35.0
var orders: Array = []        # {id, fuel, litres, unit_cost, arrive_abs, status: "transit"|"arrived"|"unloading"}
var bills: Array = []         # неоплаченные счета: {id, kind, title, amount, issued_day, due_day}
var _next_bill_id := 1
var power_units := 0          # колонки и кассы (считает main) — от них зависит счёт за электричество
signal bills_changed

## Кредит: один за раз. Платёж приходит счётом каждое утро (оплатить до конца дня).
## Две просроченные выплаты — приезжают коллекторы.
const LOAN_AMOUNTS: Array[float] = [5000.0, 20000.0, 50000.0, 100000.0]
const LOAN_MIN_DAYS := 3
const LOAN_MAX_DAYS := 30
const COLLECTORS_AFTER := 2
var loan := {}                # {amount, total, days, payment, issued, paid, taken_day}
signal loan_changed

## Товары магазина: на складе (storage) — закупленное, в зале — на стеллажах, в холодильниках и в мармите.
## Раскладывает товар и жарит хот-доги игрок.
var goods := {}
var goods_order: Array[String] = ["drinks", "snacks", "hotdog"]
var store_ext := 0            # сколько раз расширяли магазин (по 4 м)

## Управляющий: что он делает сам и с какими порогами (настраивается на планшете, вкладка «Персонал»).
var manager_cfg := {}


func _default_manager_cfg() -> Dictionary:
	return {
		"prices": true,          # держать цены актуальными (топливо — чуть ниже рынка, товары и услуги — обычные)
		"fuel": true,            # заказывать топливо
		"fuel_below": 1500.0,    # когда в резервуаре (с учётом заказанного) меньше, литров
		"fuel_order": 2000.0,    # сколько заказывать
		"goods": true,           # закупать товар на склад
		"goods_below": 12,       # когда на складе меньше, штук
		"bills": true,           # оплачивать счета
		"reserve": 5000.0,       # сколько денег оставлять в кассе
	}


func has_manager() -> bool:
	for s in staff:
		if s.role == "manager" and staff_available(s):
			return true
	return false


## Цены «как надо»: топливо на 1% дешевле рынка, но с наценкой не меньше 6%; услуги и товары — обычная цена.
func manager_set_prices() -> int:
	var changed := 0
	for id in fuel_order:
		var f: Dictionary = fuels[id]
		var target := snappedf(maxf(float(f.market) * 0.99, float(f.avg_cost) * 1.06), 0.5)
		if absf(float(f.price) - target) >= 0.5:
			f.price = target
			changed += 1
	for sid in service_order:
		if not is_equal_approx(float(services[sid].price), float(services[sid].fair)):
			services[sid].price = services[sid].fair
			changed += 1
	for gid in goods_order:
		if not is_equal_approx(float(goods[gid].price), float(goods[gid].fair)):
			goods[gid].price = goods[gid].fair
			changed += 1
	if changed > 0:
		prices_changed.emit()
	return changed
const STORE_EXT_MAX := 3
const STORE_EXT_PRICE := [60000.0, 90000.0, 130000.0]
signal goods_changed


func _default_goods() -> Dictionary:
	return {
		"drinks": {"name": "Напитки", "item": "Напиток", "unit": "бут.", "price": 90.0, "fair": 90.0, "cost": 40.0, "pack": 24, "storage": 24, "chance": 0.4},
		"snacks": {"name": "Снеки", "item": "Снек", "unit": "шт.", "price": 70.0, "fair": 70.0, "cost": 28.0, "pack": 24, "storage": 24, "chance": 0.3},
		"hotdog": {"name": "Хот-доги", "item": "Хот-дог", "unit": "шт.", "price": 160.0, "fair": 160.0, "cost": 45.0, "pack": 20, "storage": 10, "chance": 0.3},
	}


func goods_pack_price(gid: String) -> float:
	return float(goods[gid].cost) * int(goods[gid].pack)


func buy_goods(gid: String) -> bool:
	var price := goods_pack_price(gid)
	if money < price:
		return false
	add_money(-price)
	stats.purchases += price
	goods[gid].storage = int(goods[gid].storage) + int(goods[gid].pack)
	say("Закуплено на склад: %s, %d %s за %s" % [goods[gid].name, int(goods[gid].pack), goods[gid].unit, money_text(price)], COLOR_INFO)
	goods_changed.emit()
	return true


func change_goods_price(gid: String, delta_price: float) -> void:
	goods[gid].price = clampf(float(goods[gid].price) + delta_price, 10.0, 1000.0)
	prices_changed.emit()


## Насколько охотно берут товар при такой цене (1.0 — обычная цена).
func goods_appeal(gid: String) -> float:
	var g: Dictionary = goods[gid]
	return clampf(1.0 - (float(g.price) / float(g.fair) - 1.0) * 2.0, 0.05, 1.5)


## Покупатель взял товар (деньги — на кассе, себестоимость считаем сразу).
func register_goods_taken(gid: String) -> void:
	stats.goods_cost = float(stats.get("goods_cost", 0.0)) + float(goods[gid].cost)
var money := START_MONEY
var reputation := 50.0
var day := 1
var time_minutes := DAY_START
var day_running := true
var stats := {}
var ui_font: SystemFont
var ui_open := false           # открыт ли планшет (игрок не управляется)
var background_run := false    # запуск с --bg: окно спрятано, мышь не захватывается

var sign := preload("res://scripts/station_sign.gd").default_sign()   # вывеска: название, шрифт, размер, положение, цвет
signal sign_changed
var current_slot := 0           # 1..SLOT_COUNT; 0 — игра без сохранения (тесты)
var in_game := false            # идёт игра (а не главное меню)
var play_seconds := 0.0
var _autosave_timer := AUTOSAVE_SECONDS
signal saved

var _empty_warned := {}
var _next_order_id := 1


func _ready() -> void:
	ui_font = SystemFont.new()
	ui_font.font_names = PackedStringArray(["Segoe UI", "Arial", "Roboto", "Noto Sans", "DejaVu Sans"])
	ui_font.font_weight = 600
	_setup_input()
	_reset_world()
	_migrate_old_save()
	var args := OS.get_cmdline_user_args()
	if args.has("--bg"):
		# Фоновый запуск (автотесты, скриншоты): окно за краем экрана, без фокуса и без захвата мыши.
		background_run = true
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
		DisplayServer.window_set_position(Vector2i(-20000, -20000))
	# Запуск с отладочными параметрами идёт сразу в игру, минуя меню.
	# --fresh: новая игра без сохранения (для тестов), иначе — последнее сохранение.
	if args.size() > 0 and not args.has("--fresh"):
		var last := latest_slot()
		if last > 0:
			load_slot(last)
	get_tree().auto_accept_quit = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if in_game:
			save_game()
		get_tree().quit()


func _process(delta: float) -> void:
	if not in_game:
		return
	play_seconds += delta
	_autosave_timer -= delta
	if _autosave_timer <= 0.0:
		_autosave_timer = AUTOSAVE_SECONDS
		save_game()
	if not day_running:
		return
	time_minutes += delta * MINUTES_PER_SECOND
	_check_orders()
	if time_minutes >= DAY_END:
		time_minutes = DAY_END
		_end_day()


# --- Новая игра / сброс ---

func _reset_world() -> void:
	fuels = {
		"92": _fuel("АИ-92", Color(0.1, 0.65, 0.25), 54.0, 46.0),
		"95": _fuel("АИ-95", Color(0.95, 0.72, 0.05), 59.0, 50.0),
		"dt": _fuel("ДТ", Color(0.12, 0.35, 0.95), 66.0, 57.0),
	}
	services = {
		"lights": {"name": "Протереть фары", "short": "фары", "tool": "Тряпка", "price": 150.0, "fair": 150.0, "chance": 0.28, "seconds": 4.0},
		"washer": {"name": "Залить омывайку", "short": "омывайка", "tool": "Канистра омывайки", "price": 350.0, "fair": 350.0, "chance": 0.2, "seconds": 5.0},
		"tires": {"name": "Подкачать шины", "short": "шины", "tool": "Пистолет подкачки", "price": 250.0, "fair": 250.0, "chance": 0.16, "seconds": 1.5},
	}
	washer_stock = 12
	sign = preload("res://scripts/station_sign.gd").default_sign()
	layout = []
	staff = []
	_next_staff_id = 1
	_roll_candidates()
	orders.clear()
	bills.clear()
	_next_bill_id = 1
	loan = {}
	goods = _default_goods()
	manager_cfg = _default_manager_cfg()
	store_ext = 0
	money = START_MONEY
	reputation = 50.0
	day = 1
	time_minutes = DAY_START
	day_running = true
	_next_order_id = 1
	_empty_warned.clear()
	_reset_stats()


func _fuel(fuel_name_text: String, color: Color, price: float, cost: float) -> Dictionary:
	return {
		"name": fuel_name_text, "color": color,
		"price": price,             # наша цена продажи
		"cost": cost,               # оптовая цена сегодня
		"avg_cost": cost,           # средняя себестоимость того, что лежит в резервуаре
		"market": price,            # средняя цена у конкурентов
		"stock": 6000.0 * START_FUEL_SHARE, "capacity": 6000.0,
	}


## Новая игра в слоте (старое сохранение в нём перезаписывается).
func start_new_game(slot: int) -> void:
	_reset_world()
	_roll_weather()
	current_slot = slot
	play_seconds = 0.0
	ui_open = false
	save_game()


# --- Время ---

func station_title() -> String:
	return "АЗС «%s»" % String(sign.name)


func clock_text(minutes := -1.0) -> String:
	var m := int(time_minutes if minutes < 0.0 else minutes)
	return "%02d:%02d" % [(m / 60) % 24, m % 60]


func abs_minutes() -> float:
	return day * 1440.0 + time_minutes


func is_open_for_customers() -> bool:
	return day_running and time_minutes < LAST_CUSTOMER


func _end_day() -> void:
	day_running = false
	# Аренда и электричество не списываются сами — приходят счета, их оплачивают на планшете.
	var power := UTILITIES_PER_DAY + POWER_PER_UNIT * power_units
	add_bill("rent", "Аренда участка за день %d" % day, RENT_PER_DAY)
	add_bill("power", "Электричество за день %d" % day, power)
	var expenses := RENT_PER_DAY + power
	stats.bills_due = unpaid_total()
	var wages := total_wages()
	money -= wages
	stats.wages = wages
	var cozy := minf(3.0, comfort * 0.12)
	if cozy > 0.0:
		change_reputation(cozy)
	stats.comfort_rep = cozy
	stats.expenses = expenses
	money_changed.emit(money)
	day_ended.emit(stats.duplicate())


func start_next_day() -> void:
	day += 1
	time_minutes = DAY_START
	day_running = true
	_update_market()
	_roll_weather()
	_roll_candidates()
	_reset_stats()
	_empty_warned.clear()
	_check_orders()
	_apply_penalties()
	_issue_loan_payment()
	_heal_staff()
	save_game()
	day_started.emit(day)


# --- Кредит ---

## Переплата за весь срок: чем дольше кредит, тем больше процентов.
func loan_rate(days: int) -> float:
	return 0.04 + 0.012 * days


func loan_offer(amount: float, days: int) -> Dictionary:
	days = clampi(days, LOAN_MIN_DAYS, LOAN_MAX_DAYS)
	var total := roundf(amount * (1.0 + loan_rate(days)))
	return {"amount": amount, "days": days, "rate": loan_rate(days), "total": total, "payment": ceilf(total / days)}


func can_take_loan() -> String:
	if not loan.is_empty():
		return "сначала погасите текущий кредит"
	return ""


func take_loan(amount: float, days: int) -> bool:
	if can_take_loan() != "":
		return false
	var o := loan_offer(amount, days)
	loan = {"amount": amount, "total": o.total, "days": o.days, "payment": o.payment, "issued": 0, "paid": 0, "taken_day": day}
	add_money(amount)
	stats.loans = float(stats.get("loans", 0.0)) + amount
	say("Кредит %s на %d дн. Вернуть %s: по %s каждый день, первый платёж завтра" % [money_text(amount), o.days, money_text(o.total), money_text(o.payment)], COLOR_INFO)
	loan_changed.emit()
	return true


func _loan_payment_amount(n: int) -> float:
	## n — номер платежа с 1; последний добирает остаток.
	if n >= int(loan.days):
		return float(loan.total) - float(loan.payment) * (int(loan.days) - 1)
	return float(loan.payment)


func _issue_loan_payment() -> void:
	if loan.is_empty() or int(loan.issued) >= int(loan.days):
		return
	loan.issued = int(loan.issued) + 1
	bills.append({"id": _next_bill_id, "kind": "loan", "title": "Платёж по кредиту %d из %d" % [int(loan.issued), int(loan.days)],
		"amount": _loan_payment_amount(int(loan.issued)), "issued_day": day, "due_day": day})
	_next_bill_id += 1
	bills_changed.emit()
	var late := overdue_loan_payments()
	if late == COLLECTORS_AFTER - 1:
		say("Просрочен платёж по кредиту! Ещё одна просрочка — и приедут коллекторы", COLOR_BAD)
	elif late >= COLLECTORS_AFTER:
		say("Просрочено платежей по кредиту: %d. Ждите гостей…" % late, COLOR_BAD)


func overdue_loan_payments() -> int:
	return overdue_bills().filter(func(b: Dictionary) -> bool: return b.kind == "loan").size()


func collectors_due() -> bool:
	return overdue_loan_payments() >= COLLECTORS_AFTER


## Сколько ещё нужно отдать по кредиту: неоплаченные платежи плюс будущие.
func loan_left() -> float:
	if loan.is_empty():
		return 0.0
	var sum := 0.0
	for b in bills:
		if b.kind == "loan":
			sum += float(b.amount)
	for n in range(int(loan.issued) + 1, int(loan.days) + 1):
		sum += _loan_payment_amount(n)
	return sum


func repay_loan() -> bool:
	var left := loan_left()
	if loan.is_empty() or money < left:
		return false
	add_money(-left)
	stats.bills_paid = float(stats.get("bills_paid", 0.0)) + left
	bills = bills.filter(func(b: Dictionary) -> bool: return b.kind != "loan")
	loan = {}
	say("Кредит погашен досрочно: %s" % money_text(left), COLOR_GOOD)
	bills_changed.emit()
	loan_changed.emit()
	return true


func _loan_payment_done() -> void:
	loan.paid = int(loan.paid) + 1
	if int(loan.paid) >= int(loan.days):
		loan = {}
		say("Кредит полностью погашен!", COLOR_GOOD)
	loan_changed.emit()


## Коллекторы забирают деньги в счёт просроченных платежей (и сверху — «за беспокойство»).
## Возвращает, сколько забрали.
func collectors_take() -> float:
	var late := overdue_bills().filter(func(b: Dictionary) -> bool: return b.kind == "loan")
	var debt := 0.0
	for b in late:
		debt += float(b.amount)
	var want := roundf(debt * 1.2)
	var took := clampf(want, 0.0, maxf(0.0, money))
	add_money(-took)
	stats.collectors = float(stats.get("collectors", 0.0)) + took
	var left := took
	for b in late:
		if left <= 0.0:
			break
		if left >= float(b.amount):
			left -= float(b.amount)
			bills.erase(b)
			if not loan.is_empty():
				_loan_payment_done()
		else:
			b.amount = float(b.amount) - left
			left = 0.0
	bills_changed.emit()
	return took


## --- Больничный: побитые коллекторами работники ---

func staff_available(s: Dictionary) -> bool:
	return int(s.get("sick_until", 0)) <= day


func _heal_staff() -> void:
	var any := false
	for s in staff:
		if s.has("sick_until") and int(s.sick_until) <= day:
			s.erase("sick_until")
			any = true
			say("%s вернулся(-ась) с больничного" % s.name, COLOR_INFO)
	if any:
		staff_changed.emit()


func send_on_sick_leave(s: Dictionary, days: int) -> void:
	s.sick_until = day + days
	staff_changed.emit()


# --- Счета ---

func add_bill(kind: String, title: String, amount: float) -> void:
	bills.append({"id": _next_bill_id, "kind": kind, "title": title, "amount": roundf(amount), "issued_day": day, "due_day": day + BILL_DAYS})
	_next_bill_id += 1
	bills_changed.emit()


func unpaid_total() -> float:
	var sum := 0.0
	for b in bills:
		sum += float(b.amount)
	return sum


func overdue_bills() -> Array:
	return bills.filter(func(b: Dictionary) -> bool: return int(b.due_day) < day)


func pay_bill(b: Dictionary) -> bool:
	if money < float(b.amount) or not bills.has(b):
		return false
	add_money(-float(b.amount))
	stats.bills_paid = float(stats.get("bills_paid", 0.0)) + float(b.amount)
	bills.erase(b)
	say("Оплачено: %s — %s" % [b.title, money_text(b.amount)], COLOR_INFO)
	if b.kind == "loan" and not loan.is_empty():
		_loan_payment_done()
	bills_changed.emit()
	return true


## Утром: за каждый просроченный счёт начисляется пеня.
func _apply_penalties() -> void:
	var late := overdue_bills()
	for b in late:
		b.amount = roundf(float(b.amount) * (1.0 + BILL_PENALTY))
		b.late = true
	if not late.is_empty():
		say("Просрочено счетов: %d — начислены пени %d%%. Оплатите на планшете [Tab] → «Финансы»" % [late.size(), int(BILL_PENALTY * 100.0)], COLOR_BAD)
		bills_changed.emit()


func _roll_weather() -> void:
	if randf() < 0.3:
		rain_start = randf_range(8.0, 17.0) * 60.0
		rain_end = minf(DAY_END + 60.0, rain_start + randf_range(2.0, 7.0) * 60.0)
	else:
		rain_start = -1.0
		rain_end = -1.0


func is_raining() -> bool:
	return rain_start >= 0.0 and time_minutes >= rain_start and time_minutes < rain_end


func set_quality(q: int) -> void:
	quality = clampi(q, 0, 2)
	Settings.save_settings()
	Settings.changed.emit()


# --- Персонал ---

func role_name(role: String) -> String:
	match role:
		"attendant": return "Заправщик"
		"cashier": return "Кассир"
	return "Управляющий"


func _roll_candidates() -> void:
	candidates = []
	for role in ["attendant", "cashier", "attendant" if randf() < 0.5 else "cashier", "manager"]:
		candidates.append(_make_candidate(role))


func _make_candidate(role: String) -> Dictionary:
	var speed := randf_range(0.0, 1.0)
	var accuracy := randf_range(0.0, 1.0)
	var sales := randf_range(0.0, 1.0)
	var skill := (speed + accuracy + sales) / 3.0
	var g := _roll_gender()
	# Управляющий ведёт всё хозяйство сам — и стоит сильно дороже.
	var base := {"attendant": 1800.0, "cashier": 1600.0, "manager": 6500.0}
	var spread := 2500.0 if role == "manager" else 1800.0
	var wage: float = float(base.get(role, 1800.0)) + roundf(skill * spread / 50.0) * 50.0
	var c := {
		"id": _next_staff_id, "gender": g, "name": "%s %s" % [_pick_first_name(g), SURNAMES[randi() % SURNAMES.size()]],
		"role": role, "speed": snappedf(speed, 0.01), "accuracy": snappedf(accuracy, 0.01), "sales": snappedf(sales, 0.01), "wage": wage,
	}
	_next_staff_id += 1
	return c


## Пол работника: от него зависят модель и имя. У старых сохранений пола нет — угадываем по имени.
func staff_gender(s: Dictionary) -> String:
	if s.has("gender"):
		return String(s.gender)
	return "f" if String(s.get("name", "")).get_slice(" ", 0) in FEMALE_NAMES else "m"


func _roll_gender() -> String:
	var g := "f" if randf() < 0.5 else "m"
	return preload("res://scripts/person_model.gd").resolve(g) if preload("res://scripts/person_model.gd").available() else g


func _pick_first_name(g: String) -> String:
	if g == "f":
		return FEMALE_NAMES[randi() % FEMALE_NAMES.size()]
	return MALE_NAMES[randi() % MALE_NAMES.size()]


func count_role(role: String) -> int:
	var n := 0
	for s in staff:
		if s.role == role:
			n += 1
	return n


func can_hire(c: Dictionary) -> String:
	if c.role == "attendant" and count_role("attendant") >= MAX_ATTENDANTS:
		return "не больше %d заправщиков" % MAX_ATTENDANTS
	if c.role == "manager" and count_role("manager") >= MAX_MANAGERS:
		return "управляющий уже есть"
	if c.role == "cashier" and count_role("cashier") >= MAX_CASHIERS:
		return "не больше %d кассиров" % MAX_CASHIERS
	return ""


func hire(c: Dictionary) -> bool:
	if can_hire(c) != "":
		return false
	candidates.erase(c)
	staff.append(c)
	say("Нанят %s: %s. Зарплата %s в день" % [role_name(c.role).to_lower(), c.name, money_text(c.wage)], COLOR_GOOD)
	staff_changed.emit()
	return true


func fire(s: Dictionary) -> void:
	staff.erase(s)
	say("%s уволен(а)" % s.name, COLOR_INFO)
	staff_changed.emit()


func total_wages() -> float:
	var sum := 0.0
	for s in staff:
		sum += float(s.wage)
	return sum


func skill_text(v: float) -> String:
	return "%d/5" % clampi(int(round(1.0 + float(v) * 4.0)), 1, 5)


func _update_market() -> void:
	for id in fuel_order:
		var f: Dictionary = fuels[id]
		f.cost = snappedf(clampf(f.cost * randf_range(0.97, 1.045), 35.0, 90.0), 0.1)
		var target: float = f.cost * randf_range(1.13, 1.2)
		f.market = snappedf(lerpf(f.market, target, 0.6), 0.1)
	prices_changed.emit()


# --- Деньги и репутация ---

func add_money(amount: float) -> void:
	money += amount
	money_changed.emit(money)


func change_reputation(delta_rep: float) -> void:
	reputation = clampf(reputation + delta_rep, 0.0, 100.0)
	reputation_changed.emit(reputation)


## Оплата на кассе. bill — счёт клиента {fuel, litres, fuel_sum, services_sum, tip, total},
## received — сколько на самом деле осталось в кассе (ошибка со сдачей или суммой на терминале меняет его).
func register_payment(bill: Dictionary, received: float) -> void:
	var tip := float(bill.get("tip", 0.0))
	add_money(received + tip)
	Sfx.play("cash", -8.0)
	stats.customers_served += 1
	var litres := float(bill.get("litres", 0.0))
	if litres > 0.0:
		stats.litres_sold += litres
		stats.revenue += float(bill.fuel_sum)
		stats.fuel_cost += litres * float(fuels[bill.fuel].avg_cost)
	stats.services_revenue += float(bill.get("services_sum", 0.0))
	stats.goods_revenue = float(stats.get("goods_revenue", 0.0)) + float(bill.get("goods_sum", 0.0))
	stats.goods_sold = int(stats.get("goods_sold", 0)) + (bill.get("goods", []) as Array).size()
	stats.tips += tip
	stats.till_diff = float(stats.get("till_diff", 0.0)) + (received - float(bill.total))
	_coffee_chance()


## Клиент уехал, не заплатив (не дождался кассы): топливо уже в его баке.
func register_unpaid(bill: Dictionary) -> void:
	stats.customers_lost += 1
	stats.unpaid = float(stats.get("unpaid", 0.0)) + float(bill.total)
	var litres := float(bill.get("litres", 0.0))
	if litres > 0.0:
		stats.fuel_cost += litres * float(fuels[bill.fuel].avg_cost)


func _coffee_chance() -> void:
	# Кофейный автомат: часть клиентов покупает кофе.
	if coffee_machines > 0 and randf() < minf(0.45, 0.3 * coffee_machines):
		add_money(COFFEE_PRICE - COFFEE_COST)
		stats.coffee_sold += 1
		stats.coffee_revenue += COFFEE_PRICE - COFFEE_COST
		say("Клиент купил кофе в автомате: +%s" % money_text(COFFEE_PRICE - COFFEE_COST), COLOR_GOOD)


func register_lost_customer() -> void:
	stats.customers_lost += 1


func register_passed_by(reason: String) -> void:
	stats.passed_by += 1
	stats.passed_reasons[reason] = int(stats.passed_reasons.get(reason, 0)) + 1


func say(text: String, color: Color = COLOR_INFO) -> void:
	notify.emit(text, color)


# --- Топливо и цены ---

func fuel_name(fuel_id: String) -> String:
	return fuels[fuel_id].name


func fuel_color(fuel_id: String) -> Color:
	return fuels[fuel_id].color


func fuel_price(fuel_id: String) -> float:
	return fuels[fuel_id].price


func change_price(fuel_id: String, delta_price: float) -> void:
	var f: Dictionary = fuels[fuel_id]
	f.price = snappedf(clampf(f.price + delta_price, 20.0, 150.0), 0.1)
	prices_changed.emit()


## Насколько цена привлекательна: 1.0 — как у конкурентов, больше — дешевле, меньше — дороже.
func price_appeal(fuel_id: String) -> float:
	var f: Dictionary = fuels[fuel_id]
	var r: float = f.price / f.market
	return clampf(1.0 - (r - 1.0) * 6.0, 0.1, 1.6)


func demand_text(fuel_id: String) -> String:
	var a := price_appeal(fuel_id)
	if a >= 1.3:
		return "очень высокий"
	if a >= 1.05:
		return "высокий"
	if a >= 0.85:
		return "обычный"
	if a >= 0.5:
		return "низкий"
	return "почти нет"


## Забирает топливо из резервуара и возвращает, сколько удалось взять.
func take_fuel(fuel_id: String, litres: float) -> float:
	var f: Dictionary = fuels[fuel_id]
	var got := minf(litres, f.stock)
	f.stock -= got
	if got > 0.0:
		stock_changed.emit()
	if f.stock <= 0.0 and not _empty_warned.get(fuel_id, false):
		_empty_warned[fuel_id] = true
		say("Резервуар %s пуст! Закажите бензовоз на планшете [Tab]" % f.name, COLOR_BAD)
	return got


func add_stock(fuel_id: String, litres: float, unit_cost: float) -> void:
	var f: Dictionary = fuels[fuel_id]
	var total: float = f.stock + litres
	if total > 0.0:
		f.avg_cost = (f.stock * f.avg_cost + litres * unit_cost) / total
	f.stock = minf(total, f.capacity)
	_empty_warned[fuel_id] = false
	stock_changed.emit()


# --- Доп. услуги ---

func service_name(sid: String) -> String:
	return services[sid].name


func service_price(sid: String) -> float:
	return services[sid].price


func change_service_price(sid: String, delta_price: float) -> void:
	var s: Dictionary = services[sid]
	s.price = clampf(s.price + delta_price, 10.0, 3000.0)
	prices_changed.emit()


## Насколько охотно клиенты соглашаются на услугу при такой цене (1.0 — обычная цена).
func service_appeal(sid: String) -> float:
	var s: Dictionary = services[sid]
	return clampf(1.0 - (s.price / s.fair - 1.0) * 2.0, 0.05, 1.6)


func can_do_service(sid: String) -> String:
	if sid == "tires" and air_stations <= 0:
		return "нет аппарата подкачки — купите в режиме строительства [B]"
	if sid == "washer" and washer_stock <= 0:
		return "закончилась омывайка — купите на планшете"
	return ""


func register_service(sid: String) -> float:
	## Вызывается, когда услуга выполнена. Деньги клиент отдаёт на кассе вместе с топливом. Возвращает цену.
	var price := service_price(sid)
	if sid == "washer":
		washer_stock = maxi(0, washer_stock - 1)
		stock_changed.emit()
	stats.services_done += 1
	return price


func buy_washer_pack() -> bool:
	if money < WASHER_PACK_PRICE:
		return false
	add_money(-WASHER_PACK_PRICE)
	stats.purchases += WASHER_PACK_PRICE
	washer_stock += WASHER_PACK
	stock_changed.emit()
	say("Куплено %d канистр омывайки за %s" % [WASHER_PACK, money_text(WASHER_PACK_PRICE)], COLOR_INFO)
	return true


# --- Заказы бензовоза ---

func pending_litres(fuel_id: String) -> float:
	var sum := 0.0
	for o in orders:
		if o.fuel == fuel_id:
			sum += o.litres_left if o.has("litres_left") else o.litres
	return sum


func order_price(fuel_id: String, litres: float) -> float:
	return litres * float(fuels[fuel_id].cost) + DELIVERY_FEE


func can_order(fuel_id: String, litres: float) -> String:
	## Пустая строка — можно заказать, иначе причина.
	var f: Dictionary = fuels[fuel_id]
	if f.stock + pending_litres(fuel_id) + litres > f.capacity + 0.1:
		return "не влезет в резервуар"
	if order_price(fuel_id, litres) > money:
		return "не хватает денег"
	return ""


func place_order(fuel_id: String, litres: float) -> bool:
	if can_order(fuel_id, litres) != "":
		return false
	var cost := order_price(fuel_id, litres)
	add_money(-cost)
	stats.purchases += cost
	var arrive := abs_minutes() + DELIVERY_MINUTES
	orders.append({
		"id": _next_order_id, "fuel": fuel_id, "litres": litres, "litres_left": litres,
		"unit_cost": float(fuels[fuel_id].cost), "arrive_abs": arrive, "status": "transit",
	})
	_next_order_id += 1
	say("Заказан бензовоз: %s %d л за %s. Прибудет около %s" % [fuel_name(fuel_id), int(litres), money_text(cost), clock_text(fmod(arrive, 1440.0))], COLOR_INFO)
	orders_changed.emit()
	return true


func _check_orders() -> void:
	var now := abs_minutes()
	var changed := false
	for o in orders:
		if o.status == "transit" and o.arrive_abs <= now:
			o.status = "arrived"     # main заметит и пришлёт бензовоз
			changed = true
	if changed:
		orders_changed.emit()


func next_arrived_order() -> Dictionary:
	for o in orders:
		if o.status == "arrived":
			return o
	return {}


func finish_order(order: Dictionary) -> void:
	orders.erase(order)
	orders_changed.emit()


# --- Форматирование ---

func money_text(value: float) -> String:
	var s := str(int(round(absf(value))))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = " " + out
	return ("-" if value < 0.0 else "") + out + " ₽"


func _reset_stats() -> void:
	stats = {
		"day": day,
		"customers_served": 0,
		"customers_lost": 0,
		"passed_by": 0,
		"passed_reasons": {},
		"litres_sold": 0.0,
		"revenue": 0.0,
		"tips": 0.0,
		"fuel_cost": 0.0,
		"purchases": 0.0,
		"services_done": 0,
		"coffee_sold": 0,
		"coffee_revenue": 0.0,
		"builds": 0.0,
		"comfort_rep": 0.0,
		"wages": 0.0,
		"staff_served": 0,
		"services_revenue": 0.0,
		"expenses": 0.0,
		"bills_paid": 0.0,
		"bills_due": 0.0,
		"till_diff": 0.0,
		"unpaid": 0.0,
		"goods_revenue": 0.0,
		"goods_cost": 0.0,
		"goods_sold": 0,
		"hotdogs_burnt": 0,
		"money_start": money,
	}


# --- Сохранение ---

func slot_path(slot: int) -> String:
	return SAVE_DIR + "slot_%d.json" % slot


func _migrate_old_save() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	if FileAccess.file_exists(OLD_SAVE_PATH) and not FileAccess.file_exists(slot_path(1)):
		DirAccess.rename_absolute(ProjectSettings.globalize_path(OLD_SAVE_PATH), ProjectSettings.globalize_path(slot_path(1)))


## Краткие сведения о слоте для меню: пусто — {}.
func slot_info(slot: int) -> Dictionary:
	var p := slot_path(slot)
	if not FileAccess.file_exists(p):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	return {
		"day": int(data.get("day", 1)), "money": float(data.get("money", 0.0)),
		"reputation": float(data.get("reputation", 50.0)), "time": float(data.get("time", DAY_START)),
		"saved_at": String(data.get("saved_at", "")), "saved_unix": float(data.get("saved_unix", FileAccess.get_modified_time(p))),
		"play_seconds": float(data.get("play_seconds", 0.0)),
		"name": String((data.get("sign", {}) as Dictionary).get("name", "МАГИСТРАЛЬ")) if typeof(data.get("sign")) == TYPE_DICTIONARY else "МАГИСТРАЛЬ",
	}


func latest_slot() -> int:
	var best := 0
	var best_t := -1.0
	for s in range(1, SLOT_COUNT + 1):
		var info := slot_info(s)
		if not info.is_empty() and info.saved_unix > best_t:
			best_t = info.saved_unix
			best = s
	return best


func delete_slot(slot: int) -> void:
	if FileAccess.file_exists(slot_path(slot)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(slot_path(slot)))


func load_slot(slot: int) -> bool:
	_reset_world()
	current_slot = slot
	ui_open = false
	return load_game()


func save_game() -> void:
	if current_slot <= 0:
		return
	_autosave_timer = AUTOSAVE_SECONDS
	var data := {
		"version": 2, "saved_at": Time.get_datetime_string_from_system(false, true), "saved_unix": Time.get_unix_time_from_system(), "play_seconds": play_seconds,
		"money": money, "reputation": reputation, "day": day, "time": time_minutes,
		"day_running": day_running,
		"fuels": {}, "orders": [], "washer_stock": washer_stock, "sign": sign, "layout": layout, "rain_start": rain_start, "rain_end": rain_end, "staff": staff, "candidates": candidates, "next_staff_id": _next_staff_id, "service_prices": {}, "next_order_id": _next_order_id, "stats": stats,
		"bills": bills, "next_bill_id": _next_bill_id, "loan": loan,
		"goods": {}, "store_ext": store_ext, "manager_cfg": manager_cfg,
	}
	for gid in goods_order:
		data.goods[gid] = {"price": goods[gid].price, "storage": goods[gid].storage}
	# Свежие запасы на стеллажах (main хранит их в планировке).
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("refresh_layout_stock"):
		scene.refresh_layout_stock()
		data.layout = layout
	for id in fuel_order:
		var f: Dictionary = fuels[id]
		data.fuels[id] = {"price": f.price, "cost": f.cost, "avg_cost": f.avg_cost, "market": f.market, "stock": f.stock}
	for sid in service_order:
		data.service_prices[sid] = services[sid].price
	for o in orders:
		var copy: Dictionary = o.duplicate()
		if copy.status == "unloading":
			copy.status = "arrived"   # разгрузку начнём заново
		data.orders.append(copy)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	var file := FileAccess.open(slot_path(current_slot), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data, "  "))
		file.close()
		saved.emit()


func load_game() -> bool:
	if not FileAccess.file_exists(slot_path(current_slot)):
		return false
	var text := FileAccess.get_file_as_string(slot_path(current_slot))
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		return false
	play_seconds = float(data.get("play_seconds", 0.0))
	money = float(data.get("money", START_MONEY))
	reputation = float(data.get("reputation", 50.0))
	day = int(data.get("day", 1))
	time_minutes = float(data.get("time", DAY_START))
	day_running = bool(data.get("day_running", true))
	var saved_stats = data.get("stats", null)
	if not day_running:
		# Сохранились на экране итогов — продолжаем со следующего утра.
		day_running = true
		day += 1
		time_minutes = DAY_START
	_next_order_id = int(data.get("next_order_id", 1))
	var saved_fuels: Dictionary = data.get("fuels", {})
	for id in saved_fuels:
		if fuels.has(id):
			for k in saved_fuels[id]:
				fuels[id][k] = float(saved_fuels[id][k])
	washer_stock = int(data.get("washer_stock", washer_stock))
	layout = data.get("layout", [])
	var sg = data.get("sign", {})
	if typeof(sg) == TYPE_DICTIONARY:
		for k in sg:
			if sign.has(k):
				sign[k] = String(sg[k]) if k == "name" else float(sg[k])
	rain_start = float(data.get("rain_start", -1.0))
	staff = data.get("staff", [])
	for s in staff:
		s.id = int(s.id)
	candidates = data.get("candidates", candidates)
	for s in candidates:
		s.id = int(s.id)
	_next_staff_id = int(data.get("next_staff_id", 1))
	for s in staff + candidates:
		_next_staff_id = maxi(_next_staff_id, int(s.id) + 1)
	rain_end = float(data.get("rain_end", -1.0))
	var sp: Dictionary = data.get("service_prices", {})
	for sid in sp:
		if services.has(sid):
			services[sid].price = float(sp[sid])
	orders.clear()
	for o in data.get("orders", []):
		o.id = int(o.id)
		orders.append(o)
	bills.clear()
	for b in data.get("bills", []):
		b.id = int(b.id)
		b.issued_day = int(b.issued_day)
		b.due_day = int(b.due_day)
		b.amount = float(b.amount)
		bills.append(b)
	_next_bill_id = int(data.get("next_bill_id", bills.size() + 1))
	loan = {}
	var ld = data.get("loan", {})
	if typeof(ld) == TYPE_DICTIONARY and not ld.is_empty():
		for k in ld:
			loan[k] = float(ld[k])
		for k in ["days", "issued", "paid", "taken_day"]:
			loan[k] = int(loan.get(k, 0))
	for s in staff:
		if s.has("sick_until"):
			s.sick_until = int(s.sick_until)
	var gd = data.get("goods", {})
	if typeof(gd) == TYPE_DICTIONARY:
		for gid in gd:
			if goods.has(gid):
				goods[gid].price = float(gd[gid].get("price", goods[gid].price))
				goods[gid].storage = int(gd[gid].get("storage", goods[gid].storage))
	store_ext = int(data.get("store_ext", 0))
	var mc = data.get("manager_cfg", {})
	if typeof(mc) == TYPE_DICTIONARY:
		for k in mc:
			if manager_cfg.has(k):
				manager_cfg[k] = mc[k] if typeof(manager_cfg[k]) == TYPE_BOOL else float(mc[k])
	_reset_stats()
	if day_running and typeof(saved_stats) == TYPE_DICTIONARY and int(saved_stats.get("day", 0)) == day:
		for k in saved_stats:
			stats[k] = saved_stats[k]
	return true


# --- Управление (физические клавиши, чтобы работало и в русской раскладке) ---

func _setup_input() -> void:
	_bind_key("move_forward", KEY_W)
	_bind_key("move_back", KEY_S)
	_bind_key("move_left", KEY_A)
	_bind_key("move_right", KEY_D)
	_bind_key("sprint", KEY_SHIFT)
	_bind_key("jump", KEY_SPACE)
	_bind_key("interact", KEY_E)
	_bind_key("tablet", KEY_TAB)
	_bind_key("offer", KEY_F)
	_bind_key("drop", KEY_Q)
	_bind_key("build", KEY_B)
	_bind_key("quality", KEY_F2)
	_bind_key("toggle_help", KEY_F1)
	_bind_key("next_day", KEY_ENTER)
	_bind_key("next_day", KEY_KP_ENTER)
	_bind_mouse("pour_fast", MOUSE_BUTTON_LEFT)
	_bind_mouse("pour_slow", MOUSE_BUTTON_RIGHT)


func _bind_key(action: String, key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)


func _bind_mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
