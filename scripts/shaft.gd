extends Node3D
## Das Loch: eine Wand pro Gesteinsschicht, die Sohle und die Leiter.
## Die Wände werden nur in der Höhe skaliert. Weil die Texturen in Weltkoordinaten
## liegen (triplanar), verzerren sie dabei nicht und wandern nicht mit.

const Look := preload("res://scripts/look.gd")
const Craft := preload("res://scripts/craft.gd")
const Paper := preload("res://scripts/paper.gd")
const RUNG_STEP := 0.33
const LADDER_TOP := 1.2
const VIEW := 1500.0        # so weit oben und unten werden Wand und Holme gezeichnet
const RUNG_VIEW := 500.0    # Sprossen, weiter weg sind sie kleiner als ein Bildpunkt

var walls: Array[MeshInstance3D] = []
var layer_mats: Array[Material] = []
var floor_mesh: MeshInstance3D
var rails: Array[MeshInstance3D] = []
var rungs: MultiMeshInstance3D
var rung_from := -1            # erste Sprosse im gezeichneten Abschnitt
var things: Node3D             # Schilder und Kuriositäten, hängen an der echten Tiefe

# Tiefenschilder an der Wand neben der Leiter, Wahrzeichen gegenüber
const MARK_DEPTHS := [1, 2, 3, 5, 7, 10, 15, 20, 25, 30, 40, 50, 60, 70, 80, 90, 100, 125, 150, 175, 200, 250, 300, 350, 400, 500, 600, 700, 800]
const SIGN_ANGLE := 0.5
const LANDMARK_ANGLE := -0.9
var mark_idx := 0
var landmark_idx := 0
var odd_idx := 0

# Was sonst noch in der Wand steckt: Tiefe, Art oder Ding, Text, Größe, Schrifthöhe, Winkel
const ODD := [
	[2.6, "fenster", "Krüger, Keller.\nBitte nicht reinschauen.", Vector2(0.9, 0.3), 0.11, 1.5],
	[4.0, "pappe", "Nico war hier.\nUnd Mama weiß es nicht.", Vector2(0.95, 0.34), 0.13, -2.2],
	[6.2, "zwerg", "", Vector2.ZERO, 0.0, 2.3],
	[9.0, "blech", "Sie verlassen jetzt den Garten", Vector2(1.0, 0.36), 0.12, 3.1],
	[17.0, "truhe", "War schon leer.\nGruß, Blackbeard", Vector2(0.8, 0.3), 0.12, -1.9],
	[27.0, "amtlich", "Handyempfang endet hier", Vector2(0.8, 0.36), 0.12, 2.0],
	[45.0, "gruen", "NOTAUSGANG: oben", Vector2(1.0, 0.36), 0.13, -2.3],
	[66.0, "tuer", "Bitte klopfen", Vector2(0.5, 0.16), 0.1, 2.5],
	[85.0, "gelb", "Umleitung.\nWeiter nach unten.", Vector2(1.0, 0.4), 0.13, 1.4],
	[115.0, "pappe", "Vermisst: rote Schaufel.\nFinderlohn: ein Eis", Vector2(1.0, 0.38), 0.13, -2.0],
	[140.0, "blech", "Tiefgarage besetzt", Vector2(0.95, 0.3), 0.13, 2.2],
	[210.0, "amtlich", "Aufzug außer Betrieb. Nächste Wartung: ja", Vector2(0.95, 0.4), 0.11, -2.4],
	[280.0, "holz", "Ab hier Dialekt", Vector2(0.95, 0.3), 0.15, 1.9],
	[420.0, "gelb", "Bitte nicht rufen. Hier schläft wer.", Vector2(1.05, 0.42), 0.12, -1.8],
	[540.0, "holz", "Letzte Toilette vor dem Erdkern", Vector2(1.0, 0.4), 0.14, 2.4],
	[690.0, "amtlich", "Sie haben 0,005 % geschafft. Weiter so.", Vector2(0.95, 0.4), 0.11, -2.2],
]
# Auf der Fahrt mit der Kapsel ziehen Schilder vorbei. Es gibt nur ein paar davon, sie
# springen mit, sonst wären es bei 35 km Tausende. Alle 20 m die Tiefe, alle 60 m ein Spruch.
const RIDE_STEP := 20.0
const RIDE_PLATES := 9
const RIDE_TEXTS := [
	"Bitte nicht aus dem Fenster lehnen. Es gibt keins.", "Nächster Halt: unten", "Schacht frisch gestrichen",
	"Wer das liest, fährt zu langsam", "Hier wäre Ihre Werbung zu dunkel", "Wendemöglichkeit: Taste F",
	"Raststätte in 12.000 km", "Echo bitte leise stellen",
]
var ride_plates: Array = []       # [Schild, Text, gezeigte Nummer]
var ride_boards: Array = []       # je Spruch ein Schild
var landmark_labels: Array = []   # [Label3D, Meilenstein], für den Sprachwechsel


func _ready() -> void:
	things = Node3D.new()
	add_child(things)
	for i in Game.LAYERS.size():
		var mat := _rock_material(Game.LAYERS[i], i)
		layer_mats.append(mat)
		var cyl := CylinderMesh.new()
		cyl.top_radius = Game.R
		cyl.bottom_radius = Game.R
		cyl.height = 1.0
		cyl.radial_segments = 48
		cyl.rings = 1
		cyl.cap_top = false
		cyl.cap_bottom = false
		var wall := MeshInstance3D.new()
		wall.mesh = cyl
		wall.material_override = mat
		wall.visible = false
		add_child(wall)
		walls.append(wall)

	var fc := CylinderMesh.new()
	fc.top_radius = Game.R + 0.02
	fc.bottom_radius = Game.R + 0.02
	fc.height = 0.1
	fc.radial_segments = 48
	floor_mesh = MeshInstance3D.new()
	floor_mesh.mesh = fc
	add_child(floor_mesh)

	_build_ladder()
	_build_ride_signs()


## Stilisiertes Gestein: Relief aus Poly-Haven-Fotos, Farben aus der Schicht-Palette.
const LAYER_LOOK := [
	["excavated_soil_wall", "#3a2417", "#5e3d26", "#86603e", 0.7],
	["brown_mud_rocks_01", "#6e5034", "#9a7550", "#c9ab84", 0.5],
	["sandstone_cracks", "#a8763f", "#d39d5c", "#f0cc92", 0.4],
	["dark_rock", "#5f5c5c", "#8f8a86", "#d8d2ca", 0.45],
	["sandstone_cracks", "#5b4a50", "#94808a", "#e2ced2", 0.4],
	["dark_rock", "#27332f", "#4a5f58", "#93aea2", 0.35],
	["excavated_soil_wall", "#5e1c10", "#b5441f", "#ffb060", 0.5],
]


func _rock_material(_L: Dictionary, i: int) -> Material:
	var k: Array = LAYER_LOOK[mini(i, LAYER_LOOK.size() - 1)]
	return Look.ground(k[0], Color(k[1]), Color(k[2]), Color(k[3]), k[4])


func _build_ladder() -> void:
	var wood := Look.flat(Color("#9a6a3a"))
	for z in [-0.28, 0.28]:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.06, 1.0, 0.06)
		var rail := MeshInstance3D.new()
		rail.mesh = bm
		rail.material_override = wood
		rail.position = Vector3(Game.R - 0.08, 0, z)
		add_child(rail)
		rails.append(rail)
	var rung_mesh := BoxMesh.new()
	rung_mesh.size = Vector3(0.05, 0.05, 0.56)
	rung_mesh.material = wood
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = rung_mesh
	rungs = MultiMeshInstance3D.new()
	rungs.multimesh = mm
	add_child(rungs)


## Oberes Ende des sichtbaren Schachts. Das Bohrlager deckt alles darüber zu.
func _roof() -> float:
	return Game.base_depth if Game.at_camp() else 0.0


## Nach einem Kapitelwechsel oder Umzug: Schilder über dem Lager ausblenden.
func base_changed() -> void:
	rung_from = -1
	for t in things.get_children():
		_hide_above(t)


func _hide_above(t: Node3D) -> void:
	t.visible = not Game.at_camp() or -t.position.y > Game.base_depth + 1.0


func _build_ride_signs() -> void:
	for i in RIDE_PLATES:
		var p := Craft.sign_board("88.888 m", Vector2(0.62, 0.26), 0.17, "holz", 0.0, Paper.FAT)
		_wall_spot(p, -2.35, 0.05)
		p.visible = false
		add_child(p)
		ride_plates.append([p, p.get_meta("label"), -1])
	var styles := ["amtlich", "gelb", "pappe", "holz", "blech"]
	for i in RIDE_TEXTS.size():
		var b := Craft.sign_board(RIDE_TEXTS[i], Vector2(0.85, 0.36), 0.12, styles[i % styles.size()])
		_wall_spot(b, -0.75, 0.1)
		b.visible = false
		add_child(b)
		ride_boards.append(b)


func _update_ride_signs(d: float, eye: float) -> void:
	var on := Game.at_camp()
	var first := int(eye / RIDE_STEP) - RIDE_PLATES / 2
	for k in range(first, first + RIDE_PLATES):
		var e: Array = ride_plates[posmod(k, RIDE_PLATES)]
		var at := k * RIDE_STEP
		e[0].visible = on and at > Game.base_depth + 1.5 and at < d - 1.0
		e[0].position.y = Game.world_y(at)
		if e[2] != k:
			e[2] = k
			e[1].text = "%s m" % Game.fmt_num(at)
	# Das nächste Spruchschild in Reichweite, versetzt zu den Tiefenschildern
	var near := roundi((eye - 10.0) / 60.0)
	for i in ride_boards.size():
		var b: Node3D = ride_boards[i]
		var k := near + posmod(i - near + 1, ride_boards.size()) - 1
		var at := k * 60.0 + 10.0
		b.visible = on and k <= near + 1 and at > Game.base_depth + 1.5 and at < d - 1.0 and not _near_landmark(at)
		b.position.y = Game.world_y(at)


func _near_landmark(at: float) -> bool:
	for m in Game.MILESTONES:
		if m.has("name") and absf(float(m["d"]) - 1.6 - at) < 1.5:
			return true
	return false


func origin_changed() -> void:
	things.position.y = Game.world_y(0.0)
	rung_from = -1


## Passt Wände, Sohle und Leiter an die Tiefe an. Gezeichnet wird nur, was der Spieler
## von seiner Tiefe eye aus sehen kann.
func update_depth(d: float, eye: float) -> void:
	var top := maxf(_roof(), eye - VIEW)
	var bottom := minf(d + 0.02, eye + VIEW)
	for i in walls.size():
		var a := maxf(Game.layer_from(i), top)
		var b := minf(float(Game.LAYERS[i]["to"]), bottom)
		var wall := walls[i]
		if b <= a + 0.0001:
			wall.visible = false
			continue
		wall.visible = true
		wall.scale = Vector3(1.0, b - a, 1.0)
		wall.position.y = Game.world_y((a + b) / 2.0)
	floor_mesh.position.y = Game.world_y(minf(d, eye + VIEW)) - 0.05
	floor_mesh.material_override = layer_mats[Game.layer_idx(maxf(0.0, d - 0.000001))]
	_update_ladder(d, eye)
	_update_signs(d)
	_update_ride_signs(d, eye)


## Schilder entstehen, sobald die Sohle an ihnen vorbei ist.
func _update_signs(d: float) -> void:
	while mark_idx < MARK_DEPTHS.size() and d >= float(MARK_DEPTHS[mark_idx]) + 0.4:
		var md: float = MARK_DEPTHS[mark_idx]
		mark_idx += 1
		var plate := Craft.sign_board("%s m" % Game.fmt_num(md), Vector2(0.46, 0.22), 0.17, "holz", 0.0, Paper.FAT)
		_place_on_wall(plate, SIGN_ANGLE, -md + 0.35, 0.05)
		plate.rotation.z = 0.05 if mark_idx % 2 == 0 else -0.07
	# Wahrzeichen: beschriftete Pappen
	var landmarks: Array = Game.MILESTONES.filter(func(m): return m.has("name") and float(m["d"]) >= 5.0)
	while landmark_idx < landmarks.size() and d >= float(landmarks[landmark_idx]["d"]) + 0.6:
		var m: Dictionary = landmarks[landmark_idx]
		landmark_idx += 1
		var b := Craft.sign_board(_landmark_text(m), Vector2(1.2, 0.5), 0.19, "pappe")
		landmark_labels.append([b.get_meta("label"), m])
		_place_on_wall(b, LANDMARK_ANGLE, -float(m["d"]) + 1.6, 0.13)
		b.rotation.z = -0.04
	while odd_idx < ODD.size() and d >= float(ODD[odd_idx][0]) + 0.5:
		_add_odd(ODD[odd_idx])
		odd_idx += 1


## Kuriositäten in der Wand. Wer gräbt, findet nicht nur Erde.
func _add_odd(o: Array) -> void:
	var y := -float(o[0]) + 1.2
	var g := Node3D.new()
	var dy := 0.0
	var style: String = o[1]
	match style:
		"fenster":
			Craft.box(g, Vector3(0.8, 0.5, 0.08), Color("#d9d4c6"), Vector3.ZERO)
			var glow := Craft.box(g, Vector3(0.68, 0.38, 0.02), Color("#ffd98a"), Vector3(0, 0, 0.04))
			glow.material_override = Craft.flat(Color("#ffc766"), 0.9)
			# Regal mit Einmachgläsern als Schatten
			Craft.box(g, Vector3(0.68, 0.02, 0.01), Color("#5a3a1a"), Vector3(0, -0.06, 0.055))
			for i in 4:
				Craft.cyl(g, 0.035, 0.04, 0.1, Color("#6b3a1c"), Vector3(-0.24 + i * 0.15, 0.005, 0.06))
			for x in [-0.2, 0.0, 0.2]:
				Craft.box(g, Vector3(0.02, 0.4, 0.02), Color("#3a3a3c"), Vector3(x, 0, 0.1))
			style = "pappe"
			dy = -0.5
		"zwerg":
			# Ein Zwerg vom Vorbesitzer, kopfüber
			var z := Craft.gnome("schaufel", Color("#7b8f6a"))
			z.rotation = Vector3(0.25, 0, PI - 0.2)
			z.position = Vector3(0, 0.4, 0.02)
			g.add_child(z)
			_place_on_wall(g, o[5], y, 0.0)
			return
		"truhe":
			var t := Look.model("survival/chest", 1.6)
			t.position = Vector3(0, 0.2, -0.05)
			t.rotation.z = 0.2
			g.add_child(t)
			style = "pappe"
		"tuer":
			Craft.box(g, Vector3(0.82, 1.5, 0.08), Color("#5a3a22"), Vector3(0, 0.1, 0))
			Craft.box(g, Vector3(0.7, 1.4, 0.05), Color("#9c3b2c"), Vector3(0, 0.08, 0.05))
			Craft.ball(g, 0.035, Color("#d9b45a"), Vector3(0.26, 0.02, 0.1))
			Craft.box(g, Vector3(0.2, 0.05, 0.02), Color("#d9b45a"), Vector3(0, -0.2, 0.08))
			Craft.box(g, Vector3(0.75, 0.03, 0.3), Color("#8a7a4a"), Vector3(0, -0.66, 0.15))
			style = "holz"
			dy = 0.45
	var b := Craft.sign_board(o[2], o[3], o[4], style)
	b.position = Vector3(0, dy, 0.09 if dy != 0.0 else 0.0)
	b.rotation.z = 0.04 if int(o[0]) % 2 == 0 else -0.05
	g.add_child(b)
	_place_on_wall(Craft.bake(g), o[5], y, 0.1)


func _landmark_text(m: Dictionary) -> String:
	return "%s\n%s m" % [tr(m["name"]), Game.fmt_num(float(m["d"]))]


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		for e in landmark_labels:
			e[0].text = _landmark_text(e[1])
		for e in ride_plates:
			e[2] = -1


## Setzt ein Objekt an die Schachtwand, Vorderseite zur Mitte.
func _place_on_wall(node: Node3D, angle: float, y: float, inset: float) -> void:
	_wall_spot(node, angle, inset)
	node.position.y = y
	_hide_above(node)
	things.add_child(node)


func _wall_spot(node: Node3D, angle: float, inset: float) -> void:
	node.position = Vector3(cos(angle) * (Game.R - inset), 0.0, sin(angle) * (Game.R - inset))
	node.rotation.y = atan2(-cos(angle), -sin(angle))


func _update_ladder(d: float, eye: float) -> void:
	# Im Garten ragt die Leiter über den Rand, im Lager beginnt sie unter dem Fußboden
	var head := Game.base_depth + 0.3 if Game.at_camp() else -LADDER_TOP
	var top := maxf(head, eye - VIEW)
	var bottom := minf(d, eye + VIEW)
	for rail in rails:
		rail.scale = Vector3(1.0, maxf(0.01, bottom - top), 1.0)
		rail.position.y = Game.world_y((top + bottom) / 2.0)
	# Sprossen: ein Abschnitt um den Spieler, der in großen Schritten mitwandert. Beim
	# Graben wird nur eine Sprosse mehr eingeblendet, statt alle neu zu setzen.
	var per_side := int(RUNG_VIEW / RUNG_STEP)
	var at := int((eye - head) / RUNG_STEP)
	var from := maxi(0, snappedi(at, per_side / 2) - per_side - per_side / 2)
	var mm := rungs.multimesh
	if from != rung_from:
		rung_from = from
		mm.instance_count = per_side * 3
		rungs.position.y = Game.world_y(from * RUNG_STEP + head + 0.15)
		for j in mm.instance_count:
			mm.set_instance_transform(j, Transform3D(Basis(), Vector3(Game.R - 0.08, -j * RUNG_STEP, 0)))
	mm.visible_instance_count = clampi(int((d - head) / RUNG_STEP) - from, 0, mm.instance_count)
