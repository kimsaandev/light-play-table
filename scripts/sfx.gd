extends Node
## 효과음. 외부 에셋 없이 모두 코드로 합성한다.
## res://sounds/<동물id>.ogg|wav|mp3 (+ <id>_2, <id>_3 … 변형) 가 있으면 동물 소리는 실제 녹음을 우선 사용.
## 편집기에서 import 하지 않아도 실행 중에 파일에서 직접 읽는다.

const RATE := 22050
const ANIMAL_IDS := ["cat", "dog", "cow", "pig", "sheep", "duck"]

var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _cache := {}


func _ready() -> void:
	for i in 16:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_warm_up.call_deferred()


func _warm_up() -> void:
	_cache["pop"] = _to_wav(_pop())
	for id in ANIMAL_IDS:
		_get_animal(id)


func play(stream: AudioStream, vol_db := 0.0, pitch := 1.0) -> void:
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = stream
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.play()


# ---------- 공개 API ----------

func pop() -> void:
	if not _cache.has("pop"):
		_cache["pop"] = _to_wav(_pop())
	play(_cache["pop"], -3.0, randf_range(0.85, 1.2))


func note(midi: int, vol_db := -6.0) -> void:
	var key := "n%d" % midi
	if not _cache.has(key):
		_cache[key] = _to_wav(_bell(440.0 * pow(2.0, (midi - 69) / 12.0)))
	play(_cache[key], vol_db)


func chime() -> void:
	var notes := [72, 76, 79, 84]
	for i in notes.size():
		get_tree().create_timer(i * 0.09).timeout.connect(note.bind(notes[i], -4.0))


func boop() -> void:
	note(55, -14.0)


func animal(id: String) -> void:
	var list := _animal_list(id)
	var s: AudioStream = list[randi() % list.size()]
	play(s, 0.0 if s is AudioStreamWAV and _cache.get("synth_" + id, false) else -2.0, randf_range(0.97, 1.03))


## 새소리 짹짹 (꽃밭)
func chirp() -> void:
	play(_cached("chirp", _chirp), -12.0, randf_range(0.85, 1.25))


## 낙엽 바스락 (까꿍)
func rustle() -> void:
	play(_cached("rustle", _rustle), -9.0, randf_range(0.8, 1.2))


## 풍선 부푸는 '뾰옹'
func squeak() -> void:
	play(_cached("squeak", _squeak), -16.0, randf_range(0.9, 1.2))


## 바닷속: 보글 거품
func bubble() -> void:
	play(_cached("bubble", _bubble), -6.0, randf_range(0.8, 1.4))


## 바닷속: 아기 상어 웃음 "삐-히!" (상어마다 음높이 다름)
func happy(pitch := 1.0) -> void:
	play(_cached("happy", _happy), -4.0, pitch)


## 바닷속: 가오리 재주넘기 "휘이잉"
func whoosh() -> void:
	play(_cached("whoosh", _whoosh), -5.0, randf_range(0.9, 1.1))


## 문어: 띠요옹~
func boing(pitch := 1.0) -> void:
	play(_cached("boing", _boing), -5.0, pitch * randf_range(0.95, 1.05))


## 꽃게: 딱딱!
func click() -> void:
	for i in 3:
		get_tree().create_timer(i * 0.13).timeout.connect(
			func(): play(_cached("click", _click), -4.0, randf_range(0.9, 1.15)))


## 거북이: 음~ (느긋한 콧노래)
func hum() -> void:
	play(_cached("hum", _hum), -4.0)


## 해파리: 반짝반짝
func sparkle() -> void:
	var notes := [84, 88, 91, 96, 91]
	for i in notes.size():
		get_tree().create_timer(i * 0.07).timeout.connect(note.bind(notes[i], -10.0))


## 복어: 뿌우욱 부풀기 / 피슝 쪼그라들기
func puff() -> void:
	play(_cached("puff", _puff), -4.0)


func deflate() -> void:
	play(_cached("deflate", _deflate), -6.0)


## 시냇물: 퐁당
func plop() -> void:
	play(_cached("plop", _plop), -4.0, randf_range(0.85, 1.25))


## 시냇물: 돌 잡을 때 '툭'
func stone() -> void:
	play(_cached("stone", _stone), -3.0, randf_range(0.9, 1.1))


## 악기 놀이: kind = drum / xylo / bell / maracas / tambourine / piano / triangle / horn
## midi 는 음높이가 있는 악기만 사용 (나머지는 무시)
func instrument(kind: String, midi := 60) -> void:
	var pitched := kind in ["xylo", "bell", "piano", "triangle", "horn"]
	var key := "i_%s_%d" % [kind, midi if pitched else 0]
	if not _cache.has(key):
		var f := 440.0 * pow(2.0, (midi - 69) / 12.0)
		var s: PackedFloat32Array
		match kind:
			"drum": s = _drum()
			"xylo": s = _xylo(f)
			"bell": s = _bellish(f)
			"maracas": s = _maracas()
			"tambourine": s = _tambourine()
			"piano": s = _piano(f)
			"triangle": s = _triangle(f)
			"horn": s = _horn(f)
			_: s = _bell(f)
		_cache[key] = _to_wav(s)
	var vol: float = {drum = -2.0, xylo = -5.0, bell = -7.0, maracas = -6.0, tambourine = -6.0,
		piano = -5.0, triangle = -10.0, horn = -7.0}.get(kind, -6.0)
	play(_cache[key], vol, 1.0 if pitched else randf_range(0.94, 1.06))


var _amb := {}  # 종류 -> AudioStreamPlayer

## 배경음 켜기/끄기. kind: "ocean"(바닷속 웅웅) / "stream"(시냇물 졸졸)
func ambient(on: bool, kind := "ocean") -> void:
	if on:
		if not _amb.has(kind):
			var p := AudioStreamPlayer.new()
			add_child(p)
			p.stream = _stream_loop() if kind == "stream" else _ambient_loop()
			p.volume_db = -10.0 if kind == "stream" else -13.0
			_amb[kind] = p
		if not _amb[kind].playing:
			_amb[kind].play()
	elif _amb.has(kind):
		_amb[kind].stop()


func _cached(key: String, gen: Callable) -> AudioStream:
	if not _cache.has(key):
		_cache[key] = _to_wav(gen.call())
	return _cache[key]


# ---------- 합성 ----------

func _get_animal(id: String) -> AudioStream:
	return _animal_list(id)[0]


## 실제 녹음 파일들(변형 포함), 없으면 합성음 하나
func _animal_list(id: String) -> Array:
	var key := "a_" + id
	if _cache.has(key):
		return _cache[key]
	var list := []
	for name: String in [id, id + "_2", id + "_3", id + "_4"]:
		var s: AudioStream = _load_sound("res://sounds/" + name)
		if s != null:
			list.append(s)
	if list.is_empty():
		list.append(_to_wav(_animal_samples(id)))
		_cache["synth_" + id] = true
	_cache[key] = list
	return list


## 확장자 없이 경로를 받아 ogg/wav/mp3 를 찾아 읽음 (import 된 리소스 우선, 없으면 파일 직접)
static func _load_sound(base: String) -> AudioStream:
	for ext: String in ["ogg", "wav", "mp3"]:
		var path: String = base + "." + ext
		if ResourceLoader.exists(path):
			return load(path)
		if FileAccess.file_exists(path):
			match ext:
				"ogg":
					return AudioStreamOggVorbis.load_from_file(path)
				"wav":
					return AudioStreamWAV.load_from_file(path)
				"mp3":
					var m := AudioStreamMP3.new()
					m.data = FileAccess.get_file_as_bytes(path)
					return m
	return null


func _to_wav(s: PackedFloat32Array) -> AudioStreamWAV:
	var peak := 0.0
	for v in s:
		peak = maxf(peak, absf(v))
	var g := 0.8 / peak if peak > 0.0 else 1.0
	var b := PackedByteArray()
	b.resize(s.size() * 2)
	for i in s.size():
		b.encode_s16(i * 2, int(clampf(s[i] * g, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = b
	return w


func _bell(f: float) -> PackedFloat32Array:
	var n := int(0.9 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var e := exp(-t * 5.0) * minf(t / 0.005, 1.0)
		out[i] = e * (sin(TAU * f * t) + 0.3 * exp(-t * 8.0) * sin(TAU * 2.0 * f * t)
			+ 0.1 * sin(TAU * 3.0 * f * t))
	return out


func _pop() -> PackedFloat32Array:
	var n := int(0.15 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(700.0, 120.0, t / 0.15)
		ph += TAU * f / RATE
		out[i] = exp(-t * 25.0) * (0.7 * sin(ph) + 0.6 * randf_range(-1.0, 1.0) * exp(-t * 60.0))
	return out


## 하모닉 합성 목소리. f0(u, t): u=0..1 진행률, t=초
func _voice(dur: float, f0: Callable, harm: Array, a: float, r: float,
		noise := 0.0, trem_hz := 0.0, trem_d := 0.0) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f: float = f0.call(t / dur, t)
		ph += TAU * f / RATE
		var v := 0.0
		for k in harm.size():
			v += float(harm[k]) * sin(ph * (k + 1))
		v += randf_range(-1.0, 1.0) * noise
		var e := minf(t / a, 1.0) * minf((dur - t) / r, 1.0)
		if trem_hz > 0.0:
			e *= 1.0 - trem_d * 0.5 * (1.0 + sin(TAU * trem_hz * t))
		out[i] = v * e
	return out


func _chirp() -> PackedFloat32Array:
	var parts := []
	for k in 3:
		parts.append(_voice(0.07, func(u, _t): return 3200.0 + 1400.0 * sin(u * PI) - 900.0 * u, [1, .15], 0.004, 0.03))
	return _cat(parts, 0.05)


func _rustle() -> PackedFloat32Array:
	var n := int(0.32 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var hp := 0.0
	for i in n:
		var t := float(i) / RATE
		var crackle := 1.0 if randf() < 0.02 else 0.25
		var x := randf_range(-1.0, 1.0) * crackle
		lp += (x - lp) * 0.5
		var y := lp - hp
		hp += (lp - hp) * 0.05
		out[i] = y * sin(PI * t / 0.32)
	return out


func _squeak() -> PackedFloat32Array:
	return _voice(0.35, func(u, t): return 500.0 + 500.0 * u + 25.0 * sin(TAU * 18.0 * t), [1, .4, .2, .1], 0.02, 0.08)


func _bubble() -> PackedFloat32Array:
	var n := int(0.13 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		ph += TAU * 260.0 * pow(4.0, t / 0.13) / RATE
		out[i] = sin(ph) * exp(-t * 20.0) * minf(t / 0.004, 1.0)
	return out


func _happy() -> PackedFloat32Array:
	var a := _voice(0.11, func(u, _t): return 650.0 + 650.0 * u * u, [1, .35, .1], 0.01, 0.05)
	var b := _voice(0.17, func(u, _t): return 880.0 + 700.0 * u - 200.0 * u * u, [1, .35, .1], 0.01, 0.08)
	return _cat([a, b], 0.04)


func _boing() -> PackedFloat32Array:
	return _voice(0.55, func(u, t): return 260.0 + 220.0 * sin(TAU * 7.0 * t) * exp(-4.0 * t) + 120.0 * u,
		[1, .5, .2], 0.005, 0.2)


func _click() -> PackedFloat32Array:
	var n := int(0.035 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var prev := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := randf_range(-1.0, 1.0)
		out[i] = (w - prev) * exp(-t * 140.0) + sin(TAU * 2200.0 * t) * exp(-t * 90.0) * 0.5
		prev = w
	return out


func _hum() -> PackedFloat32Array:
	return _voice(0.75, func(u, t): return 170.0 + 50.0 * sin(PI * u) + 4.0 * sin(TAU * 5.0 * t),
		[1, .6, .3, .15], 0.08, 0.25)


func _puff() -> PackedFloat32Array:
	var n := int(0.5 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var y := 0.0
	for i in n:
		var u := float(i) / n
		ph += TAU * (180.0 + 520.0 * u * u) / RATE
		y += 0.15 * (randf_range(-1.0, 1.0) - y)
		var env := minf(u * 8.0, 1.0) * (1.0 if u < 0.85 else (1.0 - u) / 0.15)
		out[i] = (sin(ph) * 0.7 + y * 0.5) * env
	# 마지막에 '뽁'
	var pop := _bubble()
	for i in pop.size():
		var j := n - pop.size() + i
		out[j] += pop[i] * 0.8
	return out


func _deflate() -> PackedFloat32Array:
	var n := int(0.45 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var y := 0.0
	for i in n:
		var u := float(i) / n
		ph += TAU * (700.0 - 500.0 * u) / RATE
		y += 0.3 * (randf_range(-1.0, 1.0) - y)
		out[i] = (sin(ph) * 0.4 + y * 0.6) * (1.0 - u) * minf(u * 30.0, 1.0)
	return out


func _whoosh() -> PackedFloat32Array:
	var n := int(0.9 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	for i in n:
		var u := float(i) / n
		var a := 0.02 + 0.22 * pow(sin(PI * u), 2.0)  # 필터가 열렸다 닫힘 → 휘이잉
		y += a * (randf_range(-1.0, 1.0) - y)
		out[i] = y * pow(sin(PI * u), 1.5)
	return out


## 4초짜리 끊김 없는 배경 물소리 (갈색 잡음 + 천천히 출렁임, 끝과 시작을 겹쳐 이음)
func _ambient_loop() -> AudioStreamWAV:
	var n := int(4.0 * RATE)
	var f := int(0.5 * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n + f)
	var b1 := 0.0
	var b2 := 0.0
	for i in n + f:
		b1 += 0.03 * (randf_range(-1.0, 1.0) - b1)
		b2 += 0.08 * (b1 - b2)
		var t := float(i) / RATE
		raw[i] = b2 * (0.75 + 0.25 * sin(TAU * t / 4.0))
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = raw[i]
	for i in f:
		var k := float(i) / f
		out[i] = lerpf(raw[n + i], raw[i], k)
	var w := _to_wav(out)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w


func _plop() -> PackedFloat32Array:
	# 물방울 '퐁': 짧은 하강음 뒤 상승음
	var n := int(0.22 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := 900.0 * exp(-t * 40.0) + 350.0 + 900.0 * maxf(0.0, t - 0.03) * 4.0
		ph += TAU * f / RATE
		out[i] = sin(ph) * exp(-t * 18.0) * minf(t / 0.003, 1.0)
	return out


func _stone() -> PackedFloat32Array:
	var n := int(0.18 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var y := 0.0
	for i in n:
		var t := float(i) / RATE
		ph += TAU * (140.0 - 200.0 * t) / RATE
		y += 0.35 * (randf_range(-1.0, 1.0) - y)
		out[i] = (sin(ph) * 0.8 + y * 0.6) * exp(-t * 30.0)
	return out


## 4초짜리 시냇물 소리: 밝은 졸졸 잡음 + 가끔 보글 방울 (끝과 시작을 겹쳐 이음)
func _stream_loop() -> AudioStreamWAV:
	var n := int(4.0 * RATE)
	var f := int(0.5 * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n + f)
	var lp := 0.0
	var hp_prev := 0.0
	var bub_t := -1.0
	var bub_f := 0.0
	var bph := 0.0
	for i in n + f:
		var t := float(i) / RATE
		lp += 0.25 * (randf_range(-1.0, 1.0) - lp)
		var hp := lp - hp_prev * 0.97  # 낮은 웅웅거림을 덜어 졸졸 소리로
		hp_prev = lp
		var s := hp * (0.7 + 0.3 * sin(TAU * t * 0.7) * sin(TAU * t * 1.9))
		if bub_t < 0.0 and randf() < 0.0009:
			bub_t = 0.0
			bub_f = randf_range(500.0, 1400.0)
		if bub_t >= 0.0:
			bph += TAU * bub_f * (1.0 + bub_t * 6.0) / RATE
			s += sin(bph) * exp(-bub_t * 35.0) * 0.5
			bub_t += 1.0 / RATE
			if bub_t > 0.15:
				bub_t = -1.0
		raw[i] = s
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = raw[i]
	for i in f:
		out[i] = lerpf(raw[n + i], raw[i], float(i) / f)
	var w := _to_wav(out)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w


# ---------- 악기 합성 ----------

func _buf(dur: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(dur * RATE))
	return out


## 북 '둥': 아래로 떨어지는 낮은 음 + 짧은 가죽 소리
func _drum() -> PackedFloat32Array:
	var out := _buf(0.55)
	var ph := 0.0
	var y := 0.0
	for i in out.size():
		var t := float(i) / RATE
		ph += TAU * (55.0 + 110.0 * exp(-t * 18.0)) / RATE
		y += 0.4 * (randf_range(-1.0, 1.0) - y)
		out[i] = sin(ph) * exp(-t * 6.0) * minf(t / 0.002, 1.0) + y * 0.5 * exp(-t * 45.0)
	return out


## 실로폰 '딩': 맑은 나무 건반 (4배 배음이 금방 사라짐)
func _xylo(f: float) -> PackedFloat32Array:
	var out := _buf(0.8)
	for i in out.size():
		var t := float(i) / RATE
		out[i] = minf(t / 0.002, 1.0) * (sin(TAU * f * t) * exp(-t * 6.0)
			+ 0.5 * sin(TAU * f * 3.98 * t) * exp(-t * 22.0) + 0.2 * sin(TAU * f * 9.2 * t) * exp(-t * 50.0))
	return out


## 종 '땡': 길게 울리는 금속 배음 (살짝 어긋난 배음 → 맥놀이)
func _bellish(f: float) -> PackedFloat32Array:
	var out := _buf(1.6)
	var partials := [[1.0, 1.0, 2.2], [2.0, 0.6, 3.0], [2.76, 0.45, 4.0], [5.4, 0.25, 6.0], [1.006, 0.6, 2.4]]
	for i in out.size():
		var t := float(i) / RATE
		var v := 0.0
		for p in partials:
			v += float(p[1]) * sin(TAU * f * float(p[0]) * t) * exp(-t * float(p[2]))
		out[i] = v * minf(t / 0.003, 1.0)
	return out


## 마라카스 '차차': 밝은 잡음 두 번
func _maracas() -> PackedFloat32Array:
	var out := _buf(0.32)
	var prev := 0.0
	for i in out.size():
		var t := float(i) / RATE
		var w := randf_range(-1.0, 1.0)
		var hp := w - prev
		prev = w
		var e := exp(-maxf(t, 0.0) * 28.0) * minf(t / 0.008, 1.0)
		var t2 := t - 0.15
		if t2 > 0.0:
			e += 0.8 * exp(-t2 * 28.0) * minf(t2 / 0.008, 1.0)
		out[i] = hp * e
	return out


## 탬버린 '찰랑': 금속 방울 여러 개 + 가죽 '탁'
func _tambourine() -> PackedFloat32Array:
	var out := _buf(0.7)
	var freqs := [5200.0, 6100.0, 7300.0, 8100.0]
	var prev := 0.0
	for i in out.size():
		var t := float(i) / RATE
		var w := randf_range(-1.0, 1.0)
		var hp := w - prev
		prev = w
		var v := hp * 0.6 * exp(-t * 9.0)
		for k in freqs.size():
			v += 0.15 * sin(TAU * freqs[k] * t + k) * exp(-t * (7.0 + k))
		v += sin(TAU * 180.0 * t) * exp(-t * 40.0) * 0.6
		out[i] = v * minf(t / 0.002, 1.0)
	return out


## 피아노 '도': 배음이 차례로 줄어드는 현 소리
func _piano(f: float) -> PackedFloat32Array:
	var out := _buf(1.2)
	var harm := [1.0, 0.55, 0.35, 0.2, 0.12, 0.07]
	for i in out.size():
		var t := float(i) / RATE
		var v := 0.0
		for k in harm.size():
			v += harm[k] * sin(TAU * f * (k + 1) * 1.0005 * t) * exp(-t * (2.5 + k * 1.6))
		out[i] = v * minf(t / 0.003, 1.0)
	return out


## 트라이앵글 '띵~': 아주 높고 긴 금속음
func _triangle(f: float) -> PackedFloat32Array:
	var out := _buf(1.8)
	for i in out.size():
		var t := float(i) / RATE
		out[i] = minf(t / 0.002, 1.0) * (sin(TAU * f * t) * exp(-t * 1.6)
			+ 0.5 * sin(TAU * f * 2.42 * t) * exp(-t * 2.2) + 0.3 * sin(TAU * f * 3.7 * t) * exp(-t * 3.0))
	return out


## 나팔 '뿌우': 배음 많은 관악기 + 살짝 떨림
func _horn(f: float) -> PackedFloat32Array:
	return _voice(0.55, func(u, t): return f * (0.97 + 0.03 * minf(u * 8.0, 1.0)) + f * 0.008 * sin(TAU * 5.5 * t),
		[1, .8, .6, .45, .3, .2, .12], 0.04, 0.15, 0.02)


func _cat(parts: Array, gap: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var silence := PackedFloat32Array()
	silence.resize(int(gap * RATE))
	for i in parts.size():
		if i > 0:
			out.append_array(silence)
		out.append_array(parts[i])
	return out


func _animal_samples(id: String) -> PackedFloat32Array:
	match id:
		"cat":  # 야옹
			return _voice(0.8, func(u, _t): return 480.0 + 320.0 * sin(PI * u) - 80.0 * u,
				[1, .7, .5, .35, .2, .1], 0.06, 0.25)
		"dog":  # 멍멍
			var b := _voice(0.17, func(u, _t): return 420.0 - 180.0 * u,
				[1, .9, .7, .6, .45, .3, .2], 0.004, 0.1, 0.3)
			return _cat([b, b], 0.12)
		"cow":  # 음메
			return _voice(1.4, func(u, t): return 112.0 + 18.0 * sin(PI * u) + 2.5 * sin(TAU * 5.0 * t),
				[1, .9, .75, .6, .5, .4, .3, .25, .2, .15], 0.25, 0.45)
		"pig":  # 꿀꿀
			var o := _voice(0.26, func(u, _t): return 210.0 + 70.0 * sin(PI * u),
				[1, 1, .9, .8, .7, .6, .5, .4], 0.02, 0.1, 0.35)
			return _cat([o, o], 0.1)
		"sheep":  # 메에
			return _voice(1.0, func(u, _t): return 340.0 - 50.0 * u,
				[1, .7, .55, .4, .3, .2], 0.04, 0.3, 0.05, 8.0, 0.6)
		"duck":  # 꽥꽥
			var q := _voice(0.2, func(u, _t): return 380.0 - 90.0 * u,
				[.5, 1, .9, .8, .6, .5, .4, .3], 0.01, 0.08, 0.25)
			return _cat([q, q, q], 0.07)
	return _bell(440.0)
