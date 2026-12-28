extends Node3D
## Basis von Kapitel 1: der Garten mit Haus, Werkbank, Figuren, Zwergen und Seilwinde.
##
## Eine Basis ist der Ort, an den man nach jedem Gang zurückkommt. main.gd braucht von ihr:
## menu_cam, obstacles, update(), refresh(), origin_changed(), keep_inside(), arrival(),
## near_npc(), at_bench(), ARRIVAL_YAW und die drei Hinweistexte. station.gd bietet dasselbe an.
## Alle Positionen gelten innerhalb der Basis, y = 0 ist ihr Boden.

const Look := preload("res://scripts/look.gd")
const Craft := preload("res://scripts/craft.gd")
const Paper := preload("res://scripts/paper.gd")
const GaugeScript := preload("res://scripts/gauge.gd")

const VIEW := 1500.0            # so weit sieht man im Schacht
var DIG_HINT := "Nicht den schönen Rasen! Mit F geht es die Leiter runter."
var BENCH_HINT := "Geh zur Werkbank neben dem Schuppen."
const BENCH_HINT_AWAY := "Die Werkbank steht oben im Garten. Mit F geht es die Leiter hoch."
var ARRIVAL_YAW := -PI / 2.0
const BENCH_POS := Vector3(4.6, 0.0, 2.6)
const CONTAINER_POS := Vector3(-3.8, 0.0, 2.2)
const BOARD_POS := Vector3(3.6, 0.0, -2.8)
const TAFEL_POS := Vector3(0.0, 0.0, -3.8)
const HILL_POS := Vector3(-22.0, 0.0, -2.0)   # Aushubberg, wächst mit der Tiefe
const GNOMES := [["angel", "#3c6fa8"], ["schaufel", "#5f8a3c"], ["fernglas", "#a8542f"], ["sonne", "#7a4f94"], ["helm", "#d98a1f"],
	["laterne", "#3c6fa8"], ["schaufel", "#a8542f"], ["fernglas", "#5f8a3c"], ["helm", "#7a4f94"], ["sonne", "#3c6fa8"], ["laterne", "#a8542f"], ["angel", "#5f8a3c"]]

var player                      # setzt main.gd vor dem Einhängen
var dialog
var menu_cam: Camera3D
var obstacles: Array = []       # [Mitte, Radius] von Dingen, durch die man nicht läuft
var clock := 0.0

var pile: MeshInstance3D
var board_label: Label3D
var hill_sign: Node3D
var hill_obstacle: Array = []
var tafel_gauge
var actors: Dictionary = {}     # Figur -> {"node": Node3D, "bang": Node3D, "head": Node3D}
var gnomes: Array = []          # sichtbare Gartenzwerge
var laundry: Node3D
var newspaper: Node3D
var winch: Node3D
var winch_line: Node3D          # Seil und Eimer, stehen in Weltkoordinaten
var winch_rope: MeshInstance3D
var winch_bucket: Node3D
var winch_phase := 0.0
var granite: Node3D             # Dr. Webers Ausstellungsstück


func _ready() -> void:
	if Game.visiting:
		DIG_HINT = "Nicht den schönen Rasen! Du hast unten genug Loch."
		BENCH_HINT = "Hier oben ist alles ausverkauft. Eingekauft wird jetzt im Bohrlager."
		ARRIVAL_YAW = 2.95   # Blick zum Zaun, dort steht der Besuch
	_build_garden()
	_build_container_and_board()
	_build_winch()
	if Game.visiting:
		_build_tower()
		_build_sorting()
	obstacles.append_array([[BENCH_POS, 1.2], [CONTAINER_POS, 1.5], [BOARD_POS, 0.6]])
	_build_actors()
	_build_tafel()
	_build_garden_life()


# ---------- Was main.gd und player.gd brauchen ----------
## Jedes Bild.
func update(delta: float) -> void:
	clock += delta
	_update_winch(delta)
	_update_actors(delta)
	_update_garden_life()


## Etwa zweimal pro Sekunde: Tafeln und Aushubberg.
func refresh() -> void:
	_update_board()
	if player.depth_m < 25.0:
		tafel_gauge.queue_redraw()


func origin_changed() -> void:
	position.y = Game.world_y(0.0)


## Wo man nach dem Hochkommen steht.
func arrival() -> Vector3:
	return Vector3(Game.R + 1.1, 0.0, 0.3)


func at_bench() -> bool:
	if Game.visiting:
		return false   # die Werkbank mit den Angeboten steht im Lager
	return player.state == "base" and Vector2(player.position.x - BENCH_POS.x, player.position.z - BENCH_POS.z).length() < 2.6


## Hält den Spieler im Garten: nicht ins Loch, nicht über den Zaun, nicht durch Dinge.
func keep_inside(p: Vector3) -> Vector3:
	var r := Vector2(p.x, p.z).length()
	if r < Game.R + 0.35:
		var f := (Game.R + 0.35) / maxf(r, 0.001)
		p.x *= f
		p.z *= f
	elif r > 22.0:
		p.x *= 22.0 / r
		p.z *= 22.0 / r
	if p.z > 8.6 and absf(p.x) < 14.6:
		p.z = 8.6   # Gartenzaun
	for o in obstacles:
		var c: Vector3 = o[0]
		var rad: float = o[1]
		var dv := Vector2(p.x - c.x, p.z - c.z)
		if dv.length() < rad and dv.length() > 0.001:
			var push := dv.normalized() * rad
			p.x = c.x + push.x
			p.z = c.z + push.y
	return p


# ---------- Garten aufbauen ----------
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
	obstacles.append([Vector3(-4.0, 0.0, -16.0), 7.0])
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
		obstacles.append([Vector3(t[1], 0.0, t[2]), 0.5])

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


# ---------- Container und Tafeln ----------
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
	obstacles.append(hill_obstacle)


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
		mi.material_override = Look.flat(Color("#5e3f22"))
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
	obstacles.append([TAFEL_POS, 1.0])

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
		mi.material_override = Look.flat(part[1])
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
	if lines.size() == 1 and Game.visiting:
		lines.append(tr("- nichts. Kurz hinsetzen."))
	board_label.text = "\n".join(lines)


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
	winch_line = Node3D.new()
	winch_line.top_level = true   # ohne den Versatz des Gartens, sonst zittert der Eimer weit unten
	winch.add_child(winch_line)
	winch_line.add_child(winch_rope)
	winch_bucket = Look.model("survival/bucket", 3.2)
	winch_line.add_child(winch_bucket)
	winch.visible = false


func _update_winch(delta: float) -> void:
	var on: bool = not Game.visiting and (Game.n["kid"] > 0 or Game.n["mole"] > 0)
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
	winch_bucket.position = Vector3(-0.5, Game.world_y(-y) - 0.6, -0.5)
	# Vom Seil nur das Stück zeichnen, das in Sichtweite des Spielers liegt
	var from := minf(3.4, VIEW - player.depth_m)
	var to := maxf(y, -VIEW - player.depth_m)
	winch_rope.visible = from > to
	winch_rope.scale = Vector3(1.0, maxf(0.01, from - to), 1.0)
	winch_rope.position = Vector3(-0.5, Game.world_y(-(from + to) / 2.0), -0.5)


# ---------- Zu Besuch aus dem Bohrlager ----------
## Fördergerüst statt Dreibein: In ihm hängt die Kapsel, mit der man hochgekommen ist.
func _build_tower() -> void:
	var g := Node3D.new()
	var steel := Color("#4a4e52")
	for z in [-1.0, 1.0]:
		for x in [-0.35, 0.35]:
			Craft.box(g, Vector3(0.12, 3.5, 0.12), steel, Vector3(x, 1.75, z * 2.1))
		for y in [0.8, 1.7, 2.6]:
			Craft.box(g, Vector3(0.62, 0.07, 0.07), Color("#d99a1b"), Vector3(0, y, z * 2.1))
		obstacles.append([Vector3(0, 0, z * 2.1), 0.55])
	for x in [-0.2, 0.2]:
		Craft.box(g, Vector3(0.14, 0.18, 4.5), steel, Vector3(x, 3.5, 0))
	Craft.cyl(g, 0.3, 0.3, 0.1, Color("#8a8f94"), Vector3(0, 3.6, 0.3), Vector3(0, 0, PI / 2.0), 14)
	add_child(Craft.bake(g))


## Hier sortieren die Helfer deinen Aushub, siehe main.gd.
func _build_sorting() -> void:
	var sign := Craft.sign_board("Sortieranlage.\nLinks Steine, rechts auch.", Vector2(1.25, 0.5), 0.16, "pappe", 0.85)
	var at := sort_spot(6)
	sign.position = at + (Vector3.ZERO - at).normalized() * 0.5
	sign.rotation.y = atan2(-at.x, -at.z)
	add_child(sign)


## Platz Nummer i am Fuß des Aushubbergs.
static func sort_spot(i: int) -> Vector3:
	var r := clampf(pow(Game.R * Game.R * Game.depth / 0.2, 1.0 / 3.0), 0.5, 17.0)
	var a := 0.12 + i * 0.085
	return HILL_POS + Vector3(cos(a), 0, sin(a)) * (r * 0.97 + 0.5)


# ---------- Begegnungen ----------
func _build_actors() -> void:
	for id in Game.NPCS.keys():
		var N: Dictionary = Game.NPCS[id]
		if not N.has("look") or N.has("camp"):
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
		obstacles.append([pos, 0.45])


func _update_actors(delta: float) -> void:
	var cam: Camera3D = player.cam
	for id in actors.keys():
		var a: Dictionary = actors[id]
		var node: Node3D = a["node"]
		var pending := not Game.pending_for(id).is_empty()
		node.visible = Game.npc_visible(id)
		if not node.visible:
			continue
		var to: Vector3 = player.position - node.global_position
		var up: bool = player.state == "base"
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
			var gaze := (position + node.position * Vector3(1, 0, 1) + Vector3(0, 1.4, 0) - cam.global_position).normalized()
			var seen := up and not pending and not talking and to.length() > 3.2 and gaze.dot(-cam.global_transform.basis.z) > 0.965
			a["hide"] = 1.6 if seen else maxf(0.0, float(a.get("hide", 0.0)) - delta)
			node.position.y = lerpf(node.position.y, -1.05 if float(a["hide"]) > 0.0 else 0.0, 1.0 - exp(-delta * 9.0))


func near_npc() -> String:
	if player.state != "base":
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
	obstacles.append_array([[laundry.position, 0.6], [lounge.position, 0.9], [Vector3(3.5, 0, -12.2), 1.5]])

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

	# Ein Stück Granit auf einem Hocker, wenn man es Dr. Weber geschenkt hat
	granite = Node3D.new()
	granite.position = Vector3(7.6, 0, 5.2)
	granite.rotation.y = atan2(-7.6, -5.2)
	add_child(granite)
	Craft.box(granite, Vector3(0.5, 0.06, 0.4), Color("#a97b48"), Vector3(0, 0.62, 0))
	for x in [-0.18, 0.18]:
		for z in [-0.13, 0.13]:
			Craft.box(granite, Vector3(0.05, 0.6, 0.05), Color("#8a5a32"), Vector3(x, 0.3, z))
	Craft.ball(granite, 0.15, Color("#8d8782"), Vector3(0, 0.75, 0), Vector3(1.15, 0.8, 0.95))
	Craft.ball(granite, 0.08, Color("#b3aca5"), Vector3(0.09, 0.8, 0.06))
	var label := Craft.sign_board("Granit. Leihgabe des Lochs.", Vector2(0.56, 0.24), 0.1, "amtlich")
	label.position = Vector3(0, 0.45, 0.22)
	granite.add_child(label)

	# Krügers Garten hinter dem Zaun: gemähte Streifen und Rosen in Reih und Glied
	for i in 12:
		var st := MeshInstance3D.new()
		st.mesh = _mesh_box(Vector3(1.5, 0.02, 9.0))
		st.material_override = Look.flat(Color("#5f8a3c") if i % 2 == 0 else Color("#739d4b"))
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
	road.material_override = Look.flat(Color("#6d6a66"))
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
		obstacles.append([g.position, 0.28])
	if player.depth_m > 20.0:
		return
	var cam: Camera3D = player.cam
	for i in gnomes.size():
		if GNOMES[i][0] == "angel":
			continue   # angelt, hat zu tun
		var g: Node3D = gnomes[i]
		if (g.global_position - cam.global_position).normalized().dot(-cam.global_transform.basis.z) > 0.45:
			continue
		var target: Vector3 = player.position if player.state == "base" else Vector3.ZERO
		g.rotation.y = atan2(target.x - g.position.x, target.z - g.position.z)

	var cloth: Array = laundry.get_meta("cloth")
	for i in cloth.size():
		(cloth[i] as Node3D).rotation.x = sin(clock * 1.7 + i * 0.9) * 0.16 + sin(clock * 0.6) * 0.1
	(laundry.get_meta("socks") as Node3D).visible = Game.depth >= 12.0
	newspaper.visible = Game.enc.has("press")
	granite.visible = Game.flag("granite")
	if Game.enc.has("press2"):
		(newspaper.get_meta("label") as Label3D).text = "LOCH 1 KM TIEF\nErste Schafe zu hören" if Game.flag("sheep") else "LOCH 1 KM TIEF\nAnwohner: „Dunkel.“"
		return
	(newspaper.get_meta("label") as Label3D).text = "„ICH GRABE NACH NEUSEELAND“\nExperten ratlos" if Game.flag("famous") else "ANWOHNER GRÄBT\nSonst nichts passiert"


func _mesh_box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m
