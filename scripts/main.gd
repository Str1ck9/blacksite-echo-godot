extends Node3D
## Builds the facility from level/level1.json at runtime and runs the level:
## lighting, doors, pickups, terminals, triggers, self-destruct and win/lose.

const CELL := 2.5
const WALL_H := 3.0
const PlayerScript = preload("res://scripts/player.gd")
const EnemyScript = preload("res://scripts/enemy.gd")
const DoorScript = preload("res://scripts/door.gd")
const HudScript = preload("res://scripts/hud.gd")

const WALL_FILES := {1: "wall_1", 2: "wall_2", 3: "wall_3", 4: "wall_4", 5: "wall_metal",
	6: "wall_concrete", 7: "wall_lab_tile", 8: "wall_rusted"}
const KEY_COLORS := {"red": Color(1.0, 0.2, 0.15), "blue": Color(0.25, 0.55, 1.0),
	"yellow": Color(1.0, 0.85, 0.2)}

var grid: Array = []
var gw := 0
var gh := 0
var level: Dictionary = {}
var player
var hud
var astar := AStarGrid2D.new()
var doors: Array = []
var pickups: Array = []
var terminals: Array = []
var revealed := PackedByteArray()
var enemies: Array = []
var fired := {}
var flicker: Array = []
var blinkers: Array = []
var tex_cache := {}
var sfx_cache := {}
var checkpoint := Vector3.ZERO
var checkpoint_yaw := 0.0
var won := false
var destruct := -1.0
var beep_t := 0.0
var kills := 0
var play_time := 0.0
var shot_dir := ""
var shot_frame := 0
var freeze_ai := false


func _ready() -> void:
	randomize()
	_setup_input()
	level = JSON.parse_string(FileAccess.get_file_as_string("res://level/level1.json"))
	grid = level["grid"]
	gh = grid.size()
	gw = (grid[0] as Array).size()
	_build_env()
	_build_level()
	_build_astar()
	revealed.resize(gw * gh)
	hud = HudScript.new()
	hud.main = self
	add_child(hud)
	_spawn_entities()
	_play_ambient()
	hud.objective("OBJECTIVE: Find the source of the signal")
	hud.weapons_hint()
	hud.message("WASD move  ·  Mouse look  ·  SPACE / Click fire  ·  Right-click scope  ·  E use  ·  R reload  ·  1-6 weapons  ·  M map", 9.0)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	shot_dir = OS.get_environment("BSE_SHOT")
	if shot_dir != "":
		freeze_ai = true
		player.god = true


# ─── Input ──────────────────────────────────────────────────────────

func _setup_input() -> void:
	_act("forward", [KEY_W, KEY_UP])
	_act("back", [KEY_S, KEY_DOWN])
	_act("left", [KEY_A])
	_act("right", [KEY_D])
	_act("turn_left", [KEY_LEFT])
	_act("turn_right", [KEY_RIGHT])
	_act("sprint", [KEY_SHIFT])
	_act("crouch", [KEY_CTRL, KEY_C])
	_act("fire", [KEY_SPACE], MOUSE_BUTTON_LEFT)
	_act("reload", [KEY_R])
	_act("use", [KEY_E, KEY_F])
	_act("w1", [KEY_1])
	_act("w2", [KEY_2])
	_act("w3", [KEY_3])
	_act("w4", [KEY_4])
	_act("w5", [KEY_5])
	_act("w6", [KEY_6])
	_act("aim", [], MOUSE_BUTTON_RIGHT)
	_act("map", [KEY_M])
	_act("pause", [KEY_ESCAPE])
	_act("restart", [KEY_ENTER, KEY_KP_ENTER])


func _act(n: String, keys: Array, mb: int = -1) -> void:
	if InputMap.has_action(n):
		return
	InputMap.add_action(n)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(n, e)
	if mb >= 0:
		var m := InputEventMouseButton.new()
		m.button_index = mb as MouseButton
		InputMap.action_add_event(n, m)


# ─── Resources ──────────────────────────────────────────────────────

func tex(name: String) -> Texture2D:
	if tex_cache.has(name):
		return tex_cache[name]
	var t: Texture2D = null
	var img := Image.load_from_file("res://assets/" + name + ".png")
	if img != null and not img.is_empty():
		t = ImageTexture.create_from_image(img)
	tex_cache[name] = t
	return t


func mat(t: Texture2D, uv := Vector3.ONE) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = t
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS_ANISOTROPIC
	m.roughness = 0.75
	m.metallic_specular = 0.35
	m.uv1_scale = uv
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func glow_mat(col: Color, energy := 4.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


func sfx_stream(name: String) -> AudioStream:
	if sfx_cache.has(name):
		return sfx_cache[name]
	var s: AudioStream = AudioStreamWAV.load_from_file("res://assets/sfx/" + name + ".wav")
	sfx_cache[name] = s
	return s


func play_sfx(name: String, at: Variant = null, vol := 0.0, pitch_var := 0.08) -> void:
	var s := sfx_stream(name)
	if s == null:
		return
	if at == null:
		var p := AudioStreamPlayer.new()
		p.stream = s
		p.volume_db = vol
		p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
		add_child(p)
		p.finished.connect(p.queue_free)
		p.play()
	else:
		var p3 := AudioStreamPlayer3D.new()
		p3.stream = s
		p3.volume_db = vol + 4.0
		p3.unit_size = 8.0
		p3.max_distance = 50.0
		p3.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
		add_child(p3)
		p3.global_position = at
		p3.finished.connect(p3.queue_free)
		p3.play()


func _play_ambient() -> void:
	var s := sfx_stream("ambient") as AudioStreamWAV
	if s == null:
		return
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_end = int(s.get_length() * s.mix_rate)
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = -8.0
	add_child(p)
	p.play()


# ─── World construction ─────────────────────────────────────────────

func _build_env() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.004, 0.006, 0.01)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.4, 0.47, 0.6)
	env.ambient_light_energy = 0.22
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.15
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 0.85
	env.ssao_enabled = true
	env.ssao_intensity = 2.2
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.035
	env.volumetric_fog_albedo = Color(0.55, 0.65, 0.8)
	env.volumetric_fog_length = 48.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func is_wall(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= gw or y >= gh:
		return true
	var v := int(grid[y][x])
	return v != 0 and v != 99


func is_open(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < gw and y < gh and int(grid[y][x]) == 0


func _build_level() -> void:
	var tools := {}
	var body := StaticBody3D.new()
	add_child(body)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for y in gh:
		for x in gw:
			var v := int(grid[y][x])
			if v == 0 or v == 99:
				continue
			var exposed := false
			for d in dirs:
				if is_wall(x + d.x, y + d.y):
					continue
				exposed = true
				if not tools.has(v):
					var st := SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					tools[v] = st
				_add_face(tools[v], x, y, d)
			if exposed:
				var cs := CollisionShape3D.new()
				var bs := BoxShape3D.new()
				bs.size = Vector3(CELL, WALL_H, CELL)
				cs.shape = bs
				cs.position = Vector3((x + 0.5) * CELL, WALL_H / 2.0, (y + 0.5) * CELL)
				body.add_child(cs)
	for v in tools:
		var mi := MeshInstance3D.new()
		mi.mesh = (tools[v] as SurfaceTool).commit()
		mi.material_override = mat(tex("textures/" + str(WALL_FILES.get(v, "wall_1"))))
		add_child(mi)

	# Floor and ceiling: one tile per cell.
	for is_ceiling in [false, true]:
		var pm := PlaneMesh.new()
		pm.size = Vector2(gw * CELL, gh * CELL)
		var mi2 := MeshInstance3D.new()
		mi2.mesh = pm
		mi2.position = Vector3(gw * CELL / 2.0, WALL_H if is_ceiling else 0.0, gh * CELL / 2.0)
		if is_ceiling:
			mi2.rotation_degrees.x = 180.0
		var fm := mat(tex("textures/ceiling" if is_ceiling else "textures/floor"), Vector3(gw, gh, 1))
		fm.albedo_color = Color(0.55, 0.57, 0.62) if is_ceiling else Color(0.8, 0.8, 0.85)
		fm.roughness = 0.9 if is_ceiling else 0.45
		mi2.material_override = fm
		add_child(mi2)
	var fb := StaticBody3D.new()
	var fc := CollisionShape3D.new()
	fc.shape = WorldBoundaryShape3D.new()
	fb.add_child(fc)
	add_child(fb)

	# Ceiling light fixtures on a loose grid; some flicker, a few are red emergency lights.
	for y in range(2, gh, 5):
		for x in range(2, gw, 5):
			if not is_open(x, y):
				continue
			var r := randf()
			var col := Color(0.75, 0.85, 1.0)
			var energy := 1.7
			if r < 0.12:
				col = Color(1.0, 0.18, 0.1)
				energy = 1.3
			ceiling_light(Vector3((x + 0.5) * CELL, WALL_H, (y + 0.5) * CELL), col, energy, r > 0.8)


func _add_face(st: SurfaceTool, x: int, y: int, d: Vector2i) -> void:
	var n := Vector3(d.x, 0, d.y)
	var c := Vector3((x + 0.5) * CELL, 0, (y + 0.5) * CELL) + n * (CELL / 2.0)
	var tvec := Vector3(-d.y, 0, d.x) * (CELL / 2.0)
	var a0 := c - tvec
	var b0 := c + tvec
	var a1 := a0 + Vector3(0, WALL_H, 0)
	var b1 := b0 + Vector3(0, WALL_H, 0)
	var verts := [[a0, Vector2(0, 1)], [b0, Vector2(1, 1)], [b1, Vector2(1, 0)],
		[a0, Vector2(0, 1)], [b1, Vector2(1, 0)], [a1, Vector2(0, 0)]]
	for vv in verts:
		st.set_normal(n)
		st.set_uv(vv[1])
		st.add_vertex(vv[0])


func ceiling_light(pos: Vector3, col: Color, energy: float, flick: bool) -> void:
	var l := OmniLight3D.new()
	l.position = pos - Vector3(0, 0.35, 0)
	l.light_color = col
	l.light_energy = energy
	l.omni_range = 8.5
	l.omni_attenuation = 1.3
	l.light_volumetric_fog_energy = 1.6
	add_child(l)
	var q := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.1, 0.06, 0.35)
	q.mesh = bm
	q.position = pos - Vector3(0, 0.03, 0)
	var m := glow_mat(col, 5.0)
	q.material_override = m
	add_child(q)
	if flick:
		flicker.append({"l": l, "m": m, "e": energy, "t": randf(), "on": true})


func _build_astar() -> void:
	astar.region = Rect2i(0, 0, gw, gh)
	astar.cell_size = Vector2(1, 1)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	for y in gh:
		for x in gw:
			if int(grid[y][x]) != 0:
				astar.set_point_solid(Vector2i(x, y), true)


func to_world(cx: float, cy: float, h := 0.0) -> Vector3:
	return Vector3(cx * CELL, h, cy * CELL)


func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(clampi(int(floor(p.x / CELL)), 0, gw - 1), clampi(int(floor(p.z / CELL)), 0, gh - 1))


func find_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var a := cell_of(from)
	var b := cell_of(to)
	if astar.is_point_solid(a) or astar.is_point_solid(b):
		return out
	var ids := astar.get_id_path(a, b, true)
	for i in range(1, ids.size()):
		out.append(Vector3((ids[i].x + 0.5) * CELL, 0, (ids[i].y + 0.5) * CELL))
	return out


# ─── Entities ───────────────────────────────────────────────────────

func _spawn_entities() -> void:
	for e in level["entities"]:
		var t: String = e["type"]
		var p := to_world(float(e["x"]), float(e["y"]))
		match t:
			"spawn_player":
				player = PlayerScript.new()
				player.main = self
				player.position = p + Vector3(0, 0.05, 0)
				var a := deg_to_rad(float(e.get("angle", 0)))
				player.yaw = atan2(-cos(a), -sin(a))
				add_child(player)
				checkpoint = player.position
				checkpoint_yaw = player.yaw
			"enemy_drone", "enemy_guard", "enemy_heavy":
				spawn_enemy(t.substr(6), p, false)
			"door":
				var d = DoorScript.new()
				d.main = self
				d.cell = Vector2i(int(e["x"]), int(e["y"]))
				d.locked = bool(e.get("locked", false))
				d.keycard = str(e.get("keycard", ""))
				d.tag = str(e.get("tag", ""))
				add_child(d)
				doors.append(d)
			"keycard_red", "keycard_blue", "keycard_yellow":
				_make_pickup("key", t.substr(8), p)
			"spawn_pistol", "spawn_shotgun", "spawn_smg", "spawn_rifle", "spawn_phaser":
				_make_pickup("weapon", t.substr(6), p)
			"ammo_box":
				_make_pickup("ammo", "", p)
			"health_station":
				_make_pickup("health", "", p)
			"terminal":
				_make_terminal(p, e)
			"camera", "alarm_panel":
				var l := OmniLight3D.new()
				l.light_color = Color(1, 0.1, 0.05)
				l.light_energy = 2.0
				l.omni_range = 4.0
				l.position = p + Vector3(0, WALL_H - 0.4, 0)
				add_child(l)
				blinkers.append(l)


func spawn_enemy(kind: String, p: Vector3, alerted: bool) -> void:
	var en = EnemyScript.new()
	en.main = self
	en.kind = kind
	en.position = p + Vector3(0, 0.05, 0)
	add_child(en)
	en.alert = alerted
	enemies.append(en)


func _make_pickup(kind: String, val: String, p: Vector3) -> void:
	var n := Node3D.new()
	n.position = p
	add_child(n)
	var col := Color(1, 1, 1)
	var img := "sprites/ammo_box"
	var label := ""
	match kind:
		"key":
			col = KEY_COLORS.get(val, col)
			img = "sprites/keycard_" + val
			label = val.to_upper() + " KEYCARD"
		"weapon":
			col = Color(1.0, 0.6, 0.2)
			label = (str(player.WEAPONS[val]["name"]) if player else val.to_upper()) + " AMMO"
		"ammo":
			col = Color(1.0, 0.85, 0.3)
		"health":
			col = Color(0.3, 1.0, 0.45)
			img = "sprites/medkit"
			label = "MEDICAL"
	var s := Sprite3D.new()
	s.texture = tex(img)
	s.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	if s.texture:
		s.pixel_size = 0.55 / max(s.texture.get_width(), s.texture.get_height())
	s.position.y = 0.55
	n.add_child(s)
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 1.0
	l.omni_range = 3.0
	l.position.y = 0.7
	n.add_child(l)
	if label != "":
		var lab := Label3D.new()
		lab.text = label
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.position.y = 1.15
		lab.font_size = 40
		lab.pixel_size = 0.004
		lab.modulate = col
		lab.outline_size = 10
		lab.no_depth_test = false
		n.add_child(lab)
	pickups.append({"node": n, "kind": kind, "val": val, "sprite": s})


func _collect(pk: Dictionary) -> bool:
	var kind: String = pk["kind"]
	var val: String = pk["val"]
	match kind:
		"key":
			player.keys[val] = true
			hud.message(val.to_upper() + " KEYCARD acquired", 3.0)
		"weapon":
			player.give_weapon(val, true)
			if val == "phaser":
				player.energy = 100.0
			hud.message(str(player.WEAPONS[val]["name"]) + " ammo  —  press %d" % (player.ORDER.find(val) + 1), 3.0)
		"ammo":
			player.add_ammo()
			hud.message("Ammunition", 1.5)
		"health":
			if player.health >= 100.0:
				return false
			player.health = 100.0
			hud.message("Health restored", 2.0)
	play_sfx("pickup")
	return true


func _make_terminal(p: Vector3, e: Dictionary) -> void:
	var body := StaticBody3D.new()
	body.position = p
	add_child(body)
	var size := Vector3(0.9, 1.25, 0.55)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position.y = size.y / 2.0
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position.y = size.y / 2.0
	mi.material_override = mat(tex("textures/wall_metal"), Vector3(3, 2, 1))
	body.add_child(mi)
	var scr := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(size.x + 0.02, 0.38, size.z + 0.02)
	scr.mesh = sm
	scr.position.y = 1.0
	var smat := glow_mat(Color(0.2, 0.85, 1.0), 2.5)
	scr.material_override = smat
	body.add_child(scr)
	var l := OmniLight3D.new()
	l.light_color = Color(0.2, 0.85, 1.0)
	l.light_energy = 1.4
	l.omni_range = 4.0
	l.position.y = 1.3
	body.add_child(l)
	var lab := Label3D.new()
	lab.text = "TERMINAL  [E]"
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.position.y = 1.65
	lab.font_size = 32
	lab.pixel_size = 0.004
	lab.modulate = Color(0.5, 0.95, 1.0)
	lab.outline_size = 8
	body.add_child(lab)
	terminals.append(body)
	body.set_meta("terminal", {"script": str(e.get("script", "")), "text": str(e.get("text", "")),
		"used": false, "mat": smat, "light": l, "pos": Vector2(float(e["x"]), float(e["y"]))})


func use_terminal(body: Node) -> void:
	var d: Dictionary = body.get_meta("terminal")
	var lines: Array = ["[TERMINAL] " + str(d["text"])]
	play_sfx("terminal")
	if not d["used"]:
		d["used"] = true
		(d["mat"] as StandardMaterial3D).emission = Color(0.3, 1.0, 0.45)
		(d["mat"] as StandardMaterial3D).albedo_color = Color(0.3, 1.0, 0.45)
		(d["light"] as OmniLight3D).light_color = Color(0.3, 1.0, 0.45)
		var tpos: Vector2 = d["pos"]
		for door in doors:
			if door.locked and door.keycard == "" and door.tag != "blast_door" \
					and (Vector2(door.cell) + Vector2(0.5, 0.5)).distance_to(tpos) <= 3.0:
				door.locked = false
				door.open()
				lines.append("DOOR OVERRIDE: " + door.tag.to_upper().replace("_", " "))
		if d["script"] == "terminal_comms_3":
			destruct = 300.0
			for door in doors:
				if door.tag == "blast_door":
					door.locked = false
					door.open()
			hud.objective("SELF-DESTRUCT ARMED — reach extraction (far south-east)")
			play_sfx("alarm")
	hud.message("\n".join(lines), 7.0)


func impact(pos: Vector3, normal: Vector3, col: Color, amount := 10) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = 0.5
	p.explosiveness = 1.0
	p.direction = normal
	p.spread = 50.0
	p.initial_velocity_min = 2.5
	p.initial_velocity_max = 6.5
	p.gravity = Vector3(0, -14, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.5
	var bm := BoxMesh.new()
	bm.size = Vector3(0.045, 0.045, 0.045)
	bm.material = glow_mat(col, 3.0)
	p.mesh = bm
	add_child(p)
	p.global_position = pos + normal * 0.05
	p.emitting = true
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 2.0
	l.omni_range = 2.5
	add_child(l)
	l.global_position = pos + normal * 0.25
	get_tree().create_timer(0.07).timeout.connect(l.queue_free)
	get_tree().create_timer(1.2).timeout.connect(p.queue_free)


func tracer(a: Vector3, b: Vector3, col: Color) -> void:
	var length := a.distance_to(b)
	if length < 0.3:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 0.025, length)
	bm.material = glow_mat(col, 6.0)
	mi.mesh = bm
	add_child(mi)
	mi.global_position = (a + b) * 0.5
	if abs((b - a).normalized().dot(Vector3.UP)) < 0.99:
		mi.look_at(b, Vector3.UP)
	get_tree().create_timer(0.05).timeout.connect(mi.queue_free)


func alert_noise(pos: Vector3, radius: float) -> void:
	for en in enemies:
		if not en.dead and en.global_position.distance_to(pos) < radius:
			en.alert = true


func on_enemy_killed(_en) -> void:
	kills += 1


func on_player_dead() -> void:
	hud.big("YOU DIED", "Press ENTER to respawn at the last checkpoint")
	play_sfx("death_human")


func _win(msg: String) -> void:
	won = true
	player.frozen = true
	destruct = -1.0
	hud.timer(-1.0)
	hud.big("EXTRACTION SECURED", "%s\nKills %d   ·   Time %d:%02d\n\nPress ENTER to play again" % [msg, kills, int(play_time) / 60, int(play_time) % 60])
	play_sfx("alert")


# ─── Per-frame ──────────────────────────────────────────────────────

func _process(delta: float) -> void:
	if not won:
		play_time += delta
	_update_lights(delta)
	if player == null:
		return
	var pp: Vector3 = player.global_position
	var pcell := cell_of(pp)
	for dy in range(-6, 7):
		for dx in range(-6, 7):
			var rx := pcell.x + dx
			var ry := pcell.y + dy
			if rx >= 0 and ry >= 0 and rx < gw and ry < gh and dx * dx + dy * dy <= 36:
				revealed[ry * gw + rx] = 1
	var now := Time.get_ticks_msec() * 0.001
	for pk in pickups.duplicate():
		var n: Node3D = pk["node"]
		(pk["sprite"] as Sprite3D).position.y = 0.55 + sin(now * 3.0 + n.position.x) * 0.08
		if not player.dead and Vector2(n.position.x - pp.x, n.position.z - pp.z).length() < 1.3:
			if _collect(pk):
				pickups.erase(pk)
				n.queue_free()
	for d in doors:
		if not d.is_open and not d.locked and d.global_position.distance_to(pp + Vector3(0, 1.5, 0)) < 3.3:
			d.open()
	if not player.dead and not won:
		_check_triggers()
	if destruct >= 0.0 and not won:
		destruct -= delta
		hud.timer(destruct)
		beep_t -= delta
		if beep_t <= 0.0:
			beep_t = 1.0 if destruct > 30.0 else 0.4
			play_sfx("beep", null, -6.0, 0.0)
		if destruct <= 0.0 and not player.dead:
			player.take_damage(1000.0, pp)
	if Input.is_action_just_pressed("restart"):
		if won:
			get_tree().reload_current_scene()
		elif player.dead:
			player.respawn(checkpoint, checkpoint_yaw)
			hud.hide_big()
			if destruct >= 0.0:
				destruct = max(destruct, 120.0)
	if shot_dir != "":
		_shots()


func _update_lights(delta: float) -> void:
	for f in flicker:
		f["t"] -= delta
		if f["t"] <= 0.0:
			f["on"] = not f["on"] if randf() < 0.8 else true
			f["t"] = randf_range(0.6, 3.0) if f["on"] else randf_range(0.03, 0.18)
			(f["l"] as OmniLight3D).light_energy = f["e"] if f["on"] else f["e"] * 0.05
			(f["m"] as StandardMaterial3D).emission_energy_multiplier = 5.0 if f["on"] else 0.2
	var blink_on := int(Time.get_ticks_msec() / 500) % 2 == 0
	for l in blinkers:
		(l as OmniLight3D).light_energy = 2.0 if blink_on else 0.0


func _check_triggers() -> void:
	var c := Vector2(player.global_position.x / CELL, player.global_position.z / CELL)
	var trs: Array = level.get("triggers", [])
	for i in trs.size():
		if fired.has(i):
			continue
		var t: Dictionary = trs[i]
		if c.distance_to(Vector2(float(t["x"]), float(t["y"]))) > float(t.get("radius", 2.0)):
			continue
		fired[i] = true
		match str(t["type"]):
			"trigger_message":
				hud.message(str(t["message"]), 6.0)
			"checkpoint":
				checkpoint = player.global_position
				checkpoint_yaw = player.yaw
				hud.message("CHECKPOINT — " + str(t.get("tag", "")).to_upper().replace("_", " "), 3.0)
				play_sfx("terminal")
			"spawn_enemies":
				for k in t["enemies"]:
					spawn_enemy(str(k), _free_spot_near(float(t["x"]), float(t["y"])), true)
				hud.message("HOSTILES INBOUND", 2.5)
				play_sfx("alarm")
			"trigger_level_complete":
				_win(str(t.get("message", "")))


func _free_spot_near(cx: float, cy: float) -> Vector3:
	for _i in 40:
		var x := int(cx) + randi_range(-3, 3)
		var y := int(cy) + randi_range(-3, 3)
		if is_open(x, y) and Vector2(x + 0.5 - cx, y + 0.5 - cy).length() > 1.2:
			return to_world(x + 0.5, y + 0.5)
	return to_world(cx, cy)


# ─── Screenshot mode (BSE_SHOT=<dir>) ───────────────────────────────

func _shots() -> void:
	shot_frame += 1
	var poses := [-1, 5, 8, 0, 1]
	var k := shot_frame / 90
	var sub := shot_frame % 90
	if k >= poses.size():
		get_tree().quit()
		return
	if sub == 1 and poses[k] >= 0 and poses[k] < enemies.size():
		var en = enemies[poses[k]]
		var ec := cell_of(en.global_position)
		for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
			if is_open(ec.x + d.x, ec.y + d.y) and is_open(ec.x + 2 * d.x, ec.y + 2 * d.y):
				player.position = Vector3((ec.x + 2 * d.x + 0.5) * CELL, 0.05, (ec.y + 2 * d.y + 0.5) * CELL)
				var f: Vector3 = (en.global_position - player.position).normalized()
				player.yaw = atan2(-f.x, -f.z)
				player.pitch = 0.05
				break
		if k == 2:
			player.switch("shotgun", true)
		if k == 3:
			player.switch("rifle", true)
		if k == 4:
			player.switch("phaser", true)
	if sub == 76 and k >= 2 and k != 4:
		player.cooldown = 0.0
		player.fire()
	player.force_beam = k == 4 and sub >= 50
	if sub == 80:
		DirAccess.make_dir_recursive_absolute(shot_dir)
		get_viewport().get_texture().get_image().save_png(shot_dir + "/shot_%d.png" % k)
