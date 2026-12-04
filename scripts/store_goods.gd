extends Node3D
## Торговое оборудование магазина: стеллаж со снеками, холодильник с напитками, стенд с хот-догами.
## Покупатели по пути к кассе берут отсюда товар (он попадает в чек). Пополняет игрок:
## E по стеллажу или холодильнику — разложить товар со склада; на стенде жарят сосиски на гриле
## (ЛКМ по месту на гриле — положить, снять готовую в мармит; передержали — сгорела).
## Сколько товара осталось, видно по полкам: показывается ровно столько коробок/бутылок, сколько есть.

const B = preload("res://scripts/build.gd")
const BTN = preload("res://scripts/register_button.gd")

const RESTOCK_STEP := 8
const COOK_TIME := 14.0         # секунд до готовности
const BURN_TIME := 32.0         # после этого сгорает
const COLORS := [Color(0.85, 0.15, 0.1), Color(0.1, 0.4, 0.85), Color(0.95, 0.75, 0.1), Color(0.15, 0.6, 0.25),
	Color(0.95, 0.95, 0.95), Color(0.5, 0.2, 0.55), Color(0.95, 0.45, 0.1)]

var kind := "shelf"             # shelf | fridge | hotdog
var gid := "snacks"
var stock := 0                  # в зале (у стенда — готовые хот-доги в мармите)
var capacity := 48
var main: Node = null
var grill: Array[float] = [-1.0, -1.0, -1.0, -1.0]   # время жарки, -1 — место пустое

var _mm: MultiMesh
var _tag: Label3D
var _sausages: Array[MeshInstance3D] = []
var _sausage_mats: Array[StandardMaterial3D] = []
var _sizzle: AudioStreamPlayer3D


func build(main_node: Node, unit_kind: String) -> void:
	main = main_node
	kind = unit_kind
	match kind:
		"shelf":
			gid = "snacks"
			capacity = 48
			_build_shelf()
		"fridge":
			gid = "drinks"
			capacity = 40
			_build_fridge()
		"hotdog":
			gid = "hotdog"
			capacity = 8
			_build_hotdog()
	_refresh()


func set_stock(n: int) -> void:
	stock = clampi(n, 0, capacity)
	_refresh()


# --- Сборка ---

func _build_shelf() -> void:
	var body := StaticBody3D.new()
	body.name = "Body"
	add_child(body)
	B.collider_box(body, Vector3(3.3, 1.6, 0.9), Vector3(0, 0.8, 0))
	var metal := B.mat(Color(0.25, 0.27, 0.3), 0.5, 0.5)
	B.box(body, Vector3(3.2, 0.1, 0.62), Vector3(0, 0.05, 0), metal)
	B.box(body, Vector3(3.2, 1.55, 0.04), Vector3(0, 0.8, 0), metal)
	for x in [-1.58, 1.58]:
		B.box(body, Vector3(0.04, 1.6, 0.62), Vector3(x, 0.8, 0), metal)
	for lvl in range(3):
		B.box(body, Vector3(3.16, 0.025, 0.6), Vector3(0, 0.22 + lvl * 0.48, 0), B.mat(Color(0.85, 0.86, 0.88), 0.4, 0.3))
	# Товар: 3 полки × 8 коробок × 2 стороны.
	var items: Array[Transform3D] = []
	var cols: Array[Color] = []
	for side in [1.0, -1.0]:
		for lvl in range(3):
			for k in range(8):
				var h := randf_range(0.2, 0.32)
				items.append(Transform3D(Basis.from_scale(Vector3(randf_range(0.18, 0.26), h, 0.18)), Vector3(-1.4 + k * 0.4, 0.235 + lvl * 0.48 + h * 0.5, side * 0.17)))
				cols.append(COLORS[randi() % COLORS.size()])
	_make_multimesh(BoxMesh.new(), items, cols)
	_tag = _price_tag(Vector3(0, 1.72, 0))


func _build_fridge() -> void:
	var body := StaticBody3D.new()
	body.name = "Body"
	add_child(body)
	B.collider_box(body, Vector3(2.45, 2.3, 0.78), Vector3(0, 1.15, 0))
	var shell := B.mat(Color(0.85, 0.87, 0.9), 0.3, 0.6)
	B.box(body, Vector3(2.4, 2.3, 0.05), Vector3(0, 1.15, -0.35), shell)
	for x in [-1.18, 1.18, 0.0]:
		B.box(body, Vector3(0.05 if x != 0.0 else 0.04, 2.3, 0.72), Vector3(x, 1.15, 0), shell)
	B.box(body, Vector3(2.4, 0.12, 0.72), Vector3(0, 0.06, 0), shell)
	B.box(body, Vector3(2.4, 0.22, 0.72), Vector3(0, 2.2, 0), B.mat(Color(0.0, 0.5, 0.55), 0.35, 0.2, Color(0.0, 0.8, 0.85), 1.5))
	for lvl in range(4):
		B.box(body, Vector3(2.3, 0.02, 0.62), Vector3(0, 0.25 + lvl * 0.45, 0), B.mat(Color(0.8, 0.85, 0.9), 0.2, 0.0, Color(0.7, 0.8, 0.9), 0.5))
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.75, 0.85, 0.95, 0.15)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	glass.metallic = 0.3
	for x in [-0.59, 0.59]:
		var g := B.box(body, Vector3(1.12, 1.95, 0.02), Vector3(x, 1.12, 0.37), glass)
		g.name = "Door%d" % int(x * 10)
	# Бутылки: 2 двери × 4 полки × 5.
	var items: Array[Transform3D] = []
	var cols: Array[Color] = []
	for door in [-0.59, 0.59]:
		for lvl in range(4):
			for k in range(5):
				items.append(Transform3D(Basis.IDENTITY, Vector3(door - 0.44 + k * 0.22, 0.38 + lvl * 0.45, 0.05)))
				cols.append(COLORS[(lvl * 3 + k) % COLORS.size()])
	var bottle := CylinderMesh.new()
	bottle.top_radius = 0.035
	bottle.bottom_radius = 0.045
	bottle.height = 0.24
	bottle.radial_segments = 10
	_make_multimesh(bottle, items, cols)
	_tag = _price_tag(Vector3(0, 2.2, 0.37))


func _build_hotdog() -> void:
	var body := StaticBody3D.new()
	body.name = "Body"
	add_child(body)
	B.collider_box(body, Vector3(1.85, 0.95, 0.85), Vector3(0, 0.475, 0))
	B.box(body, Vector3(1.8, 0.92, 0.8), Vector3(0, 0.46, 0), B.mat(Color(0.75, 0.15, 0.08), 0.45, 0.2))
	B.box(body, Vector3(1.86, 0.04, 0.86), Vector3(0, 0.94, 0), B.mat(Color(0.7, 0.72, 0.75), 0.3, 0.8))
	B.box(body, Vector3(1.8, 0.12, 0.02), Vector3(0, 0.75, 0.41), B.mat(Color(1, 0.85, 0.2), 0.4, 0.0, Color(1.0, 0.75, 0.1), 1.2))
	# Гриль с роликами (слева) и мармит со стеклом (справа).
	var steel := B.mat(Color(0.6, 0.62, 0.65), 0.3, 0.9)
	B.box(body, Vector3(0.8, 0.06, 0.6), Vector3(-0.45, 0.99, 0), B.mat(Color(0.15, 0.15, 0.16), 0.4, 0.6))
	for k in range(8):
		var r := B.cylinder(body, 0.018, 0.56, Vector3(-0.8 + k * 0.1, 1.04, 0), steel, 10)
		r.rotation.x = PI * 0.5
	for i in range(4):
		var slot := _slot_button(i)
		var s := MeshInstance3D.new()
		s.name = "Sausage"
		var cm := CapsuleMesh.new()
		cm.radius = 0.022
		cm.height = 0.5
		cm.radial_segments = 10
		cm.rings = 2
		s.mesh = cm
		s.rotation.x = PI * 0.5
		var m := StandardMaterial3D.new()
		m.roughness = 0.4
		s.material_override = m
		slot.add_child(s)
		_sausages.append(s)
		_sausage_mats.append(m)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.85, 0.9, 1.0, 0.18)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	var w := B.box(body, Vector3(0.7, 0.32, 0.55), Vector3(0.45, 1.12, 0), glass)
	w.name = "WarmerGlass"
	B.box(body, Vector3(0.7, 0.02, 0.55), Vector3(0.45, 0.97, 0), B.mat(Color(1.0, 0.85, 0.6), 0.3, 0.0, Color(1.0, 0.6, 0.2), 0.8))
	# Готовые хот-доги в мармите: 2 ряда по 4.
	var items: Array[Transform3D] = []
	var cols: Array[Color] = []
	for row in range(2):
		for k in range(4):
			items.append(Transform3D(Basis.from_euler(Vector3(PI * 0.5, 0, 0)).scaled(Vector3(1, 1, 1)), Vector3(0.18 + k * 0.17, 1.02 + row * 0.07, -0.08 + row * 0.12)))
			cols.append(Color(0.95, 0.75, 0.45))
	var bun := CapsuleMesh.new()
	bun.radius = 0.04
	bun.height = 0.2
	bun.radial_segments = 10
	bun.rings = 2
	_make_multimesh(bun, items, cols)
	_sizzle = Sfx.make_3d(self, "sizzle", -6.0, 2.5)
	_sizzle.position = Vector3(-0.45, 1.05, 0)
	var title := B.label3d(self, "ХОТ-ДОГИ", Vector3(0, 1.55, 0), 64, Color(1.0, 0.85, 0.2), 0.004)
	title.outline_size = 10
	title.outline_modulate = Color(0.4, 0.05, 0.0)
	_tag = _price_tag(Vector3(0, 1.38, 0))


func _slot_button(i: int) -> StaticBody3D:
	var b: StaticBody3D = BTN.new()
	b.name = "Grill%d" % i
	b.position = Vector3(-0.75 + i * 0.2, 1.08, 0)
	add_child(b)
	b.setup(self, "slot:%d" % i, Vector3(0.12, 0.08, 0.56))
	return b


func _make_multimesh(mesh: Mesh, items: Array[Transform3D], cols: Array[Color]) -> void:
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = mesh
	_mm.instance_count = items.size()
	for i in range(items.size()):
		_mm.set_instance_transform(i, items[i])
		_mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Goods"
	mmi.multimesh = _mm
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.5
	mmi.material_override = m
	add_child(mmi)
	capacity = items.size()


func _price_tag(pos: Vector3) -> Label3D:
	var l := B.label3d(self, "", pos, 34, Color(1, 1, 1), 0.0028)
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.8)
	return l


# --- Состояние ---

func _refresh() -> void:
	if _mm != null:
		_mm.visible_instance_count = stock
	if _tag != null:
		var g: Dictionary = Game.goods[gid]
		_tag.text = "%s · %s   %d/%d" % [g.name, Game.money_text(g.price), stock, capacity]
		_tag.modulate = Game.COLOR_BAD if stock == 0 else (Game.COLOR_WARN if stock < capacity / 4 else Color.WHITE)


## Куда встаёт покупатель, чтобы взять товар: перед лицевой стороной (у стеллажа — с ближней стороны).
func customer_spot(from: Vector3) -> Vector3:
	var front := to_global(Vector3(0, 0, 0.95))
	if kind == "shelf":
		var back := to_global(Vector3(0, 0, -0.95))
		if back.distance_to(from) < front.distance_to(from):
			return back
	return front


func take() -> bool:
	if stock <= 0:
		return false
	stock -= 1
	Game.register_goods_taken(gid)
	_refresh()
	return true


func _process(delta: float) -> void:
	if kind != "hotdog":
		set_process(false)
		return
	var frying := grill.any(func(t: float) -> bool: return t >= 0.0)
	if frying != _sizzle.playing:
		if frying:
			_sizzle.play(randf() * 4.0)
		else:
			_sizzle.stop()
	for i in range(4):
		var t := grill[i]
		_sausages[i].visible = t >= 0.0
		if t < 0.0:
			continue
		grill[i] = t + delta
		var c := Color(0.95, 0.55, 0.5)
		if t < COOK_TIME:
			c = c.lerp(Color(0.62, 0.3, 0.15), t / COOK_TIME)
		elif t < BURN_TIME:
			c = Color(0.62, 0.3, 0.15).lerp(Color(0.45, 0.2, 0.1), (t - COOK_TIME) / (BURN_TIME - COOK_TIME))
		else:
			c = Color(0.08, 0.06, 0.05)
		_sausage_mats[i].albedo_color = c
		# Крутится на роликах вокруг своей длинной оси (она смотрит вдоль Z).
		_sausages[i].basis = Basis(Vector3.RIGHT, PI * 0.5) * Basis(Vector3.UP, t * 1.5)


# --- Взаимодействие ---

func get_interaction_prompt(_who: Node) -> String:
	var g: Dictionary = Game.goods[gid]
	if kind == "hotdog":
		return "Хот-доги: в мармите %d/%d, сосисок на складе %d. ЛКМ по грилю — жарить" % [stock, capacity, int(g.storage)]
	if stock >= capacity:
		return "%s: полно (%d/%d)" % [g.name, stock, capacity]
	if int(g.storage) <= 0:
		return "%s: %d/%d — на складе пусто, закупите на планшете («Магазин»)" % [g.name, stock, capacity]
	return "[E] Разложить товар: %s %d/%d (на складе %d)" % [g.name, stock, capacity, int(g.storage)]


func interact(_who: Node) -> void:
	if kind == "hotdog":
		return
	var g: Dictionary = Game.goods[gid]
	var n := mini(RESTOCK_STEP, mini(capacity - stock, int(g.storage)))
	if n <= 0:
		return
	g.storage = int(g.storage) - n
	stock += n
	Sfx.play_at(global_position + Vector3.UP, "drop", -4.0, 0.9)
	Game.goods_changed.emit()
	_refresh()


## Кнопки гриля (через register_button).
func button_prompt(action: String, _who: Node) -> String:
	var i := int(action.substr(5))
	var t := grill[i]
	if t < 0.0:
		return "[ЛКМ] Положить сосиску на гриль (на складе %d)" % int(Game.goods.hotdog.storage)
	if t < COOK_TIME:
		return "Жарится… %d%%" % int(t / COOK_TIME * 100.0)
	if t < BURN_TIME:
		return "[ЛКМ] Готово! Собрать хот-дог в мармит (%d/%d)" % [stock, capacity]
	return "[ЛКМ] Сгорела — выбросить"


func press(action: String, _who: Node) -> void:
	var i := int(action.substr(5))
	var t := grill[i]
	var g: Dictionary = Game.goods.hotdog
	if t < 0.0:
		if int(g.storage) <= 0:
			Game.say("Сосиски закончились — закупите на планшете («Магазин»)", Game.COLOR_WARN)
			return
		g.storage = int(g.storage) - 1
		grill[i] = 0.0
		Sfx.play_at(global_position + Vector3.UP, "drop", -6.0, 0.7)
		Game.goods_changed.emit()
	elif t < COOK_TIME:
		return
	elif t < BURN_TIME:
		if stock >= capacity:
			Game.say("Мармит полон", Game.COLOR_WARN)
			return
		grill[i] = -1.0
		stock += 1
		Sfx.play_at(global_position + Vector3.UP, "click", -4.0)
		_refresh()
	else:
		grill[i] = -1.0
		Game.stats.hotdogs_burnt = int(Game.stats.get("hotdogs_burnt", 0)) + 1
		Game.say("Сосиска сгорела", Game.COLOR_WARN)
