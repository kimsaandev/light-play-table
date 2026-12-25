extends Node3D
## 복어: 동그랗게 헤엄치다 만지면 빵빵하게 부풀고 가시가 돋음 → 잠시 뒤 피슝 쪼그라듦

const Parts := preload("res://scripts/ocean/parts.gd")

var kind := "puffer"
var hit_px := 95.0
var fx_color := Color(1.0, 0.9, 0.5)
var t := 0.0
var cool := 0.0
var puff := 0.0      # 0 = 보통, 1 = 최대로 부풂
var hold := 0.0
var vel := Vector3.ZERO
var goal := Vector3.ZERO
var body: Node3D
var tail: Node3D
var spikes := []


func _ready() -> void:
	t = randf() * 10.0
	var skin := Parts.mat(Color(1.0, 0.78, 0.3))
	var belly := Parts.mat(Color(1.0, 0.95, 0.8))
	var spot := Parts.mat(Color(0.85, 0.55, 0.2))
	body = Node3D.new()
	add_child(body)
	Parts.ball(body, Vector3.ZERO, Vector3(0.62, 0.56, 0.66), skin)
	Parts.ball(body, Vector3(0, -0.12, 0.02), Vector3(0.5, 0.36, 0.52), belly)
	for p in [Vector3(-0.12, 0.25, 0.1), Vector3(0.14, 0.24, 0.16), Vector3(0.0, 0.27, -0.02)]:
		Parts.ball(body, p, Vector3(0.09, 0.03, 0.09), spot)
	Parts.eyes(body, Vector3(0, 0.2, -0.17), 0.15, 0.16)
	Parts.ball(body, Vector3(0, 0.02, -0.33), Vector3(0.1, 0.1, 0.06), Parts.dark())
	for sx in [-1.0, 1.0]:
		Parts.ball(body, Vector3(sx * 0.32, 0.0, 0.0), Vector3(0.18, 0.05, 0.12), skin, Vector3(0, sx * 0.5, 0))
	tail = Node3D.new()
	tail.position = Vector3(0, 0, 0.3)
	body.add_child(tail)
	Parts.ball(tail, Vector3(0, 0, 0.12), Vector3(0.26, 0.06, 0.2), skin)
	# 가시 (평소엔 숨김)
	var spike_mat := Parts.mat(Color(1.0, 0.92, 0.7))
	for i in 26:
		var y := 1.0 - (i + 0.5) / 26.0 * 2.0  # 피보나치 구 위 고른 점
		var r := sqrt(1.0 - y * y)
		var a := i * 2.39996
		var n := Vector3(cos(a) * r, y, sin(a) * r)
		var c := Parts.cone(body, n * 0.28, n, 0.16, 0.035, spike_mat)
		spikes.append(c)
	_new_goal()


func _new_goal() -> void:
	var a := randf() * TAU
	var r := randf_range(0.5, 3.2)
	goal = Vector3(cos(a) * r, randf_range(1.5, 2.2), sin(a) * r)


func poke() -> bool:
	if cool > 0.0:
		return false
	cool = 3.0
	hold = 1.6
	Sfx.puff()
	return true


func step(d: float) -> void:
	t += d
	cool = maxf(0.0, cool - d)
	var was_holding := hold > 0.0
	hold = maxf(0.0, hold - d)
	if was_holding and hold <= 0.0:
		Sfx.deflate()
	var target_puff := 1.0 if hold > 0.0 else 0.0
	puff = lerpf(puff, target_puff, minf(1.0, d * (9.0 if hold > 0.0 else 3.0)))
	var s := 1.0 + puff * 0.9 + (sin(t * 30.0) * 0.03 * puff if hold > 0.0 else 0.0)
	body.scale = Vector3.ONE * s
	for sp in spikes:
		sp.visible = puff > 0.08
		sp.scale = Vector3.ONE * clampf(puff * 1.2, 0.01, 1.0)
	# 부풀면 둥실 떠오르고 거의 멈춤
	if position.distance_to(goal) < 0.4:
		_new_goal()
	var speed := 0.9 * (1.0 - puff * 0.85)
	vel = vel.lerp((goal - position).normalized() * speed, minf(1.0, d * 1.5))
	position += vel * d
	position.y = lerpf(position.y, goal.y + puff * 0.6, minf(1.0, d))
	if Vector2(vel.x, vel.z).length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-vel.x, -vel.z), minf(1.0, d * 3.0))
	tail.rotation.y = sin(t * 9.0) * 0.5 * (1.0 - puff)
	body.rotation.z = sin(t * 2.0) * 0.08
