extends Node3D
## 꽃게: 모래 위를 옆으로 왔다 갔다. 만지면 폴짝 뛰며 집게를 딱딱

const Parts := preload("res://scripts/ocean/parts.gd")

var kind := "crab"
var hit_px := 95.0
var fx_color := Color(1.0, 0.55, 0.4)
var radius := 2.3
var base_ang := 0.8
var t := 0.0
var cool := 0.0
var snap := 0.0
var body: Node3D
var jaws := []  # [위턱, 아래턱] x 2
var legs := []


func _ready() -> void:
	t = randf() * 10.0
	var shell := Parts.mat(Color(0.95, 0.36, 0.26))
	var light := Parts.mat(Color(1.0, 0.6, 0.45))
	body = Node3D.new()
	add_child(body)
	Parts.ball(body, Vector3(0, 0.22, 0), Vector3(0.95, 0.42, 0.68), shell)
	# 눈자루 + 눈
	for sx in [-1.0, 1.0]:
		Parts.ball(body, Vector3(sx * 0.15, 0.42, -0.2), Vector3(0.07, 0.3, 0.07), shell)
	Parts.eyes(body, Vector3(0, 0.6, -0.22), 0.15, 0.17, false)
	Parts.ball(body, Vector3(0, 0.36, -0.33), Vector3(0.14, 0.05, 0.05), Parts.dark())
	# 집게팔 + 집게 (위아래 두 턱이 벌어졌다 닫힘)
	for sx in [-1.0, 1.0]:
		Parts.ball(body, Vector3(sx * 0.5, 0.22, -0.28), Vector3(0.18, 0.15, 0.34), shell, Vector3(0, -sx * 0.5, 0))
		var pivot := Node3D.new()
		pivot.position = Vector3(sx * 0.62, 0.26, -0.52)
		body.add_child(pivot)
		var a := Node3D.new()
		var b := Node3D.new()
		pivot.add_child(a)
		pivot.add_child(b)
		Parts.ball(a, Vector3(sx * 0.04, 0, -0.14), Vector3(0.24, 0.16, 0.32), shell)
		Parts.ball(b, Vector3(-sx * 0.06, -0.02, -0.12), Vector3(0.14, 0.12, 0.26), light)
		jaws.append([a, b, sx])
	# 다리 3쌍
	for sx in [-1.0, 1.0]:
		for i in 3:
			var lp := Node3D.new()
			lp.position = Vector3(sx * 0.4, 0.15, -0.05 + i * 0.16)
			body.add_child(lp)
			Parts.ball(lp, Vector3(sx * 0.18, -0.05, 0), Vector3(0.36, 0.06, 0.07), shell, Vector3(0, -sx * (0.3 - i * 0.3), -sx * 0.4))
			legs.append([lp, sx, i])


func poke() -> bool:
	if cool > 0.0:
		return false
	cool = 1.6
	snap = 1.0
	Sfx.click()
	return true


func step(d: float) -> void:
	t += d
	cool = maxf(0.0, cool - d)
	snap = maxf(0.0, snap - d * 0.9)
	# 옆걸음: 원호를 따라 왔다 갔다, 몸은 항상 테이블 가운데를 바라봄
	var ang := base_ang + sin(t * 0.35) * 0.6
	var walking := cos(t * 0.35)
	position = Vector3(cos(ang) * radius, 0.12, sin(ang) * radius)
	rotation.y = atan2(position.x, position.z)
	var k := 1.0 - snap
	body.position.y = absf(sin(k * PI * 2.0)) * 0.35 if snap > 0.0 else absf(sin(t * 8.0)) * 0.03 * absf(walking)
	for j in jaws:
		var open := (0.25 + absf(sin(k * PI * 6.0)) * 0.5) if snap > 0.0 else (0.15 + sin(t * 1.3) * 0.08)
		j[0].rotation.y = j[2] * open
		j[1].rotation.y = -j[2] * open
	for l in legs:
		l[0].rotation.z = sin(t * 9.0 + l[2] * 1.8 + l[1]) * 0.25 * absf(walking)
