extends Node3D
## Was unten im Loch passiert (ab Kapitel 2): Risse, Kristalle, Brocken und die Sprengladung.
## main.gd fragt, worauf man zielt, und meldet Treffer. Was davon in Korb und Tasche landet,
## entscheidet main.gd.

signal rock_broken
signal event_started(kind: String)
signal blasted

const Craft := preload("res://scripts/craft.gd")

# ---------- Riss ----------
const CRACK_HITS := 12       # so viele Treffer, bis er aufspringt
const CRACK_WIDTH := 0.42    # so genau muss man zielen, in m
const CRACK_PAUSE := 0.6     # Sekunden bis zum nächsten Riss
const CRACK_REACH := 1.1     # so weit von der Mitte liegen Risse höchstens

# ---------- Ereignisse ----------
const FIRST_EVENT := 7.0     # Sekunden auf der Sohle bis zum ersten Ereignis überhaupt
const CRYSTAL_TIME := 7.0
const CRYSTAL_STEP := 0.03   # solange der Hohlraum offen ist, gibt der Boden kaum nach: m pro Schlag
const ROCK_HP := 34.0

# ---------- Sprengladung ----------
const FUSE := 4.0

var player                   # setzt main.gd
var crack: Node3D
var crack_hits := 0
var crack_wait := 0.0
var next_event := FIRST_EVENT
var last_kind := ""
var crystal: Node3D
var crystal_left := 0.0
var crystal_at := 0.0        # Tiefe des Hohlraums in m
var rock: Node3D
var rock_hp := 0.0
var charges := 1             # Ladungen, die man auf dieser Fahrt noch hat
var charge: Node3D
var fuse := 0.0
var in_crack := false        # steckt die Ladung in einem Riss?


## Jedes Bild. at_work = man steht auf der Sohle und es wird gespielt.
func update(delta: float, at_work: bool) -> void:
	if charge:
		charge.position.y = Game.world_y(Game.depth)
		var before := ceili(fuse * 2.0)
		fuse -= delta
		(charge.get_meta("light") as OmniLight3D).light_energy = randf_range(0.6, 1.8)
		if ceili(fuse * 2.0) != before:
			Sfx.play("knock", 1.7 - fuse * 0.15, -4.0)
		if fuse <= 0.0:
			blast()
	if rock:
		rock.position.y = Game.world_y(Game.depth)
	if crack:
		crack.position.y = Game.world_y(Game.depth) + 0.015
	if not at_work:
		if player.state != "bottom":
			_drop_event()
		return
	if crack == null:
		crack_wait -= delta
		if crack_wait <= 0.0:
			_open_crack()
	if rock:
		_push_away()
	if crystal:
		# Die Sohle sinkt, der Hohlraum bleibt höchstens auf Augenhöhe zurück
		crystal_at = maxf(crystal_at, player.depth_m - 1.7)
		crystal.position.y = Game.world_y(crystal_at)
		crystal_left -= delta
		(crystal.get_meta("light") as OmniLight3D).light_energy = 1.6 * clampf(crystal_left, 0.2, 1.0)
		if crystal_left <= 0.0:
			_close_crystal()
	elif rock == null and charge == null and Game.load_kg < Game.cap_kg() - 0.001:
		next_event -= delta
		if next_event <= 0.0:
			start_event(_pick())


## Nach der Fahrt: neue Ladung, neue Sohle. next_event läuft über Fahrten hinweg weiter.
func end_trip() -> void:
	charges = 1
	_drop_event()
	for node in [crack, charge]:
		if node:
			node.queue_free()
	crack = null
	charge = null
	crack_wait = 0.0


func _drop_event() -> void:
	for node in [rock, crystal]:
		if node:
			node.queue_free()
	rock = null
	crystal = null


# ---------- Riss ----------
## Ein glühender Riss in der Sohle, nie dort, wo der letzte war.
func _open_crack() -> void:
	var old: Vector3 = get_meta("last_crack", Vector3(9, 0, 9))
	var at := Vector3.ZERO
	for i in 30:
		var a := randf() * TAU
		var r := sqrt(randf()) * CRACK_REACH
		at = Vector3(cos(a) * r, 0, sin(a) * r)
		if Vector2(at.x - old.x, at.z - old.z).length() > 0.8 and not (rock and _flat(rock.position, at) < 0.85):
			break
	set_meta("last_crack", at)
	crack_hits = 0
	crack = Node3D.new()
	crack.position = Vector3(at.x, Game.world_y(Game.depth) + 0.015, at.z)
	crack.rotation.y = randf() * TAU
	# Zickzack: unten ein breiter dunkler Spalt, darauf die Glut
	var p := Vector2(-0.4, 0.0)
	for i in 6:
		var q := Vector2(-0.4 + (i + 1) * 0.8 / 6.0, (0.09 if i % 2 == 0 else -0.09) * randf_range(0.6, 1.3))
		var mid := (p + q) / 2.0
		var turn := Vector3(0, -(q - p).angle(), 0)
		var length := (q - p).length() + 0.02
		var fat := 1.0 - absf(i - 2.5) * 0.22
		Craft.box(crack, Vector3(length, 0.012, 0.11 * fat), Color("#17100c"), Vector3(mid.x, 0, mid.y), turn)
		var ember := Craft.box(crack, Vector3(length, 0.014, 0.045 * fat), Color("#ff9a3c"), Vector3(mid.x, 0.004, mid.y), turn)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color("#ff9a3c")
		ember.material_override = mat
		p = q
	var light := OmniLight3D.new()
	light.light_color = Color("#ff8a3a")
	light.omni_range = 1.3
	light.light_energy = 0.7
	light.position.y = 0.25
	crack.add_child(light)
	crack.set_meta("light", light)
	add_child(crack)
	crack.scale = Vector3(0.1, 1.0, 0.1)
	crack.create_tween().tween_property(crack, "scale", Vector3(0.8, 1.0, 0.8), 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func on_crack(at: Vector3) -> bool:
	return crack != null and _flat(crack.position, at) < CRACK_WIDTH


## Ein Treffer in den Riss. Gibt true zurück, wenn er aufspringt.
func hit_crack() -> bool:
	crack_hits += 1
	var f := float(crack_hits) / CRACK_HITS
	crack.scale = Vector3(lerpf(0.8, 1.35, f), 1.0, lerpf(0.8, 1.9, f))
	(crack.get_meta("light") as OmniLight3D).light_energy = 0.7 + 2.2 * f
	if crack_hits < CRACK_HITS:
		return false
	crack.queue_free()
	crack = null
	crack_wait = CRACK_PAUSE
	return true


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# ---------- Sprengladung ----------
func can_place() -> bool:
	return charges > 0 and charge == null

func burning() -> bool:
	return charge != null

func place_charge(at: Vector3) -> void:
	charges -= 1
	fuse = FUSE
	in_crack = on_crack(at)
	charge = Node3D.new()
	charge.position = at
	for i in 3:
		var a := i * TAU / 3.0
		Craft.cyl(charge, 0.045, 0.045, 0.26, Color("#c8321f"), Vector3(cos(a) * 0.05, 0.13, sin(a) * 0.05))
	Craft.cyl(charge, 0.108, 0.108, 0.05, Color("#e9dcc0"), Vector3(0, 0.13, 0))
	Craft.cyl(charge, 0.008, 0.008, 0.12, Color("#3a3128"), Vector3(0.02, 0.31, 0), Vector3(0, 0, -0.3))
	var light := OmniLight3D.new()
	light.light_color = Color("#ffc04a")
	light.omni_range = 2.2
	light.position.y = 0.42
	charge.add_child(light)
	charge.set_meta("light", light)
	add_child(charge)


func blast() -> void:
	charge.queue_free()
	charge = null
	if crack:
		crack.queue_free()
		crack = null
		crack_wait = CRACK_PAUSE
	if rock:
		_break_rock()
	blasted.emit()


# ---------- Ereignisse ----------
func _pick() -> String:
	# Das allererste ist immer ein Kristall, danach wechseln sie sich meistens ab
	if last_kind == "" or Game.mod_is("druse"):
		return "kristall"
	var other := "brocken" if last_kind == "kristall" else "kristall"
	return other if randf() < 0.75 else last_kind


func start_event(kind: String) -> void:
	last_kind = kind
	next_event = randf_range(9.0, 15.0) * (0.5 if Game.mod_is("druse") else 1.0)
	if kind == "kristall":
		_open_crystal()
	else:
		_place_rock()
	event_started.emit(kind)


## Ein Hohlraum bricht seitlich vom Blick auf, damit man sich umsehen muss.
func _open_crystal() -> void:
	crystal_left = CRYSTAL_TIME
	crystal_at = player.depth_m - 1.3
	crystal = Node3D.new()
	var view := atan2(-cos(player.yaw), -sin(player.yaw))
	var a: float = view + randf_range(0.8, 1.9) * (1.0 if randf() < 0.5 else -1.0)
	crystal.position = Vector3(cos(a) * (Game.R - 0.02), Game.world_y(crystal_at), sin(a) * (Game.R - 0.02))
	crystal.rotation.y = atan2(-cos(a), -sin(a))
	var shell := Node3D.new()
	Craft.ball(shell, 0.34, Color("#1d1726"), Vector3(0, 0, -0.06), Vector3(1.15, 0.95, 0.3))
	for i in 9:
		var b := i * TAU / 9.0
		Craft.ball(shell, 0.1, Color("#6f6a68").darkened(0.08 * (i % 3)), Vector3(cos(b) * 0.4, sin(b) * 0.33, 0.0), Vector3(1.2, 1.0, 0.7))
	crystal.add_child(Craft.bake(shell))
	for i in 7:
		var b := i * 2.4
		var r := 0.05 + 0.028 * i
		var c := Color("#b78bff") if i % 2 == 0 else Color("#8fd8ff")
		var gem := Craft.cyl(crystal, 0.0, 0.05, 0.26 - 0.02 * (i % 4), c, Vector3(cos(b) * r, sin(b) * r, 0.08), Vector3(PI / 2.0 - sin(b) * 0.5, 0, -cos(b) * 0.5), 6)
		gem.material_override = Craft.flat(c, 0.9)
	var light := OmniLight3D.new()
	light.light_color = Color("#b99bff")
	light.omni_range = 2.6
	light.light_energy = 1.6
	light.position.z = 0.35
	crystal.add_child(light)
	crystal.set_meta("light", light)
	add_child(crystal)
	crystal.scale = Vector3.ONE * 0.05
	crystal.create_tween().tween_property(crystal, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _close_crystal() -> void:
	var old := crystal
	crystal = null
	var tw := old.create_tween()
	tw.tween_property(old, "scale", Vector3.ONE * 0.05, 0.25)
	tw.tween_callback(old.queue_free)


func aims_at_crystal() -> bool:
	return crystal != null and _aims(crystal.global_position, 0.42)


## Geht der Blick höchstens width m an diesem Punkt vorbei?
func _aims(at: Vector3, width: float) -> bool:
	if player.state != "bottom":
		return false
	var cam: Camera3D = player.cam
	var ahead := -cam.global_transform.basis.z
	var t := (at - cam.global_position).dot(ahead)
	return t > 0.0 and (cam.global_position + ahead * t).distance_to(at) < width


## Kristalle abgeschlagen. Gibt zurück, wo sie waren.
func take_crystal() -> Vector3:
	var at := crystal.global_position
	_close_crystal()
	return at


## Ein Brocken steckt in der Sohle, gegenüber vom Spieler.
func _place_rock() -> void:
	rock_hp = ROCK_HP
	rock = Node3D.new()
	var body := Node3D.new()
	Craft.ball(body, 0.46, Color("#5a5350"), Vector3(0, 0.16, 0), Vector3(1.1, 0.95, 1.0))
	for i in 5:
		var a := i * TAU / 5.0
		Craft.ball(body, 0.27, Color("#4b4644").lightened(0.06 * (i % 3)), Vector3(cos(a) * 0.34, 0.1 + 0.07 * (i % 2), sin(a) * 0.34), Vector3(1.1, 0.9, 1.0))
	rock.add_child(Craft.bake(body))
	var side := Vector3(-player.position.x, 0, -player.position.z)
	side = side.normalized() if side.length() > 0.1 else Vector3(0, 0, -1).rotated(Vector3.UP, player.yaw)
	rock.position = side * 0.7 + Vector3(0, Game.world_y(Game.depth), 0)
	add_child(rock)
	if crack and _flat(crack.position, rock.position) < 0.85:
		crack.queue_free()   # läge sonst unter dem Brocken
		crack = null


## Durch den Brocken kann man nicht laufen.
func _push_away() -> void:
	var off := Vector2(player.position.x - rock.position.x, player.position.z - rock.position.z)
	if off.length() < 0.75:
		off = off.normalized() * 0.75 if off.length() > 0.01 else Vector2(0, 0.75)
		player.position.x = rock.position.x + off.x
		player.position.z = rock.position.z + off.y


func aims_at_rock() -> bool:
	return rock != null and _aims(rock.global_position + Vector3(0, 0.2, 0), 0.5)


## Ein Schlag auf den Brocken, im Takt bis zu 2,5-mal so stark.
func hit_rock(strength: float) -> void:
	rock_hp -= strength
	rock.rotation.y += randf_range(-0.1, 0.1)
	rock.scale = Vector3.ONE * lerpf(0.7, 1.0, maxf(0.0, rock_hp) / ROCK_HP)
	if rock_hp <= 0.0:
		_break_rock()


func _break_rock() -> void:
	rock.queue_free()
	rock = null
	rock_broken.emit()
