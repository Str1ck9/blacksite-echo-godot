extends CharacterBody3D
## First-person player: movement, mouse look, flashlight, hitscan weapons.

const WEAPONS := {
	"wrench": {"name": "KNIFE", "dmg": 55.0, "rate": 0.5, "melee": true, "range": 2.8, "pellets": 1,
		"spread": 0.0, "mag": 0, "max": 0, "reload": 0.0, "auto": false, "kick": 0.03, "sfx": "swing"},
	"pistol": {"name": "PISTOL", "dmg": 30.0, "rate": 0.22, "melee": false, "range": 80.0, "pellets": 1,
		"spread": 0.008, "mag": 12, "max": 120, "reload": 1.1, "auto": false, "kick": 0.04, "sfx": "pistol"},
	"shotgun": {"name": "SHOTGUN", "dmg": 16.0, "rate": 0.8, "melee": false, "range": 35.0, "pellets": 9,
		"spread": 0.075, "mag": 6, "max": 42, "reload": 1.6, "auto": false, "kick": 0.1, "sfx": "shotgun"},
	"rifle": {"name": "RIFLE", "dmg": 65.0, "rate": 0.6, "melee": false, "range": 120.0, "pellets": 1,
		"spread": 0.0015, "mag": 8, "max": 64, "reload": 1.8, "auto": false, "kick": 0.08, "sfx": "rifle"},
	"smg": {"name": "MACHINE GUN", "dmg": 15.0, "rate": 0.065, "melee": false, "range": 60.0, "pellets": 1,
		"spread": 0.032, "mag": 50, "max": 300, "reload": 1.6, "auto": true, "kick": 0.02, "sfx": "smg"},
	"phaser": {"name": "PHASER", "dmg": 110.0, "rate": 0.0, "melee": false, "beam": true, "range": 45.0,
		"pellets": 1, "spread": 0.0, "mag": 100, "max": 0, "reload": 0.0, "auto": true, "kick": 0.0,
		"sfx": "phaser", "vm": 3.0},
}
const ORDER := ["wrench", "pistol", "shotgun", "rifle", "smg", "phaser"]
const BEAM_DRAIN := 26.0
const BEAM_REGEN := 14.0
const SENS := 0.0022
const EYE := 1.6

var main
var cam: Camera3D
var flashlight: SpotLight3D
var muzzle: OmniLight3D
var health := 100.0
var yaw := 0.0
var pitch := 0.0
var bob_t := 0.0
var shake := 0.0
var kick := 0.0
var keys := {}
var owned := {"wrench": true, "pistol": true, "shotgun": true, "rifle": true, "smg": true, "phaser": true}
var cur := "pistol"
var mag := {"wrench": 0, "pistol": 12, "shotgun": 6, "rifle": 8, "smg": 50, "phaser": 100}
var reserve := {"wrench": 0, "pistol": 36, "shotgun": 12, "rifle": 16, "smg": 100, "phaser": 0}
var energy := 100.0
var beaming := false
var beam_idle := 0.0
var beam_fx := 0.0
var beam_mesh: MeshInstance3D
var beam_light: OmniLight3D
var beam_snd: AudioStreamPlayer
var aiming := false
var force_beam := false  # screenshot mode
var cooldown := 0.0
var reload_t := 0.0
var fire_t := 0.0
var hurt_cd := 0.0
var dead := false
var god := false
var frozen := false


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1 | 2
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.875
	add_child(cs)
	cam = Camera3D.new()
	cam.position.y = EYE
	cam.fov = 80.0
	cam.near = 0.05
	add_child(cam)
	cam.current = true
	flashlight = SpotLight3D.new()
	flashlight.spot_range = 26.0
	flashlight.spot_angle = 27.0
	flashlight.spot_attenuation = 1.1
	flashlight.light_energy = 3.2
	flashlight.light_color = Color(1.0, 0.95, 0.85)
	flashlight.shadow_enabled = true
	flashlight.light_volumetric_fog_energy = 0.5
	flashlight.position = Vector3(0.3, -0.25, 0.0)
	cam.add_child(flashlight)
	muzzle = OmniLight3D.new()
	muzzle.light_color = Color(1.0, 0.7, 0.35)
	muzzle.light_energy = 0.0
	muzzle.omni_range = 8.0
	muzzle.position = Vector3(0.1, -0.25, -0.9)
	cam.add_child(muzzle)
	beam_mesh = MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.03
	bm.bottom_radius = 0.03
	bm.height = 1.0
	bm.radial_segments = 8
	bm.rings = 1
	bm.material = main.glow_mat(Color(1.0, 0.85, 0.6), 6.0)
	beam_mesh.mesh = bm
	# Outer orange halo around the hot core.
	var halo := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.09
	hm.bottom_radius = 0.09
	hm.height = 1.0
	hm.radial_segments = 10
	hm.rings = 1
	var hmat: StandardMaterial3D = main.glow_mat(Color(1.0, 0.35, 0.05), 3.5)
	hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hmat.albedo_color.a = 0.55
	hmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	hm.material = hmat
	halo.mesh = hm
	beam_mesh.add_child(halo)
	beam_mesh.visible = false
	main.add_child.call_deferred(beam_mesh)
	beam_light = OmniLight3D.new()
	beam_light.light_color = Color(1.0, 0.5, 0.15)
	beam_light.omni_range = 5.0
	beam_light.light_energy = 0.0
	main.add_child.call_deferred(beam_light)
	beam_snd = AudioStreamPlayer.new()
	var ph := main.sfx_stream("phaser") as AudioStreamWAV
	if ph:
		ph.loop_mode = AudioStreamWAV.LOOP_FORWARD
		ph.loop_end = int(ph.get_length() * ph.mix_rate)
	beam_snd.stream = ph
	beam_snd.volume_db = -6.0
	add_child(beam_snd)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
			and not dead and not frozen:
		var sens := SENS * (0.4 if aiming else 1.0)
		yaw -= event.relative.x * sens
		pitch = clamp(pitch - event.relative.y * sens, -1.4, 1.4)


func _physics_process(delta: float) -> void:
	var input := Vector2.ZERO
	var crouch := false
	var sprint := false
	if not dead and not frozen:
		input = Input.get_vector("left", "right", "forward", "back")
		yaw += (Input.get_action_strength("turn_left") - Input.get_action_strength("turn_right")) * 2.6 * delta
		crouch = Input.is_action_pressed("crouch")
		sprint = Input.is_action_pressed("sprint") and input.y < 0.0 and not crouch
	rotation.y = yaw
	if not is_on_floor():
		velocity.y -= 20.0 * delta
	var speed := 2.6 if crouch else (8.5 if sprint else 5.5)
	var wish := (transform.basis * Vector3(input.x, 0, input.y)).normalized() * speed
	var accel := 10.0 * speed if is_on_floor() else 2.0 * speed
	velocity.x = move_toward(velocity.x, wish.x, accel * delta)
	velocity.z = move_toward(velocity.z, wish.z, accel * delta)
	move_and_slide()

	var hv := Vector2(velocity.x, velocity.z).length()
	if hv > 0.5 and is_on_floor():
		bob_t += delta * hv * 1.4
	var eye := EYE - (0.6 if crouch else 0.0)
	if dead:
		eye = 0.35
	cam.position.y = lerp(cam.position.y, eye + sin(bob_t * 2.0) * 0.045 * min(hv / 5.5, 1.5), 12.0 * delta)
	aiming = cur == "rifle" and Input.is_action_pressed("aim") and not dead and not frozen
	cam.fov = lerp(cam.fov, 32.0 if aiming else 80.0, 14.0 * delta)
	cam.rotation.x = pitch + kick
	var roll := 0.6 if dead else -input.x * 0.025
	cam.rotation.z = lerp(cam.rotation.z, roll, 6.0 * delta)
	kick = lerp(kick, 0.0, 10.0 * delta)
	shake = max(shake - delta * 0.25, 0.0)
	cam.h_offset = randf_range(-1.0, 1.0) * shake
	cam.v_offset = randf_range(-1.0, 1.0) * shake
	muzzle.light_energy = move_toward(muzzle.light_energy, 0.0, delta * 80.0)
	if not beaming:
		muzzle.light_color = Color(1.0, 0.7, 0.35)


func _process(delta: float) -> void:
	cooldown -= delta
	fire_t -= delta
	hurt_cd -= delta
	if reload_t > 0.0:
		reload_t -= delta
		if reload_t <= 0.0:
			_finish_reload()
	var want_beam := false
	if not dead and not frozen and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var w: Dictionary = WEAPONS[cur]
		if w.get("beam", false):
			want_beam = Input.is_action_pressed("fire") and energy > (1.0 if beaming else 12.0)
		elif (w["auto"] and Input.is_action_pressed("fire")) or Input.is_action_just_pressed("fire"):
			fire()
		if Input.is_action_just_pressed("reload"):
			start_reload()
		for i in ORDER.size():
			if Input.is_action_just_pressed("w%d" % (i + 1)):
				switch(ORDER[i])
		if Input.is_action_just_pressed("use"):
			interact()
	_beam(delta, want_beam or force_beam)
	var bob := Vector2(cos(bob_t) * 16.0, abs(sin(bob_t)) * 14.0)
	var firing := fire_t > 0.0 or (beaming and int(Time.get_ticks_msec() / 60) % 2 == 0)
	main.hud.viewmodel(cur, firing, bob, reload_t > 0.0, kick, dead or aiming,
		float(WEAPONS[cur].get("vm", 4.8)))


func _beam(delta: float, on: bool) -> void:
	beaming = on
	if on:
		energy = max(energy - BEAM_DRAIN * delta, 0.0)
		beam_idle = 0.0
	else:
		beam_idle += delta
		if beam_idle > 0.6:
			energy = min(energy + BEAM_REGEN * delta, 100.0)
	mag["phaser"] = int(energy)
	if not on:
		beam_mesh.visible = false
		beam_light.light_energy = 0.0
		if beam_snd.playing:
			beam_snd.stop()
		return
	if not beam_snd.playing:
		beam_snd.play()
	var w: Dictionary = WEAPONS["phaser"]
	var b := cam.global_transform.basis
	var origin := cam.global_position
	var dir := -b.z
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * float(w["range"]))
	q.exclude = [get_rid()]
	q.collision_mask = 1 | 2
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	var end: Vector3 = origin + dir * float(w["range"]) if r.is_empty() else r["position"]
	var start := origin + b.x * 0.18 - b.y * 0.2 + dir * 0.7
	var length := start.distance_to(end)
	beam_mesh.visible = length > 0.2
	beam_mesh.global_position = (start + end) * 0.5
	if length > 0.2:
		beam_mesh.look_at(end, Vector3.UP if abs(dir.y) < 0.99 else Vector3.RIGHT)
		beam_mesh.rotate_object_local(Vector3.RIGHT, PI / 2.0)
		var pulse := 1.0 + 0.35 * sin(Time.get_ticks_msec() * 0.05)
		beam_mesh.scale = Vector3(pulse, length, pulse)
	beam_light.global_position = end - dir * 0.3
	beam_light.light_energy = 3.0
	muzzle.light_color = Color(1.0, 0.5, 0.15)
	muzzle.light_energy = 3.0
	shake = max(shake, 0.006)
	beam_fx -= delta
	var fx := beam_fx <= 0.0
	if fx:
		beam_fx = 0.09
		main.alert_noise(global_position, 22.0)
	if r.is_empty():
		return
	var c = r["collider"]
	if c.has_method("hit"):
		c.hit(float(w["dmg"]) * delta, r["position"], dir, fx)
		if fx:
			main.hud.hitmarker()
	elif fx:
		main.impact(r["position"], r["normal"], Color(1.0, 0.55, 0.15), 5)


func fire() -> void:
	if cooldown > 0.0 or reload_t > 0.0 or dead:
		return
	var w: Dictionary = WEAPONS[cur]
	if w.get("beam", false):
		return
	var melee: bool = w["melee"]
	if not melee:
		if mag[cur] <= 0:
			main.play_sfx("empty")
			cooldown = 0.25
			start_reload()
			return
		mag[cur] -= 1
	cooldown = w["rate"]
	fire_t = 0.22 if melee else 0.07
	kick += float(w["kick"])
	shake = max(shake, float(w["kick"]) * 0.5)
	main.play_sfx(w["sfx"], null, -3.0)
	if not melee:
		muzzle.light_energy = 7.0
	main.alert_noise(global_position, 5.0 if melee else 28.0)
	var space := get_world_3d().direct_space_state
	var origin := cam.global_position
	var b := cam.global_transform.basis
	var hit_enemy := false
	for i in int(w["pellets"]):
		var s: float = w["spread"]
		var dir := (-b.z + b.x * randf_range(-s, s) + b.y * randf_range(-s, s)).normalized()
		var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * float(w["range"]))
		q.exclude = [get_rid()]
		q.collision_mask = 1 | 2
		var r := space.intersect_ray(q)
		if not melee and i == 0:
			var end: Vector3 = r["position"] if not r.is_empty() else origin + dir * 40.0
			main.tracer(origin + b.x * 0.12 - b.y * 0.15 + dir * 0.6, end, Color(1.0, 0.8, 0.45))
		if r.is_empty():
			continue
		var c = r["collider"]
		if c.has_method("hit"):
			c.hit(float(w["dmg"]), r["position"], dir)
			hit_enemy = true
		else:
			main.impact(r["position"], r["normal"], Color(1.0, 0.75, 0.4), 4 if w["pellets"] > 1 else 8)
			if melee:
				main.play_sfx("clank", r["position"])
	if hit_enemy:
		main.hud.hitmarker()
	if not melee and mag[cur] == 0:
		start_reload()


func start_reload() -> void:
	var w: Dictionary = WEAPONS[cur]
	if w["melee"] or reload_t > 0.0 or mag[cur] >= int(w["mag"]) or reserve[cur] <= 0:
		return
	reload_t = w["reload"]
	main.play_sfx("reload")


func _finish_reload() -> void:
	var w: Dictionary = WEAPONS[cur]
	var take: int = mini(int(w["mag"]) - mag[cur], reserve[cur])
	mag[cur] += take
	reserve[cur] -= take


func switch(n: String, force := false) -> void:
	if force:
		give_weapon(n, true)
	if not owned.has(n) or n == cur:
		return
	_beam(0.0, false)
	cur = n
	reload_t = 0.0
	cooldown = 0.3
	main.play_sfx("switch")


func give_weapon(n: String, quiet := false) -> void:
	var w: Dictionary = WEAPONS[n]
	var first := not owned.has(n)
	owned[n] = true
	if first:
		mag[n] = int(w["mag"])
		if n == "phaser":
			energy = 100.0
	reserve[n] = mini(reserve[n] + int(w["mag"]) * 2, int(w["max"]))
	if first and not quiet:
		switch(n)


func add_ammo() -> void:
	for n in [["pistol", 24], ["shotgun", 8], ["rifle", 8], ["smg", 80]]:
		if owned.has(n[0]):
			reserve[n[0]] = mini(reserve[n[0]] + n[1], int(WEAPONS[n[0]]["max"]))


func interact() -> void:
	var q := PhysicsRayQueryParameters3D.create(cam.global_position,
		cam.global_position - cam.global_transform.basis.z * 3.2)
	q.exclude = [get_rid()]
	q.collision_mask = 1
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	if r.is_empty():
		return
	var c = r["collider"]
	if c.has_meta("terminal"):
		main.use_terminal(c)
	elif c.has_method("try_open"):
		c.try_open(self)


func take_damage(d: float, src: Vector3) -> void:
	if dead or god:
		return
	health -= d
	shake = max(shake, 0.05)
	main.hud.damage(d, src)
	if hurt_cd <= 0.0:
		main.play_sfx("hurt")
		hurt_cd = 0.35
	if health <= 0.0:
		health = 0.0
		dead = true
		main.on_player_dead()


func respawn(pos: Vector3, y: float) -> void:
	position = pos
	yaw = y
	pitch = 0.0
	health = 100.0
	velocity = Vector3.ZERO
	dead = false
	cam.rotation.z = 0.0
	energy = 100.0
	for n in owned:
		if n != "wrench" and n != "phaser":
			reserve[n] = maxi(reserve[n], int(WEAPONS[n]["mag"]) * 2)
