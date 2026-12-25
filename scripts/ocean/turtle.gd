extends Node3D
## 바다거북: 지느러미로 노 저으며 천천히 큰 원. 만지면 빙그르르

const Parts := preload("res://scripts/ocean/parts.gd")

var kind := "turtle"
var hit_px := 120.0
var fx_color := Color(0.6, 1.0, 0.6)
var orbit_r := 2.2
var height := 1.0
var ang := 2.0
var t := 0.0
var cool := 0.0
var spin := 0.0
var body: Node3D
var flippers := []
var head: Node3D


func _ready() -> void:
	t = randf() * 10.0
	var shell := Parts.mat(Color(0.32, 0.66, 0.36), 0.5)
	var plate := Parts.mat(Color(0.22, 0.5, 0.28), 0.5)
	var rim := Parts.mat(Color(0.75, 0.62, 0.35), 0.5)
	var skin := Parts.mat(Color(0.62, 0.85, 0.45))
	body = Node3D.new()
	add_child(body)
	Parts.ball(body, Vector3(0, -0.04, 0), Vector3(1.2, 0.3, 1.4), rim)
	Parts.ball(body, Vector3.ZERO, Vector3(1.05, 0.52, 1.25), shell)
	# 등딱지 무늬
	Parts.ball(body, Vector3(0, 0.24, 0), Vector3(0.36, 0.1, 0.4), plate)
	for p in [Vector3(-0.26, 0.19, -0.26), Vector3(0.26, 0.19, -0.26), Vector3(-0.26, 0.19, 0.26), Vector3(0.26, 0.19, 0.26)]:
		Parts.ball(body, p, Vector3(0.28, 0.08, 0.3), plate)
	# 머리
	head = Node3D.new()
	head.position = Vector3(0, 0.02, -0.72)
	body.add_child(head)
	Parts.ball(head, Vector3(0, 0, -0.1), Vector3(0.4, 0.32, 0.44), skin)
	Parts.eyes(head, Vector3(0, 0.12, -0.18), 0.1, 0.12)
	# 지느러미 4개
	for sx in [-1.0, 1.0]:
		for front in [true, false]:
			var pv := Node3D.new()
			pv.position = Vector3(sx * (0.5 if front else 0.4), -0.02, -0.3 if front else 0.45)
			body.add_child(pv)
			var size := Vector3(0.6, 0.08, 0.24) if front else Vector3(0.36, 0.07, 0.2)
			Parts.ball(pv, Vector3(sx * size.x * 0.45, 0, 0), size, skin, Vector3(0, sx * (0.5 if front else -0.6), 0))
			flippers.append([pv, sx, front])


func poke() -> bool:
	if cool > 0.0:
		return false
	cool = 2.2
	spin = 1.0
	Sfx.hum()
	return true


func step(d: float) -> void:
	t += d
	cool = maxf(0.0, cool - d)
	ang -= d * 0.1
	var p := Vector3(cos(ang) * orbit_r, height + sin(t * 0.6) * 0.1, sin(ang) * orbit_r * 0.9)
	var dir := p - position
	position = p
	if dir.length() > 0.0001:
		rotation.y = atan2(-dir.x, -dir.z)
	if spin > 0.0:
		spin = maxf(0.0, spin - d * 0.7)
		body.rotation.y = ease(1.0 - spin, -2.0) * TAU
		body.position.y = sin((1.0 - spin) * PI) * 0.5
	else:
		body.rotation.y = 0.0
		body.position.y = 0.0
	var paddle := 2.2 if spin > 0.0 else 1.2
	for f in flippers:
		var ph: float = t * paddle * TAU * 0.3 + (0.0 if f[2] else PI)
		f[0].rotation.y = -f[1] * sin(ph) * 0.45
		f[0].rotation.z = f[1] * cos(ph) * 0.2
	head.position.z = -0.72 + sin(t * 1.3) * 0.04
