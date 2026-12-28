extends Node3D
## Basis von Kapitel 2: das Bohrlager, ein runder Raum im Schacht, der mit nach unten zieht.
## Bietet main.gd dasselbe an wie garden.gd. y = 0 ist der Boden des Lagers.

const Look := preload("res://scripts/look.gd")
const Craft := preload("res://scripts/craft.gd")
const Paper := preload("res://scripts/paper.gd")

const RADIUS := 4.2
const HEIGHT := 3.6
const DIG_HINT := "Hier nicht, das ist der Fußboden. Mit F geht es in die Kapsel."
const BENCH_HINT := "Die Werkbank steht neben dem Kapselloch."
const BENCH_HINT_AWAY := "Die Werkbank steht im Lager. Mit F geht es hoch."
const ARRIVAL_YAW := -0.2
const BENCH_POS := Vector3(2.5, 0.0, -2.4)
const CHUTE_POS := Vector3(-2.35, 0.0, -1.5)
const CART_POS := Vector3(-3.0, 0.0, 0.0)
const LIFT_ANGLE := 1.6         # Aufzug in den Garten, Richtung von der Lagermitte aus
const INGE_POS := Vector3(-1.75, 0.0, 2.6)
const RADIO_POS := Vector3(2.22, 0.36, 2.85)
const TIMBER := Color("#7c5632")

var player                      # setzt main.gd vor dem Einhängen
var dialog
var menu_cam: Camera3D
var obstacles: Array = []
var clock := 0.0
var lamps: Array = []           # [Leuchte, Licht, Versatz]
var depth_label: Label3D
var streak_label: Label3D
var lift_lamp: MeshInstance3D   # leuchtet, wenn oben jemand wartet
var lift_light: OmniLight3D
var lift_note: Node3D
var inge: Node3D                # Frau Kowalski
var inge_bang: Node3D
var radio: Node3D               # Funkgerät, darüber spricht Herr Krüger
var radio_lamp: MeshInstance3D


func _ready() -> void:
	_build_room()
	_build_timber()
	_build_lamps()
	_build_furniture()
	_build_lift()
	_build_signs()
	_build_people()
	menu_cam = Camera3D.new()
	menu_cam.fov = 62.0
	add_child(menu_cam)
	menu_cam.look_at_from_position(Vector3(-2.6, 2.3, 2.7), Vector3(1.6, 0.9, -1.4))
	origin_changed()
	refresh()


# ---------- Was main.gd und player.gd brauchen ----------
func update(delta: float) -> void:
	clock += delta
	for l in lamps:
		# Grubenlampen brennen nie ganz ruhig
		l[1].light_energy = 1.5 + 0.12 * sin(clock * 7.0 + l[2]) + 0.08 * sin(clock * 17.0 + l[2] * 3.0)
	var on := lift_note.visible and fmod(clock, 1.6) < 1.0
	lift_lamp.visible = on
	lift_light.visible = on
	_update_people(delta)


func refresh() -> void:
	depth_label.text = tr("Bohrlager\n%s m") % Game.fmt_num(Game.base_depth)
	streak_label.text = tr("Unfallfrei seit\n%d Gängen") % Game.streak
	lift_note.visible = Game.garden_waiting()
	inge.visible = int(Game.n["kumpel"]) >= 1
	radio.visible = Game.depth >= 1200.0


func origin_changed() -> void:
	position.y = Game.world_y(Game.base_depth)


func arrival() -> Vector3:
	return Vector3(2.35, 0.0, 0.0)


func at_bench() -> bool:
	return player.state == "base" and Vector2(player.position.x - BENCH_POS.x, player.position.z - BENCH_POS.z).length() < 2.6


func at_lift() -> bool:
	var d := Vector2(cos(LIFT_ANGLE), sin(LIFT_ANGLE)) * (RADIUS - 0.8)
	return player.state == "base" and Vector2(player.position.x, player.position.z).distance_to(d) < 1.3


func near_npc() -> String:
	if player.state != "base":
		return ""
	var me := Vector2(player.position.x, player.position.z)
	var best := ""
	var best_d := 1.5
	for id in {"inge": INGE_POS, "funk": RADIO_POS}:
		if id == "inge" and not inge.visible or id == "funk" and not radio.visible:
			continue
		var at: Vector3 = INGE_POS if id == "inge" else RADIO_POS
		var d := me.distance_to(Vector2(at.x, at.z))
		if d < best_d:
			best_d = d
			best = id
	return best


## Hält den Spieler im Raum, weg vom Loch und aus den Möbeln.
func keep_inside(p: Vector3) -> Vector3:
	for o in obstacles:
		var c: Vector3 = o[0]
		var rad: float = o[1]
		var dv := Vector2(p.x - c.x, p.z - c.z)
		if dv.length() < rad and dv.length() > 0.001:
			var push := dv.normalized() * rad
			p.x = c.x + push.x
			p.z = c.z + push.y
	var r := Vector2(p.x, p.z).length()
	var want := clampf(r, Game.R + 0.35, RADIUS - 0.55)
	if r > 0.001:
		p.x *= want / r
		p.z *= want / r
	return p


# ---------- Raum ----------
func _build_room() -> void:
	var rock := Look.ground("dark_rock", Color("#4f4a47"), Color("#7d7670"), Color("#b3aba2"), 0.4)
	var ground := Look.ground("dirt", Color("#3b322b"), Color("#5d5046"), Color("#85776a"), 0.7)
	var csg := CSGCombiner3D.new()
	add_child(csg)
	var slab := CSGCylinder3D.new()
	slab.radius = RADIUS + 0.2
	slab.height = 0.3
	slab.sides = 48
	slab.position.y = -0.15
	slab.material = ground
	csg.add_child(slab)
	var hole := CSGCylinder3D.new()
	hole.radius = Game.R + 0.02
	hole.height = 2.0
	hole.sides = 48
	hole.operation = CSGShape3D.OPERATION_SUBTRACTION
	csg.add_child(hole)

	var wall := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = RADIUS - 0.25
	cm.bottom_radius = RADIUS
	cm.height = HEIGHT
	cm.radial_segments = 22
	cm.cap_top = false
	cm.cap_bottom = false
	wall.mesh = cm
	wall.material_override = rock
	wall.position.y = HEIGHT / 2.0
	add_child(wall)
	var ceiling := MeshInstance3D.new()
	var top := CylinderMesh.new()
	top.top_radius = RADIUS
	top.bottom_radius = RADIUS
	top.height = 0.2
	top.radial_segments = 22
	ceiling.mesh = top
	ceiling.material_override = rock
	ceiling.position.y = HEIGHT + 0.1
	add_child(ceiling)

	# Pfützen: nasser Boden, auf dem die Lampen glänzen
	var water := StandardMaterial3D.new()
	water.albedo_color = Color("#38302a")
	water.roughness = 0.14
	for p in [[Vector3(0.5, 0.006, 3.0), 0.5, 1.5], [Vector3(3.3, 0.006, 1.5), 0.3, 1.2], [Vector3(-1.5, 0.006, 2.5), 0.26, 1.7]]:
		var pm := CylinderMesh.new()
		pm.top_radius = p[1]
		pm.bottom_radius = p[1]
		pm.height = 0.008
		pm.radial_segments = 14
		var puddle := MeshInstance3D.new()
		puddle.mesh = pm
		puddle.material_override = water
		puddle.position = p[0]
		puddle.scale.x = p[2]
		add_child(puddle)

	# Bohlenkranz und Warnstreifen ums Loch
	var rim := Node3D.new()
	for i in 24:
		var a := i * TAU / 24.0
		Craft.box(rim, Vector3(0.16, 0.05, 0.42), Color("#e0aa28") if i % 2 == 0 else Color("#33302c"),
			Vector3(cos(a) * (Game.R + 0.11), 0.025, sin(a) * (Game.R + 0.11)), Vector3(0, -a, 0))
	add_child(Craft.bake(rim))


## Holzstempel an der Wand, Balken unter der Decke.
func _build_timber() -> void:
	var g := Node3D.new()
	for i in 8:
		var a := i * TAU / 8.0 + 0.2
		var dir := Vector3(cos(a), 0, sin(a))
		Craft.cyl(g, 0.11, 0.13, HEIGHT, TIMBER.darkened(0.08 * (i % 3)), dir * (RADIUS - 0.32) + Vector3(0, HEIGHT / 2.0, 0), Vector3(0.015 * (i % 3 - 1), 0, 0))
		Craft.box(g, Vector3(RADIUS - 1.2, 0.2, 0.18), TIMBER.darkened(0.06 * (i % 2)), dir * (RADIUS + 1.0) / 2.0 + Vector3(0, HEIGHT - 0.12, 0), Vector3(0, -a, 0))
		Craft.box(g, Vector3(0.1, 0.1, 0.7), TIMBER.lightened(0.05), dir * (RADIUS - 0.6) + Vector3(0, HEIGHT - 0.42, 0), Vector3(0.75, PI / 2.0 - a, 0))
	# Seilscheibe über der Kapsel
	Craft.box(g, Vector3(2.5, 0.16, 0.16), Color("#4a4e52"), Vector3(0, HEIGHT - 0.1, 0.16))
	Craft.box(g, Vector3(2.5, 0.16, 0.16), Color("#4a4e52"), Vector3(0, HEIGHT - 0.1, -0.16))
	Craft.cyl(g, 0.3, 0.3, 0.09, Color("#8a8f94"), Vector3(0.3, HEIGHT - 0.2, 0), Vector3(PI / 2.0, 0, 0), 14)
	add_child(Craft.bake(g))


func _build_lamps() -> void:
	for i in 4:
		var a := i * TAU / 4.0 + 0.6
		var g := Node3D.new()
		g.position = Vector3(cos(a), 0, sin(a)) * (RADIUS - 0.75) + Vector3(0, 2.55, 0)
		Craft.cyl(g, 0.01, 0.01, 0.75, Color("#2c2a28"), Vector3(0, 0.52, 0))
		Craft.cyl(g, 0.05, 0.1, 0.08, Color("#3f4347"), Vector3(0, 0.16, 0))
		Craft.cyl(g, 0.1, 0.1, 0.05, Color("#3f4347"), Vector3(0, -0.13, 0))
		for k in 4:
			var b := k * TAU / 4.0
			Craft.cyl(g, 0.008, 0.008, 0.26, Color("#3f4347"), Vector3(cos(b) * 0.085, 0.01, sin(b) * 0.085))
		Craft.bake(g)
		var glow := Craft.cyl(g, 0.06, 0.07, 0.2, Color("#ffd98a"), Vector3(0, 0.01, 0))
		glow.material_override = Craft.flat(Color("#ffc766"), 2.2)
		add_child(g)
		var light := OmniLight3D.new()
		light.light_color = Color("#ffc98a")
		light.omni_range = 6.0
		light.omni_attenuation = 1.1
		light.position = g.position + Vector3(0, -0.2, 0)
		add_child(light)
		lamps.append([glow, light, i * 1.7])


# ---------- Einrichtung ----------
func _build_furniture() -> void:
	var bench := Look.model("survival/workbench", 4.0)
	bench.position = BENCH_POS
	bench.rotation.y = atan2(-BENCH_POS.x, -BENCH_POS.z)
	add_child(bench)
	obstacles.append([BENCH_POS, 1.0])

	# Gleis quer durchs Lager, an beiden Enden verschwindet es im Stollen
	var rails := Node3D.new()
	for x in [-0.28, 0.28]:
		Craft.box(rails, Vector3(0.05, 0.06, 5.6), Color("#7d8388"), Vector3(CART_POS.x + x, 0.07, 0))
	for i in 10:
		Craft.box(rails, Vector3(0.85, 0.05, 0.14), TIMBER.darkened(0.2), Vector3(CART_POS.x, 0.025, -2.6 + i * 0.58), Vector3(0, 0.03 * (i % 3 - 1), 0))
	for z in [-1.0, 1.0]:
		Craft.box(rails, Vector3(1.15, 1.5, 0.12), Color("#14100d"), Vector3(CART_POS.x + 0.1, 0.75, z * 2.75))
		Craft.box(rails, Vector3(1.4, 0.16, 0.2), TIMBER, Vector3(CART_POS.x + 0.1, 1.56, z * 2.7))
		for x in [-0.6, 0.65]:
			Craft.box(rails, Vector3(0.15, 1.5, 0.2), TIMBER.darkened(0.1), Vector3(CART_POS.x + 0.07 + x, 0.75, z * 2.7))
	add_child(Craft.bake(rails))

	# Lore mit Granit
	var cart := Node3D.new()
	cart.position = CART_POS + Vector3(0, 0.1, 0.35)
	var steel := Color("#8a4a2e")
	Craft.box(cart, Vector3(0.72, 0.06, 1.05), steel.darkened(0.2), Vector3(0, 0.26, 0))
	for x in [-1.0, 1.0]:
		Craft.box(cart, Vector3(0.05, 0.5, 1.1), steel, Vector3(x * 0.38, 0.5, 0), Vector3(0, 0, x * -0.12))
		Craft.box(cart, Vector3(0.78, 0.5, 0.05), steel.lightened(0.04), Vector3(0, 0.5, x * 0.53), Vector3(x * 0.1, 0, 0))
		for z in [-0.33, 0.33]:
			Craft.cyl(cart, 0.13, 0.13, 0.06, Color("#3a3d40"), Vector3(x * 0.3, 0.13, z), Vector3(0, 0, PI / 2.0), 12)
	for i in 9:
		Craft.ball(cart, 0.14 + 0.02 * (i % 3), Color("#8d8782").darkened(0.07 * (i % 3)), Vector3(-0.2 + 0.2 * (i % 3), 0.66 + 0.04 * (i % 2), -0.33 + 0.33 * (i / 3)), Vector3(1.1, 0.8, 1.0))
	add_child(Craft.bake(cart))
	obstacles.append([CART_POS + Vector3(0, 0, 0.35), 0.95])

	# Schütte: hier landet der Korb
	var chute := Node3D.new()
	chute.position = CHUTE_POS
	chute.rotation.y = atan2(-CHUTE_POS.x, -CHUTE_POS.z)
	var yellow := Color("#d99a1b")
	Craft.box(chute, Vector3(0.9, 0.05, 1.0), yellow.darkened(0.15), Vector3(0, 0.85, -0.1), Vector3(0.5, 0, 0))
	for x in [-1.0, 1.0]:
		Craft.box(chute, Vector3(0.05, 0.3, 1.0), yellow, Vector3(x * 0.45, 0.98, -0.1), Vector3(0.5, 0, 0))
		for z in [-0.45, 0.3]:
			Craft.box(chute, Vector3(0.06, 0.75 if z < 0.0 else 1.05, 0.06), Color("#4a4e52"), Vector3(x * 0.4, 0.37 if z < 0.0 else 0.52, z))
	add_child(Craft.bake(chute))
	obstacles.append([CHUTE_POS, 0.6])

	# Ein Platz zum Sitzen. Wurde beim Umzug natürlich auch mitgenommen.
	var corner := Node3D.new()
	corner.position = Vector3(1.6, 0, 3.1)
	for p in [[Vector3(0, 0.2, 0), Color("#b98a55")], [Vector3(0.62, 0.17, -0.25), Color("#a67a48")]]:
		Craft.box(corner, Vector3(0.48, 0.38, 0.4), p[1], p[0], Vector3(0, 0.2, 0))
	Craft.cyl(corner, 0.045, 0.038, 0.1, Color("#d8503c"), Vector3(0.05, 0.44, 0.02))
	Craft.box(corner, Vector3(0.2, 0.09, 0.13), Color("#3c6fa8"), Vector3(-0.1, 0.43, -0.08), Vector3(0, 0.5, 0))
	add_child(Craft.bake(corner))
	obstacles.append([Vector3(1.85, 0, 3.0), 0.75])
	for b in [[Vector3(0.95, 0, -3.25), 2.4], [Vector3(0.3, 0, -3.5), 2.0]]:
		var barrel := Look.model("survival/barrel", b[1])
		barrel.position = b[0]
		add_child(barrel)
		obstacles.append([b[0], 0.5])


## Aufzug in den Garten: Türrahmen mit Scherengitter, dahinter geht es hoch.
func _build_lift() -> void:
	var lift := Node3D.new()
	var dir := Vector3(cos(LIFT_ANGLE), 0, sin(LIFT_ANGLE))
	lift.position = dir * (RADIUS - 0.5)
	lift.rotation.y = atan2(-dir.x, -dir.z)
	add_child(lift)
	var g := Node3D.new()
	var steel := Color("#7d8388")
	Craft.box(g, Vector3(1.3, 2.1, 0.06), Color("#191512"), Vector3(0, 1.05, -0.1))
	Craft.box(g, Vector3(1.6, 0.2, 0.26), Color("#d99a1b"), Vector3(0, 2.15, 0))
	Craft.box(g, Vector3(1.5, 0.05, 0.5), steel.darkened(0.25), Vector3(0, 0.025, 0.1))
	for x in [-0.7, 0.7]:
		Craft.box(g, Vector3(0.18, 2.1, 0.24), Color("#d99a1b").darkened(0.1), Vector3(x, 1.05, 0))
	# Scherengitter, einen Spalt offen
	for i in 6:
		var x := -0.55 + i * 0.17
		Craft.box(g, Vector3(0.025, 1.95, 0.025), steel, Vector3(x, 1.0, 0.02))
		if i < 5:
			for k in 5:
				for tilt in [-0.45, 0.45]:
					Craft.box(g, Vector3(0.015, 0.4, 0.012), steel.darkened(0.15), Vector3(x + 0.085, 0.24 + k * 0.38, 0.03), Vector3(0, 0, tilt))
	Craft.box(g, Vector3(0.1, 0.2, 0.04), Color("#3c464e"), Vector3(0.7, 1.25, 0.13))
	Craft.cyl(g, 0.025, 0.028, 0.03, Color("#3f9b57"), Vector3(0.7, 1.29, 0.155), Vector3(PI / 2.0, 0, 0))
	Craft.cyl(g, 0.05, 0.07, 0.05, steel.darkened(0.3), Vector3(0.55, 2.28, 0.02))
	lift.add_child(Craft.bake(g))
	var sign := Craft.sign_board("Garten", Vector2(0.95, 0.28), 0.2, "gelb")
	sign.position = Vector3(-0.1, 2.46, 0.02)
	lift.add_child(sign)
	lift_lamp = Craft.ball(lift, 0.065, Color("#8fe08a"), Vector3(0.55, 2.35, 0.02))
	lift_lamp.material_override = Craft.flat(Color("#7be07a"), 2.4)
	lift_light = OmniLight3D.new()
	lift_light.light_color = Color("#8ff08a")
	lift_light.omni_range = 2.2
	lift_light.light_energy = 0.9
	lift_light.position = Vector3(0.55, 2.35, 0.3)
	lift.add_child(lift_light)
	lift_note = Craft.sign_board("Oben steht Besuch", Vector2(0.62, 0.28), 0.12, "pappe")
	lift_note.position = Vector3(-0.1, 1.5, 0.08)
	lift_note.rotation.z = 0.06
	lift.add_child(lift_note)
	obstacles.append([lift.position, 0.85])   # so bleibt das Schild lesbar


## Frau Kowalski rechnet, und auf der Kiste steht das Funkgerät.
func _build_people() -> void:
	inge = Craft.person(Game.NPCS["inge"]["look"])
	inge.position = INGE_POS
	inge.rotation.y = atan2(-INGE_POS.x, -INGE_POS.z)
	add_child(inge)
	obstacles.append([INGE_POS, 0.45])
	inge_bang = Node3D.new()
	Craft.ball(inge_bang, 0.15, Color("#fbf4e2"), Vector3.ZERO, Vector3(1.15, 0.95, 0.25))
	Craft.cyl(inge_bang, 0.04, 0.0, 0.11, Color("#fbf4e2"), Vector3(-0.05, -0.16, 0), Vector3(0, 0, -0.4))
	Craft.text3d(inge_bang, "!", 0.3, 0.23, Paper.RED, Vector3(0, 0, 0.06), Paper.FAT)
	inge.add_child(inge_bang)

	radio = Node3D.new()
	radio.position = RADIO_POS
	radio.rotation.y = atan2(-RADIO_POS.x, -RADIO_POS.z)
	add_child(radio)
	var g := Node3D.new()
	Craft.box(g, Vector3(0.36, 0.22, 0.16), Color("#54614a"), Vector3(0, 0.11, 0))
	Craft.box(g, Vector3(0.15, 0.13, 0.01), Color("#2b2a26"), Vector3(-0.08, 0.11, 0.083))
	for i in 4:
		Craft.box(g, Vector3(0.13, 0.008, 0.006), Color("#8b8f96"), Vector3(-0.08, 0.07 + i * 0.027, 0.09))
	for x in [0.05, 0.12]:
		Craft.cyl(g, 0.024, 0.024, 0.03, Color("#d9d2bd"), Vector3(x, 0.07, 0.09), Vector3(PI / 2.0, 0, 0))
	Craft.cyl(g, 0.006, 0.008, 0.62, Color("#8b8f96"), Vector3(0.14, 0.5, -0.03), Vector3(0, 0, -0.18), 5)
	Craft.box(g, Vector3(0.06, 0.13, 0.04), Color("#2b2a26"), Vector3(-0.27, 0.07, 0.03), Vector3(0.1, 0.3, 0.1))
	radio.add_child(Craft.bake(g))
	radio_lamp = Craft.ball(radio, 0.022, Color("#ff6a4a"), Vector3(0.09, 0.165, 0.09))
	radio_lamp.material_override = Craft.flat(Color("#ff5a3a"), 3.0)


func _update_people(delta: float) -> void:
	radio_lamp.visible = not Game.pending_for("funk").is_empty() and fmod(clock, 0.9) < 0.5
	if not inge.visible:
		return
	var who: String = dialog.enc_data.get("npc", "") if dialog.active else ""
	inge_bang.visible = who != "inge" and not Game.pending_for("inge").is_empty()
	var to: Vector3 = player.position - inge.position
	inge_bang.position = Vector3(0.26, 2.0 + sin(clock * 4.0) * 0.04, 0)
	inge_bang.rotation = Vector3(0, atan2(to.x, to.z) - inge.rotation.y, sin(clock * 2.6) * 0.08)
	# Schaut den Spieler an, wenn er da ist, sonst aufs Klemmbrett
	var head: Node3D = inge.get_meta("head")
	var here: bool = player.state == "base"
	var want := clampf(wrapf(atan2(to.x, to.z) - inge.rotation.y, -PI, PI), -1.1, 1.1) if here else 0.0
	head.rotation.y = lerp_angle(head.rotation.y, want, 1.0 - exp(-delta * 5.0))
	head.rotation.x = sin(clock * 11.0) * 0.07 if who == "inge" else (0.0 if here else 0.3)


func _build_signs() -> void:
	var big := Craft.sign_board("Bohrlager\n88.888 m", Vector2(1.5, 0.66), 0.25, "gelb")
	_hang(big, -PI / 2.0, 2.2)
	depth_label = big.get_meta("label")
	var safe := Craft.sign_board("Unfallfrei seit\n888 Gängen", Vector2(0.85, 0.36), 0.13, "gruen")
	_hang(safe, -0.02, 2.0)
	streak_label = safe.get_meta("label")
	_hang(Craft.sign_board("Tageslicht bitte selbst mitbringen", Vector2(1.0, 0.42), 0.13, "pappe"), 1.15, 1.9)
	_hang(Craft.sign_board("Notausgang: ja, aber weit", Vector2(1.0, 0.36), 0.13, "gruen"), 2.1, 2.1)
	var dump := Craft.sign_board("Hier abladen", Vector2(0.8, 0.22), 0.13, "gelb")
	_hang(dump, PI + 0.55, 1.95)


func _hang(node: Node3D, a: float, y: float) -> void:
	node.position = Vector3(cos(a), 0, sin(a)) * (RADIUS - 0.52) + Vector3(0, y, 0)
	node.rotation.y = atan2(-cos(a), -sin(a))
	add_child(node)
