extends Node3D
## Baut die Welt auf und führt die Spielschleife aus:
## graben, hochklettern, verkaufen, an der Werkbank aufrüsten, wieder runter.

const ShaftScript := preload("res://scripts/shaft.gd")
const GardenScript := preload("res://scripts/garden.gd")
const StationScript := preload("res://scripts/station.gd")
const DrillScript := preload("res://scripts/drill.gd")
const CapsuleScript := preload("res://scripts/capsule.gd")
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
const BLAST := 0.25            # Anteil eines vollen Korbs, den eine Sprengladung löst,
const BLAST_HITS := 220.0      # aber nie mehr, als so viele Schläge schaffen würden
const BLAST_COOLANT := 10.0    # s Kühlmittel, die es kostet, daneben zu stehen

# Ohne festen Typ, damit die eigenen Eigenschaften der Skripte (state, cam, refresh …) erreichbar sind
var base                     # die Basis des Kapitels: garden.gd oder station.gd
var capsule                  # die Förderkapsel, ab Kapitel 2
var drill                    # Risse, Ereignisse und Sprengladung auf der Sohle, ab Kapitel 2
var curtain: ColorRect       # schwarze Blende für Kapitelwechsel und Umzug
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
var blast_wanted := false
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
var crew: Node3D             # die Kolonne auf der Sohle, ab Kapitel 2
var belts: Array = []        # Becher der Becherwerke
var belt_t := 0.0
var nose_t := 0.0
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
	Game.visiting = false
	var loaded := Game.load_game() and Game.depth > 0.05
	_build_environment()
	player = PlayerScript.new()
	add_child(player)
	dialog = DialogScript.new()
	_build_base()
	shaft = ShaftScript.new()
	add_child(shaft)
	_build_particles()
	hud = HudScript.new()
	add_child(hud)
	bench_ui = WorkbenchScript.new()
	add_child(bench_ui)

	player.dig_pressed.connect(_on_dig)
	player.use_pressed.connect(_on_use)
	player.blast_pressed.connect(_on_blast_pressed)
	player.arrived_base.connect(_on_arrived_base)
	player.descend_started.connect(_on_descend)
	player.lift_called.connect(_visit.bind(false))
	bench_ui.closed.connect(_on_bench_closed)
	bench_ui.capsule_chosen.connect(_on_capsule_chosen)
	bench_ui.move_chosen.connect(_on_move_chosen)
	_build_gold_disc()
	_build_floor_body()
	kids = Node3D.new()
	add_child(kids)
	add_child(dialog)
	dialog.finished.connect(_on_dialog_finished)
	menu = MenuScript.new()
	add_child(menu)
	menu.closed.connect(_on_menu_closed)

	_build_curtain()
	if loaded:
		player.place_at_base()
	if Game.save_locked:
		Game.toast.emit("Dein Spielstand ist aus einer neueren Version. Er bleibt unberührt, gespeichert wird nicht.", "warn")
	_update_origin()
	if capsule:
		capsule.update(0.0)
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
	if Game.night_eur > 0.0:
		Game.toast.emit(tr("Nachtschicht: Die Kolonne hat ohne dich %s verdient.") % Game.fmt_eur(Game.night_eur), "money")
		Game.night_eur = 0.0
	hud.visible = true
	player.cam.make_current()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not bench_ui.visible:
		hud.visible = false
		menu.open_pause()
		get_viewport().set_input_as_handled()
	elif Game.mouse_captured and not bench_ui.visible and not dialog.active and (event.is_action_pressed("site1") or event.is_action_pressed("site2") or event.is_action_pressed("site3")):
		_choose_site(0 if event.is_action_pressed("site1") else (1 if event.is_action_pressed("site2") else 2))
	elif event.is_action_pressed("mute"):
		Sfx.muted = not Sfx.muted
		AudioServer.set_bus_mute(0, Sfx.muted)   # auch die Musik
		Game.toast.emit("Ton aus" if Sfx.muted else "Ton an", "")


func _process(delta: float) -> void:
	cooldown -= delta
	clock += delta
	# Presslufthammer: gedrückt halten hämmert von selbst
	if Game.role_lv("power") >= int(Game.ch["auto_from"]) and Input.is_action_pressed("dig") and Game.mouse_captured:
		_on_dig(false)

	Game.digging = clock - last_hit < 1.0
	Game.away = player.state != "bottom"
	# Vor dem Schacht, sonst hängt der Boden der Kolonne ein Bild hinterher
	Game.update_site(delta)
	_update_helpers(delta)
	if Game.in_capsule():
		Game.check_prize()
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
	base.update(delta)
	if blast_wanted:
		_on_blast_pressed()
	if capsule:
		drill.update(delta, player.state == "bottom" and player.landed() and not bench_ui.visible and not dialog.active)
		capsule.update(delta)
	if old_mole and old_mole.visible and not old_mole.has_meta("sinking"):
		old_mole.position.y = Game.world_y(Game.depth)
	player.set_tool(PlayerScript.HAMMER + Game.lv["drill"] if Game.in_capsule() else Game.lv["tool"])
	player.set_bucket(Game.load_kg / Game.cap_kg(), Game.current_layer()["base"])
	floor_body.position.y = Game.world_y(Game.depth) - 0.1
	player.climb_locked = dialog.active
	# Der alte Maulwurf meldet sich von selbst, unten im Loch
	if player.state == "bottom" and not Game.in_capsule() and not dialog.active and not bench_ui.visible:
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
	if not Game.site.is_empty():
		boosts.append(tr("%s, noch %d s") % [tr(Game.site["name"]), ceili(float(Game.site["left"]))])
	var sonar_text := ""
	if not Game.sonar.is_empty():
		sonar_text = tr("Echolot: %s, noch %s") % [tr(Game.sonar_kind()["name"]), Game.fmt_len(maxf(0.0, float(Game.sonar["d"]) - Game.depth))]
	hud.refresh(zone, p[0], p[1], {
		"combo": combo, "combo_mult": _combo_mult(), "boosts": ", ".join(boosts),
		"sonar": sonar_text, "aim_find": _aimed_find() >= 0 or (Game.in_capsule() and drill.aimed_sign() >= 0), "bag": Game.bag.size(),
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
## fresh = gerade erst geklickt. Gehalten wird nur gegraben, sonst träfe man aus Versehen ein Schild.
func _on_dig(fresh := true) -> void:
	if fresh and Game.in_capsule() and not bench_ui.visible and not dialog.active and drill.aimed_sign() >= 0:
		_choose_site(drill.aimed_sign())
		return
	if cooldown > 0.0 or bench_ui.visible or _moving():
		return
	if dialog.active:
		cooldown = 0.2
		dialog.advance()
		return
	if player.state == "base":
		cooldown = 1.0
		Game.toast.emit(base.DIG_HINT, "")
		return
	if player.state != "bottom" or not player.landed():
		return
	var aimed := _aimed_find()
	if aimed >= 0:
		cooldown = 0.15
		_collect(aimed)
		return
	var room := (Game.cap_kg() - Game.load_kg) / Game.KG_PER_M
	if room <= 0.000001:
		cooldown = 1.0
		Game.hint(Game.text("full"), "warn")
		return
	cooldown = Game.ch["cooldown"][mini(Game.role_lv("power"), Game.ch["cooldown"].size() - 1)]

	var mult := _takt()
	var at := _aim_point()

	var crit := randf() < (0.1 if Game.mod_is("crit") else 0.05)
	var gold := _gold_on()
	var power: float = float(Game.ch["dig_power"]) * Game.power() * mult * (5.0 if crit else 1.0) * (1.5 if Game.mod_is("soft") else 1.0)
	var r := Game.dig(power, room)
	Game.load_kg += r["kg"]
	Game.load_val += r["val"] * (5.0 if gold else 1.0)

	player.do_swing()
	player.shake = 0.05 if crit else 0.02
	if capsule:
		player.shake *= 0.6   # der Hammer läuft durch, da reicht weniger
	var L := Game.current_layer()
	at.y = Game.world_y(Game.depth)
	dirt.global_position = at
	dirt.color = L["spot"]
	dirt.restart()
	_spawn_chunks(at, L, 4 if crit else 2)
	if crit or gold:
		sparks.global_position = at
		sparks.color = Color.WHITE if crit else Color("#ffcf3f")
		sparks.amount = 30 if crit else 10
		sparks.restart()
	if Game.in_capsule() or Game.lv["tool"] == 3:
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
	if not Game.in_capsule() and Game.flag("ringQuest") and not Game.flag("ringFound") and Game.depth >= 10.0 and not _ring_lying() \
			and randf() < (0.12 if Game.depth >= 16.0 else 0.02):
		_spawn_find(_scatter(at), Game.RING)
	if Game.load_kg >= Game.cap_kg() - 0.000001:
		Sfx.play("full")
		Game.toast.emit(Game.text("full_now"), "warn")


## Takt: Schläge innerhalb von 0,8 s bauen ihn auf. Gibt die Stärke des Schlags zurück.
func _takt() -> float:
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
	return mult


# ---------- Auf der Sohle, ab Kapitel 2 ----------
## Neue Schilder hängen da.
func _on_signs_up() -> void:
	Sfx.play("card")
	if not Game.flag("siteHint"):
		Game.flags["siteHint"] = true
		Game.toast.emit("Drei Schilder, drei Stellen. Zeig auf eine, dann zieht die ganze Kolonne dorthin.", "big")


func _choose_site(i: int) -> void:
	if drill == null or i >= drill.signs.size():
		return
	cooldown = 0.25
	drill.pick(i)
	Sfx.play("stamp")
	Sfx.play("jack", 0.8, -6.0)


func _on_site_event(what: String) -> void:
	match what:
		"wasser":
			Sfx.play("splash", 0.6)
			Game.toast.emit(tr("Wasser im Hohlraum! Die Kolonne schöpft %d Sekunden lang.") % roundi(float(Game.site["wet"])), "warn")
			if Game.flag("probeQuest") and not Game.flag("probeDone") and Game.samples() <= Game.SAMPLES:
				Game.toast.emit(tr("Wasserprobe %d von %d. Frau Kowalski freut sich, auf ihre Art.") % [Game.samples(), Game.SAMPLES], "gold")
		"fund":
			Sfx.play("gold")
			Sfx.play("find", 1.2)
			for i in 3:
				var a := randf() * TAU
				_spawn_find(Vector3(cos(a), 0, sin(a)) * randf_range(0.3, 0.9), Game.crystal_find())
			Game.toast.emit(tr("Der Hohlraum ist trocken und voller Kristalle: %s.") % Game.fmt_eur(Game.site["fund"]), "money")
		"fertig":
			Game.toast.emit(tr("Stelle abgebaut: %s tiefer, %s verdient.") % [Game.fmt_len(Game.depth - float(Game.site["d0"])), Game.fmt_eur(roundf(Game.total_eur - float(Game.site["e0"])))], "")


func _on_blast_pressed() -> void:
	blast_wanted = false
	if drill == null or player.state != "bottom" or bench_ui.visible or dialog.active or drill.burning():
		return
	if not player.landed():
		blast_wanted = true   # noch im Fallen gedrückt, gilt ab der Landung
		return
	if Game.load_kg >= Game.cap_kg() - 0.000001:
		Game.toast.emit(Game.text("full"), "warn")
	elif not drill.can_place():
		Game.toast.emit("Die Sprengladung war für diese Fahrt schon dran.", "")
	else:
		drill.place_charge(_aim_point())
		Sfx.play("card", 0.7)


## Die Ladung geht hoch. Der Aushub landet im Korb, auch wenn man schon fährt.
func _on_blasted() -> void:
	var room := (Game.cap_kg() - Game.load_kg) / Game.KG_PER_M
	var hits: float = BLAST_HITS * float(Game.ch["dig_power"]) * Game.power() / float(Game.current_layer()["hard"])
	var way: float = minf(Game.cap_kg() / Game.KG_PER_M * BLAST, hits)
	var was := Game.depth
	var r := Game.dig(1.0e9, minf(room, way))
	Game.load_kg += r["kg"]
	Game.load_val += r["val"] * (5.0 if _gold_on() else 1.0)
	var at := Vector3(0, Game.world_y(was), 0)
	_spawn_chunks(at, Game.current_layer(), 14)
	for p in [dirt, sparks]:
		p.global_position = at
	dirt.color = Game.current_layer()["spot"]
	dirt.restart()
	sparks.color = Color("#ffb45a")
	sparks.amount = 30
	sparks.restart()
	Sfx.play("crit", 0.45, 4.0)
	Sfx.play("dig_hard", 0.4, 2.0)
	Sfx.play("splash", 0.4)
	player.shake = 0.12
	hud.show_gain(tr("RUMMS") + " +" + Game.fmt_len(r["m"]), Color("#ffb45a"))
	if player.state == "bottom":
		player.shake = 0.25
		Game.batt = maxf(0.5, Game.batt - BLAST_COOLANT)
		Game.toast.emit("Das war zu nah. Die Ohren pfeifen, und zehn Sekunden Kühlmittel sind verdampft.", "warn")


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
			Game.hint(tr("Da glitzert was: %s!") % tr(Game.RARITY[r]["name"]), "big")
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
	var reach := 3.2
	var width := 0.17
	for i in finds.size():
		var c: Vector3 = finds[i]["node"].global_position + Vector3(0, 0.05, 0)
		var t := (c - o).dot(d)
		if t < 0.0 or t > reach:
			continue
		# Liegen zwei nebeneinander, gewinnt der, auf den man genauer zielt
		var off := (o + d * t).distance_to(c)
		if off < width:
			best = i
			width = off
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
		Game.hint(Game.text("found") % [tr(Game.RARITY[r]["glow"]), tr(Game.RARITY[r]["name"])], "big" if r >= 2 else "")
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
	Game.hint(tr("Echolot-Ziel erreicht: %s! Der Klumpen liegt in der Sohle.") % tr(k["name"]), "big")


# ---------- Helfer ----------
## Helfer graben laufend und bringen ihren Aushub selbst hoch: das Geld kommt sofort.
func _update_helpers(delta: float) -> void:
	var rate := Game.helper_rate()
	if rate > 0.0:
		var r := Game.dig(rate * delta)
		Game.eur += r["val"]
		Game.total_eur += r["val"]
	var sorted := Game.sort_rate() * delta
	Game.eur += sorted
	Game.total_eur += sorted
	# Nachbarskinder graben sichtbar neben dir (höchstens sechs), später sortieren sie am Aushubberg
	_update_crew(delta)
	var want := 0 if Game.at_camp() else mini(6, int(Game.n["kid"]))
	kids.visible = want > 0
	while kids.get_child_count() < want:
		kids.add_child(_make_kid(kids.get_child_count()))
	kids.position.y = Game.world_y(0.0 if Game.visiting else Game.depth)
	for child in kids.get_children():
		var kid := child as Node3D
		var ph: float = float(kid.get_meta("phase")) + delta * 5.0
		kid.set_meta("phase", ph)
		var arm: Node3D = kid.get_meta("arm")
		arm.rotation.x = sin(ph) * 0.6 - 0.2
		kid.position.y = absf(sin(ph)) * 0.03
	# Maulwürfe werfen ab und zu Erde auf
	if Game.n["mole"] > 0 and not Game.at_camp():
		mole_acc += delta * minf(3.0, Game.n["mole"] * 0.4)
		if mole_acc > 1.0:
			mole_acc = 0.0
			var a := 0.6 + randf() * 5.0
			if Game.visiting:
				dirt.global_position = GardenScript.sort_spot(randi() % 6) + Vector3(-0.8, 0.1, 0)
			else:
				dirt.global_position = Vector3(cos(a) * (Game.R - 0.3), Game.world_y(Game.depth), sin(a) * (Game.R - 0.3))
			dirt.color = Game.current_layer()["base"]
			dirt.restart()


# ---------- Die Kolonne, ab Kapitel 2 ----------
# Jeder Kauf ist unten zu sehen: erst auf der Sohle, dann auf Hängebühnen an der Wand,
# Reihe für Reihe nach oben. Auf der Fahrt kommt man an allen vorbei.
const FLOOR_SPOTS := {"kumpel": [0, 5, 8, 3, 7, 2], "bagger": [4, 1, 9, 6], "bohrer": [-0.22, 0.24, -0.66, 0.68]}   # Bohrer: Winkel vor der Leiter
const WALL_ROWS := {"kumpel": [0.95, 3.0, 5.0, 7.0], "bagger": [2.3, 4.4, 6.4, 8.4], "bohrer": [9.4, 10.8, 12.2]}
const WALL_ORDER := [4, 0, 8, 2, 6, 1, 7, 3, 5]     # neun Bühnen je Reihe, zwischen den Plätzen der Sohle
const CREW_FROM := 1.0              # Winkel, zwischen denen die Kolonne steht, der Rest
const CREW_TO := 5.0                # gehört Leiter und Becherwerken
const ROPE_IN := 6.0                # so hoch über ihrem Platz seilen sich Neue ab
const BELT_ANGLES := [5.55, 0.45, 5.8, 0.72, 5.3]
const BUCKET_GAP := 0.6
var crew_mesh := {}
var team_signs: Array = []

## Kumpel und Bagger arbeiten auf der Sohle, das Becherwerk leert den Korb.
func _update_crew(delta: float) -> void:
	var first := crew == null
	if first:
		if not Game.in_capsule():
			return
		crew = Node3D.new()
		add_child(crew)
	crew.visible = Game.at_camp()
	crew.position.y = Game.world_y(Game.depth)
	_fill_crew("kumpel", _make_kumpel, first)
	_fill_crew("bagger", _make_digger, first)
	_fill_crew("bohrer", _make_rig, first)
	_fill_belts()
	_hang_team_signs()
	Game.haul(delta)
	# Je mehr Becherwerke, desto flotter laufen sie, aber nur mit etwas im Korb
	belt_t = fmod(belt_t + delta * (0.8 + Game.haul_rate() * 0.05 if Game.load_kg > 0.0 else 0.0), BUCKET_GAP)
	for b in belts:
		b.position.y = belt_t
	var wet := Game.site_x("wet") > 0.0 and not Game.site.is_empty()
	var duck := 0.6 if drill and drill.burning() else 1.0
	for w in crew.get_children():
		if not w.has_meta("arm"):
			continue
		if w.has_meta("drop"):
			_rope_in(w, delta)
		elif w.has_meta("home"):
			_go_to_site(w, delta)
		# Eingespielte Leute schwingen auch schneller
		var ph: float = float(w.get_meta("phase")) + delta * float(w.get_meta("pace")) * (0.0 if wet else 1.0) * (1.0 + 0.3 * float(crew.get_meta(w.get_meta("id") + "_x", 0)))
		w.set_meta("phase", ph)
		var arm: Node3D = w.get_meta("arm")
		if w.has_meta("spin"):
			arm.rotation.y = fmod(ph, TAU)
			arm.position.y = float(w.get_meta("spin")) + sin(ph * 0.23) * 0.05
		else:
			arm.rotation.x = sin(ph) * 0.55 - 0.15
		# Brennt die Zündschnur, machen sich alle klein
		w.scale.y = lerpf(w.scale.y, duck, 1.0 - exp(-delta * 8.0))
	if player.state == "bottom":
		if Game.ex.has("nose") and not finds.is_empty():
			nose_t += delta
			if nose_t > 1.5:
				nose_t = 0.0
				_collect(0)
		if Game.follow_camp():
			base.origin_changed()
			base.refresh()
			shaft.base_changed()


## Stellt neue Leute auf. Wer gerade erst gekauft wurde, seilt sich ab, sobald man unten ist.
func _fill_crew(id: String, make: Callable, at_once: bool) -> void:
	var on_floor: Array = FLOOR_SPOTS[id]
	var rows: Array = WALL_ROWS[id]
	var have: int = crew.get_meta(id, 0)
	var want := mini(on_floor.size() + rows.size() * WALL_ORDER.size(), int(Game.n[id]))
	if have == want:
		return
	for i in range(have, want):
		var up := i - on_floor.size()
		var w: Node3D = make.call(i, up >= 0)
		if up < 0 and id == "bohrer":
			w.position = Vector3(cos(on_floor[i]), 0, sin(on_floor[i])) * (Game.R - 0.34)
			w.rotation.y = atan2(-w.position.x, -w.position.z)
		elif up < 0:
			w.position = _around(float(on_floor[i]) / 9.0, 0.38)
			# Bagger stehen schräg, sonst verdeckt der Arm die Risse
			w.rotation.y = atan2(-w.position.x, -w.position.z) + (0.9 if id == "bagger" else 0.0)
		else:
			w.position = _around((WALL_ORDER[up % 9] + 0.5) / 9.0 * 0.95, 0.17)
			w.position.y = rows[up / 9]
			# Kumpel mit dem Gesicht zur Wand, Bagger der Länge nach
			w.rotation.y = atan2(w.position.x, w.position.z) - (PI / 2.0 if id == "bagger" else 0.0)
		if up < 0:
			w.set_meta("home", w.position)
			w.set_meta("turn", w.rotation.y)
		w.set_meta("id", id)
		w.set_meta("phase", randf() * 6.0)
		crew.add_child(w)
		if not at_once:
			w.set_meta("spot", w.position)
			w.set_meta("drop", -minf(0.35, 3.0 / (want - have)) * (i - have))   # einer nach dem anderen
			w.visible = false
	crew.set_meta(id, want)
	for h in Game.HELPERS:
		if h["id"] == id:
			crew.set_meta(id + "_x", Game._doubled(h))


## Pappschilder an der Wand: Hier arbeitet, wer als was eingeteilt ist.
func _hang_team_signs() -> void:
	var key := str(Game.teams) + TranslationServer.get_locale()
	if crew.get_meta("teams", "") == key:
		return
	crew.set_meta("teams", key)
	for s in team_signs:
		s.queue_free()
	team_signs.clear()
	for h in Game.HELPERS:
		var names := PackedStringArray()
		for i in Game.team_pairs(h["id"]).size():
			if Game.teams.has(h["id"] + str(i)):
				names.append(tr(Game.team_pairs(h["id"])[i][int(Game.teams[h["id"] + str(i)])]["name"]))
		if names.is_empty():
			continue
		var s := Craft.sign_board("\n".join(names), Vector2(0.62, 0.1 + 0.11 * names.size()), 0.085, "pappe")
		var a := 0.0   # an der Leiter, dort hängt sonst nichts
		s.position = Vector3(cos(a), 0, sin(a)) * (Game.R - 0.3) + Vector3(0, {"kumpel": 2.1, "bagger": 2.75, "bohrer": 3.4}[h["id"]], 0)
		s.rotation.y = atan2(-cos(a), -sin(a))
		crew.add_child(s)
		team_signs.append(s)


## Wer auf der Sohle steht, rückt an die gewählte Stelle heran und dreht sich zu ihr.
func _go_to_site(w: Node3D, delta: float) -> void:
	var home: Vector3 = w.get_meta("home")
	var goal := home
	var turn: float = w.get_meta("turn")
	var at: Vector3 = drill.spot_at() if drill else Vector3.INF
	if at.is_finite():
		goal = home + (at - home).limit_length(clampf(home.distance_to(at) - 0.55, 0.0, 0.5))
		turn = atan2(at.x - goal.x, at.z - goal.z)
	var way := Vector2(goal.x - w.position.x, goal.z - w.position.z).length()
	var step := w.position.move_toward(Vector3(goal.x, w.position.y, goal.z), delta * 0.7)
	w.position = Vector3(step.x, absf(sin(clock * 9.0)) * 0.05 if way > 0.02 else 0.0, step.z)
	w.rotation.y = lerp_angle(w.rotation.y, turn, 1.0 - exp(-delta * 5.0))


## Am Seil die Wand runter, das letzte Stück zum eigenen Platz.
func _rope_in(w: Node3D, delta: float) -> void:
	if player.state != "bottom" or not player.landed() and not w.visible:
		return
	var t: float = float(w.get_meta("drop")) + delta
	w.set_meta("drop", t)
	if t < 0.0:
		return
	w.visible = true
	var spot: Vector3 = w.get_meta("spot")
	var k := minf(1.0, t / 0.9)
	var wall := Vector3(spot.x, 0, spot.z).normalized() * (Game.R - 0.17)
	var at := wall.lerp(Vector3(spot.x, 0, spot.z), smoothstep(0.75, 1.0, k))
	w.position = Vector3(at.x, spot.y + ROPE_IN * (1.0 - k) * (1.0 - k), at.z)
	if k >= 1.0:
		w.position = spot
		w.scale.y = 0.75   # federt beim Aufkommen kurz nach
		w.remove_meta("drop")
		Sfx.play("knock", randf_range(0.8, 1.1), -8.0)


## Platz auf dem Bogen der Kolonne, t von 0 bis 1.
func _around(t: float, inset: float) -> Vector3:
	var a := lerpf(CREW_FROM, CREW_TO, t)
	return Vector3(cos(a), 0, sin(a)) * (Game.R - inset)


## Netze werden je Aussehen nur einmal gebaut, danach stehen alle auf denselben.
func _crew_part(key: String, build: Callable) -> Mesh:
	if not crew_mesh.has(key):
		crew_mesh[key] = Craft.melt(build.call())
	return crew_mesh[key]


## Brett an zwei Seilen.
func _stage(g: Node3D, w: float) -> void:
	Craft.box(g, Vector3(w, 0.035, 0.26), Color("#8c6235"), Vector3(0, -0.02, 0))
	for x in [-0.5, 0.5]:
		Craft.cyl(g, 0.01, 0.01, 1.9, Color("#c9b78f"), Vector3(x * (w - 0.04), 0.94, 0), Vector3.ZERO, 4)


func _make_kumpel(i: int, on_wall: bool) -> Node3D:
	var g := Node3D.new()
	var v := i % 12
	Craft.place(g, _crew_part("kumpel%d%s" % [v, on_wall], func() -> Node3D:
		var b := Node3D.new()
		b.add_child(Craft.person({"shirt": ["#d9772b", "#3f6b8f", "#7c8a3a", "#a8443a"][v % 4], "pants": ["#3a3f47", "#4a3f33", "#2f4256"][v / 4], "skin": ["#c98f64", "#f0c9a0", "#8f5f41", "#e3b894"][(v + v / 4) % 4],
			"hard": ["#f2c14e", "#f4f4f0", "#f2c14e", "#d8503c", "#5b9bd0"][v % 5], "short": true, "smile": 0.2, "h": 0.6 if on_wall else 0.68, "arms": [0.5, 0.9]}))
		if on_wall:
			_stage(b, 0.42)
		return b))
	var arm := Node3D.new()
	arm.position = Vector3(0.12, 0.7, 0.05) if on_wall else Vector3(0.12, 0.78, 0.18)
	g.add_child(arm)
	Craft.place(arm, _crew_part("hacke", func() -> Node3D:
		var b := Node3D.new()
		Craft.cyl(b, 0.016, 0.016, 0.5, Color("#a0763f"), Vector3(0, -0.1, 0.14), Vector3(0.9, 0, 0))
		Craft.box(b, Vector3(0.03, 0.04, 0.32), Color("#7d8388"), Vector3(0, -0.25, 0.33), Vector3(0.9 - PI / 2.0, 0, 0))
		return b))
	if on_wall:
		arm.scale = Vector3.ONE * 0.6
	g.set_meta("arm", arm)
	g.set_meta("pace", randf_range(5.2, 6.8))
	return g


func _make_digger(i: int, on_wall: bool) -> Node3D:
	var g := Node3D.new()
	var v := i % 4
	var paint := Color(["#f2b61f", "#d9772b", "#5b9bd0", "#c9503f"][v])
	var size := 0.68 if on_wall else 0.9
	Craft.place(g, _crew_part("bagger%d%s" % [v, on_wall], func() -> Node3D:
		var b := Node3D.new()
		var body := Node3D.new()
		body.scale = Vector3.ONE * size
		b.add_child(body)
		for x in [-0.15, 0.15]:
			Craft.box(body, Vector3(0.09, 0.1, 0.46), Color("#33302c"), Vector3(x, 0.05, 0))
		Craft.box(body, Vector3(0.32, 0.14, 0.36), paint, Vector3(0, 0.18, -0.04))
		Craft.box(body, Vector3(0.18, 0.22, 0.2), Color("#b9dff0"), Vector3(-0.05, 0.35, -0.02))
		Craft.box(body, Vector3(0.22, 0.03, 0.24), paint.darkened(0.15), Vector3(-0.05, 0.475, -0.02))
		if on_wall:
			var stage := Node3D.new()
			stage.rotation.y = PI / 2.0
			_stage(stage, 0.56)
			b.add_child(stage)
		return b))
	var arm := Node3D.new()
	arm.position = Vector3(0.1, 0.25, 0.12) * size
	arm.scale = Vector3.ONE * size
	g.add_child(arm)
	Craft.place(arm, _crew_part("arm%d" % v, func() -> Node3D:
		var b := Node3D.new()
		Craft.box(b, Vector3(0.05, 0.05, 0.34), paint, Vector3(0, 0.09, 0.14), Vector3(-0.6, 0, 0))
		Craft.box(b, Vector3(0.045, 0.3, 0.045), paint.darkened(0.1), Vector3(0, 0.05, 0.31), Vector3(-0.25, 0, 0))
		Craft.box(b, Vector3(0.15, 0.1, 0.12), Color("#5c646b"), Vector3(0, -0.12, 0.33), Vector3(0.4, 0, 0))
		return b))
	g.set_meta("arm", arm)
	g.set_meta("pace", randf_range(2.8, 3.6))
	return g


## Brunnenbohrer: ein Dreibein mit Motor, in der Mitte dreht sich die Schnecke.
func _make_rig(i: int, on_wall: bool) -> Node3D:
	var g := Node3D.new()
	var v := i % 3
	var paint := Color(["#3f8f7a", "#b8402c", "#e8e2d0"][v])
	var size := 0.62 if on_wall else 1.0
	Craft.place(g, _crew_part("rig%d%s" % [v, on_wall], func() -> Node3D:
		var b := Node3D.new()
		var body := Node3D.new()
		body.scale = Vector3.ONE * size
		b.add_child(body)
		for k in 3:
			var a := k * TAU / 3.0 + 0.5
			Craft.cyl(body, 0.016, 0.022, 1.22, Color("#5c646b"), Vector3(cos(a) * 0.12, 0.6, sin(a) * 0.12), Vector3(sin(a) * -0.2, 0, cos(a) * 0.2), 5)
		Craft.box(body, Vector3(0.2, 0.2, 0.2), paint, Vector3(0, 1.12, 0))
		Craft.cyl(body, 0.05, 0.05, 0.1, Color("#33302c"), Vector3(0, 1.27, 0))
		Craft.box(body, Vector3(0.13, 0.08, 0.02), Color("#f3eee2"), Vector3(0, 1.12, 0.105))
		if on_wall:
			_stage(b, 0.46)
		return b))
	var arm := Node3D.new()
	arm.scale = Vector3.ONE * size
	arm.position.y = 0.06
	g.add_child(arm)
	Craft.place(arm, _crew_part("schnecke", func() -> Node3D:
		var b := Node3D.new()
		Craft.cyl(b, 0.02, 0.02, 0.95, Color("#8b9299"), Vector3(0, 0.5, 0), Vector3.ZERO, 6)
		for k in 7:
			Craft.box(b, Vector3(0.15, 0.018, 0.06), Color("#c9924a"), Vector3(0, 0.06 + k * 0.09, 0), Vector3(0, k * 0.9, 0.25))
		return b))
	g.set_meta("arm", arm)
	g.set_meta("spin", 0.06)
	g.set_meta("pace", randf_range(7.0, 9.0))
	return g


## Fünf Schienenpaare passen an die Wand, danach bekommt jedes doppelt so viele Becher.
func _fill_belts() -> void:
	var want := mini(BELT_ANGLES.size() * 2, int(Game.n.get("band", 0)))
	while belts.size() < want:
		var i := belts.size()
		var a: float = BELT_ANGLES[i % BELT_ANGLES.size()]
		var holder := Node3D.new()
		holder.position = Vector3(cos(a), 0, sin(a)) * (Game.R - 0.12)
		holder.rotation.y = atan2(-cos(a), -sin(a))
		crew.add_child(holder)
		var lift := 0.0
		if i < BELT_ANGLES.size():
			Craft.place(holder, _crew_part("schiene", func() -> Node3D:
				var b := Node3D.new()
				for x in [-0.14, 0.14]:
					Craft.box(b, Vector3(0.03, 16.0, 0.03), Color("#5c646b"), Vector3(x, 8.0, 0))
				return b))
		else:
			lift = BUCKET_GAP / 2.0
		var cups := Node3D.new()
		var shifted := Node3D.new()
		shifted.position.y = lift
		cups.add_child(shifted)
		holder.add_child(cups)
		Craft.place(shifted, _crew_part("becher", func() -> Node3D:
			var b := Node3D.new()
			for k in 25:
				Craft.box(b, Vector3(0.22, 0.12, 0.12), Color("#d99a1b"), Vector3(0, 0.1 + k * BUCKET_GAP, 0.05))
				Craft.ball(b, 0.08, Color("#8d8782"), Vector3(0, 0.17 + k * BUCKET_GAP, 0.05), Vector3(1.1, 0.6, 0.6))
			return b))
		belts.append(cups)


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
	if Game.visiting:
		g.position = GardenScript.sort_spot(i)
		var to: Vector3 = GardenScript.HILL_POS - g.position
		g.rotation.y = atan2(to.x, to.z)
		return g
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
			Game.hint(Game.text("bonus") % Game.fmt_x(Game.depth_bonus(under_t)), "gold")


## Goldader: etwa alle ein bis zwei Minuten leuchtet die Sohle 10 Sekunden lang golden.
func _update_gold(delta: float) -> void:
	# In Kapitel 2 gibt es keine Goldader, dort wählt man die Erzader
	if player.state == "bottom" and not Game.in_capsule() and not _gold_on() and not bench_ui.visible:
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
	# Das Lager zieht mit, bevor es losgeht. Von innen sieht man davon nichts.
	if Game.in_capsule() and Game.follow_camp():
		player.depth_m = Game.base_depth
		player.capsule_m = Game.base_depth
		Game.origin = Game.base_depth - 0.001   # sonst hält _update_origin() den alten Stand für nah genug
		player.position.y = Game.world_y(player.depth_m)
		shaft.origin_changed()
		Look.set_origin(Game.origin)
		base.origin_changed()
		base.refresh()
		shaft.base_changed()
	var m := Game.roll_mod()
	if capsule:
		capsule.push_button()
		if not Game.flag("crackHint"):
			Game.flags["crackHint"] = true
			Game.toast.emit("Mit R legst du eine Sprengladung, eine pro Fahrt. Danach zügig einsteigen.", "")
	if m.is_empty():
		return
	Sfx.play("card")
	if m["id"] == "gold":
		gold_timer = 10.0
	hud.show_mod_card(Game.text("trip") % [Game.trips + 1, (tr(", Serie %d") % Game.streak) if Game.streak > 0 else ""], m["name"], m["desc"])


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
	if drill and drill.burning():
		drill.blast()   # vor dem Abladen, damit der Aushub noch mitkommt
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
	if drill:
		drill.end_trip()


func _update_lamp(delta: float) -> void:
	if player.below_base() <= 1.0 or bench_ui.visible:
		return
	# In Kapitel 2 läuft das Kühlmittel auf der Sohle und auf der Rückfahrt, nicht auf dem Weg runter
	if Game.in_capsule() and player.state == "climb" and player.climb_dir < 0:
		return
	Game.batt -= delta
	var ratio := Game.batt / Game.lamp_max()
	if ratio < 0.3 and warned < 1:
		warned = 1
		Sfx.play("warn")
		Game.toast.emit(Game.text("low"), "warn")
	if ratio < 0.1 and warned < 2:
		warned = 2
		Sfx.play("warn", 1.2)
		Game.toast.emit(Game.text("very_low"), "warn")
	if Game.batt <= 0.0:
		_faint()


func _faint() -> void:
	# Das Fangnetz von Frau Kowalski rettet alle Klumpen und den halben Korb
	var net := Game.in_capsule() and Game.flag("net")
	Game.load_kg *= 0.5 if net else 0.0
	Game.load_val *= 0.5 if net else 0.0
	# Die Hälfte der Klumpen geht verloren
	var lost := 0 if net else Game.bag.size() / 2
	for i in lost:
		Game.bag.remove_at(randi() % Game.bag.size())
	var items: Array = Game.bag.duplicate()
	Game.bag.clear()
	if not items.is_empty():
		get_tree().create_timer(1.5).timeout.connect(_queue_reveal.bind(items))
	if lost > 0:
		Game.toast.emit(Game.text("lost") % lost, "warn")
	var had_streak := Game.streak
	Game.streak = 0
	_end_trip()
	player.place_at_base()
	if net:
		Game.sell()
		Game.streak = 0
		Game.toast.emit("Notaufstieg! Das Netz hat alle Klumpen und den halben Korb gefangen.", "warn")
	else:
		Game.toast.emit(Game.text("faint"), "warn")
	if had_streak > 1:
		Game.toast.emit(Game.text("streak_lost") % had_streak, "warn")
	Game.save_game()


func _on_use() -> void:
	if _moving():
		return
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
	if Game.at_camp() and base.at_lift():
		_visit(true)
	elif base.at_bench():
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
			if drill and drill.burning():
				return [tr("F  Zündschnur brennt: %d. Ab in die Kapsel!") % ceili(drill.fuse), true]
			if Game.load_kg >= Game.cap_kg() - 0.000001:
				return [Game.text("p_full"), true]
			if zone == "riskant":
				return [Game.text("p_risky"), true]
			if zone == "knapp":
				return [Game.text("p_low"), true]
			if Game.in_capsule() and not drill.signs.is_empty():
				var s: int = drill.aimed_sign()
				return ["Klick auf ein Schild oder 1, 2, 3: Wo graben wir?", true] if s < 0 else [tr("Klick  hier graben: %s") % tr(Game.offers[s]["name"]), true]
			if _aimed_find() >= 0:
				return ["Klick  Klumpen aufheben", false]
			if _gold_on():
				return ["Klick  Goldader! Schnell, jeder Schlag ×5", true]
			return [Game.text("p_blast" if drill and drill.can_place() else "p_dig"), false]
		"climb":
			if drill and drill.burning():
				return [tr("Zündschnur brennt: %d") % ceili(drill.fuse), true]
			return [Game.text("p_up" if player.climb_dir > 0 else "p_down"), false]
		_:
			if dialog.active:
				return ["", false]
			var npc: String = base.near_npc()
			if npc != "":
				return [tr("E  Mit %s reden") % tr(Game.NPCS[npc]["short"]), false]
			if Game.visiting:
				return [Game.text("p_garden"), false]
			if Game.at_camp() and base.at_lift():
				return [Game.text("p_lift"), false]
			if base.at_bench():
				return ["E  Werkbank öffnen", false]
			return [Game.text("p_base") % (Game.trips + 1), false]


# ---------- Basis wechseln ----------
## Baut die Basis des aktuellen Kapitels und, wenn nötig, die Kapsel.
func _build_base() -> void:
	if base:
		base.queue_free()
	base = (StationScript if Game.at_camp() else GardenScript).new()
	base.player = player
	base.dialog = dialog
	add_child(base)
	player.base = base
	# Im Lager gibt es keinen Himmel, auch nicht als Spiegelung in den Pfützen
	var camp := Game.at_camp()
	env.background_mode = Environment.BG_COLOR if camp else Environment.BG_SKY
	env.background_color = Color("#0b0908")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR if camp else Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color("#c9b8a0") if camp else Color.BLACK
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED if camp else Environment.REFLECTION_SOURCE_BG
	if Game.in_capsule() and capsule == null:
		capsule = CapsuleScript.new()
		capsule.player = player
		add_child(capsule)
		drill = DrillScript.new()
		drill.player = player
		drill.signs_up.connect(_on_signs_up)
		Game.site_event.connect(_on_site_event)
		drill.blasted.connect(_on_blasted)
		add_child(drill)


func _build_curtain() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	curtain = ColorRect.new()
	curtain.color = Color("#14100d")
	curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	curtain.visible = false
	layer.add_child(curtain)


## Läuft gerade ein Umzug? Solange sind Graben und Werkbank gesperrt.
func _moving() -> bool:
	return curtain.visible


## Blendet ab, führt change aus, setzt den Spieler an die neue Basis und blendet wieder auf.
func _change_base(change: Callable) -> void:
	if _moving():
		return
	player.input_enabled = false
	curtain.modulate.a = 0.0
	curtain.visible = true
	var tw := create_tween()
	tw.tween_property(curtain, "modulate:a", 1.0, 0.5)
	tw.tween_callback(func():
		if change.call():
			_base_changed())
	tw.tween_interval(0.5)
	tw.tween_property(curtain, "modulate:a", 0.0, 0.7)
	tw.tween_callback(func():
		curtain.visible = false
		player.input_enabled = true)


func _base_changed() -> void:
	for f in finds:
		f["node"].queue_free()
	finds.clear()
	_end_trip()
	_arrive()
	Sfx.play("full", 0.7)


## Stellt den Spieler an die Basis und richtet die Welt nach ihr aus.
func _arrive() -> void:
	player.place_at_base()
	_update_origin()
	base.origin_changed()
	base.refresh()
	shaft.base_changed()


## Mit dem Aufzug in den Garten (up) oder zurück ins Lager. Klumpen in der Sohle bleiben liegen.
func _visit(up: bool) -> void:
	if _moving() or dialog.active:
		return
	Sfx.play("jack", 0.5, -10.0)
	_change_base(func() -> bool:
		Game.visiting = up
		for k in kids.get_children():
			kids.remove_child(k)   # die Kinder stehen gleich woanders
			k.queue_free()
		_build_base()
		_arrive()
		if up and not Game.flag("wasBack"):
			Game.flags["wasBack"] = true
			Game.toast.emit("Tageslicht! Das gibt es also noch.", "big")
		return false)


func _on_capsule_chosen() -> void:
	bench_ui.close_ui()
	_change_base(func() -> bool:
		if not Game.buy_capsule():
			return false
		_build_base()
		Game.toast.emit("Willkommen im Bohrlager. Gegraben wird weiter von Hand, nur der Weg ist kürzer.", "big")
		Game.toast.emit("Die Kapsel steht über dem Loch. Mit F steigst du ein.", "")
		Game.toast.emit("Im Lager fährt ein Aufzug. Der Garten ist noch da, wo er war.", "")
		return true)


func _on_move_chosen() -> void:
	bench_ui.close_ui()
	_change_base(func() -> bool:
		if not Game.move_base():
			return false
		Game.toast.emit(tr("Umgezogen! Das Lager steht jetzt auf %s m. Der Kaffee ist noch warm.") % Game.fmt_num(Game.base_depth), "big")
		return true)


# ---------- Nullpunkt der Welt ----------
## Hält den Spieler nahe am Nullpunkt, weil Godot weit draußen ungenau rechnet (siehe
## Game.origin). An der Basis liegt der Nullpunkt genau dort, unterwegs wird er nachgezogen,
## sobald man weiter als ORIGIN_REACH entfernt ist. Zu sehen ist davon nichts.
func _update_origin() -> void:
	var want := Game.origin
	if player.state == "base":
		want = Game.here_depth()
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
	env.ambient_light_energy = (0.3 if Game.at_camp() else 0.04) + 0.96 * day
	var ratio := clampf(Game.batt / Game.lamp_max(), 0.0, 1.0)
	var flick := 1.0
	if not Game.in_capsule() and ratio < 0.25 and randf() < (0.25 - ratio) * 1.2:
		flick = 0.15
	var on := 1.0 if Game.batt > 0.0 else 0.0
	player.lamp.light_energy = (1.8 + Game.lv["lamp"] * 0.5) * flick * on * (1.0 if not Game.in_capsule() or player.state == "bottom" else (0.35 if player.state == "climb" else 0.2))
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
