extends AnimatableBody3D
## Sliding security door. Unlocked doors open on approach; locked ones need a
## keycard (press E) or an override from a nearby terminal.

var main
var cell := Vector2i.ZERO
var locked := false
var keycard := ""
var tag := ""
var is_open := false
var light: OmniLight3D


func _ready() -> void:
	var C: float = main.CELL
	var H: float = main.WALL_H
	var across_x: bool = main.is_wall(cell.x - 1, cell.y) and main.is_wall(cell.x + 1, cell.y)
	var size := Vector3(C, H, 0.3) if across_x else Vector3(0.3, H, C)
	position = Vector3((cell.x + 0.5) * C, H / 2.0, (cell.y + 0.5) * C)
	collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var tname := "textures/door" if keycard == "" else "textures/door_" + keycard
	mi.material_override = main.mat(main.tex(tname), Vector3(3, 2, 1))
	add_child(mi)
	light = OmniLight3D.new()
	light.omni_range = 3.5
	light.light_energy = 1.4
	light.position.y = H / 2.0 - 0.25
	light.light_color = _status_color()
	add_child(light)


func _status_color() -> Color:
	if is_open or not locked:
		return Color(0.3, 1.0, 0.4)
	if keycard != "":
		return main.KEY_COLORS.get(keycard, Color(1, 0.5, 0.1))
	return Color(1.0, 0.45, 0.1)


func open() -> void:
	if is_open:
		return
	is_open = true
	locked = false
	main.astar.set_point_solid(cell, false)
	main.play_sfx("door", global_position)
	light.light_color = _status_color()
	var tw := create_tween()
	tw.tween_property(self, "position:y", position.y + main.WALL_H - 0.12, 1.1) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)


func try_open(p) -> void:
	if is_open:
		return
	if not locked:
		open()
		return
	if keycard != "":
		if p.keys.has(keycard):
			main.hud.message(keycard.to_upper() + " KEYCARD accepted", 2.0)
			open()
		else:
			main.hud.message("Requires " + keycard.to_upper() + " keycard", 2.5)
			main.play_sfx("deny")
	else:
		main.hud.message("LOCKED — override it from a nearby terminal", 2.5)
		main.play_sfx("deny")
