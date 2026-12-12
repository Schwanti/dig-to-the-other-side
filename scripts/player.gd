extends Node3D
## Spielfigur in der Ich-Perspektive: umschauen, laufen, Leiter klettern.
## Zustände: "surface" (Garten), "bottom" (Sohle des Lochs), "climb" (auf der Leiter).

signal dig_pressed
signal use_pressed
signal arrived_surface
signal arrived_bottom
signal descend_started

const Look := preload("res://scripts/look.gd")
const Craft := preload("res://scripts/craft.gd")
const LOOK_SPEED := 0.0022
const RUNG_STEP := 0.33

var state := "bottom"
var climb_dir := 0
var yaw := 0.0
var pitch := -1.0
var shake := 0.0
var input_enabled := true
var climb_locked := false   # während eines Gesprächs
var obstacles: Array = []   # [Mitte, Radius] von Dingen im Garten, durch die man nicht läuft

var cam: Camera3D
var lamp: SpotLight3D
var near_light: OmniLight3D
var tool: Node3D
var tools: Array[Node3D] = []
var tool_tier := -1
var bucket: Node3D
var bucket_fill: MeshInstance3D
var bucket_heap: MeshInstance3D
var _swing := 1.0
var _rung_acc := 0.0


func _ready() -> void:
	cam = Camera3D.new()
	cam.fov = 72.0
	cam.near = 0.05
	cam.far = 5000.0
	cam.position.y = Game.EYE
	add_child(cam)

	lamp = SpotLight3D.new()
	lamp.spot_range = 22.0
	lamp.spot_angle = 38.0
	lamp.light_energy = 2.0
	lamp.light_color = Color(1.0, 0.94, 0.84)
	cam.add_child(lamp)

	near_light = OmniLight3D.new()
	near_light.omni_range = 4.0
	near_light.light_energy = 0.35
	near_light.light_color = Color(1.0, 0.89, 0.75)
	cam.add_child(near_light)

	tool = _make_tool()
	tool.position = Vector3(0.34, -0.36, -0.62)
	cam.add_child(tool)
	set_tool(Game.lv["tool"])

	bucket = _make_bucket()
	bucket.position = Vector3(-0.42, -0.5, -0.62)
	cam.add_child(bucket)

	position = Vector3(0, 0, 0.4)


## Umschauen schon in _input, bevor die Oberfläche (HUD) die Mausbewegung abfangen kann.
func _input(event: InputEvent) -> void:
	if input_enabled and event is InputEventMouseMotion and Game.mouse_captured:
		var motion := event as InputEventMouseMotion
		yaw -= motion.relative.x * LOOK_SPEED
		pitch = clampf(pitch - motion.relative.y * LOOK_SPEED, -1.55, 1.55)


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event.is_action_pressed("dig") or event.is_action_pressed("dig_key"):
		if not Game.mouse_captured:
			Game.capture_mouse(true)
			return
		dig_pressed.emit()
	elif event.is_action_pressed("climb"):
		if not climb_locked:
			toggle_climb()
	elif event.is_action_pressed("use"):
		use_pressed.emit()
	elif event.is_action_pressed("ui_cancel"):
		Game.capture_mouse(false)


func _process(delta: float) -> void:
	if state != "climb" and input_enabled:
		var fwd := Input.get_axis("move_forward", "move_back")
		var side := Input.get_axis("move_left", "move_right")
		if fwd != 0.0 or side != 0.0:
			var dir := Vector2(side, fwd).normalized()
			var speed := (3.2 if state == "surface" else 2.0) * delta
			position.x += (dir.x * cos(yaw) + dir.y * sin(yaw)) * speed
			position.z += (dir.y * cos(yaw) - dir.x * sin(yaw)) * speed
	_keep_inside()

	match state:
		"bottom":
			position.y = -Game.depth
		"surface":
			position.y = 0.0
		"climb":
			_climb_step(delta)

	# Kamera, Wackeln beim Graben und Werkzeug-Schwung
	shake *= pow(0.001, delta)
	var bob := sin(position.y / RUNG_STEP * PI) * 0.03 if state == "climb" else 0.0
	cam.position = Vector3(randf_range(-shake, shake), Game.EYE + bob + randf_range(-shake, shake), 0.0)
	cam.rotation = Vector3(pitch, yaw, 0.0)
	_swing = minf(1.0, _swing + delta * 4.2)
	var s := sin(_swing * PI)
	tool.rotation = Vector3(-s * 0.9, 0.0, s * 0.15)
	tool.visible = state != "climb"
	bucket.visible = state == "bottom"


func _keep_inside() -> void:
	var r := Vector2(position.x, position.z).length()
	if state == "bottom" and r > Game.R - 0.35:
		var f := (Game.R - 0.35) / r
		position.x *= f
		position.z *= f
	elif state == "surface":
		if r < Game.R + 0.35:
			var f := (Game.R + 0.35) / maxf(r, 0.001)
			position.x *= f
			position.z *= f
		elif r > 22.0:
			position.x *= 22.0 / r
			position.z *= 22.0 / r
		if position.z > 8.6 and absf(position.x) < 14.6:
			position.z = 8.6   # Gartenzaun
		for o in obstacles:
			var c: Vector3 = o[0]
			var rad: float = o[1]
			var dv := Vector2(position.x - c.x, position.z - c.z)
			if dv.length() < rad and dv.length() > 0.001:
				var push := dv.normalized() * rad
				position.x = c.x + push.x
				position.z = c.z + push.y


func toggle_climb() -> void:
	match state:
		"bottom":
			start_climb(1)
		"surface":
			start_climb(-1)
			descend_started.emit()
		"climb":
			climb_dir = -climb_dir


func start_climb(dir: int) -> void:
	state = "climb"
	climb_dir = dir
	position.x = Game.R - 0.5
	position.z = 0.0
	yaw = -PI / 2.0
	pitch = 0.35 if dir > 0 else -0.35


func _climb_step(delta: float) -> void:
	var v := Game.climb_v() * (3.0 if climb_dir < 0 else 1.0)  # runter geht schneller
	var before := position.y
	position.y += climb_dir * v * delta
	_rung_acc += absf(position.y - before)
	if _rung_acc > RUNG_STEP:
		_rung_acc = 0.0
		Sfx.play("rung", randf_range(0.95, 1.1), -8.0)
	if climb_dir > 0 and position.y >= 0.0:
		place_on_surface()
		arrived_surface.emit()
	elif climb_dir < 0 and position.y <= -Game.depth:
		state = "bottom"
		position = Vector3(Game.R - 0.7, -Game.depth, 0.0)
		yaw = PI / 2.0
		pitch = -0.7
		arrived_bottom.emit()


func place_on_surface() -> void:
	state = "surface"
	climb_dir = 0
	position = Vector3(Game.R + 1.1, 0.0, 0.3)
	yaw = -PI / 2.0
	pitch = -0.1


func do_swing() -> void:
	_swing = 0.0


## Werkzeug in der Hand: Kenney-Modelle, der Presslufthammer aus Grundformen.
func _make_tool() -> Node3D:
	var g := Node3D.new()
	for i in 4:
		var holder := Node3D.new()
		holder.visible = false
		g.add_child(holder)
		tools.append(holder)
	_make_toy_shovel(tools[0])
	_add_tool_model(1, "survival/tool-shovel-upgraded", 2.2, 0.0)
	_add_tool_model(2, "survival/tool-pickaxe-upgraded", 2.3, PI / 2.0)
	# Presslufthammer
	var jack := tools[3]
	Craft.cyl(jack, 0.065, 0.055, 0.34, Color("#d99a1b"), Vector3(0, 0, -0.1))
	Craft.cyl(jack, 0.045, 0.06, 0.06, Color("#3a3a3c"), Vector3(0, 0.19, -0.1))
	Craft.box(jack, Vector3(0.36, 0.045, 0.045), Color("#3a3a3c"), Vector3(0, 0.22, -0.1))
	Craft.cyl(jack, 0.02, 0.012, 0.26, Color("#8b9299"), Vector3(0, -0.29, -0.1))
	Craft.box(jack, Vector3(0.1, 0.06, 0.01), Color("#f3eee2"), Vector3(0, 0.02, -0.035))
	for x in [-0.15, 0.15]:
		_make_glove(jack, Vector3(x, 0.22, -0.1), 0.0)
	jack.position = Vector3(-0.08, 0.05, -0.05)
	jack.rotation.x = -0.35
	return g


## Kinderschaufel aus Plastik, rot und gelb.
func _make_toy_shovel(h: Node3D) -> void:
	var g := Node3D.new()
	g.rotation = Vector3(2.35, 0.35, -0.2)
	g.position = Vector3(0.0, -0.02, -0.05)
	h.add_child(g)
	Craft.cyl(g, 0.018, 0.02, 0.32, Color("#f2c23a"), Vector3(0, 0, 0))
	Craft.cyl(g, 0.018, 0.018, 0.12, Color("#f2c23a"), Vector3(0, 0.17, 0), Vector3(0, 0, PI / 2.0))
	Craft.box(g, Vector3(0.14, 0.17, 0.016), Color("#d8402c"), Vector3(0, -0.23, 0))
	Craft.box(g, Vector3(0.09, 0.06, 0.016), Color("#d8402c"), Vector3(0, -0.335, 0))
	for x in [-0.07, 0.07]:
		Craft.box(g, Vector3(0.014, 0.17, 0.045), Color("#c23624"), Vector3(x, -0.23, 0.016))
	_make_glove(h, Vector3(0.0, -0.06, 0.01), 0.1)


## Gartenhandschuh um den Stiel: Handrücken, vier Finger, Daumen, Bündchen.
func _make_glove(parent: Node3D, pos: Vector3, tilt: float) -> void:
	var g := Node3D.new()
	g.position = pos
	g.rotation.z = tilt
	parent.add_child(g)
	var c := Color("#6f8f4e")
	Craft.ball(g, 0.048, c, Vector3(0.012, 0, 0.03), Vector3(0.9, 1.05, 0.75))
	for i in 4:
		Craft.ball(g, 0.019, c.lightened(0.06), Vector3(-0.03, 0.033 - i * 0.022, 0.012), Vector3(1.5, 0.85, 1.2))
	Craft.ball(g, 0.02, c.lightened(0.06), Vector3(0.0, 0.055, 0.0), Vector3(0.9, 1.5, 0.9))
	Craft.cyl(g, 0.032, 0.036, 0.05, Color("#a88a52"), Vector3(0.04, -0.045, 0.05), Vector3(0.5, 0, 0.6))


func _add_tool_model(i: int, path: String, scale: float, turn: float) -> void:
	var m := Look.model(path, scale)
	# Stiel nach hinten oben, Blatt nach vorne unten
	m.rotation = Vector3(0.55, turn, 0.0)
	m.position = Vector3(-0.05, -0.32, -0.25)
	tools[i].add_child(m)
	_make_glove(tools[i], Vector3(-0.04, -0.06, -0.08), 0.1)


## Zeigt das Werkzeug der aktuellen Stufe.
func set_tool(tier: int) -> void:
	if tier == tool_tier:
		return
	tool_tier = tier
	for i in tools.size():
		tools[i].visible = i == tier


## Eimer unten links im Bild, füllt sich sichtbar mit Erde.
func _make_bucket() -> Node3D:
	var g := Node3D.new()
	g.add_child(Look.model("survival/bucket", 1.4))
	bucket_fill = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 0.006
	cm.radial_segments = 16
	bucket_fill.mesh = cm
	bucket_heap = MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 1.0
	hm.height = 1.0
	hm.is_hemisphere = true
	hm.radial_segments = 12
	hm.rings = 4
	bucket_heap.mesh = hm
	g.add_child(bucket_fill)
	g.add_child(bucket_heap)
	g.rotation = Vector3(0.35, 0.4, 0.0)
	return g


## ratio 0..1, color = Farbe der aktuellen Schicht
func set_bucket(ratio: float, color: Color) -> void:
	bucket_fill.visible = ratio > 0.01
	# Maße des Eimermodells: Boden bei 0 (Radius 0,084), Rand bei 0,168 (Radius 0,103)
	var y := lerpf(0.02, 0.152, clampf(ratio, 0.0, 1.0))
	var r := lerpf(0.084, 0.103, y / 0.168) * 0.94
	bucket_fill.position.y = y
	bucket_fill.scale = Vector3(r, 1.0, r)
	var m := bucket_fill.material_override as StandardMaterial3D
	if m == null or not m.albedo_color.is_equal_approx(color):
		bucket_fill.material_override = Look.flat(color, 1.0)
		bucket_heap.material_override = bucket_fill.material_override
	bucket_heap.visible = ratio >= 0.999
	# Randvoll: flacher Haufen, der unter dem Henkel bleibt
	bucket_heap.position.y = y
	bucket_heap.scale = Vector3(r, 0.05, r)
