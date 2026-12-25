extends Node3D
## 해파리: 반투명하게 빛나며 둥실둥실. 만지면 반짝 빛나며 위로 쑥

const Parts := preload("res://scripts/ocean/parts.gd")

var kind := "jelly"
var hit_px := 100.0
var tint := Color(1.0, 0.6, 0.85)
var fx_color := Color(1.0, 0.8, 0.95)
var t := 0.0
var cool := 0.0
var flash := 0.0
var vel := Vector3.ZERO
var goal := Vector3.ZERO
var bell_mat: StandardMaterial3D
var core_mat: StandardMaterial3D
var bell: Node3D
var frills := []


func _ready() -> void:
	t = randf() * 10.0
	fx_color = tint.lightened(0.4)
	bell_mat = Parts.mat(Color(tint.r, tint.g, tint.b, 0.55), 0.2, 0.6)
	core_mat = Parts.mat(tint.lightened(0.3), 0.2, 1.2)
	bell = Node3D.new()
	add_child(bell)
	Parts.ball(bell, Vector3(0, 0.05, 0), Vector3(0.4, 0.25, 0.4), core_mat)
	Parts.ball(bell, Vector3.ZERO, Vector3(0.9, 0.48, 0.9), bell_mat)
	Parts.eyes(bell, Vector3(0, 0.2, -0.16), 0.13, 0.13)
	for i in 10:
		var a := i * TAU / 10.0
		frills.append(Parts.ball(self, Vector3(cos(a) * 0.42, -0.12, sin(a) * 0.42), Vector3.ONE * 0.13, bell_mat))
	_new_goal()


func _new_goal() -> void:
	var a := randf() * TAU
	var r := randf_range(0.5, 3.0)
	goal = Vector3(cos(a) * r, randf_range(2.6, 3.2), sin(a) * r)


func poke() -> bool:
	if cool > 0.0:
		return false
	cool = 1.6
	flash = 1.0
	vel.y += 1.2
	Sfx.sparkle()
	return true


func step(d: float) -> void:
	t += d
	cool = maxf(0.0, cool - d)
	flash = maxf(0.0, flash - d * 0.8)
	if position.distance_to(goal) < 0.4:
		_new_goal()
	# 펄스에 맞춰 밀려가듯 이동
	var pulse := maxf(0.0, sin(t * 2.4))
	vel = vel.lerp((goal - position).normalized() * 0.35 * (0.3 + pulse), minf(1.0, d * 1.5))
	position += vel * d
	position.y = clampf(position.y, 2.4, 3.6)
	var s := sin(t * 2.4)
	bell.scale = Vector3(1.0 + s * 0.09, 1.0 - s * 0.12, 1.0 + s * 0.09) * (1.0 + flash * 0.25)
	for i in frills.size():
		var a := i * TAU / frills.size() + t * 0.3
		var rr := 0.42 + s * 0.05
		frills[i].position = Vector3(cos(a) * rr, -0.12 - absf(s) * 0.05, sin(a) * rr)
	bell_mat.emission_energy_multiplier = 0.6 + flash * 1.1
	core_mat.emission_energy_multiplier = 1.2 + flash * 1.8
