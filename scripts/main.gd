extends Node3D
## Baut die Welt auf und führt die Spielschleife aus:
## graben, hochklettern, verkaufen, an der Werkbank aufrüsten, wieder runter.

const ShaftScript := preload("res://scripts/shaft.gd")
const GardenScript := preload("res://scripts/garden.gd")
const PlayerScript := preload("res://scripts/player.gd")
const HudScript := preload("res://scripts/hud.gd")
const WorkbenchScript := preload("res://scripts/workbench_ui.gd")
const DialogScript := preload("res://scripts/dialog_ui.gd")
const MenuScript := preload("res://scripts/menu.gd")
const Look := preload("res://scripts/look.gd")
const Craft := preload("res://scripts/craft.gd")
const Paper := preload("res://scripts/paper.gd")
const SHIRTS := ["#3c8dde", "#e0533d", "#46b06a", "#f2b632", "#a05cc9", "#e07ab0"]
const ORIGIN_REACH := 1000.0
const COOLDOWN := [0.24, 0.26, 0.32, 0.1]   # Pause zwischen zwei Schlägen je Werkzeug

# Ohne festen Typ, damit die eigenen Eigenschaften der Skripte (state, cam, refresh …) erreichbar sind
var base                     # die Basis des Kapitels, im Garten garden.gd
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
# Helfer
var kids: Node3D
var mole_acc := 0.0
var quest_timer := 0.0
# Begegnungen
var dialog
var old_mole: Node3D
# Fortschritt und Atmosphäre
var menu
var small_talk := 0
var ambient_acc := 3.0
# Erdbrocken mit Physik
var floor_body: StaticBody3D
var chunks: Array = []
var chunk_mats: Dictionary = {}


func _ready() -> void:
	Paper.setup()
	Look.forget_grounds()   # nach „Neu anfangen“ gibt es die alten Böden nicht mehr
	Game.origin = 0.0
	_build_environment()
	player = PlayerScript.new()
	add_child(player)
	base = GardenScript.new()
	base.player = player
	add_child(base)
	player.base = base
	shaft = ShaftScript.new()
	add_child(shaft)
	_build_particles()
	hud = HudScript.new()
	add_child(hud)
	bench_ui = WorkbenchScript.new()
	add_child(bench_ui)

	player.dig_pressed.connect(_on_dig)
	player.use_pressed.connect(_on_use)
	player.arrived_base.connect(_on_arrived_base)
	player.descend_started.connect(_on_descend)
	bench_ui.closed.connect(_on_bench_closed)
	_build_gold_disc()
	_build_floor_body()
	kids = Node3D.new()
	add_child(kids)
	dialog = DialogScript.new()
	add_child(dialog)
	base.dialog = dialog
	dialog.finished.connect(_on_dialog_finished)
	menu = MenuScript.new()
	add_child(menu)
	menu.closed.connect(_on_menu_closed)

	var loaded := Game.load_game() and Game.depth > 0.05
	if loaded:
		player.place_at_base()
	if Game.save_locked:
		Game.toast.emit("Dein Spielstand ist aus einer neueren Version. Er bleibt unberührt, gespeichert wird nicht.", "warn")
	_update_origin()
	Music.set_place(player.depth_m if loaded else 0.0, 1.0)
	shaft.update_depth(Game.depth, player.depth_m)
	base.refresh()
	# Startbildschirm: das Spiel wartet, bis man auf Losgraben oder Weitergraben klickt
	hud.visible = false
	base.menu_cam.make_current()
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

	_update_origin()
	_update_lamp(delta)
	shaft.update_depth(Game.depth, player.depth_m)
	_update_light()
	Music.set_place(player.depth_m, Game.batt / Game.lamp_max())
	_update_bonus(delta)
	_update_gold(delta)
	_update_finds()
	if not Game.sonar.is_empty() and Game.depth >= float(Game.sonar["d"]):
		_sonar_reached()
	_update_helpers(delta)
	base.update(delta)
	if old_mole and old_mole.visible and not old_mole.has_meta("sinking"):
		old_mole.position.y = Game.world_y(Game.depth)
	player.set_tool(Game.lv["tool"])
	player.set_bucket(Game.load_kg / Game.cap_kg(), Game.current_layer()["base"])
	floor_body.position.y = Game.world_y(Game.depth) - 0.1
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
		base.refresh()
	# Geräuschkulisse: oben Vögel, unten Tropfen
	ambient_acc -= delta
	if ambient_acc <= 0.0:
		ambient_acc = 4.0 + randf() * 6.0
		if player.depth_m < 2.0:
			Sfx.play("chirp" if randf() < 0.65 else "chirp2", randf_range(0.95, 1.06), -6.0)
		else:
			Sfx.play("drip", randf_range(0.85, 1.2), -8.0)
	if clock - last_hit > 0.8:
		combo = 0
		combo_level = 0

	var zone := Game.return_zone(player.below_base(), player.state == "base" or player.below_base() < 1.0)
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
		"player_depth": player.depth_m, "show_player": player.state != "bottom",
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
	if player.state == "base":
		cooldown = 1.0
		Game.toast.emit(base.DIG_HINT, "")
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
	var power := 0.03 * Game.power() * mult * (5.0 if crit else 1.0) * (1.5 if Game.mod_is("soft") else 1.0)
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
	g.position = Vector3(at.x, Game.world_y(Game.depth) - 0.015, at.z)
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
		node.position.y = Game.world_y(Game.depth) - 0.015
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
	kids.position.y = Game.world_y(Game.depth)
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
			dirt.global_position = Vector3(cos(a) * (Game.R - 0.3), Game.world_y(Game.depth), sin(a) * (Game.R - 0.3))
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


# ---------- Begegnungen ----------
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
	old_mole.position = Vector3(at.x * 0.6, Game.world_y(Game.depth), at.z * 0.6)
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
	if player.state != "bottom" or Game.below_base(Game.depth) <= 1.0 or bench_ui.visible:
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
		gold_disc.position.y = Game.world_y(Game.depth) + 0.012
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
	var fy := Game.world_y(Game.depth)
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


# ---------- An der Basis ankommen, Verkaufen, Ohnmacht ----------
func _on_arrived_base() -> void:
	var items: Array = Game.bag.duplicate()
	Game.bag.clear()
	var knapp := Game.batt / Game.lamp_max() < 0.1 and Game.below_base(Game.depth) > 3.0 and (Game.load_kg > 0.0 or not items.is_empty())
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
	if player.below_base() <= 1.0 or bench_ui.visible:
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
	player.place_at_base()
	Game.toast.emit("Licht aus! Die Nachbarskinder haben dich rausgezogen. Der Eimer ist weg, dein Stolz auch.", "warn")
	if had_streak > 1:
		Game.toast.emit(tr("Deine Serie von %d Gängen ist gerissen.") % had_streak, "warn")
	Game.save_game()


func _on_use() -> void:
	if dialog.active:
		dialog.advance()
		return
	var npc: String = base.near_npc()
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
	if base.at_bench():
		player.input_enabled = false
		hud.visible = false
		bench_ui.open()
	else:
		Game.toast.emit(base.BENCH_HINT if player.state == "base" else base.BENCH_HINT_AWAY, "")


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
			var npc: String = base.near_npc()
			if npc != "":
				return [tr("E  Mit %s reden") % tr(Game.NPCS[npc]["short"]), false]
			if base.at_bench():
				return ["E  Werkbank öffnen", false]
			return [tr("F  Wieder runter, Gang %d") % (Game.trips + 1), false]


# ---------- Nullpunkt der Welt ----------
## Hält den Spieler nahe am Nullpunkt, weil Godot weit draußen ungenau rechnet (siehe
## Game.origin). An der Basis liegt der Nullpunkt genau dort, unterwegs wird er nachgezogen,
## sobald man weiter als ORIGIN_REACH entfernt ist. Zu sehen ist davon nichts.
func _update_origin() -> void:
	var want := Game.origin
	if player.state == "base":
		want = Game.base_depth
	elif absf(player.depth_m - Game.origin) > ORIGIN_REACH:
		want = snappedf(player.depth_m, 250.0)
	if want == Game.origin:
		return
	var shift := want - Game.origin
	Game.origin = want
	player.position.y = Game.world_y(player.depth_m)
	shaft.origin_changed()
	base.origin_changed()
	Look.set_origin(want)
	# Alles, was gerade frei herumliegt oder fliegt. Der Rest bekommt seinen Platz jedes Bild neu.
	for b in chunks:
		if is_instance_valid(b):
			b.position.y += shift
	for node in [dirt, sparks]:
		node.position.y += shift
		node.emitting = false


# ---------- Licht ----------
func _update_light() -> void:
	# Tageslicht hängt an der echten Tiefe, nicht an der Basis
	var under: float = player.depth_m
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


