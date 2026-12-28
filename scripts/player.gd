extends Node3D
## Spielfigur in der Ich-Perspektive: umschauen, laufen, Leiter klettern.
## Zustände: "base" (an der Basis, in Kapitel 1 der Garten), "bottom" (Sohle des Lochs), "climb" (auf der Leiter).

signal dig_pressed
signal use_pressed
signal blast_pressed
signal arrived_base
signal arrived_bottom
signal descend_started
signal lift_called       # F im Garten, wenn man dort nur zu Besuch ist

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
var base                    # die Basis (garden.gd), setzt main.gd
var ride_v := 0.0            # Tempo der Kapsel in m/s, nach oben positiv
var capsule_m := 0.0        # Tiefe, in der die Kapsel hängt
var boarding := false       # klettert gerade von der Sohle in die Kapsel
var fall_v := 0.0           # Tempo beim Sprung aus der Kapsel in m/s
var depth_m := 0.0          # echte Tiefe in m. position.y folgt daraus, siehe Game.origin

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
	elif event.is_action_pressed("blast"):
		blast_pressed.emit()
	elif event.is_action_pressed("use"):
		use_pressed.emit()
	elif event.is_action_pressed("ui_cancel"):
		Game.capture_mouse(false)


func _process(delta: float) -> void:
	var riding := Game.in_capsule() and state == "climb"
	if (state != "climb" or riding) and input_enabled:
		var fwd := Input.get_axis("move_forward", "move_back")
		var side := Input.get_axis("move_left", "move_right")
		if fwd != 0.0 or side != 0.0:
			var dir := Vector2(side, fwd).normalized()
			var speed := (3.2 if state == "base" else (1.4 if riding else 2.0)) * delta
			position.x += (dir.x * cos(yaw) + dir.y * sin(yaw)) * speed
			position.z += (dir.y * cos(yaw) - dir.x * sin(yaw)) * speed
	_keep_inside()

	match state:
		"bottom":
			_stand(delta)
		"base":
			depth_m = Game.here_depth()
			capsule_m = depth_m
		"climb":
			if riding:
				_ride_step(delta)
			else:
				_climb_step(delta)
	position.y = Game.world_y(depth_m)

	# Kamera, Wackeln beim Graben und Werkzeug-Schwung
	shake *= pow(0.001, delta)
	var bob := sin(-depth_m / RUNG_STEP * PI) * 0.03 if state == "climb" and not riding else 0.0
	cam.position = Vector3(randf_range(-shake, shake), Game.EYE + bob + randf_range(-shake, shake), 0.0)
	cam.rotation = Vector3(pitch, yaw, 0.0)
	_swing = minf(1.0, _swing + delta * 4.2)
	var s := sin(_swing * PI)
	tool.rotation = Vector3(-s * 0.9, 0.0, s * 0.15)
	_show_hands()


## Auf der Sohle. Aus der Kapsel springt man das letzte Stück, sie bleibt darüber hängen.
func _stand(delta: float) -> void:
	if not Game.in_capsule():
		depth_m = Game.depth
		return
	# Die Kapsel folgt, bleibt aber immer über dem Kopf
	var above := lerpf(capsule_m, Game.stand_depth(), 1.0 - exp(-6.0 * delta))
	capsule_m = maxf(capsule_m, minf(above, depth_m - 2.2))
	if landed():
		depth_m = Game.depth
		return
	# Je weiter es runtergeht, desto schneller, damit man nach großen Schlägen gleich weitergraben kann
	fall_v += 20.0 * delta
	var v := Game.crew_speed() + maxf(fall_v, (Game.depth - depth_m) * 7.0 if fall_v > 1.0 else 0.0)
	depth_m = minf(Game.depth, depth_m + v * delta)
	if depth_m >= Game.depth:
		fall_v = 0.0   # gelandet, auch wenn die Kolonne die Sohle weiter senkt
		shake = maxf(shake, 0.05)
		Sfx.play("dig_hard", 0.7, -4.0)


## Steht man auf der Sohle? Ein kräftiger Schlag darf sie einen Meter wegnehmen, tiefer fällt man.
func landed() -> bool:
	return fall_v == 0.0 and Game.depth - depth_m < 1.5 + Game.crew_speed() * get_process_delta_time() * 2.0


func _show_hands() -> void:
	tool.visible = state != "climb"
	bucket.visible = state == "bottom"


func _keep_inside() -> void:
	var r := Vector2(position.x, position.z).length()
	if Game.in_capsule() and state == "climb":
		# Weich, damit es beim Einsteigen nicht ruckt
		if r > 0.8:
			position.x = lerpf(position.x, position.x * 0.8 / r, 0.25)
			position.z = lerpf(position.z, position.z * 0.8 / r, 0.25)
		if position.z < -0.35:   # da steht das Pult
			position.z = lerpf(position.z, -0.35, 0.25)
	elif state == "bottom" and r > Game.R - 0.35:
		var f := (Game.R - 0.35) / r
		position.x *= f
		position.z *= f
	elif state == "base":
		position = base.keep_inside(position)


## Meter bis zur Basis.
func below_base() -> float:
	return Game.below_base(depth_m)


func toggle_climb() -> void:
	match state:
		"bottom":
			start_climb(1)
		"base":
			if Game.visiting:
				lift_called.emit()
				return
			start_climb(-1)
			descend_started.emit()
		"climb":
			climb_dir = -climb_dir


func start_climb(dir: int) -> void:
	var from_base := state == "base"
	state = "climb"
	climb_dir = dir
	if Game.in_capsule():
		ride_v = 0.0
		boarding = not from_base
		if from_base:
			position.x = 0.0
			position.z = 0.35
			yaw = 0.0
			pitch = -0.25
		return
	position.x = Game.R - 0.5
	position.z = 0.0
	yaw = -PI / 2.0
	pitch = 0.35 if dir > 0 else -0.35


func _climb_step(delta: float) -> void:
	var v := Game.climb_v() * (float(Game.ch["down"]) if climb_dir < 0 else 1.0)  # runter geht schneller
	depth_m -= climb_dir * v * delta
	_rung_acc += v * delta
	if _rung_acc > RUNG_STEP:
		_rung_acc = 0.0
		Sfx.play("rung", randf_range(0.95, 1.1), -8.0)
	if climb_dir > 0 and depth_m <= Game.base_depth:
		place_at_base()
		arrived_base.emit()
	elif climb_dir < 0 and depth_m >= Game.depth:
		state = "bottom"
		depth_m = Game.depth
		position = Vector3(Game.R - 0.7, Game.world_y(depth_m), 0.0)
		yaw = PI / 2.0
		pitch = -0.7
		arrived_bottom.emit()


## Fahrt mit der Kapsel: fährt weich an, bremst vor dem Ziel, F kehrt unterwegs um.
func _ride_step(delta: float) -> void:
	if boarding:
		# Erst hochziehen, dann fahren. Wer dabei F drückt, lässt wieder los.
		if climb_dir < 0:
			boarding = false
			_drop_out()
			return
		depth_m = maxf(capsule_m, depth_m - 6.0 * delta)
		if depth_m > capsule_m:
			return
		boarding = false
		Sfx.play("full", 1.2, -8.0)
	var goal := Game.base_depth if climb_dir > 0 else Game.stand_depth()
	var vmax := Game.climb_v() * (float(Game.ch["down"]) if climb_dir < 0 else 1.0)
	# Unten gräbt die Kolonne weiter: Man muss schneller sein als die Sohle
	var sinks := Game.crew_speed() if climb_dir < 0 else 0.0
	vmax += sinks * 2.0
	ride_v = move_toward(ride_v, climb_dir * vmax, vmax * 2.0 * delta)
	var left := (depth_m - goal) * climb_dir
	if ride_v * climb_dir > 0.0:
		ride_v = climb_dir * minf(absf(ride_v), maxf(0.6 + sinks * 2.0, left * 3.0))
	depth_m = clampf(depth_m - ride_v * delta, Game.base_depth, Game.stand_depth())
	capsule_m = depth_m
	shake = maxf(shake, minf(0.006, absf(ride_v) * 0.0002))
	# Das Seil läuft hörbar über die Rolle, schneller bei Tempo
	_rung_acc += delta * clampf(absf(ride_v) / 8.0, 0.5, 3.0)
	if _rung_acc > 0.5:
		_rung_acc = 0.0
		Sfx.play("rung", randf_range(0.5, 0.6), -12.0)
	if (depth_m - goal) * climb_dir > 0.02:
		return
	ride_v = 0.0
	if climb_dir > 0:
		place_at_base()
		arrived_base.emit()
	else:
		_drop_out()
		if pitch > -0.8:
			# Wer noch aufs Pult schaut, bekommt die Sohle zu sehen
			create_tween().tween_property(self, "pitch", -0.95, 0.5).set_trans(Tween.TRANS_SINE)


## Die Bodenklappe geht auf, man springt auf die Sohle.
func _drop_out() -> void:
	state = "bottom"
	ride_v = 0.0
	fall_v = 0.01
	Sfx.play("knock", 0.6)
	arrived_bottom.emit()


func place_at_base() -> void:
	state = "base"
	ride_v = 0.0
	fall_v = 0.0
	boarding = false
	climb_dir = 0
	depth_m = Game.here_depth()
	capsule_m = depth_m
	position = base.arrival() + Vector3(0.0, Game.world_y(depth_m), 0.0)
	yaw = base.ARRIVAL_YAW
	pitch = -0.1
	_show_hands()


func do_swing() -> void:
	_swing = 0.0


## Werkzeug in der Hand: Kenney-Modelle, der Presslufthammer aus Grundformen.
func _make_tool() -> Node3D:
	var g := Node3D.new()
	for i in 9:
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
	# Kapitel 2: fünf Hämmer, jeder ein Stück gröber
	_make_hammer(tools[4], 1.0, Color("#7d5a3a"), Color("#8b9299"))
	_make_hammer(tools[5], 1.15, Color("#2f6f8f"), Color("#c9924a"))
	_make_hammer(tools[6], 1.3, Color("#b8402c"), Color("#b9dff0"))
	_make_hammer(tools[7], 1.4, Color("#e8e2d0"), Color("#d99a1b"))
	_make_hammer(tools[8], 1.5, Color("#4b3a6b"), Color("#ff9ae0"))
	# Der Plasmabohrer glüht an der Spitze
	var tip := Craft.ball(tools[8], 0.045, Color("#ffd0f4"), Vector3(0, -0.47, -0.1))
	tip.material_override = Craft.flat(Color("#ff8ae0"), 2.0)
	return g


## Bohrhammer: dicker Zylinder mit Kühlrippen, Quergriff und Bohrkrone. HAMMER = Nummer des ersten.
const HAMMER := 4
func _make_hammer(h: Node3D, size: float, paint: Color, bit: Color) -> void:
	var steel := Color("#3a3a3c")
	Craft.cyl(h, 0.075, 0.075, 0.3, paint, Vector3(0, 0.02, -0.1))
	for i in 4:
		Craft.cyl(h, 0.092, 0.092, 0.014, paint.darkened(0.3), Vector3(0, -0.07 + i * 0.045, -0.1))
	Craft.cyl(h, 0.05, 0.07, 0.07, steel, Vector3(0, 0.2, -0.1))
	Craft.box(h, Vector3(0.4, 0.045, 0.045), steel, Vector3(0, 0.24, -0.1))
	Craft.cyl(h, 0.055, 0.03, 0.08, steel, Vector3(0, -0.17, -0.1))
	Craft.cyl(h, 0.022, 0.022, 0.2, Color("#8b9299"), Vector3(0, -0.3, -0.1))
	Craft.cyl(h, 0.035, 0.05, 0.07, bit, Vector3(0, -0.42, -0.1), Vector3.ZERO, 6)
	for x in [-0.16, 0.16]:
		_make_glove(h, Vector3(x, 0.24, -0.1), 0.0)
	h.position = Vector3(-0.08, 0.05, -0.05)
	h.rotation.x = -0.35
	h.scale = Vector3(size, lerpf(1.0, size, 0.5), size)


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
