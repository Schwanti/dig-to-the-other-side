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
var hill_label: Label3D
var hill_obstacle: Array = []
var quest_timer := 0.0
# Begegnungen
var dialog
var actors: Dictionary = {}     # Figur -> {"node": Node3D, "bang": Label3D, "head": Node3D}
var old_mole: Node3D
# Fortschritt und Atmosphäre
var tafel_gauge
var menu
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
	bench_ui.closed.connect(func(): player.input_enabled = true)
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
	menu = MenuScript.new()
	add_child(menu)

	var loaded := Game.load_game() and Game.depth > 0.05
	if loaded:
		player.place_on_surface()
	Music.set_place(maxf(0.0, -player.position.y) if loaded else 0.0, 1.0)
	# Startbildschirm: das Spiel wartet, bis man auf Losgraben oder Weitergraben klickt
	menu.open_start(loaded)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not bench_ui.visible:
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
	player.set_tool(Game.lv["tool"])
	player.set_bucket(Game.load_kg / Game.cap_kg(), Game.current_layer()["spot"])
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
		ambient_acc = 2.5 + randf() * 5.0
		Sfx.play("chirp" if player.position.y > -2.0 else "drip", randf_range(0.9, 1.15), -6.0)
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
		sonar_text = tr("Echolot: %s · noch %s") % [tr(Game.sonar_kind()["name"]), Game.fmt_len(maxf(0.0, float(Game.sonar["d"]) - Game.depth))]
	hud.refresh(zone, p[0], p[1], {
		"combo": combo, "combo_mult": _combo_mult(), "boosts": " · ".join(boosts),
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
		Game.toast.emit("Hier oben wird nicht gegraben. Mit F geht es die Leiter runter.", "")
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
		Sfx.play("dig", randf_range(0.85, 1.1) * (1.0 + float(L["hard"]) * 0.12))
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
		Game.toast.emit("Herrn Krügers Ehering! Innen steht „H & K 1962“. Bring ihn ihm.", "gold")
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
	var shirt := Color(SHIRTS[i % SHIRTS.size()])
	var parts := [
		[_mesh_box(Vector3(0.22, 0.5, 0.18)), Color("#2f3b55"), Vector3(0, 0.25, 0)],
		[_mesh_cyl(0.15, 0.13, 0.45), shirt, Vector3(0, 0.72, 0)],
		[_mesh_sphere(0.13, false), Color("#f0c9a0"), Vector3(0, 1.08, 0)],
		[_mesh_sphere(0.135, true), Color(SHIRTS[(i + 2) % SHIRTS.size()]), Vector3(0, 1.1, 0)],
	]
	for p in parts:
		var mi := MeshInstance3D.new()
		mi.mesh = p[0]
		mi.material_override = _mat(p[1])
		mi.position = p[2]
		g.add_child(mi)
	var arm := Node3D.new()
	arm.position = Vector3(0, 0.85, 0.12)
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
	var cont := Node3D.new()
	cont.position = CONTAINER_POS
	cont.rotation.y = 0.5
	add_child(cont)
	var yel := Color("#e0a21c")
	for part in [
		[Vector3(2.4, 0.08, 1.4), Vector3(0, 0.1, 0)],
		[Vector3(2.4, 1.0, 0.08), Vector3(0, 0.55, 0.7)],
		[Vector3(2.4, 1.0, 0.08), Vector3(0, 0.55, -0.7)],
		[Vector3(0.08, 1.0, 1.4), Vector3(1.2, 0.55, 0)],
		[Vector3(0.08, 1.0, 1.4), Vector3(-1.2, 0.55, 0)],
	]:
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh_box(part[0])
		mi.material_override = _mat(yel, 0.6)
		mi.position = part[1]
		cont.add_child(mi)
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
	hill_label = Label3D.new()
	hill_label.font_size = 64
	hill_label.pixel_size = 0.008
	hill_label.outline_size = 12
	hill_label.modulate = Color("#e8c9a0")
	hill_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(hill_label)
	hill_obstacle = [HILL_POS, 1.0]
	player.obstacles.append(hill_obstacle)
	_sign("CONTAINER", CONTAINER_POS + Vector3(0, 1.7, 0), Color("#e0a21c"))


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
	player.obstacles.append([TAFEL_POS, 1.0])

	# Auftragstafel, zum Loch gedreht
	var board := Node3D.new()
	board.position = BOARD_POS
	board.rotation.y = atan2(-BOARD_POS.x, -BOARD_POS.z)
	add_child(board)
	for part in [
		[Vector3(0.08, 1.9, 0.08), Color("#5e3f22"), Vector3(-0.8, 0.95, 0)],
		[Vector3(0.08, 1.9, 0.08), Color("#5e3f22"), Vector3(0.8, 0.95, 0)],
		[Vector3(1.7, 1.1, 0.04), Color("#2c3a2a"), Vector3(0, 1.35, 0)],
	]:
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh_box(part[0])
		mi.material_override = _mat(part[1])
		mi.position = part[2]
		board.add_child(mi)
	board_label = Label3D.new()
	board_label.font_size = 40
	board_label.pixel_size = 0.0035
	board_label.width = 440.0
	board_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	board_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	board_label.modulate = Color("#f0ead8")
	board_label.position = Vector3(0, 1.35, 0.03)
	board.add_child(board_label)
	_update_board()


func _update_board() -> void:
	# Volumen des Lochs als Kegel aufgeschüttet: r wächst mit der dritten Wurzel der Tiefe
	var vol := PI * Game.R * Game.R * Game.depth
	var r := clampf(pow(vol / (0.2 * PI), 1.0 / 3.0), 0.5, 17.0)
	var h := r * 0.6
	pile.scale = Vector3(r, h, r)
	pile.position.y = h / 2.0 - 0.05
	hill_label.position = HILL_POS + Vector3(0, h + 1.2, 0)
	hill_label.text = tr("AUSHUBBERG") + "\n%s m³" % Game.fmt_num(roundf(vol))
	hill_obstacle[1] = r * 0.92
	var lines := PackedStringArray([tr("AUFTRÄGE")])
	for l in Game.quest_lines():
		lines.append("□ " + l)
	board_label.text = "\n".join(lines)


# ---------- Begegnungen ----------
func _build_actors() -> void:
	for id in Game.NPCS.keys():
		var N: Dictionary = Game.NPCS[id]
		if not N.has("look"):
			continue
		var node := _make_person(N["look"])
		var pos: Vector3 = N["pos"]
		node.position = pos
		node.rotation.y = atan2(-pos.x, -pos.z)   # Blick zum Loch
		node.visible = false
		add_child(node)
		var bang := Label3D.new()
		bang.text = "!"
		bang.font_size = 160
		bang.pixel_size = 0.004
		bang.outline_size = 24
		bang.modulate = Color("#f2c14e")
		bang.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		bang.position.y = 2.25
		node.add_child(bang)
		actors[id] = {"node": node, "bang": bang, "head": node.get_meta("head")}
		player.obstacles.append([pos, 0.45])


func _update_actors(_delta: float) -> void:
	for id in actors.keys():
		var a: Dictionary = actors[id]
		var node: Node3D = a["node"]
		var pending := not Game.pending_for(id).is_empty()
		node.visible = Game.npc_visible(id)
		var bang: Label3D = a["bang"]
		bang.visible = pending
		bang.position.y = 2.25 + sin(clock * 4.0) * 0.06
		var head: Node3D = a["head"]
		var talking: bool = dialog.active and dialog.enc_data.get("npc", "") == id
		head.position.y = 1.7 + (absf(sin(clock * 8.0)) * 0.02 if talking else 0.0)
	if old_mole and old_mole.visible and not old_mole.has_meta("sinking"):
		old_mole.position.y = -Game.depth


func _near_npc() -> String:
	if player.state != "surface":
		return ""
	var best := ""
	var best_d := 2.9
	for id in actors.keys():
		var node: Node3D = actors[id]["node"]
		if not node.visible or Game.pending_for(id).is_empty():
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
	var body := MeshInstance3D.new()
	body.mesh = _mesh_sphere(0.2, false)
	body.material_override = _mat(Color("#3b2a22"))
	body.scale = Vector3(1.0, 0.75, 1.3)
	body.position.y = 0.12
	old_mole.add_child(body)
	var nose := MeshInstance3D.new()
	nose.mesh = _mesh_sphere(0.04, false)
	nose.material_override = _mat(Color("#e79aa0"))
	nose.position = Vector3(0, 0.14, 0.27)
	old_mole.add_child(nose)
	for x in [-0.06, 0.06]:
		var glass := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.026
		tm.outer_radius = 0.036
		glass.mesh = tm
		glass.material_override = _mat(Color("#cfcfcf"), 0.3)
		glass.position = Vector3(x, 0.2, 0.22)
		glass.rotation.x = PI / 2.0
		old_mole.add_child(glass)
	add_child(old_mole)
	var at := _aim_point()
	old_mole.position = Vector3(at.x * 0.6, -Game.depth, at.z * 0.6)
	var cam_pos: Vector3 = player.cam.global_position
	old_mole.rotation.y = atan2(cam_pos.x - old_mole.position.x, cam_pos.z - old_mole.position.z)


## Eine einfache Figur aus Grundformen, +Z ist vorne.
func _make_person(look: Dictionary) -> Node3D:
	var g := Node3D.new()
	var add := func(mesh: Mesh, color: Color, pos: Vector3) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = _mat(color)
		mi.position = pos
		g.add_child(mi)
		return mi
	add.call(_mesh_box(Vector3(0.3, 0.85, 0.22)), Color(look["pants"]), Vector3(0, 0.425, 0))
	add.call(_mesh_cyl(0.22, 0.2, 0.66), Color(look["shirt"]), Vector3(0, 1.18, 0))
	add.call(_mesh_box(Vector3(0.09, 0.6, 0.1)), Color(look["shirt"]), Vector3(-0.27, 1.13, 0))
	add.call(_mesh_box(Vector3(0.09, 0.6, 0.1)), Color(look["shirt"]), Vector3(0.27, 1.13, 0))
	var head: MeshInstance3D = add.call(_mesh_sphere(0.16, false), Color(look["skin"]), Vector3(0, 1.7, 0))
	for x in [-0.055, 0.055]:
		var eye: MeshInstance3D = add.call(_mesh_sphere(0.022, false), Color("#1b1b1b"), Vector3(x, 0.03, 0.145))
		eye.reparent(head, false)
	if look.has("hat"):
		add.call(_mesh_cyl(0.17, 0.17, 0.07), Color(look["hat"]), Vector3(0, 1.83, 0))
		add.call(_mesh_box(Vector3(0.22, 0.02, 0.12)), Color(look["hat"]), Vector3(0, 1.8, 0.15))
	if look.has("hard"):
		add.call(_mesh_sphere(0.18, true), Color(look["hard"]), Vector3(0, 1.75, 0))
	if look.has("hair"):
		add.call(_mesh_sphere(0.17, true), Color(look["hair"]), Vector3(0, 1.72, -0.02))
	match look.get("prop", ""):
		"bag": add.call(_mesh_box(Vector3(0.32, 0.26, 0.1)), Color("#6b4a2a"), Vector3(0.32, 0.98, 0.04))
		"hammer":
			add.call(_mesh_box(Vector3(0.04, 0.36, 0.04)), Color("#8c6235"), Vector3(0.3, 0.92, 0.12))
			add.call(_mesh_box(Vector3(0.15, 0.05, 0.05)), Color("#888888"), Vector3(0.3, 1.1, 0.12))
		"clipboard": add.call(_mesh_box(Vector3(0.24, 0.32, 0.02)), Color("#a77a45"), Vector3(0, 1.15, 0.24))
		"camera": add.call(_mesh_box(Vector3(0.2, 0.14, 0.12)), Color("#1b1b1b"), Vector3(0.16, 1.42, 0.2))
	g.set_meta("head", head)
	return g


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
			Game.toast.emit("GOLDADER! 10 Sekunden lang ist jeder Schlag 5× so viel wert.", "gold")
	gold_disc.visible = _gold_on()
	if gold_disc.visible:
		gold_disc.position.y = -Game.depth + 0.012
		gold_mat.albedo_color.a = 0.25 + 0.15 * sin(clock * 9.0)


func _on_descend() -> void:
	var m := Game.roll_mod()
	Sfx.play("card")
	if m["id"] == "gold":
		gold_timer = 10.0
	hud.show_mod_card(tr("Gang %d%s") % [Game.trips + 1, (tr("  ·  Serie %d") % Game.streak) if Game.streak > 0 else ""], m["name"], m["desc"])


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
		Game.toast.emit("Gleich ist es dunkel! Hoch, sofort!", "warn")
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
	Game.toast.emit("Licht aus! Die Nachbarskinder haben dich rausgezogen. Der Eimer ist weg.", "warn")
	if had_streak > 1:
		Game.toast.emit(tr("Deine Serie von %d Gängen ist gerissen.") % had_streak, "warn")
	Game.save_game()


func _on_use() -> void:
	if dialog.active:
		dialog.advance()
		return
	var npc := _near_npc()
	if npc != "":
		dialog.start(Game.pending_for(npc))
		return
	if player.state == "surface" and Vector2(player.position.x - BENCH_POS.x, player.position.z - BENCH_POS.z).length() < 2.6:
		player.input_enabled = false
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
				return ["Klick  GOLDADER! Schnell graben, jeder Schlag ×5", true]
			return ["Klick  graben   ·   F  hochklettern", false]
		"climb":
			return ["Klettert hoch …   F  umkehren" if player.climb_dir > 0 else "Klettert runter …   F  umkehren", false]
		_:
			if dialog.active:
				return ["", false]
			var npc := _near_npc()
			if npc != "":
				return [tr("E  Mit %s reden") % tr(Game.NPCS[npc]["short"]), false]
			if Vector2(player.position.x - BENCH_POS.x, player.position.z - BENCH_POS.z).length() < 2.6:
				return ["E  Werkbank öffnen", false]
			return [tr("F  Sofort wieder runter in Gang %d") % (Game.trips + 1), true]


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
	sky_mat.sky_top_color = Color("#3f8fe0")
	sky_mat.sky_horizon_color = Color("#cfe9f7")
	sky_mat.ground_horizon_color = Color("#cfe9f7")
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
	# Kräftigere Farben für den Low-Poly-Stil
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.18
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	sun.light_color = Color(1.0, 0.95, 0.86)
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


func _sign(text: String, pos: Vector3, color := Color("#ff8a3d")) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = 0.006
	l.outline_size = 12
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = pos
	add_child(l)


## Stellt ein Modell in den Garten. rot_y in Bogenmaß.
func _place(path: String, scale: float, pos: Vector3, rot_y := 0.0, palette: Dictionary = {}) -> Node3D:
	var n := Look.model(path, scale, palette)
	n.position = pos
	n.rotation.y = rot_y
	add_child(n)
	return n


## Frei für Deko? Nicht am Loch, nicht auf Wegen, bei Figuren, Werkbank, Tafeln und Berg.
func _free_spot(p: Vector3) -> bool:
	var flat := Vector2(p.x, p.z)
	if flat.length() < Game.R + 1.5:
		return false
	for c in [BENCH_POS, CONTAINER_POS, BOARD_POS, TAFEL_POS, Vector3(-4, 0, -16)]:
		if flat.distance_to(Vector2(c.x, c.z)) < 3.0:
			return false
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
	ground.material = Look.ground("sparse_grass", Color("#4a7d2f"), Color("#6aa142"), Color("#a3cf63"), 0.35)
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
	tm.inner_radius = Game.R + 0.02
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
	for h in [["suburban/building-type-d", Vector3(26, 0, -24), -0.6], ["suburban/building-type-c", Vector3(-30, 0, -22), 0.7],
			["suburban/building-type-h", Vector3(30, 0, 14), -2.2], ["suburban/building-type-b", Vector3(-6, 0, 34), PI]]:
		_place(h[0], 7.5, h[1], h[2])

	# Bäume
	for t in [["nature/tree_oak", -7.0, -5.0, 4.2], ["nature/tree_default", -9.0, -12.0, 4.0], ["nature/tree_detailed", 14.0, 8.0, 4.5],
			["nature/tree_fat", -16.0, 10.0, 4.6], ["nature/tree_oak", 10.0, -9.0, 4.4], ["suburban/tree-large", 17.0, -3.0, 8.0],
			["suburban/tree-large", 5.0, -19.0, 8.5], ["nature/tree_default", 19.0, 15.0, 4.0]]:
		_place(t[0], t[3], Vector3(t[1], 0.0, t[2]), rng.randf() * TAU, Look.GARDEN_PALETTE)
		player.obstacles.append([Vector3(t[1], 0.0, t[2]), 0.5])

	# Gartenzaun vorne
	for i in 15:
		_place("suburban/fence", 4.2, Vector3(-14.0 + i * 2.0, 0.0, 9.0))

	# Gras, Büsche, Steine und Pilze verstreut
	var deco := [["nature/grass", 3.0, 70], ["nature/grass_large", 3.0, 40], ["nature/plant_bush", 3.0, 10],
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
	for part in [
		[Vector3(2.8, 2.3, 1.6), Color("#a8774a"), Vector3(0, 1.15, -1.4)],
		[Vector3(3.1, 0.12, 2.2), Color("#4f5866"), Vector3(0, 2.4, -1.25)],
	]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = part[0]
		mi.mesh = bm
		mi.material_override = _mat(part[1])
		mi.position = part[2]
		bench.add_child(mi)
	# Werkzeug an der Schuppenwand
	for t in [["survival/tool-shovel-upgraded", -0.9], ["survival/tool-pickaxe", -0.45], ["survival/tool-shovel", 0.0]]:
		var tool := Look.model(t[0], 3.2)
		tool.position = Vector3(t[1], 0.0, -0.55)
		tool.rotation.x = -0.12
		bench.add_child(tool)
	var barrel := Look.model("survival/barrel", 3.0)
	barrel.position = Vector3(1.6, 0, -0.4)
	bench.add_child(barrel)
	_sign("WERKBANK", BENCH_POS + Vector3(0, 2.0, 0))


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
