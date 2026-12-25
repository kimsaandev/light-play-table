extends Node2D
## 터치 반응용 반짝이/별/링 파티클 (테이블 좌표계)

var parts := []
var rings := []


func burst(pos: Vector2, col: Color, n := 18) -> void:
	for i in n:
		parts.append({
			p = pos,
			v = Vector2.from_angle(randf() * TAU) * randf_range(120.0, 380.0),
			life = 1.0,
			dur = randf_range(0.6, 1.1),
			c = col.lerp(Color.WHITE, randf() * 0.4),
			s = randf_range(8.0, 18.0),
			star = randf() < 0.6,
			rot = randf() * TAU,
		})
	rings.append({p = pos, t = 0.0, c = col})


func _process(d: float) -> void:
	for q in parts:
		q.p += q.v * d
		q.v *= pow(0.08, d)
		q.life -= d / q.dur
		q.rot += d * 4.0
	parts = parts.filter(func(q): return q.life > 0.0)
	for r in rings:
		r.t += d
	rings = rings.filter(func(r): return r.t < 0.6)
	queue_redraw()


func _draw() -> void:
	for r in rings:
		var k: float = r.t / 0.6
		var c: Color = r.c
		c.a = 1.0 - k
		draw_arc(r.p, 30.0 + 110.0 * k, 0.0, TAU, 48, c, 10.0 * (1.0 - k) + 1.0, true)
	for q in parts:
		var c: Color = q.c
		c.a = clampf(q.life * 1.5, 0.0, 1.0)
		var s: float = q.s * (0.5 + 0.5 * q.life)
		if q.star:
			draw_colored_polygon(star_pts(q.p, s, q.rot), c)
		else:
			draw_circle(q.p, s * 0.6, c)


static func star_pts(c: Vector2, r: float, rot: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var rr := r if i % 2 == 0 else r * 0.45
		pts.append(c + Vector2.from_angle(rot + i * TAU / 10.0) * rr)
	return pts
