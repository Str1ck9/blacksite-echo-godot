extends CanvasLayer
## HUD: viewmodel, crosshair, health/ammo, messages, damage vignette, pause.

const W := 1600.0
const H := 900.0

var main
var vm: TextureRect
var vignette: ColorRect
var cross: Array = []
var health_l: Label
var ammo_l: Label
var weapon_l: Label
var keys_l: Label
var msg_l: Label
var obj_l: Label
var timer_l: Label
var big_l: Label
var sub_l: Label
var pause_l: Label
var hit_t := 0.0
var msg_t := 0.0
var dmg_a := 0.0
var paused := false
var minimap


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	vm = TextureRect.new()
	vm.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	vm.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vm.stretch_mode = TextureRect.STRETCH_SCALE
	vm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vm)
	vignette = ColorRect.new()
	vignette.color = Color(0.75, 0.0, 0.0, 0.0)
	vignette.size = Vector2(W, H)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vignette)
	for r in [Rect2(-14, -1, 9, 2), Rect2(5, -1, 9, 2), Rect2(-1, -14, 2, 9), Rect2(-1, 5, 2, 9)]:
		var c := ColorRect.new()
		c.position = Vector2(W / 2.0, H / 2.0) + r.position
		c.size = r.size
		c.color = Color(1, 1, 1, 0.85)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(c)
		cross.append(c)
	health_l = _label(44, Vector2(40, H - 86), Color(0.5, 1.0, 0.6))
	keys_l = _label(24, Vector2(40, H - 126), Color(1, 1, 1))
	weapon_l = _label(26, Vector2(W - 440, H - 128), Color(0.75, 0.85, 1.0), 400, HORIZONTAL_ALIGNMENT_RIGHT)
	ammo_l = _label(50, Vector2(W - 440, H - 92), Color(1.0, 0.85, 0.35), 400, HORIZONTAL_ALIGNMENT_RIGHT)
	obj_l = _label(24, Vector2(40, 28), Color(1.0, 0.85, 0.4))
	timer_l = _label(60, Vector2(0, 70), Color(1.0, 0.3, 0.2), W, HORIZONTAL_ALIGNMENT_CENTER)
	msg_l = _label(26, Vector2(150, 110), Color(0.85, 0.95, 1.0), W - 480, HORIZONTAL_ALIGNMENT_CENTER)
	msg_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	big_l = _label(88, Vector2(0, H * 0.3), Color(1.0, 0.3, 0.25), W, HORIZONTAL_ALIGNMENT_CENTER)
	sub_l = _label(30, Vector2(0, H * 0.3 + 120), Color(1, 1, 1), W, HORIZONTAL_ALIGNMENT_CENTER)
	pause_l = _label(48, Vector2(0, H * 0.4), Color(1, 1, 1), W, HORIZONTAL_ALIGNMENT_CENTER)
	pause_l.text = "PAUSED\n\nClick to resume   ·   Q to quit"
	pause_l.visible = false
	minimap = preload("res://scripts/minimap.gd").new()
	minimap.main = main
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(minimap)


func _label(sz: int, pos: Vector2, col: Color, width := 0.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.position = pos
	if width > 0.0:
		l.size = Vector2(width, 10)
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 10)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


func viewmodel(id: String, firing: bool, bob: Vector2, reloading: bool, kick: float, dead: bool, s := 4.8) -> void:
	vm.visible = not dead
	var t: Texture2D = main.tex("sprites/weapon_" + id + ("_fire" if firing else ""))
	if t == null:
		t = main.tex("sprites/weapon_" + id)
	if t == null:
		return
	vm.texture = t
	var sz := t.get_size() * s
	vm.size = sz
	vm.position = Vector2((W - sz.x) / 2.0 + bob.x + 40.0,
		H - sz.y + bob.y + (180.0 if reloading else 0.0) + kick * 700.0 + 10.0)


func message(text: String, dur := 4.0) -> void:
	msg_l.text = text
	msg_t = dur


func weapons_hint() -> void:
	var wl := _label(22, Vector2(40, H - 160), Color(0.8, 0.85, 0.95))
	wl.text = "1 Knife   2 Pistol   3 Shotgun   4 Rifle   5 Machine gun   6 Phaser"
	var tw := create_tween()
	tw.tween_interval(14.0)
	tw.tween_property(wl, "modulate:a", 0.0, 2.0)


func objective(text: String) -> void:
	obj_l.text = text


func timer(sec: float) -> void:
	timer_l.text = "" if sec < 0.0 else "SELF-DESTRUCT  %d:%02d" % [int(sec) / 60, int(sec) % 60]


func big(title: String, sub: String) -> void:
	big_l.text = title
	sub_l.text = sub


func hide_big() -> void:
	big_l.text = ""
	sub_l.text = ""


func damage(d: float, _src: Vector3) -> void:
	dmg_a = min(0.55, dmg_a + d / 35.0)


func hitmarker() -> void:
	hit_t = 0.12


func _process(delta: float) -> void:
	msg_t -= delta
	msg_l.modulate.a = clamp(msg_t, 0.0, 1.0)
	dmg_a = max(dmg_a - delta * 0.8, 0.0)
	vignette.color.a = dmg_a
	hit_t -= delta
	for c in cross:
		c.color = Color(1, 0.25, 0.2, 1) if hit_t > 0.0 else Color(1, 1, 1, 0.85)
	var p = main.player
	if p == null:
		return
	health_l.text = "+ %d" % int(ceil(p.health))
	health_l.add_theme_color_override("font_color",
		Color(0.5, 1.0, 0.6) if p.health > 50 else (Color(1, 0.8, 0.3) if p.health > 25 else Color(1, 0.3, 0.25)))
	var w: Dictionary = p.WEAPONS[p.cur]
	weapon_l.text = w["name"]
	if w["melee"]:
		ammo_l.text = ""
	elif w.get("beam", false):
		ammo_l.text = "ENERGY %d%%" % int(p.energy)
	elif p.reload_t > 0.0:
		ammo_l.text = "RELOADING"
	else:
		ammo_l.text = "%d / %d" % [p.mag[p.cur], p.reserve[p.cur]]
	var ks: Array = []
	for k in ["red", "blue", "yellow"]:
		if p.keys.has(k):
			ks.append(k.to_upper())
	keys_l.text = "" if ks.is_empty() else "KEYS: " + "  ".join(ks)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("map") and not paused:
		minimap.mode = (minimap.mode + 1) % 3
	elif event.is_action_pressed("pause"):
		_set_paused(not paused)
	elif paused and event is InputEventKey and event.pressed and event.keycode == KEY_Q:
		get_tree().quit()
	elif paused and event is InputEventMouseButton and event.pressed:
		_set_paused(false)
	elif not paused and event is InputEventMouseButton and event.pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not main.won:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _set_paused(v: bool) -> void:
	paused = v
	get_tree().paused = v
	pause_l.visible = v
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if v else Input.MOUSE_MODE_CAPTURED
