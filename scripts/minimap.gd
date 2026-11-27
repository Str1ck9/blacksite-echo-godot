extends Control
## Fog-of-war map. Mode 0: corner minimap, 1: full-screen map, 2: hidden (M cycles).

const WALL := Color(0.55, 0.6, 0.72)
const FLOOR := Color(0.13, 0.16, 0.2)

var main
var mode := 0


func _process(_delta: float) -> void:
	visible = mode != 2
	if mode == 0:
		position = Vector2(1600 - 300, 60)
		size = Vector2(270, 270)
	else:
		position = Vector2(200, 60)
		size = Vector2(1200, 780)
	if visible:
		queue_redraw()


func _draw() -> void:
	var m = main
	var p = m.player
	if p == null:
		return
	var pc := Vector2(p.global_position.x / m.CELL, p.global_position.z / m.CELL)
	var cs: float
	var origin: Vector2
	if mode == 1:
		cs = min(size.x / m.gw, size.y / m.gh)
		origin = (size - Vector2(m.gw, m.gh) * cs) / 2.0
	else:
		cs = 9.0
		origin = size / 2.0 - pc * cs
	var bounds := Rect2(Vector2.ZERO, size)
	draw_rect(bounds, Color(0, 0, 0, 0.65))
	var x0 := 0
	var x1: int = m.gw
	var y0 := 0
	var y1: int = m.gh
	if mode == 0:
		x0 = maxi(0, int(pc.x) - 16)
		x1 = mini(m.gw, int(pc.x) + 17)
		y0 = maxi(0, int(pc.y) - 16)
		y1 = mini(m.gh, int(pc.y) + 17)
	for y in range(y0, y1):
		for x in range(x0, x1):
			if m.revealed[y * m.gw + x] == 0:
				continue
			var r := Rect2(origin + Vector2(x, y) * cs, Vector2(cs, cs))
			if not bounds.encloses(r):
				continue
			var v := int(m.grid[y][x])
			draw_rect(r, FLOOR if v == 0 or v == 99 else WALL)
	for d in m.doors:
		if m.revealed[d.cell.y * m.gw + d.cell.x] == 0:
			continue
		var r := Rect2(origin + Vector2(d.cell) * cs, Vector2(cs, cs))
		if bounds.encloses(r):
			draw_rect(r, d.light.light_color)
	for pk in m.pickups:
		_dot(pk["node"].global_position, origin, cs, bounds, _pickup_color(pk), 0.3)
	for t in m.terminals:
		_dot(t.global_position, origin, cs, bounds, Color(0.2, 0.85, 1.0), 0.32)
	for en in m.enemies:
		if not en.dead and en.global_position.distance_to(p.global_position) < 16.0:
			_dot(en.global_position, origin, cs, bounds, Color(1, 0.2, 0.15), 0.35)
	# Player arrow.
	var c := origin + pc * cs
	var f := Vector2(-sin(p.yaw), -cos(p.yaw))
	var side := Vector2(-f.y, f.x)
	var s: float = maxf(cs * 0.9, 7.0)
	draw_colored_polygon(PackedVector2Array([c + f * s, c - f * s * 0.6 + side * s * 0.6,
		c - f * s * 0.6 - side * s * 0.6]), Color(1, 1, 0.4))
	draw_rect(bounds, Color(0.6, 0.75, 0.9, 0.8), false, 2.0)


func _dot(wp: Vector3, origin: Vector2, cs: float, bounds: Rect2, col: Color, rad: float) -> void:
	var cell := Vector2i(int(wp.x / main.CELL), int(wp.z / main.CELL))
	if main.revealed[cell.y * main.gw + cell.x] == 0:
		return
	var c: Vector2 = origin + Vector2(wp.x, wp.z) / float(main.CELL) * cs
	if bounds.has_point(c):
		draw_circle(c, maxf(cs * rad, 3.0), col)


func _pickup_color(pk: Dictionary) -> Color:
	match pk["kind"]:
		"key":
			return main.KEY_COLORS.get(pk["val"], Color.WHITE)
		"health":
			return Color(0.3, 1.0, 0.45)
		"weapon":
			return Color(1.0, 0.6, 0.2)
	return Color(1.0, 0.85, 0.3)
