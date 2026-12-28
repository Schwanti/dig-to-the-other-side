extends Node3D
## Die Förderkapsel: offener Käfig mit Pult und einer Bodenklappe aus Glas, durch die man aussteigt.
## y = 0 ist der Boden der Kapsel. Wo sie hängt, sagt player.capsule_m.

const Craft := preload("res://scripts/craft.gd")
const Paper := preload("res://scripts/paper.gd")
const RADIUS := 1.22
const TOP := 2.45

var player                 # setzt main.gd
var screen: Label3D
var button: Node3D
var flaps: Array[Node3D] = []   # Bodenklappe in zwei Hälften
var open := 0.0            # 0 = zu, 1 = offen
var cable: MeshInstance3D
var lamp: OmniLight3D
var work_light: SpotLight3D
var press := 0.0


func _ready() -> void:
	var steel := Color("#767d83")
	var yellow := Color("#d99a1b")
	var g := Node3D.new()
	# Boden: nur der Ring, die Mitte ist die Klappe
	for i in 18:
		var a := i * TAU / 18.0
		Craft.box(g, Vector3(0.12, 0.1, 0.45), yellow if i % 2 == 0 else Color("#33302c"), Vector3(cos(a) * RADIUS, -0.05, sin(a) * RADIUS), Vector3(0, -a, 0))
		Craft.box(g, Vector3(0.06, 0.06, 0.45), steel, Vector3(cos(a) * RADIUS, 0.95, sin(a) * RADIUS), Vector3(0, -a, 0))
	# Pfosten und Dach
	for i in 6:
		var a := i * TAU / 6.0
		Craft.box(g, Vector3(0.08, TOP, 0.08), steel, Vector3(cos(a) * RADIUS, TOP / 2.0, sin(a) * RADIUS), Vector3(0, -a, 0))
	Craft.cyl(g, RADIUS * 0.55, RADIUS + 0.06, 0.22, yellow.darkened(0.1), Vector3(0, TOP + 0.1, 0), Vector3.ZERO, 12)
	Craft.cyl(g, 0.09, 0.14, 0.2, steel, Vector3(0, TOP + 0.3, 0))
	# Pult
	Craft.box(g, Vector3(0.95, 0.85, 0.26), Color("#54606a"), Vector3(0, 0.43, -0.92))
	Craft.box(g, Vector3(1.02, 0.06, 0.4), Color("#3c464e"), Vector3(0, 0.9, -0.86), Vector3(0.3, 0, 0))
	Craft.box(g, Vector3(0.84, 0.5, 0.08), Color("#3c464e"), Vector3(0, 1.28, -1.0), Vector3(-0.12, 0, 0))
	for k in [[-0.36, "#3f9b57"], [-0.26, "#f2b61f"], [-0.16, "#f1efe6"]]:
		Craft.cyl(g, 0.022, 0.026, 0.04, Color(k[1]), Vector3(k[0], 0.95, -0.82), Vector3(0.3, 0, 0))
	add_child(Craft.bake(g))

	for side in [-1.0, 1.0]:
		_make_flap(side, steel.darkened(0.25))

	# Bildschirm
	var face := Craft.box(self, Vector3(0.74, 0.4, 0.02), Color("#10231a"), Vector3(0, 1.28, -0.955), Vector3(-0.12, 0, 0))
	face.material_override = Craft.flat(Color("#10231a"), 0.6)
	screen = Craft.text3d(self, "", 0.72, 0.06, Color("#9df0b0"), Vector3(0, 1.28, -0.938), Paper.TILL)
	screen.rotation.x = -0.12
	screen.shaded = false
	screen.autowrap_mode = TextServer.AUTOWRAP_OFF

	# Roter Knopf
	button = Node3D.new()
	button.position = Vector3(0.28, 0.94, -0.82)
	button.rotation.x = 0.3
	Craft.cyl(button, 0.06, 0.07, 0.05, Color("#c8321f"), Vector3(0, 0.025, 0), Vector3.ZERO, 12)
	add_child(button)
	var note := Craft.sign_board("Nicht drücken", Vector2(0.3, 0.1), 0.05, "pappe")
	note.position = Vector3(0.28, 0.72, -0.775)
	note.rotation.z = -0.05
	add_child(note)

	var cm := CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = 0.025
	cm.height = 1.0
	cm.radial_segments = 5
	cable = MeshInstance3D.new()
	cable.mesh = cm
	cable.material_override = Craft.flat(Color("#2f3235"))
	add_child(cable)

	lamp = OmniLight3D.new()
	lamp.light_color = Color("#ffd9a0")
	lamp.omni_range = 4.5
	lamp.light_energy = 0.9
	lamp.position = Vector3(0, 2.2, 0)
	add_child(lamp)
	work_light = SpotLight3D.new()
	work_light.light_color = Color("#fff1d0")
	work_light.spot_range = 9.0
	work_light.spot_angle = 55.0
	work_light.light_energy = 0.7
	work_light.position = Vector3(0, -0.15, 0.6)
	work_light.rotation.x = -PI / 2.0
	add_child(work_light)


## Jedes Bild von main.gd.
func update(delta: float) -> void:
	position.y = Game.world_y(player.capsule_m)
	var out: bool = player.state == "bottom" or player.boarding
	open = move_toward(open, 1.0 if out else 0.0, delta * 5.0)
	for i in 2:
		flaps[i].rotation.z = (1.0 if i == 0 else -1.0) * -1.45 * smoothstep(0.0, 1.0, open)
	press = move_toward(press, 0.0, delta * 3.0)
	button.position.y = 0.94 - press * 0.025
	var up: float = maxf(0.05, player.capsule_m - Game.here_depth() + 3.4 - TOP - 0.3)
	cable.scale.y = up
	cable.position.y = TOP + 0.3 + up / 2.0
	var cool := clampf(Game.batt / Game.lamp_max(), 0.0, 1.0)
	screen.text = "%s %s\n%s %s\n%s %s %%\n%s %s kg\n%s %s °C" % [tr("TIEFE"), Game.fmt_depth(player.capsule_m),
		tr("TEMPO"), Game.fmt_num(absf(player.ride_v) * 3.6) + " km/h",
		tr("KÜHLUNG"), Game.fmt_num(cool * 100.0), tr("KORB"), Game.fmt_num(Game.load_kg),
		tr("DRAUSSEN"), Game.fmt_num(10.0 + player.capsule_m * 0.02)]   # rund 20 Grad pro Kilometer
	var alarm: bool = cool < 0.3 and player.state != "base" and fmod(Time.get_ticks_msec() / 400.0, 2.0) < 1.0
	screen.modulate = Color("#ff8a70") if alarm else Color("#9df0b0")
	lamp.light_color = Color("#ff9a80") if alarm else Color("#ffd9a0")


## Halbe Bodenklappe: Glasstreifen in einem Stahlrahmen, außen angeschlagen.
func _make_flap(side: float, steel: Color) -> void:
	var flap := Node3D.new()
	var edge := RADIUS - 0.05
	flap.position = Vector3(side * edge, -0.03, 0)
	add_child(flap)
	flaps.append(flap)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.62, 0.8, 0.85, 0.12)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.1
	var bars := Node3D.new()
	for i in 6:
		var x := (i + 0.5) * edge / 6.0
		var length := 2.0 * sqrt(maxf(0.0, edge * edge - x * x))
		var pane := Craft.box(flap, Vector3(edge / 6.0, 0.02, length), Color.WHITE, Vector3(side * (x - edge), 0, 0))
		pane.material_override = glass
		pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Craft.box(bars, Vector3(0.05, 0.05, edge * 2.0), steel, Vector3(side * (0.03 - edge), 0, 0))
	for z in [-0.6, 0.0, 0.6]:
		var length := sqrt(edge * edge - z * z)
		Craft.box(bars, Vector3(length, 0.045, 0.045), steel, Vector3(side * (length / 2.0 - edge), 0, z))
	flap.add_child(Craft.bake(bars))


func push_button() -> void:
	press = 1.0
