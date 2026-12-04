extends Node
## Звуки (автозагрузка «Sfx»). Все звуки синтезируются при запуске, внешних файлов нет.

const RATE := 22050

const AMBIENT := ["wind", "rain", "crickets", "bird"]
const UI := ["click", "beep", "select", "confirm", "error", "keypad"]
## Файлы в assets/sounds: имя -> зацикливать ли.
const FILES := {
	"engine": true, "truck": true, "pump": true, "hiss": true, "sizzle": true, "spray": true,
	"wind": true, "rain": true, "crickets": true,
	"bird": false, "beep": false, "cash": false, "coins": false, "thud": false, "door": false,
	"keypad": false, "click": false, "select": false, "confirm": false, "error": false, "drop": false,
}

var streams := {}
var _players: Array[AudioStreamPlayer] = []


func _ready() -> void:
	streams.engine = _loop(_engine(1.0))
	streams.truck = _loop(_engine(1.0, 26.0))
	streams.pump = _loop(_pump(1.0))
	streams.spray = _loop(_noise_loop(0.6, 0.35, 0.6))
	streams.hiss = _loop(_noise_loop(0.6, 0.9, 0.5))
	streams.wind = _loop(_noise_loop(3.0, 0.02, 0.35))
	streams.rain = _loop(_noise_loop(2.0, 0.25, 0.5))
	streams.crickets = _loop(_crickets(2.0))
	streams.cash = _wav(_cash())
	streams.click = _wav(_click())
	streams.beep = _wav(_tone(0.09, 1250.0, 0.35))
	streams.bird = _wav(_bird())
	streams.thud = _wav(_thud())
	# Записанные звуки (CC0, assets/sounds/CREDITS.txt) заменяют синтез; без файла остаётся синтез.
	for sound_name in FILES:
		var path := "res://assets/sounds/%s.ogg" % sound_name
		if ResourceLoader.exists(path):
			var st: AudioStream = load(path)
			if st is AudioStreamOggVorbis:
				(st as AudioStreamOggVorbis).loop = FILES[sound_name]
			streams[sound_name] = st
	for extra in ["coins", "sizzle", "door", "keypad", "select", "confirm", "error", "drop"]:
		if not streams.has(extra):
			streams[extra] = streams.click
	process_mode = Node.PROCESS_MODE_ALWAYS   # звуки интерфейса работают и на паузе
	for i in range(6):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)


## Короткий звук без позиции (интерфейс, касса).
func play(stream_name: String, volume_db := 0.0, pitch := 1.0) -> void:
	for p in _players:
		if not p.playing:
			p.stream = streams[stream_name]
			p.bus = bus_for(stream_name)
			p.volume_db = volume_db
			p.pitch_scale = pitch
			p.play()
			return


## Короткий звук в точке мира (дверь машины, удар): слышно тише издалека.
func play_at(pos: Vector3, stream_name: String, volume_db := 0.0, pitch := 1.0) -> void:
	var scene := get_tree().current_scene
	if scene == null or not streams.has(stream_name):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = streams[stream_name]
	p.bus = bus_for(stream_name)
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.unit_size = 5.0
	p.max_distance = 45.0
	scene.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()


## Петля в 3D (двигатель машины и т. п.).
func make_3d(parent: Node3D, stream_name: String, volume_db := 0.0, unit_size := 6.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = streams[stream_name]
	p.bus = bus_for(stream_name)
	p.volume_db = volume_db
	p.unit_size = unit_size
	p.max_distance = 70.0
	parent.add_child(p)
	return p


func make_2d(parent: Node, stream_name: String, volume_db := 0.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = streams[stream_name]
	p.bus = bus_for(stream_name)
	p.volume_db = volume_db
	parent.add_child(p)
	return p


## Шина громкости для звука: окружение, интерфейс или эффекты.
func bus_for(stream_name: String) -> StringName:
	if stream_name in AMBIENT:
		return &"Ambient"
	if stream_name in UI:
		return &"UI"
	return &"Effects"


# --- Синтез ---

func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in range(samples.size()):
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w


func _loop(samples: PackedFloat32Array) -> AudioStreamWAV:
	# Сглаживаем шов: последние 5% плавно переходят в начало.
	var n := samples.size()
	var fade := int(n * 0.05)
	for i in range(fade):
		var t := float(i) / fade
		samples[n - fade + i] = lerpf(samples[n - fade + i], samples[i], t)
	var w := _wav(samples)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w


func _engine(seconds: float, f0 := 34.0) -> PackedFloat32Array:
	var n := int(RATE * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	# Частоты кратны 1 Гц, чтобы петля длиной 1 с была бесшовной.
	for i in range(n):
		var t := float(i) / RATE
		var firing := 0.5 + 0.5 * sin(TAU * f0 * 2.0 * t)
		var v := 0.5 * sin(TAU * f0 * t) + 0.3 * sin(TAU * f0 * 2.0 * t + 0.4) + 0.15 * sin(TAU * f0 * 3.0 * t + 1.1)
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.08)
		out[i] = (v * (0.6 + 0.4 * firing) + lp * 0.35) * 0.55
	return out


func _pump(seconds: float) -> PackedFloat32Array:
	var n := int(RATE * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in range(n):
		var t := float(i) / RATE
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.25)
		out[i] = (0.25 * sin(TAU * 100.0 * t) + 0.12 * sin(TAU * 200.0 * t) + 0.08 * sin(TAU * 300.0 * t) + lp * 0.35) * 0.6
	return out


func _noise_loop(seconds: float, brightness: float, gain: float) -> PackedFloat32Array:
	var n := int(RATE * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in range(n):
		lp = lerpf(lp, randf_range(-1.0, 1.0), brightness)
		lp2 = lerpf(lp2, lp, brightness)
		var slow := 0.7 + 0.3 * sin(TAU * float(i) / n * 2.0)
		out[i] = lp2 * gain * slow * (2.5 if brightness < 0.1 else 1.0)
	return out


func _crickets(seconds: float) -> PackedFloat32Array:
	var n := int(RATE * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / RATE
		var chirp := 1.0 if fmod(t * 3.0, 1.0) < 0.35 and fmod(t * 60.0, 1.0) < 0.5 else 0.0
		var chirp2 := 1.0 if fmod(t * 2.5 + 0.4, 1.0) < 0.3 and fmod(t * 55.0, 1.0) < 0.5 else 0.0
		out[i] = (sin(TAU * 4400.0 * t) * chirp + sin(TAU * 4000.0 * t) * chirp2 * 0.7) * 0.12
	return out


func _tone(seconds: float, freq: float, gain: float) -> PackedFloat32Array:
	var n := int(RATE * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / RATE
		var env := minf(1.0, t * 200.0) * minf(1.0, (seconds - t) * 60.0)
		out[i] = sin(TAU * freq * t) * gain * env
	return out


func _cash() -> PackedFloat32Array:
	var seconds := 0.7
	var n := int(RATE * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / RATE
		var a := sin(TAU * 1318.0 * t) * exp(-t * 7.0)
		var b := 0.0
		if t > 0.08:
			b = sin(TAU * 1760.0 * (t - 0.08)) * exp(-(t - 0.08) * 6.0)
		var rattle := randf_range(-1.0, 1.0) * exp(-t * 30.0) * 0.4
		out[i] = (a * 0.4 + b * 0.45 + rattle) * 0.6
	return out


func _click() -> PackedFloat32Array:
	var n := int(RATE * 0.06)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / RATE
		out[i] = (randf_range(-1.0, 1.0) * 0.6 + sin(TAU * 900.0 * t) * 0.4) * exp(-t * 90.0) * 0.7
	return out


## Глухой удар (бита): низкий тон с быстрым затуханием и шлепком шума.
func _thud() -> PackedFloat32Array:
	var n := int(RATE * 0.35)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in range(n):
		var t := float(i) / RATE
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.2)
		var f := 90.0 - 40.0 * t
		out[i] = (sin(TAU * f * t) * 0.8 * exp(-t * 14.0) + lp * exp(-t * 40.0) * 0.9) * 0.9
	return out


func _bird() -> PackedFloat32Array:
	var seconds := 0.45
	var n := int(RATE * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in range(n):
		var t := float(i) / RATE
		var local := fmod(t, 0.15) / 0.15
		var freq := 2800.0 + 1500.0 * sin(local * PI)
		phase += TAU * freq / RATE
		var env := sin(local * PI)
		out[i] = sin(phase) * env * 0.18
	return out
