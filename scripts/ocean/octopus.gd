extends Node3D
## 문어: 바닥에 앉아 다리 8개를 하늘하늘. 만지면 폴짝 + 몸 색이 바뀜

const Parts := preload("res://scripts/ocean/parts.gd")
const COLORS := [Color(1.0, 0.42, 0.5), Color(1.0, 0.62, 0.25), Color(0.7, 0.45, 1.0), Color(0.25, 0.8, 0.75)]

var kind := "octopus"
var hit_px := 110.0
var fx_color := Color(1.0, 0.6, 0.7)
var t := 0.0
var cool := 0.0
var hop := 0.0
var color_i := 0
var skin: StandardMaterial3D
var body: Node3D
var legs := []  # [ [MeshInstance3D x5], ... ]


func _ready() -> void:
	t = randf() * 10.0
	skin = Parts.mat(COLORS[0])
	body = Node3D.new()
	add_child(body)
	Parts.ball(body, Vector3(0, 0.38, 0.05), Vector3(0.95, 0.8, 1.05), skin)
	Parts.eyes(body, Vector3(0, 0.66, -0.3), 0.17, 0.2)
	var mouth := Parts.ball(body, Vector3(0, 0.5, -0.5), Vector3(0.1, 0.08, 0.06), Parts.dark())
	mouth.name = "mouth"
	for i in 8:
		var segs := []
		for k in 5:
			segs.append(Parts.ball(self, Vector3.ZERO, Vector3.ONE * (0.24 - k * 0.035), skin))
		legs.append(segs)


func poke() -> bool:
	if cool > 0.0:
		return false
	cool = 1.5
	hop = 1.0
	color_i = (color_i + 1) % COLORS.size()
	fx_color = COLORS[color_i].lightened(0.3)
	Sfx.boing(1.0)
	return true


func step(d: float) -> void:
	var excited := hop > 0.0
	t += d * (3.0 if excited else 1.0)
	cool = maxf(0.0, cool - d)
	hop = maxf(0.0, hop - d * 0.8)
	skin.albedo_color = skin.albedo_color.lerp(COLORS[color_i], minf(1.0, d * 3.0))
	var k := 1.0 - hop
	body.position.y = sin(k * PI) * 0.6 if excited else 0.0
	var breathe := 1.0 + sin(t * 1.6) * 0.04
	body.scale = Vector3(breathe, 1.0 / breathe, breathe)
	for i in 8:
		var a := i * TAU / 8.0 + PI / 8.0
		var dir := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-dir.z, 0, dir.x)
		var segs: Array = legs[i]
		for j in segs.size():
			var r := 0.36 + j * 0.17
			var wave := sin(t * 2.2 + j * 0.9 + i * 1.3) * 0.07 * j
			var lift := 0.12 + body.position.y * (1.0 - j * 0.18) + sin(t * 1.5 + i) * 0.03 * j
			segs[j].position = dir * r + side * wave + Vector3(0, lift, 0)
