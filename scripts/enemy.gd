extends CharacterBody3D
## Billboarded sprite enemy with line-of-sight, grid A* pathing and attacks.

const STATS := {
	"drone": {"hp": 45.0, "speed": 4.2, "range": 16.0, "dmg": 6.0, "rate": 1.2, "acc": 0.6, "h": 1.0,
		"fly": 1.7, "keep": 7.0, "radius": 0.4, "sheet": "sprites/enemy_drone",
		"glow": Color(0.3, 0.9, 1.0), "sfx": "zap", "tracer": Color(0.3, 0.9, 1.0)},
	"guard": {"hp": 80.0, "speed": 3.4, "range": 18.0, "dmg": 9.0, "rate": 1.0, "acc": 0.5, "h": 1.95,
		"fly": 0.0, "keep": 8.0, "radius": 0.4, "sheet": "sprites/enemy_guard",
		"glow": Color(0, 0, 0), "sfx": "enemy_shot", "tracer": Color(1.0, 0.75, 0.35)},
	"heavy": {"hp": 350.0, "speed": 2.7, "range": 2.9, "dmg": 26.0, "rate": 1.3, "acc": 1.0, "h": 2.7,
		"fly": 0.0, "keep": 1.9, "radius": 0.65, "sheet": "sprites/enemy_heavy",
		"glow": Color(1.0, 0.5, 0.1), "sfx": "smash", "tracer": Color(0, 0, 0)},
}

var main
var kind := "guard"
var st: Dictionary
var hp := 1.0
var sprite: Sprite3D
var glow: OmniLight3D
var flash: OmniLight3D
var alert := false
var was_alert := false
var dead := false
var anim_t := 0.0
var attack_t := 0.0
var hurt_t := 0.0
var cd := 1.0
var path := PackedVector3Array()
var repath := 0.0
var t := 0.0
var death_t := 0.0
var base_y := 0.0


func _ready() -> void:
	st = STATS[kind]
	hp = st["hp"]
	t = randf() * 10.0
	cd = randf_range(0.5, 1.5)
	collision_layer = 2
	collision_mask = 1 | 2 | 4
	var fly: float = st["fly"]
	var h: float = st["h"]
	if fly > 0.0:
		motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = st["radius"]
	cap.height = max(h, cap.radius * 2.0 + 0.1)
	cs.shape = cap
	cs.position.y = fly + cap.height / 2.0 if fly == 0.0 else fly
	add_child(cs)
	sprite = Sprite3D.new()
	sprite.texture = main.tex(st["sheet"])
	sprite.hframes = 8
	sprite.vframes = 4
	sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.shaded = false
	sprite.modulate = Color(0.85, 0.85, 0.9)
	sprite.pixel_size = h / 60.0
	base_y = 30.0 * sprite.pixel_size + (fly - h * 0.5 if fly > 0.0 else 0.0)
	sprite.position.y = base_y
	add_child(sprite)
	var gc: Color = st["glow"]
	if gc.r + gc.g + gc.b > 0.0:
		glow = OmniLight3D.new()
		glow.light_color = gc
		glow.light_energy = 1.3
		glow.omni_range = 3.5
		glow.position.y = fly if fly > 0.0 else h * 0.85
		add_child(glow)
	flash = OmniLight3D.new()
	flash.light_color = Color(1.0, 0.7, 0.35) if kind == "guard" else gc
	flash.light_energy = 0.0
	flash.omni_range = 6.0
	flash.position = Vector3(0, fly if fly > 0.0 else h * 0.7, 0)
	add_child(flash)


func _eye() -> Vector3:
	var fly: float = st["fly"]
	return global_position + Vector3(0, fly if fly > 0.0 else float(st["h"]) * 0.85, 0)


func _los() -> bool:
	var p = main.player
	var to: Vector3 = p.global_position + Vector3(0, 1.4, 0)
	var from := _eye()
	if from.distance_to(to) > 32.0:
		return false
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _physics_process(delta: float) -> void:
	t += delta
	anim_t += delta
	hurt_t -= delta
	attack_t -= delta
	cd -= delta
	repath -= delta
	flash.light_energy = move_toward(flash.light_energy, 0.0, delta * 60.0)
	if dead:
		_death(delta)
		return
	if main.freeze_ai:
		_animate(false)
		return
	var p = main.player
	var to_p: Vector3 = p.global_position - global_position
	to_p.y = 0.0
	var dist := to_p.length()
	var sees: bool = not p.dead and _los()
	if sees:
		alert = true
	if alert and not was_alert:
		was_alert = true
		main.play_sfx({"drone": "alert", "guard": "alert", "heavy": "roar"}[kind], global_position)
	var want := Vector3.ZERO
	var spd: float = st["speed"]
	if alert and not p.dead:
		var keep: float = st["keep"]
		if sees and dist <= keep:
			if kind != "heavy":
				want = to_p.normalized().cross(Vector3.UP) * sin(t * 1.3) * spd * 0.6
		else:
			if kind == "heavy" and sees and dist < 9.0:
				spd *= 1.9
			if sees and dist < 6.0:
				want = to_p.normalized() * spd
			else:
				if repath <= 0.0:
					path = main.find_path(global_position, p.global_position)
					repath = 0.45
				want = _follow() * spd
				if want == Vector3.ZERO and sees:
					want = to_p.normalized() * spd
		if sees and dist <= float(st["range"]) and cd <= 0.0:
			_attack(dist)
	velocity.x = move_toward(velocity.x, want.x, 25.0 * delta)
	velocity.z = move_toward(velocity.z, want.z, 25.0 * delta)
	if st["fly"] > 0.0:
		velocity.y = 0.0
		sprite.position.y = base_y + sin(t * 3.0) * 0.12
	elif not is_on_floor():
		velocity.y -= 20.0 * delta
	move_and_slide()
	_animate(Vector2(velocity.x, velocity.z).length() > 0.3)


func _follow() -> Vector3:
	while path.size() > 0 and Vector2(path[0].x - global_position.x, path[0].z - global_position.z).length() < 0.5:
		path.remove_at(0)
	if path.is_empty():
		return Vector3.ZERO
	var d := path[0] - global_position
	d.y = 0.0
	return d.normalized()


func _attack(dist: float) -> void:
	var p = main.player
	cd = float(st["rate"]) * randf_range(0.8, 1.25)
	attack_t = 0.35
	main.play_sfx(st["sfx"], global_position)
	if kind == "heavy":
		p.take_damage(float(st["dmg"]), global_position)
		p.shake = max(p.shake, 0.12)
		return
	flash.light_energy = 6.0
	var chance: float = float(st["acc"]) * clamp(1.25 - dist / float(st["range"]), 0.3, 1.0)
	if Vector2(p.velocity.x, p.velocity.z).length() > 6.0:
		chance *= 0.65
	var target: Vector3 = p.global_position + Vector3(0, 1.3, 0)
	if randf() < chance:
		p.take_damage(float(st["dmg"]) * randf_range(0.8, 1.2), global_position)
	else:
		target += Vector3(randf_range(-1.2, 1.2), randf_range(-0.6, 0.8), randf_range(-1.2, 1.2))
	main.tracer(_eye(), target, st["tracer"])


func _animate(moving: bool) -> void:
	var row := 0
	var fr := 0
	if hurt_t > 0.0:
		row = 2
		fr = int(anim_t * 10.0) % 3
	elif attack_t > 0.0:
		row = 1
		fr = clampi(int((0.35 - attack_t) / 0.35 * 3.0), 0, 2)
	elif moving or kind == "drone":
		fr = int(anim_t * (10.0 if kind == "drone" else 7.0)) % 8
	sprite.frame = row * 8 + fr
	sprite.modulate = Color(1.6, 0.6, 0.6) if hurt_t > 0.0 else Color(0.85, 0.85, 0.9)


func hit(dmg: float, pos: Vector3, dir: Vector3, fx := true) -> void:
	if dead:
		return
	hp -= dmg
	hurt_t = 0.13
	alert = true
	var organic := kind == "guard"
	if fx:
		main.impact(pos, -dir, Color(0.75, 0.04, 0.03) if organic else Color(1.0, 0.7, 0.25), 10)
		main.play_sfx("hit_flesh" if organic else "hit_metal", pos, -2.0)
		velocity += dir * (2.5 if kind != "heavy" else 0.4)
	if hp <= 0.0:
		_die()


func _die() -> void:
	dead = true
	death_t = 0.0
	collision_layer = 0
	collision_mask = 1
	main.on_enemy_killed(self)
	main.play_sfx("death_human" if kind == "guard" else "death_robot", global_position)
	if kind != "guard":
		main.impact(_eye(), Vector3.UP, Color(1.0, 0.6, 0.2), 30)
	if glow:
		glow.queue_free()
		glow = null
	if st["fly"] > 0.0:
		var tw := create_tween()
		tw.tween_property(sprite, "position:y", 30.0 * sprite.pixel_size, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _death(delta: float) -> void:
	death_t += delta
	sprite.frame = 24 + mini(7, int(death_t * 11.0))
	sprite.modulate = Color(0.7, 0.7, 0.75)
	velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
	if st["fly"] == 0.0 and not is_on_floor():
		velocity.y -= 20.0 * delta
	move_and_slide()
	if death_t > 1.0:
		set_physics_process(false)
