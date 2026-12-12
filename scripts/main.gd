extends Node3D
## Baut die Welt auf und führt die Spielschleife aus:
## graben, hochklettern, verkaufen, an der Werkbank aufrüsten, wieder runter.

const ShaftScript := preload("res://scripts/shaft.gd")
const PlayerScript := preload("res://scripts/player.gd")
const HudScript := preload("res://scripts/hud.gd")
const WorkbenchScript := preload("res://scripts/workbench_ui.gd")
const DialogScript := preload("res://scripts/dialog_ui.gd")
const GaugeScript := preload("res://scripts/gauge.gd")
const MenuScript := preload("res://scripts/menu.gd")
const Look := preload("res://scripts/look.gd")
const Craft := preload("res://scripts/craft.gd")
const Paper := preload("res://scripts/paper.gd")
const TAFEL_POS := Vector3(0.0, 0.0, -3.8)

const BENCH_POS := Vector3(4.6, 0.0, 2.6)
const CONTAINER_POS := Vector3(-3.8, 0.0, 2.2)
const BOARD_POS := Vector3(3.6, 0.0, -2.8)
const HILL_POS := Vector3(-22.0, 0.0, -2.0)   # Aushubberg, wächst mit der Tiefe
const SHIRTS := ["#3c8dde", "#e0533d", "#46b06a", "#f2b632", "#a05cc9", "#e07ab0"]
const COOLDOWN := [0.24, 0.26, 0.32, 0.1]   # Pause zwischen zwei Schlägen je Werkzeug

# Ohne festen Typ, damit die eigenen Eigenschaften der Skripte (state, cam, refresh …) erreichbar sind
var shaft
var player
var hud
var bench_ui
var sun: DirectionalLight3D
var env: Environment
var dirt: CPUParticles3D
var sparks: CPUParticles3D
var gold_disc: MeshInstance3D
var gold_mat: StandardMaterial3D

var cooldown := 0.0
var warned := 0
var save_timer := 0.0
var clock := 0.0            # Spielzeit in Sekunden, für Takt und Goldader

# Takt: wer im Rhythmus gräbt, gräbt schneller (bis ×2,5)
var combo := 0
var last_hit := -10.0
var combo_level := 0
# Tiefenbonus: Zeit unten in diesem Gang
var under_t := 0.0
var last_bonus_step := 0
# Goldader: taucht ab und zu in der Sohle auf
var gold_until := -1.0
var gold_timer := 45.0
# Klumpen, die in der Sohle liegen: {"node": Node3D, "F": Fundstück}
var finds: Array = []
var reveal_queue: Array = []
var revealing := false
# Helfer und Garten
var kids: Node3D
var mole_acc := 0.0
var pile: MeshInstance3D
var board_label: Label3D
var hill_sign: Node3D
var hill_obstacle: Array = []
var quest_timer := 0.0
# Begegnungen
var dialog
var actors: Dictionary = {}     # Figur -> {"node": Node3D, "bang": Label3D, "head": Node3D}
var old_mole: Node3D
# Fortschritt und Atmosphäre
var tafel_gauge
var menu
var menu_cam: Camera3D
# Gartenleben
var gnomes: Array = []          # sichtbare Gartenzwerge
var laundry: Node3D
var newspaper: Node3D
var small_talk := 0
const GNOMES := [["angel", "#3c6fa8"], ["schaufel", "#5f8a3c"], ["fernglas", "#a8542f"], ["sonne", "#7a4f94"], ["helm", "#d98a1f"],
	["laterne", "#3c6fa8"], ["schaufel", "#a8542f"], ["fernglas", "#5f8a3c"], ["helm", "#7a4f94"], ["sonne", "#3c6fa8"], ["laterne", "#a8542f"], ["angel", "#5f8a3c"]]
var ambient_acc := 3.0
# Erdbrocken mit Physik und Seilwinde
var floor_body: StaticBody3D
var chunks: Array = []
var chunk_mats: Dictionary = {}
var winch: Node3D
var winch_rope: MeshInstance3D
var winch_bucket: Node3D
var winch_phase := 0.0


func _ready() -> void:
	Paper.setup()
	_build_environment()
	player = PlayerScript.new()
	add_child(player)
	_build_garden()
	shaft = ShaftScript.new()
	add_child(shaft)
	_build_particles()
	hud = HudScript.new()
	add_child(hud)
	bench_ui = WorkbenchScript.new()
	add_child(bench_ui)

	player.dig_pressed.connect(_on_dig)
	player.use_pressed.connect(_on_use)
	player.arrived_surface.connect(_on_arrived_surface)
	player.descend_started.connect(_on_descend)
	bench_ui.closed.connect(_on_bench_closed)
	_build_gold_disc()
	_build_container_and_board()
	_build_floor_body()
	_build_winch()
	kids = Node3D.new()
	add_child(kids)
	player.obstacles.append_array([[BENCH_POS, 1.2], [CONTAINER_POS, 1.5], [BOARD_POS, 0.6]])
	dialog = DialogScript.new()
	add_child(dialog)
	dialog.finished.connect(_on_dialog_finished)
	_build_actors()
	_build_tafel()
	_build_garden_life()
	menu = MenuScript.new()
	add_child(menu)
	menu.closed.connect(_on_menu_closed)

	var loaded := Game.load_game() and Game.depth > 0.05
	if loaded:
		player.place_on_surface()
	Music.set_place(maxf(0.0, -player.position.y) if loaded else 0.0, 1.0)
	shaft.update_depth(Game.depth)
	_update_board()
	# Startbildschirm: das Spiel wartet, bis man auf Losgraben oder Weitergraben klickt
	hud.visible = false
	menu_cam.make_current()
	menu.open_start(loaded)


func _on_bench_closed() -> void:
	player.input_enabled = true
	hud.visible = true


func _on_menu_closed() -> void:
	hud.visible = true
	player.cam.make_current()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not bench_ui.visible:
		hud.visible = false
		menu.open_pause()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("mute"):
		Sfx.muted = not Sfx.muted
		AudioServer.set_bus_mute(0, Sfx.muted)   # auch die Musik
		Game.toast.emit("Ton aus" if Sfx.muted else "Ton an", "")


func _process(delta: float) -> void:
	cooldown -= delta
	clock += delta
	# Presslufthammer: gedrückt halten hämmert von selbst
	if Game.lv["tool"] == 3 and Input.is_action_pressed("dig") and Game.mouse_captured:
		_on_dig()

	_update_lamp(delta)
	shaft.update_depth(Game.depth)
	_update_light()
	Music.set_place(maxf(0.0, -player.position.y), Game.batt / Game.lamp_max())
	_update_bonus(delta)
	_update_gold(delta)
	_update_finds()
	if not Game.sonar.is_empty() and Game.depth >= float(Game.sonar["d"]):
		_sonar_reached()
	_update_helpers(delta)
	_update_winch(delta)
	_update_actors(delta)
	_update_garden_life()
	player.set_tool(Game.lv["tool"])
	player.set_bucket(Game.load_kg / Game.cap_kg(), Game.current_layer()["base"])
	floor_body.position.y = -Game.depth - 0.1
	player.climb_locked = dialog.active
	# Der alte Maulwurf meldet sich von selbst, unten im Loch
	if player.state == "bottom" and not dialog.active and not bench_ui.visible:
		var e: Dictionary = Game.pending_for("mole")
		if not e.is_empty():
			_show_old_mole()
			dialog.start(e)
	Game.check_milestones()
	quest_timer += delta
	if quest_timer > 0.5:
		quest_timer = 0.0
		Game.check_quests()
		_update_board()
		if player.state == "surface" or player.position.y > -25.0:
			tafel_gauge.queue_redraw()
	# Geräuschkulisse: oben Vögel, unten Tropfen
	ambient_acc -= delta
	if ambient_acc <= 0.0:
		ambient_acc = 4.0 + randf() * 6.0
		if player.position.y > -2.0:
			Sfx.play("chirp" if randf() < 0.65 else "chirp2", randf_range(0.95, 1.06), -6.0)
		else:
			Sfx.play("drip", randf_range(0.85, 1.2), -8.0)
	if clock - last_hit > 0.8:
		combo = 0
		combo_level = 0

	var zone := Game.return_zone(player.position.y, player.state == "surface" or player.position.y > -1.0)
	var p := _prompt(zone)
	var boosts := PackedStringArray()
	if Game.depth_bonus(under_t) > 1.0:
		boosts.append(tr("Tiefenbonus") + " " + Game.fmt_x(Game.depth_bonus(under_t)))
	if Game.streak > 0:
		boosts.append(tr("Serie %d %s") % [Game.streak, Game.fmt_x(Game.streak_mult())])
	if not Game.mod.is_empty():
		boosts.append(tr(Game.mod["name"]))
	var sonar_text := ""
	if not Game.sonar.is_empty():
		sonar_text = tr("Echolot: %s, noch %s") % [tr(Game.sonar_kind()["name"]), Game.fmt_len(maxf(0.0, float(Game.sonar["d"]) - Game.depth))]
	hud.refresh(zone, p[0], p[1], {
		"combo": combo, "combo_mult": _combo_mult(), "boosts": ", ".join(boosts),
		"sonar": sonar_text, "aim_find": _aimed_find() >= 0, "bag": Game.bag.size(),
		"quests": Game.quest_lines(), "helpers": Game.helper_rate(),
		"player_depth": maxf(0.0, -player.position.y), "show_player": player.state != "bottom",
	})

	save_timer += delta
	if save_timer > 5.0:
		save_timer = 0.0
		Game.save_game()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		Game.save_game()


# ---------- Graben ----------
func _on_dig() -> void:
	if cooldown > 0.0 or bench_ui.visible:
		return
	if dialog.active:
		cooldown = 0.2
		dialog.advance()
		return
	if player.state == "surface":
		cooldown = 1.0
		Game.toast.emit("Nicht den schönen Rasen! Mit F geht es die Leiter runter.", "")
		return
	if player.state != "bottom":
		return
	var aimed := _aimed_find()
	if aimed >= 0:
		cooldown = 0.15
		_collect(aimed)
		return
	var room := (Game.cap_kg() - Game.load_kg) / Game.KG_PER_M
	if room <= 0.000001:
		cooldown = 1.0
		Game.toast.emit("Der Eimer ist voll. Ab nach oben mit F!", "warn")
		return
	cooldown = COOLDOWN[Game.lv["tool"]]

	# Takt: Schläge innerhalb von 0,8 s bauen ihn auf
	if clock - last_hit < 0.8:
		combo += 2 if Game.mod_is("combo") else 1
	else:
		combo = 0
	last_hit = clock
	var mult := _combo_mult()
	Game.best_mult = maxf(Game.best_mult, mult)
	var level := 3 if mult >= 2.5 else (2 if mult >= 2.0 else (1 if mult >= 1.5 else 0))
	if level > combo_level:
		hud.show_takt_level(mult)
	combo_level = level

	var crit := randf() < (0.1 if Game.mod_is("crit") else 0.05)
	var gold := _gold_on()
	var power := 0.03 * Game.tier("tool") * mult * (5.0 if crit else 1.0) * (1.5 if Game.mod_is("soft") else 1.0)
	var r := Game.dig(power, room)
	Game.load_kg += r["kg"]
	Game.load_val += r["val"] * (5.0 if gold else 1.0)

	player.do_swing()
	player.shake = 0.05 if crit else 0.02
	var L := Game.current_layer()
	var at := _aim_point()
	dirt.global_position = at
	dirt.color = L["spot"]
	dirt.restart()
	_spawn_chunks(at, L, 4 if crit else 2)
	if crit or gold:
		sparks.global_position = at
		sparks.color = Color.WHITE if crit else Color("#ffcf3f")
		sparks.amount = 30 if crit else 10
		sparks.restart()
	if Game.lv["tool"] == 3:
		Sfx.play("jack", randf_range(0.9, 1.1), -4.0)
	else:
		# Erde und Lehm klingen weich, ab Sandstein kratzt die Schaufel am Stein
		Sfx.play("dig" if float(L["hard"]) < 2.0 else "dig_hard", randf_range(0.88, 1.12))
	if crit:
		Sfx.play("crit")
	elif gold:
		Sfx.play("gold", randf_range(0.9, 1.3), -6.0)
	if crit:
		hud.show_gain(tr("GLÜCKSTREFFER") + " +" + Game.fmt_len(r["m"]), Color.WHITE)
	elif gold:
		hud.show_gain("GOLD ×5 +" + Game.fmt_len(r["m"]), Color("#ffcf3f"))
	else:
		hud.show_gain("+" + Game.fmt_len(r["m"]))
	if randf() < Game.FIND_CHANCE * (2.0 if Game.mod_is("finds") else 1.0) * (2.0 if Game.flag("geoDone") else 1.0):
		_spawn_find(_scatter(at), Game.roll_find())
	# Herrn Krügers Ehering, sobald man ihm versprochen hat, die Augen offen zu halten
	if Game.flag("ringQuest") and not Game.flag("ringFound") and Game.depth >= 10.0 and not _ring_lying() \
			and randf() < (0.12 if Game.depth >= 16.0 else 0.02):
		_spawn_find(_scatter(at), Game.RING)
	if Game.load_kg >= Game.cap_kg() - 0.000001:
		Sfx.play("full")
		Game.toast.emit("Eimer voll! Ab nach oben mit F.", "warn")


# ---------- Erdbrocken ----------
## Unsichtbarer Boden auf der Sohle, auf dem die Brocken liegen bleiben.
func _build_floor_body() -> void:
	floor_body = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(Game.R * 2.0, 0.2, Game.R * 2.0)
	cs.shape = bs
	floor_body.add_child(cs)
	add_child(floor_body)


## Ein paar Brocken fliegen beim Graben aus der Sohle und bleiben kurz liegen.
func _spawn_chunks(at: Vector3, L: Dictionary, count: int) -> void:
	for i in count:
		if chunks.size() >= 36:
			_drop_chunk(chunks[0])
		var b := RigidBody3D.new()
		var size := randf_range(0.05, 0.12)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3.ONE * size
		cs.shape = bs
		b.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(size * randf_range(0.8, 1.3), size, size * randf_range(0.8, 1.3))
		mi.mesh = bm
		var key := str(L["name"]) + str(i % 2)
		if not chunk_mats.has(key):
			chunk_mats[key] = Look.flat((L["spot"] as Color) if i % 2 == 0 else (L["base"] as Color), 1.0)
		mi.material_override = chunk_mats[key]
		b.add_child(mi)
		b.mass = 0.3
		b.position = at + Vector3(randf_range(-0.1, 0.1), 0.1, randf_range(-0.1, 0.1))
		b.rotation = Vector3(randf() * TAU, randf() * TAU, 0.0)
		var inward := -Vector3(at.x, 0.0, at.z).normalized() * randf_range(0.2, 0.9)
		b.linear_velocity = inward + Vector3(randf_range(-0.6, 0.6), randf_range(2.0, 3.5), randf_range(-0.6, 0.6))
		b.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))
		add_child(b)
		chunks.append(b)
		get_tree().create_timer(4.0).timeout.connect(_drop_chunk.bind(b))


func _drop_chunk(b) -> void:   # ohne Typ: b kann schon freigegeben sein
	chunks.erase(b)
	if is_instance_valid(b):
		b.queue_free()


# ---------- Seilwinde ----------
## Dreibein über dem Loch: sobald Helfer da sind, fährt ein Eimer sichtbar auf und ab.
func _build_winch() -> void:
	winch = Node3D.new()
	add_child(winch)
	var apex := Vector3(-0.5, 3.4, -0.5)
	var wood := Look.flat(Color("#8a5a32"))
	for k in 3:
		var a := 0.9 + k * TAU / 3.0
		var foot := Vector3(cos(a) * (Game.R + 0.6), 0.0, sin(a) * (Game.R + 0.6))
		var leg := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 0.08
		cm.height = foot.distance_to(apex)
		cm.radial_segments = 6
		leg.mesh = cm
		leg.material_override = wood
		winch.add_child(leg)
		leg.position = (foot + apex) / 2.0
		leg.look_at_from_position(leg.position, apex, Vector3.FORWARD if absf((apex - foot).normalized().y) > 0.99 else Vector3.UP)
		leg.rotate_object_local(Vector3.RIGHT, PI / 2.0)
	var wheel := MeshInstance3D.new()
	var wm := CylinderMesh.new()
	wm.top_radius = 0.22
	wm.bottom_radius = 0.22
	wm.height = 0.08
	wheel.mesh = wm
	wheel.material_override = Look.flat(Color("#555a60"), 0.5)
	wheel.position = apex
	wheel.rotation.z = PI / 2.0
	winch.add_child(wheel)
	winch_rope = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.015
	rm.bottom_radius = 0.015
	rm.height = 1.0
	rm.radial_segments = 5
	winch_rope.mesh = rm
	winch_rope.material_override = Look.flat(Color("#d9c9a0"))
	winch.add_child(winch_rope)
	winch_bucket = Look.model("survival/bucket", 3.2)
	winch.add_child(winch_bucket)
	winch.visible = false


func _update_winch(delta: float) -> void:
	var on: bool = Game.n["kid"] > 0 or Game.n["mole"] > 0
	winch.visible = on
	if not on:
		return
	var top := 2.6
	var bottom := -Game.depth + 0.4
	var span := top - bottom
	var speed := maxf(2.0, span / 12.0)
	winch_phase = fmod(winch_phase + delta * speed / span, 2.0)
	var t := winch_phase if winch_phase < 1.0 else 2.0 - winch_phase   # 0 oben, 1 unten
	var y := lerpf(top, bottom, smoothstep(0.0, 1.0, t))
	winch_bucket.position = Vector3(-0.5, y - 0.6, -0.5)
	var rope_len := 3.4 - y
	winch_rope.scale = Vector3(1.0, maxf(0.01, rope_len), 1.0)
	winch_rope.position = Vector3(-0.5, 3.4 - rope_len / 2.0, -0.5)


# ---------- Klumpen ----------
## Ein Klumpen zeigt nur, wie selten er ist. Was drin ist, sieht man erst oben beim Aufklopfen.
func _spawn_find(at: Vector3, F: Dictionary) -> void:
	var r: int = F["r"]
	var col: Color = Game.RARITY[r]["color"]
	var g := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#6e5a46")
	mat.roughness = 0.95
	if r > 0:
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 0.3 + r * 0.35
	var parts := [[0.09, Vector3(0, 0.04, 0), Vector3(1.3, 0.8, 1.05)], [0.05, Vector3(0.07, 0.03, 0.03), Vector3.ONE]]
	if F.has("special"):
		# Der Ehering ist kein Klumpen, man erkennt ihn sofort
		parts = []
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.04
		tm.outer_radius = 0.056
		ring.mesh = tm
		var gm := StandardMaterial3D.new()
		gm.albedo_color = Color("#ffd66b")
		gm.metallic = 0.9
		gm.roughness = 0.2
		gm.emission_enabled = true
		gm.emission = Color("#ffd66b")
		gm.emission_energy_multiplier = 0.4
		ring.material_override = gm
		ring.position.y = 0.03
		ring.rotation.x = 0.4
		g.add_child(ring)
	for part in parts:
		var sm := SphereMesh.new()
		sm.radius = part[0]
		sm.height = part[0] * 1.5
		sm.radial_segments = 7
		sm.rings = 3
		var mi := MeshInstance3D.new()
		mi.mesh = sm
		mi.material_override = mat
		mi.position = part[1]
		mi.scale = part[2]
		mi.rotation = Vector3(randf(), randf() * TAU, randf())
		g.add_child(mi)
	if r >= 1:
		# Lichtsäule und Schein wie bei einer Belohnung
		var bm := CylinderMesh.new()
		bm.top_radius = 0.025
		bm.bottom_radius = 0.025
		bm.height = 2.4
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(col, 0.5)
		bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var beam := MeshInstance3D.new()
		beam.mesh = bm
		beam.material_override = bmat
		beam.position.y = 1.2
		g.add_child(beam)
		g.set_meta("beam_mat", bmat)
		var glow := OmniLight3D.new()
		glow.light_color = col
		glow.omni_range = 2.2
		glow.light_energy = 0.8
		glow.position.y = 0.2
		g.add_child(glow)
		Sfx.play("find", 0.8 + r * 0.15)
		if F.has("special"):
			Game.toast.emit("Da glitzert ein goldener Ring!", "gold")
		else:
			Game.toast.emit(tr("Da glitzert was: %s!") % tr(Game.RARITY[r]["name"]), "big")
	add_child(g)
	g.position = Vector3(at.x, -Game.depth - 0.015, at.z)
	finds.append({"node": g, "F": F})
	# Höchstens vier Klumpen gleichzeitig: der älteste verschwindet (der Ring bleibt)
	if finds.size() > 4:
		var drop := 0
		for i in finds.size():
			if not finds[i]["F"].has("special"):
				drop = i
				break
		var old: Dictionary = finds[drop]
		finds.remove_at(drop)
		old["node"].queue_free()


func _ring_lying() -> bool:
	for f in finds:
		if f["F"].has("special"):
			return true
	return false


func _scatter(p: Vector3) -> Vector3:
	var q := p + Vector3(randf_range(-0.25, 0.25), 0.0, randf_range(-0.25, 0.25))
	var r := Vector2(q.x, q.z).length()
	if r > Game.R - 0.25:
		q.x *= (Game.R - 0.25) / r
		q.z *= (Game.R - 0.25) / r
	return q


## Liegt ein Klumpen unter dem Fadenkreuz (höchstens 3,2 m entfernt)?
func _aimed_find() -> int:
	if player.state != "bottom" or finds.is_empty():
		return -1
	var cam: Camera3D = player.cam
	var o := cam.global_position
	var d := -cam.global_transform.basis.z
	var best := -1
	var best_t := 3.2
	for i in finds.size():
		var c: Vector3 = finds[i]["node"].global_position + Vector3(0, 0.05, 0)
		var t := (c - o).dot(d)
		if t < 0.0 or t > best_t:
			continue
		if (o + d * t).distance_to(c) < 0.17:
			best = i
			best_t = t
	return best


func _collect(i: int) -> void:
	var f: Dictionary = finds[i]
	finds.remove_at(i)
	var F: Dictionary = f["F"]
	var r: int = F["r"]
	Sfx.play("pick", 1.0 + r * 0.15)
	if F.has("special"):
		Game.flags["ringFound"] = true
		Game.toast.emit("Herrn Krügers Ehering! Innen steht „H & K 1962“. Da wird jemand Augen machen.", "gold")
	else:
		Game.bag.append(F["id"])
		Game.found_total += 1
		Game.best_rarity = maxi(Game.best_rarity, r)
		Game.toast.emit(tr("Klumpen eingesammelt. Er %s (%s). Was drin ist, siehst du oben.") % [tr(Game.RARITY[r]["glow"]), tr(Game.RARITY[r]["name"])], "big" if r >= 2 else "")
	# Der Klumpen fliegt in die Hand
	var node: Node3D = f["node"]
	for c in node.get_children():
		if c is OmniLight3D or (c is MeshInstance3D and (c as MeshInstance3D).position.y > 1.0):
			c.visible = false
	var target: Vector3 = player.cam.global_position + Vector3(0, -0.3, 0)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(node, "global_position", target, 0.35)
	tw.tween_property(node, "scale", Vector3.ONE * 0.05, 0.35)
	tw.chain().tween_callback(node.queue_free)


## Klumpen liegen in der Sohle und wandern mit ihr nach unten. Lichtsäulen pulsieren.
func _update_finds() -> void:
	for f in finds:
		var node: Node3D = f["node"]
		node.position.y = -Game.depth - 0.015
		if node.has_meta("beam_mat"):
			var bm: StandardMaterial3D = node.get_meta("beam_mat")
			bm.albedo_color.a = 0.35 + 0.25 * sin(clock * 5.0)


func _sonar_reached() -> void:
	var k := Game.sonar_kind()
	var F := Game.pick_sonar_find()
	Game.sonar = {}
	var at := _scatter(_aim_point()) if player.state == "bottom" else Vector3(randf_range(-0.8, 0.8), 0, randf_range(-0.8, 0.8))
	_spawn_find(at, F)
	Game.toast.emit(tr("Echolot-Ziel erreicht: %s! Der Klumpen liegt in der Sohle.") % tr(k["name"]), "big")


# ---------- Helfer ----------
## Helfer graben laufend und bringen ihren Aushub selbst hoch: das Geld kommt sofort.
func _update_helpers(delta: float) -> void:
	var rate := Game.helper_rate()
	if rate > 0.0:
		var r := Game.dig(rate * delta)
		Game.eur += r["val"]
		Game.total_eur += r["val"]
	# Nachbarskinder graben sichtbar neben dir (höchstens sechs)
	var want := mini(6, int(Game.n["kid"]))
	while kids.get_child_count() < want:
		kids.add_child(_make_kid(kids.get_child_count()))
	kids.position.y = -Game.depth
	for child in kids.get_children():
		var kid := child as Node3D
		var ph: float = float(kid.get_meta("phase")) + delta * 5.0
		kid.set_meta("phase", ph)
		var arm: Node3D = kid.get_meta("arm")
		arm.rotation.x = sin(ph) * 0.6 - 0.2
		kid.position.y = absf(sin(ph)) * 0.03
	# Maulwürfe werfen ab und zu Erde auf
	if Game.n["mole"] > 0:
		mole_acc += delta * minf(3.0, Game.n["mole"] * 0.4)
		if mole_acc > 1.0:
			mole_acc = 0.0
			var a := 0.6 + randf() * 5.0
			dirt.global_position = Vector3(cos(a) * (Game.R - 0.3), -Game.depth, sin(a) * (Game.R - 0.3))
			dirt.color = Game.current_layer()["base"]
			dirt.restart()


func _make_kid(i: int) -> Node3D:
	var g := Node3D.new()
	g.add_child(Craft.person({"shirt": SHIRTS[i % SHIRTS.size()], "pants": "#2f3b55", "skin": ["#f0c9a0", "#c98f64", "#8f5f41", "#f3d3b3"][i % 4],
		"hat": SHIRTS[(i + 2) % SHIRTS.size()], "short": true, "shoes": "#d8503c", "smile": 0.25, "h": 0.68, "arms": [0.5, 0.9]}))
	var arm := Node3D.new()
	arm.position = Vector3(0.12, 0.8, 0.2)
	g.add_child(arm)
	var stick := MeshInstance3D.new()
	stick.mesh = _mesh_cyl(0.015, 0.015, 0.5)
	stick.material_override = _mat(Color("#a0763f"))
	stick.position = Vector3(0, -0.15, 0.12)
	stick.rotation.x = 0.9
	arm.add_child(stick)
	var blade := MeshInstance3D.new()
	blade.mesh = _mesh_box(Vector3(0.1, 0.01, 0.12))
	blade.material_override = _mat(Color("#9aa0a6"), 0.4)
	blade.position = Vector3(0, -0.32, 0.32)
	blade.rotation.x = 0.9
	arm.add_child(blade)
	g.set_meta("arm", arm)
	g.set_meta("phase", randf() * 6.0)
	# Rund um die Wand verteilt, die Leiterseite bleibt frei, Blick zur Mitte
	var a := 0.7 + (float(i) / 6.0) * (TAU - 1.4)
	var x := cos(a) * (Game.R - 0.38)
	var z := sin(a) * (Game.R - 0.38)
	g.position = Vector3(x, 0, z)
	g.rotation.y = atan2(-x, -z)
	return g


func _mesh_box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


func _mesh_cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = 12
	return m


func _mesh_sphere(radius: float, half: bool) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * (1.0 if half else 2.0)
	m.is_hemisphere = half
	m.radial_segments = 14
	m.rings = 8
	return m


# ---------- Container und Auftragstafel ----------
func _build_container_and_board() -> void:
	var cont := Craft.skip()
	cont.position = CONTAINER_POS
	cont.rotation.y = 2.1
	add_child(cont)
	Craft.text3d(cont, "NUR ERDE!", 1.7, 0.23, Color("#33210f"), Vector3(0.0, 0.62, 0.745), Paper.FAT)
	var note := Craft.sign_board("Wird abgeholt. Irgendwann.", Vector2(0.75, 0.34), 0.13, "pappe")
	note.position = Vector3(0.55, 1.2, 0.78)
	note.rotation.z = -0.07
	cont.add_child(note)
	# Der Aushubberg neben dem Garten: so viel Erde, wie aus dem Loch kam
	pile = MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.22
	cone.bottom_radius = 1.0
	cone.height = 1.0
	cone.radial_segments = 14
	cone.rings = 3
	pile.mesh = cone
	pile.material_override = Look.ground("dirt", Color("#4a3020"), Color("#71492d"), Color("#9c7450"), 0.6)
	pile.position = HILL_POS
	add_child(pile)
	hill_sign = Craft.sign_board("", Vector2(1.6, 0.62), 0.2, "holz", 1.0)
	add_child(hill_sign)
	hill_obstacle = [HILL_POS, 1.0]
	player.obstacles.append(hill_obstacle)


## Querschnitt-Tafel im Garten: die große Tiefenleiste mit der ganzen Erde,
## gezeichnet in ein eigenes Bild, das als Textur auf der Tafel liegt.
func _build_tafel() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(512, 560)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	tafel_gauge = GaugeScript.new()
	tafel_gauge.big = true
	tafel_gauge.size = Vector2(512, 560)
	vp.add_child(tafel_gauge)
	var t := Node3D.new()
	t.position = TAFEL_POS
	t.rotation.y = atan2(-TAFEL_POS.x, -TAFEL_POS.z)
	add_child(t)
	for part in [
		[Vector3(0.1, 2.9, 0.1), Vector3(-0.92, 1.45, 0)],
		[Vector3(0.1, 2.9, 0.1), Vector3(0.92, 1.45, 0)],
		[Vector3(1.86, 2.02, 0.05), Vector3(0, 1.8, -0.03)],
	]:
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh_box(part[0])
		mi.material_override = _mat(Color("#5e3f22"))
		mi.position = part[1]
		t.add_child(mi)
	var face := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.76, 1.92)
	face.mesh = qm
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = vp.get_texture()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	face.material_override = fm
	face.position = Vector3(0, 1.8, 0.0)
	t.add_child(face)
	var back := Craft.text3d(t, "Das ist die Rückseite.\nVorne ist es spannender.", 1.6, 0.17, Color("#e9d3ac"), Vector3(0, 1.9, -0.075))
	back.rotation.y = PI
	player.obstacles.append([TAFEL_POS, 1.0])

	# Auftragstafel, zum Loch gedreht
	var board := Node3D.new()
	board.position = BOARD_POS
	board.rotation.y = atan2(-BOARD_POS.x, -BOARD_POS.z)
	add_child(board)
	for part in [
		[Vector3(0.08, 1.9, 0.08), Color("#5e3f22"), Vector3(-0.8, 0.95, -0.06)],
		[Vector3(0.08, 1.9, 0.08), Color("#5e3f22"), Vector3(0.8, 0.95, -0.06)],
		[Vector3(1.9, 1.3, 0.04), Color("#b98a55"), Vector3(0, 1.4, 0)],
	]:
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh_box(part[0])
		mi.material_override = _mat(part[1])
		mi.position = part[2]
		board.add_child(mi)
	var sheet := Craft.box(board, Vector3(1.22, 1.1, 0.012), Color("#f6f1e2"), Vector3(-0.28, 1.4, 0.03), Vector3(0, 0, 0.02))
	for c in [[Vector3(-0.28, 1.92, 0.04), "#c8321f"], [Vector3(0.66, 1.8, 0.05), "#3c6fa8"]]:
		Craft.ball(board, 0.028, Color(c[1]), c[0])
	Craft.box(board, Vector3(0.42, 0.42, 0.01), Color("#f7dd62"), Vector3(0.66, 1.62, 0.03), Vector3(0, 0, -0.08))
	Craft.text3d(board, "Milch kaufen!\nLampe laden!\nMilch!!", 0.42, 0.085, Paper.PEN, Vector3(0.66, 1.6, 0.045)).rotation.z = -0.08
	board_label = Label3D.new()
	board_label.font = Paper.HAND
	board_label.font_size = 48
	board_label.pixel_size = 0.0018
	board_label.width = 610.0
	board_label.line_spacing = -4.0
	board_label.outline_size = 0
	board_label.double_sided = false
	board_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	board_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	board_label.modulate = Paper.PEN
	board_label.position = Vector3(-0.54, 0, 0.012)
	sheet.add_child(board_label)
	_update_board()


func _update_board() -> void:
	# Volumen des Lochs als Kegel aufgeschüttet: r wächst mit der dritten Wurzel der Tiefe
	var vol := PI * Game.R * Game.R * Game.depth
	var r := clampf(pow(vol / (0.2 * PI), 1.0 / 3.0), 0.5, 17.0)
	var h := r * 0.6
	pile.scale = Vector3(r, h, r)
	pile.position.y = h / 2.0 - 0.05
	var to_garden := (Vector3(0, 0, -4.5) - HILL_POS).normalized()
	hill_sign.position = HILL_POS + to_garden * (r * 0.97 + 0.4)
	hill_sign.rotation.y = atan2(to_garden.x, to_garden.z)
	(hill_sign.get_meta("label") as Label3D).text = tr("Aushub: %s m³\nRodeln verboten") % Game.fmt_num(roundf(vol))
	hill_obstacle[1] = r * 0.92
	var lines := PackedStringArray([tr("Zu erledigen:")])
	for l in Game.quest_lines():
		lines.append("- " + str(l).trim_prefix("★ "))
	board_label.text = "\n".join(lines)


# ---------- Begegnungen ----------
func _build_actors() -> void:
	for id in Game.NPCS.keys():
		var N: Dictionary = Game.NPCS[id]
		if not N.has("look"):
			continue
		var node := Craft.person(N["look"])
		var pos: Vector3 = N["pos"]
		node.position = pos
		node.rotation.y = atan2(-pos.x, -pos.z)   # Blick zum Loch
		node.visible = false
		add_child(node)
		# Sprechblase aus Pappe
		var bang := Node3D.new()
		Craft.ball(bang, 0.19, Color("#fbf4e2"), Vector3.ZERO, Vector3(1.15, 0.95, 0.25))
		Craft.cyl(bang, 0.05, 0.0, 0.14, Color("#fbf4e2"), Vector3(-0.07, -0.2, 0), Vector3(0, 0, -0.4))
		Craft.text3d(bang, "!", 0.4, 0.3, Paper.RED, Vector3(0, 0, 0.07), Paper.FAT)
		node.add_child(bang)
		actors[id] = {"node": node, "bang": bang, "head": node.get_meta("head")}
		player.obstacles.append([pos, 0.45])


func _update_actors(delta: float) -> void:
	var cam: Camera3D = player.cam
	for id in actors.keys():
		var a: Dictionary = actors[id]
		var node: Node3D = a["node"]
		var pending := not Game.pending_for(id).is_empty()
		node.visible = Game.npc_visible(id)
		if not node.visible:
			continue
		var to: Vector3 = player.position - node.position
		var up: bool = player.state == "surface"
		var talking: bool = dialog.active and dialog.enc_data.get("npc", "") == id
		var bang: Node3D = a["bang"]
		bang.visible = pending and not talking
		bang.position = Vector3(0.28, 2.15 + sin(clock * 4.0) * 0.04, 0)
		bang.rotation = Vector3(0, atan2(to.x, to.z) - node.rotation.y, sin(clock * 2.6) * 0.08)
		# Der Kopf dreht sich zum Spieler, beim Reden nickt er
		var head: Node3D = a["head"]
		var want := clampf(wrapf(atan2(to.x, to.z) - node.rotation.y, -PI, PI), -1.1, 1.1) if up else 0.0
		head.rotation.y = lerp_angle(head.rotation.y, want, 1.0 - exp(-delta * 5.0))
		head.rotation.x = sin(clock * 11.0) * 0.07 if talking else (0.0 if up else 0.3)
		head.rotation.z = sin(clock * 0.7 + node.position.x) * 0.06
		# Herr Krüger schaut über den Zaun. Schaut man zurück, muss er sich gerade bücken.
		if id == "kruger":
			var gaze := (node.position * Vector3(1, 0, 1) + Vector3(0, 1.4, 0) - cam.global_position).normalized()
			var seen := up and not pending and not talking and to.length() > 3.2 and gaze.dot(-cam.global_transform.basis.z) > 0.965
			a["hide"] = 1.6 if seen else maxf(0.0, float(a.get("hide", 0.0)) - delta)
			node.position.y = lerpf(node.position.y, -1.05 if float(a["hide"]) > 0.0 else 0.0, 1.0 - exp(-delta * 9.0))
	if old_mole and old_mole.visible and not old_mole.has_meta("sinking"):
		old_mole.position.y = -Game.depth


func _near_npc() -> String:
	if player.state != "surface":
		return ""
	var best := ""
	var best_d := 2.9
	for id in actors.keys():
		var node: Node3D = actors[id]["node"]
		if not node.visible:
			continue
		var d := Vector2(player.position.x - node.position.x, player.position.z - node.position.z).length()
		if d < best_d:
			best_d = d
			best = id
	return best


func _on_dialog_finished(id: String) -> void:
	if id == "mole" and old_mole:
		# Der Maulwurf gräbt sich wieder ein
		old_mole.set_meta("sinking", true)
		var tw := create_tween()
		tw.tween_property(old_mole, "position:y", old_mole.position.y - 0.5, 1.0)
		tw.tween_callback(old_mole.queue_free)
		old_mole = null
	Game.check_quests()


func _show_old_mole() -> void:
	old_mole = Node3D.new()
	var fur := Color("#4a372c")
	Craft.ball(old_mole, 0.2, fur, Vector3(0, 0.12, 0), Vector3(1.0, 0.8, 1.35))
	Craft.ball(old_mole, 0.13, fur.lightened(0.05), Vector3(0, 0.17, 0.2), Vector3(0.95, 0.85, 1.0))
	Craft.ball(old_mole, 0.04, Color("#e79aa0"), Vector3(0, 0.16, 0.335))
	for x in [-1.0, 1.0]:
		# Schaufelhände mit Krallen, weiße Augenbrauen, Lesebrille
		Craft.ball(old_mole, 0.07, Color("#dba69a"), Vector3(x * 0.2, 0.05, 0.2), Vector3(1.1, 0.5, 1.2))
		for c in 3:
			Craft.cyl(old_mole, 0.003, 0.011, 0.06, Color("#efe6d2"), Vector3(x * (0.17 + c * 0.03), 0.045, 0.3), Vector3(PI / 2.0, 0, 0), 5)
		Craft.ball(old_mole, 0.012, Color("#1b1b1b"), Vector3(x * 0.055, 0.215, 0.305))
		Craft.box(old_mole, Vector3(0.07, 0.02, 0.03), Color("#e9e4d6"), Vector3(x * 0.06, 0.262, 0.285), Vector3(0, 0, x * -0.3))
		var glass := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.032
		tm.outer_radius = 0.041
		glass.mesh = tm
		glass.material_override = _mat(Color("#b08a3c"), 0.4)
		glass.position = Vector3(x * 0.055, 0.215, 0.315)
		glass.rotation.x = PI / 2.0
		old_mole.add_child(glass)
	Craft.bake(old_mole)
	add_child(old_mole)
	var at := _aim_point()
	old_mole.position = Vector3(at.x * 0.6, -Game.depth, at.z * 0.6)
	var cam_pos: Vector3 = player.cam.global_position
	old_mole.rotation.y = atan2(cam_pos.x - old_mole.position.x, cam_pos.z - old_mole.position.z)


## Oben werden die Klumpen einzeln aufgeklopft: erst Klopfen und Spannung, dann der Inhalt.
func _queue_reveal(items: Array) -> void:
	reveal_queue.append_array(items)
	if revealing:
		return
	revealing = true
	while not reveal_queue.is_empty():
		var id: String = reveal_queue.pop_front()
		var F := Game.find_by_id(id)
		var fast := reveal_queue.size() > 3
		hud.show_reveal_start(Game.RARITY[F["r"]], reveal_queue.size() + 1)
		for k in 3:
			Sfx.play("knock", 1.0 + k * 0.08)
			await get_tree().create_timer(0.12 if fast else 0.24).timeout
		await get_tree().create_timer(0.1 if fast else 0.15).timeout
		var res := Game.reveal(id)
		hud.show_reveal_result(res, Game.RARITY[F["r"]])
		Sfx.play("find", 0.8 + float(F["r"]) * 0.15)
		Sfx.play("coins", 1.0, -4.0)
		await get_tree().create_timer(0.7 if fast else 1.4).timeout
	hud.hide_reveal()
	revealing = false


func _combo_mult() -> float:
	return 1.0 + minf(float(combo), 30.0) / 20.0


func _gold_on() -> bool:
	return clock < gold_until


## Tiefenbonus wächst, solange man unten gräbt.
func _update_bonus(delta: float) -> void:
	if player.state != "bottom" or Game.depth <= 1.0 or bench_ui.visible:
		return
	under_t += delta
	var step := int(minf(15.0, floorf(under_t / 10.0)))
	if step > last_bonus_step:
		last_bonus_step = step
		if step % 5 == 0:
			Game.toast.emit(tr("Tiefenbonus %s! Je länger du unten bleibst, desto mehr ist der Eimer wert.") % Game.fmt_x(Game.depth_bonus(under_t)), "gold")


## Goldader: etwa alle ein bis zwei Minuten leuchtet die Sohle 10 Sekunden lang golden.
func _update_gold(delta: float) -> void:
	if player.state == "bottom" and not _gold_on() and not bench_ui.visible:
		gold_timer -= delta
		if gold_timer <= 0.0:
			gold_timer = 50.0 + randf() * 60.0
			gold_until = clock + 10.0
			Sfx.play("find", 1.4)
			Game.toast.emit("Goldader! 10 Sekunden lang ist jeder Schlag 5× so viel wert.", "gold")
	gold_disc.visible = _gold_on()
	if gold_disc.visible:
		gold_disc.position.y = -Game.depth + 0.012
		gold_mat.albedo_color.a = 0.25 + 0.15 * sin(clock * 9.0)


func _on_descend() -> void:
	var m := Game.roll_mod()
	Sfx.play("card")
	if m["id"] == "gold":
		gold_timer = 10.0
	hud.show_mod_card(tr("Gang %d%s") % [Game.trips + 1, (tr(", Serie %d") % Game.streak) if Game.streak > 0 else ""], m["name"], m["desc"])


## Wo trifft der Blick die Sohle?
func _aim_point() -> Vector3:
	var cam: Camera3D = player.cam
	var dir := -cam.global_transform.basis.z
	var origin := cam.global_position
	var fy := -Game.depth
	var t := 0.8
	if dir.y < -0.05:
		t = minf((fy - origin.y) / dir.y, 2.2)
	var p := origin + dir * t
	p.y = fy
	var r := Vector2(p.x, p.z).length()
	if r > Game.R - 0.25:
		p.x *= (Game.R - 0.25) / r
		p.z *= (Game.R - 0.25) / r
	return p


# ---------- Hochkommen, Verkaufen, Ohnmacht ----------
func _on_arrived_surface() -> void:
	var items: Array = Game.bag.duplicate()
	Game.bag.clear()
	var knapp := Game.batt / Game.lamp_max() < 0.1 and Game.depth > 3.0 and (Game.load_kg > 0.0 or not items.is_empty())
	Game.sell(knapp, under_t)
	_end_trip()
	if not items.is_empty():
		get_tree().create_timer(0.7).timeout.connect(_queue_reveal.bind(items))
	if Game.sonar.is_empty():
		get_tree().create_timer(1.5 + items.size() * 0.4).timeout.connect(Game.new_sonar)


func _end_trip() -> void:
	Game.batt = Game.lamp_max()
	Game.mod = {}
	warned = 0
	under_t = 0.0
	last_bonus_step = 0
	gold_until = -1.0


func _update_lamp(delta: float) -> void:
	if player.position.y >= -1.0 or bench_ui.visible:
		return
	Game.batt -= delta
	var ratio := Game.batt / Game.lamp_max()
	if ratio < 0.3 and warned < 1:
		warned = 1
		Sfx.play("warn")
		Game.toast.emit("Die Lampe wird schwach!", "warn")
	if ratio < 0.1 and warned < 2:
		warned = 2
		Sfx.play("warn", 1.2)
		Game.toast.emit("Gleich ist es zappenduster! Hoch, sofort!", "warn")
	if Game.batt <= 0.0:
		_faint()


func _faint() -> void:
	Game.load_kg = 0.0
	Game.load_val = 0.0
	# Die Hälfte der Klumpen geht verloren
	var lost := Game.bag.size() / 2
	for i in lost:
		Game.bag.remove_at(randi() % Game.bag.size())
	var items: Array = Game.bag.duplicate()
	Game.bag.clear()
	if not items.is_empty():
		get_tree().create_timer(1.5).timeout.connect(_queue_reveal.bind(items))
	if lost > 0:
		Game.toast.emit(tr("%d Klumpen sind beim Rausziehen verloren gegangen.") % lost, "warn")
	var had_streak := Game.streak
	Game.streak = 0
	_end_trip()
	player.place_on_surface()
	Game.toast.emit("Licht aus! Die Nachbarskinder haben dich rausgezogen. Der Eimer ist weg, dein Stolz auch.", "warn")
	if had_streak > 1:
		Game.toast.emit(tr("Deine Serie von %d Gängen ist gerissen.") % had_streak, "warn")
	Game.save_game()


func _on_use() -> void:
	if dialog.active:
		dialog.advance()
		return
	var npc := _near_npc()
	if npc != "":
		var e := Game.pending_for(npc)
		if e.is_empty():
			# Nichts Neues, aber ein Spruch geht immer
			var talk: Array = Game.SMALL_TALK[npc]
			small_talk += 1
			Game.toast.emit(talk[small_talk % talk.size()], "")
			Sfx.play("blip", randf_range(0.9, 1.1), -4.0)
		else:
			dialog.start(e)
		return
	if player.state == "surface" and Vector2(player.position.x - BENCH_POS.x, player.position.z - BENCH_POS.z).length() < 2.6:
		player.input_enabled = false
		hud.visible = false
		bench_ui.open()
	elif player.state == "surface":
		Game.toast.emit("Geh zur Werkbank neben dem Schuppen.", "")
	else:
		Game.toast.emit("Die Werkbank steht oben im Garten. Mit F geht es die Leiter hoch.", "")


func _prompt(zone: String) -> Array:
	if dialog.active:
		return ["", false]
	match player.state:
		"bottom":
			if Game.load_kg >= Game.cap_kg() - 0.000001:
				return ["F  Eimer voll. Hochklettern und verkaufen!", true]
			if zone == "riskant":
				return ["F  Riskant! Jetzt hoch, sonst wird es dunkel!", true]
			if zone == "knapp":
				return ["F  Die Lampe wird knapp. Bald hochklettern!", true]
			if _aimed_find() >= 0:
				return ["Klick  Klumpen aufheben", false]
			if _gold_on():
				return ["Klick  Goldader! Schnell, jeder Schlag ×5", true]
			return ["Klick  graben   ·   F  hochklettern", false]
		"climb":
			return ["Klettert hoch   ·   F  umkehren" if player.climb_dir > 0 else "Klettert runter   ·   F  umkehren", false]
		_:
			if dialog.active:
				return ["", false]
			var npc := _near_npc()
			if npc != "":
				return [tr("E  Mit %s reden") % tr(Game.NPCS[npc]["short"]), false]
			if Vector2(player.position.x - BENCH_POS.x, player.position.z - BENCH_POS.z).length() < 2.6:
				return ["E  Werkbank öffnen", false]
			return [tr("F  Wieder runter, Gang %d") % (Game.trips + 1), false]


# ---------- Licht ----------
func _update_light() -> void:
	var under := maxf(0.0, -player.position.y)
	var day := clampf(1.0 - under / 7.0, 0.0, 1.0)
	sun.light_energy = 1.2 * day
	env.ambient_light_energy = 0.04 + 0.96 * day
	var ratio := clampf(Game.batt / Game.lamp_max(), 0.0, 1.0)
	var flick := 1.0
	if ratio < 0.25 and randf() < (0.25 - ratio) * 1.2:
		flick = 0.15
	var on := 1.0 if Game.batt > 0.0 else 0.0
	player.lamp.light_energy = (1.8 + Game.lv["lamp"] * 0.5) * flick * on
	player.lamp.spot_range = 18.0 + Game.lv["lamp"] * 8.0
	player.near_light.light_energy = 0.35 * flick * on
	player.lamp.visible = under > 0.5
	player.near_light.visible = under > 0.5


# ---------- Welt aufbauen ----------
func _build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#5b9cc9")
	sky_mat.sky_horizon_color = Color("#f3e3c3")
	sky_mat.ground_horizon_color = Color("#e6dcb8")
	sky_mat.ground_bottom_color = Color("#5d7a45")
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.ssao_enabled = true
	env.ssao_intensity = 1.6
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.05
	# Farben wie auf einem alten Sommerfoto: warm, nicht neon
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.02
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-36.0, 42.0, 0.0)
	sun.light_color = Color(1.0, 0.89, 0.72)
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 70.0
	sun.light_energy = 1.2
	add_child(sun)


func _mat(color: Color, rough := 0.85) -> StandardMaterial3D:
	return Look.flat(color, rough)


func _box(size: Vector3, color: Color, pos: Vector3, rot_y := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(color)
	mi.position = pos
	mi.rotation.y = rot_y
	add_child(mi)
	return mi


## Stellt ein Modell in den Garten. rot_y in Bogenmaß.
func _place(path: String, scale: float, pos: Vector3, rot_y := 0.0, palette: Dictionary = {}) -> Node3D:
	if path.contains("tree_"):
		# Kein Baum im Garten hat genau dieselbe Farbe
		palette = palette.duplicate()
		var t := absf(sin(pos.x * 3.7 + pos.z * 1.9))
		palette["leafsGreen"] = Color("#4b6d30").lerp(Color("#87924a"), t)
	var n := Look.model(path, scale, palette)
	n.position = pos
	n.rotation.y = rot_y
	add_child(n)
	# Gräser und ferne Bäume ohne Schatten, das merkt niemand außer der Grafikkarte
	if path.contains("grass") or pos.length() > 35.0:
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


## Frei für Deko? Nicht am Loch, nicht auf Wegen, bei Figuren, Werkbank, Tafeln und Berg.
func _free_spot(p: Vector3) -> bool:
	var flat := Vector2(p.x, p.z)
	if flat.length() < Game.R + 1.5:
		return false
	for c in [BENCH_POS, CONTAINER_POS, BOARD_POS, TAFEL_POS, Vector3(-4, 0, -16)]:
		if flat.distance_to(Vector2(c.x, c.z)) < 3.0:
			return false
	for c in [Vector2(9.5, -4.2), Vector2(9.8, 5.4), Vector2(3.5, -12.2)]:
		if flat.distance_to(c) < 2.2:
			return false   # Wäsche, Liegestuhl, Tonnen
	if flat.distance_to(Vector2(HILL_POS.x, HILL_POS.z)) < 9.0:
		return false
	if absf(p.x) < 5.0 and p.z > 3.5:
		return false   # hier stehen die Besucher
	if absf(p.x + 4.0) < 1.2 and p.z < -3.0:
		return false   # Gartenweg zum Haus
	return true


func _build_garden() -> void:
	# Rasen mit einem runden Loch in der Mitte
	var csg := CSGCombiner3D.new()
	add_child(csg)
	var ground := CSGBox3D.new()
	ground.size = Vector3(160.0, 0.2, 160.0)
	ground.position.y = -0.1
	ground.material = Look.ground("sparse_grass", Color("#4c6a30"), Color("#74904a"), Color("#a3ad62"), 0.35)
	csg.add_child(ground)
	var hole := CSGCylinder3D.new()
	hole.radius = Game.R + 0.02
	hole.height = 2.0
	hole.sides = 48
	hole.operation = CSGShape3D.OPERATION_SUBTRACTION
	csg.add_child(hole)

	# Aufgeworfener Erdrand ums Loch
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = Game.R - 0.05
	tm.outer_radius = Game.R + 0.75
	tm.rings = 48
	tm.ring_segments = 10
	rim.mesh = tm
	rim.scale = Vector3(1.0, 0.35, 1.0)
	rim.material_override = Look.ground("dirt", Color("#4a3020"), Color("#6e4a30"), Color("#94704c"), 0.8)
	add_child(rim)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4711
	for i in 6:
		var a := 0.9 + i * 0.85 + rng.randf() * 0.3
		var rr := Game.R + 0.8 + rng.randf() * 0.3
		_place(["survival/rock-a", "survival/rock-b", "survival/rock-c"][i % 3], 0.8 + rng.randf() * 0.5,
			Vector3(cos(a) * rr, 0.0, sin(a) * rr), rng.randf() * TAU)

	# Haus aus roten Ziegeln mit Gartenweg
	_place("suburban/building-type-b", 7.5, Vector3(-4.0, 0.0, -16.0))
	player.obstacles.append([Vector3(-4.0, 0.0, -16.0), 7.0])
	for z in range(-12, -3, 2):
		_place("suburban/path-stones-long", 4.5, Vector3(-4.0, 0.01, z), rng.randf() * 0.2)
	for x in [-9.0, -7.0, -1.0, 1.0]:
		_place("nature/plant_bushDetailed", 3.0, Vector3(x, 0.0, -11.4), rng.randf() * TAU, Look.GARDEN_PALETTE)
	for i in 10:
		var x := -9.5 + i * 1.2
		if absf(x + 4.0) < 1.2:
			continue
		_place(["nature/flower_redA", "nature/flower_yellowA", "nature/flower_purpleA"][i % 3], 3.0,
			Vector3(x, 0.0, -10.2 + rng.randf() * 0.4), rng.randf() * TAU, Look.GARDEN_PALETTE)

	# Nachbarhäuser hinter dem Garten
	for h in [["suburban/building-type-d", Vector3(26, 0, -24), -0.6], ["suburban/building-type-c", Vector3(-34, 0, -24), 0.7],
			["suburban/building-type-h", Vector3(31, 0, 22), -2.2], ["suburban/building-type-b", Vector3(-4, 0, 27), PI],
			["suburban/building-type-c", Vector3(6, 0, -50), 0.0], ["suburban/building-type-h", Vector3(-16, 0, -51), 0.1], ["suburban/building-type-d", Vector3(-27, 0, 25), 2.6]]:
		_place(h[0], 7.5, h[1], h[2])

	# Bäume
	for t in [["nature/tree_oak", -7.0, -5.0, 4.2], ["nature/tree_default", -9.0, -12.0, 4.0], ["nature/tree_detailed", 14.0, 8.0, 4.5],
			["nature/tree_fat", -16.0, 10.0, 4.6], ["nature/tree_oak", 10.0, -9.0, 4.4], ["nature/tree_default", 17.0, -3.0, 5.2],
			["nature/tree_fat", 5.0, -21.0, 5.6], ["nature/tree_default", 19.0, 15.0, 4.0]]:
		_place(t[0], t[3], Vector3(t[1], 0.0, t[2]), rng.randf() * TAU, Look.GARDEN_PALETTE)
		player.obstacles.append([Vector3(t[1], 0.0, t[2]), 0.5])

	# Gartenzaun vorne
	for i in 15:
		_place("suburban/fence", 4.2, Vector3(-14.0 + i * 2.0, 0.0, 9.0))

	# Gras, Büsche, Steine und Pilze verstreut
	var deco := [["nature/grass", 2.2, 80], ["nature/grass_large", 2.0, 30], ["nature/plant_bush", 2.6, 7],
			["nature/rock_smallA", 2.5, 8], ["nature/stone_smallA", 2.5, 6], ["nature/mushroom_tanGroup", 2.5, 5],
			["nature/flower_yellowA", 3.0, 12], ["nature/stump_round", 3.0, 2]]
	for d in deco:
		var placed := 0
		var tries := 0
		while placed < int(d[2]) and tries < 400:
			tries += 1
			var p := Vector3(rng.randf_range(-21.0, 21.0), 0.0, rng.randf_range(-20.0, 8.5))
			if not _free_spot(p):
				continue
			_place(d[0], d[1] * rng.randf_range(0.8, 1.3), p, rng.randf() * TAU, Look.GARDEN_PALETTE)
			placed += 1

	# Gemüsebeet mit Kürbissen
	for i in 3:
		_place("nature/crops_dirtRow", 3.0, Vector3(12.0, 0.01, -14.0 + i * 1.9), 0.0, Look.GARDEN_PALETTE)
		_place("nature/crop_pumpkin", 2.4, Vector3(11.0 + i * 0.9, 0.05, -14.0 + i * 1.9), rng.randf() * TAU, Look.GARDEN_PALETTE)

	# Werkbank mit Schuppen
	var face := atan2(-BENCH_POS.x, -BENCH_POS.z)
	var bench := Node3D.new()
	bench.position = BENCH_POS
	bench.rotation.y = face
	add_child(bench)
	var wb := Look.model("survival/workbench", 3.6)
	wb.position = Vector3(-0.35, 0, 0)
	bench.add_child(wb)
	var anvil := Look.model("survival/workbench-anvil", 3.0)
	anvil.position = Vector3(0.75, 0, 0.1)
	bench.add_child(anvil)
	var shed := Craft.shed()
	shed.position = Vector3(0, 0, -1.4)
	bench.add_child(shed)
	# Werkzeug an der Schuppenwand
	for t in [["survival/tool-shovel-upgraded", -0.9], ["survival/tool-pickaxe", -0.45], ["survival/tool-shovel", 0.0]]:
		var tool := Look.model(t[0], 3.2)
		tool.position = Vector3(t[1] - 0.3, 0.0, -0.45)
		tool.rotation.x = -0.12
		bench.add_child(tool)
	var barrel := Look.model("survival/barrel", 3.0)
	barrel.position = Vector3(1.6, 0, -0.4)
	bench.add_child(barrel)
	var ws := Craft.sign_board("WERKBANK", Vector2(1.5, 0.36), 0.24, "holz", 0.0, Paper.FAT)
	ws.position = Vector3(-0.55, 2.0, -0.5)
	ws.rotation.z = 0.04
	bench.add_child(ws)


func _build_particles() -> void:
	dirt = CPUParticles3D.new()
	dirt.emitting = false
	dirt.one_shot = true
	dirt.amount = 12
	dirt.lifetime = 0.9
	dirt.explosiveness = 1.0
	dirt.direction = Vector3.UP
	dirt.spread = 55.0
	dirt.initial_velocity_min = 1.5
	dirt.initial_velocity_max = 3.0
	dirt.gravity = Vector3(0, -9.8, 0)
	dirt.scale_amount_min = 0.5
	dirt.scale_amount_max = 1.4
	var pm := BoxMesh.new()
	pm.size = Vector3(0.05, 0.05, 0.05)
	var pmat := StandardMaterial3D.new()
	pmat.vertex_color_use_as_albedo = true
	pm.material = pmat
	dirt.mesh = pm
	add_child(dirt)

	# Funken für Glückstreffer und Goldader: leuchten von selbst
	sparks = dirt.duplicate() as CPUParticles3D
	var sm := BoxMesh.new()
	sm.size = Vector3(0.035, 0.035, 0.035)
	var smat := StandardMaterial3D.new()
	smat.vertex_color_use_as_albedo = true
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = smat
	sparks.mesh = sm
	sparks.initial_velocity_max = 4.0
	add_child(sparks)


func _build_gold_disc() -> void:
	gold_mat = StandardMaterial3D.new()
	gold_mat.albedo_color = Color(1.0, 0.81, 0.25, 0.3)
	gold_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gold_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var cm := CylinderMesh.new()
	cm.top_radius = Game.R - 0.05
	cm.bottom_radius = Game.R - 0.05
	cm.height = 0.01
	cm.radial_segments = 40
	gold_disc = MeshInstance3D.new()
	gold_disc.mesh = cm
	gold_disc.material_override = gold_mat
	gold_disc.visible = false
	add_child(gold_disc)


# ---------- Gartenleben ----------
## Alles, was für das Spiel nicht nötig wäre und den Garten deshalb bewohnt aussehen lässt.
func _build_garden_life() -> void:
	menu_cam = Camera3D.new()
	menu_cam.fov = 52.0
	menu_cam.far = 5000.0
	add_child(menu_cam)
	menu_cam.look_at_from_position(Vector3(-4.6, 2.2, -4.2), Vector3(3.0, 0.75, -2.0))

	# Wäsche, Liegestuhl, Tonnen
	laundry = Craft.clothesline()
	laundry.position = Vector3(9.5, 0, -4.2)
	laundry.rotation.y = -0.9
	add_child(laundry)
	var lounge := Craft.lounge()
	lounge.position = Vector3(9.6, 0, 5.6)
	lounge.rotation.y = -2.0
	add_child(lounge)
	var bins := Craft.bins()
	bins.position = Vector3(2.4, 0, -12.2)
	add_child(bins)
	player.obstacles.append_array([[laundry.position, 0.6], [lounge.position, 0.9], [Vector3(3.5, 0, -12.2), 1.5]])

	# Schilder: Text, Größe, Schrifthöhe, Art, Ort, Pfostenhöhe, Drehung
	for e in [
		["Betreten des Lochs auf eigene Gefahr. Eltern haften für ihre Löcher.", Vector2(1.3, 0.62), 0.12, "gelb", Vector3(-2.2, 0, -2.0), 0.95, 0.5],
		["Rasen nicht betreten!", Vector2(0.85, 0.4), 0.16, "holz", Vector3(-1.0, 0, 2.5), 0.55, -0.2],
		["Kürbisse.\nNICHT ausgraben.", Vector2(1.0, 0.46), 0.17, "holz", Vector3(9.6, 0, -11.0), 0.7, -0.6],
		["Hier entsteht demnächst nichts.", Vector2(1.2, 0.46), 0.17, "pappe", Vector3(13.0, 0, 3.0), 0.8, -1.8],
		["Gepflegter Rasen.\nNur gucken! Krüger", Vector2(1.5, 0.62), 0.22, "holz", Vector3(4.6, 0, 9.75), 1.55, PI],
	]:
		var sg := Craft.sign_board(e[0], e[1], e[2], e[3], e[5])
		sg.position = e[4]
		sg.rotation = Vector3(0, e[6], 0.04)
		add_child(sg)

	# Zeitung an der Auftragstafel, hängt erst nach dem Interview
	newspaper = Node3D.new()
	newspaper.position = BOARD_POS
	newspaper.rotation.y = atan2(-BOARD_POS.x, -BOARD_POS.z)
	add_child(newspaper)
	Craft.box(newspaper, Vector3(0.52, 0.5, 0.01), Color("#e4dfcf"), Vector3(0.66, 1.08, 0.04), Vector3(0, 0, 0.05))
	newspaper.set_meta("label", Craft.text3d(newspaper, "", 0.48, 0.066, Color("#1d1d1d"), Vector3(0.66, 1.1, 0.055), Paper.TILL))

	# Krügers Garten hinter dem Zaun: gemähte Streifen und Rosen in Reih und Glied
	for i in 12:
		var st := MeshInstance3D.new()
		st.mesh = _mesh_box(Vector3(1.5, 0.02, 9.0))
		st.material_override = _mat(Color("#5f8a3c") if i % 2 == 0 else Color("#739d4b"))
		st.position = Vector3(-11.25 + i * 1.5, 0.0, 14.6)
		add_child(st)
	for i in 8:
		_place("nature/plant_bush", 2.0, Vector3(-11.4 + i * 2.2, 0, 10.9), i * 1.3, Look.GARDEN_PALETTE)
		_place("nature/flower_redA", 2.6, Vector3(-11.2 + i * 2.2, 0.12, 10.8), i * 0.8, Look.GARDEN_PALETTE)

	# Straße hinter dem Haus
	var far := Node3D.new()
	add_child(far)
	var road := MeshInstance3D.new()
	road.mesh = _mesh_box(Vector3(160, 0.03, 6))
	road.material_override = _mat(Color("#6d6a66"))
	road.position = Vector3(0, 0.0, -36)
	add_child(road)
	for i in 26:
		Craft.box(far, Vector3(1.6, 0.02, 0.14), Color("#e8e2d2"), Vector3(-75 + i * 6.0, 0.02, -36))
	# Hecke auf der rechten Seite
	for i in 10:
		Craft.box(far, Vector3(1.3, 1.5 + 0.12 * (i % 3), 3.0), Color("#47692f").lightened(0.03 * (i % 2)), Vector3(23.4 + 0.1 * (i % 2), 0.75, -20.0 + i * 2.95))

	# Hügel am Horizont, damit der Rasen nicht ins Nichts läuft
	var rng := RandomNumberGenerator.new()
	rng.seed = 1962
	for i in 18:
		var a := i * TAU / 18.0
		var rr := rng.randf_range(30.0, 46.0)
		var at := Vector3(cos(a), 0, sin(a)) * rng.randf_range(84.0, 98.0)
		Craft.ball(far, 1.0, Color("#7d9457").lerp(Color("#a8ac6d"), float(i * 7 % 18) / 18.0), at + Vector3(0, -2.0, 0), Vector3(rr, rng.randf_range(8.0, 15.0), rr), true)
		for k in 2:
			var t := at * rng.randf_range(0.5, 0.6) + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
			if absf(t.z + 36.0) > 5.0:
				_place(["nature/tree_default", "nature/tree_fat", "nature/tree_oak"][(i + k) % 3], rng.randf_range(4.5, 7.0), t, rng.randf() * TAU, Look.GARDEN_PALETTE)
	for i in 9:
		var a := i * TAU / 9.0 + rng.randf() * 0.4
		var c := Craft.cloud(i + 3)
		c.position = Vector3(cos(a) * 170.0, rng.randf_range(48.0, 85.0), sin(a) * 170.0)
		c.rotation.y = -a + PI / 2.0
		add_child(c)
	Craft.bake(far)
	for mi in far.get_children():
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Gartenzwerge: mit jedem Meilenstein steht einer mehr am Loch. Sie drehen sich nur,
## wenn keiner hinsieht. Bist du im Garten, schauen sie dich an, sonst ins Loch.
func _update_garden_life() -> void:
	while gnomes.size() < mini(Game.ms + 1, GNOMES.size()):
		var i := gnomes.size()
		var g := Craft.gnome(GNOMES[i][0], Color(GNOMES[i][1]))
		var angler: bool = GNOMES[i][0] == "angel"
		# Die Leiterseite (Winkel 0) bleibt frei
		var a := 1.15 + fmod(i * 1.618, 1.0) * 3.75
		var rr := Game.R + (0.45 if angler else 1.0 + 0.35 * (i % 3))
		g.position = Vector3(cos(a) * rr, 0.1 if angler else 0.02, sin(a) * rr)
		g.rotation.y = atan2(-g.position.x, -g.position.z)
		add_child(g)
		gnomes.append(g)
		player.obstacles.append([g.position, 0.28])
	if player.position.y < -20.0:
		return
	var cam: Camera3D = player.cam
	for i in gnomes.size():
		if GNOMES[i][0] == "angel":
			continue   # angelt, hat zu tun
		var g: Node3D = gnomes[i]
		if (g.global_position - cam.global_position).normalized().dot(-cam.global_transform.basis.z) > 0.45:
			continue
		var target: Vector3 = player.position if player.state == "surface" else Vector3.ZERO
		g.rotation.y = atan2(target.x - g.position.x, target.z - g.position.z)

	var cloth: Array = laundry.get_meta("cloth")
	for i in cloth.size():
		(cloth[i] as Node3D).rotation.x = sin(clock * 1.7 + i * 0.9) * 0.16 + sin(clock * 0.6) * 0.1
	(laundry.get_meta("socks") as Node3D).visible = Game.depth >= 12.0
	newspaper.visible = Game.enc.has("press")
	(newspaper.get_meta("label") as Label3D).text = "„ICH GRABE NACH NEUSEELAND“\nExperten ratlos" if Game.flag("famous") else "ANWOHNER GRÄBT\nSonst nichts passiert"
