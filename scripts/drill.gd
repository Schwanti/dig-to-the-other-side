extends Node3D
## Was unten im Loch passiert (ab Kapitel 2): die drei Schilder zur Wahl, die Stelle, an der
## die Kolonne gräbt, und die Sprengladung. Die Regeln dazu stehen in game_state.gd.

signal blasted
signal signs_up

const Craft := preload("res://scripts/craft.gd")
const Paper := preload("res://scripts/paper.gd")
const SIGN_PAUSE := 1.2      # Sekunden auf der Sohle, bis die Schilder kommen
const SIGN_NEAR := 0.85      # so weit weg vom Auge hängen sie
const FUSE := 4.0            # Zündschnur der Sprengladung

var player                   # setzt main.gd
var signs: Array = []        # die Schilder, in der Reihenfolge von Game.offers
var sign_wait := SIGN_PAUSE
var spot: Node3D             # die gewählte Stelle in der Sohle
var spot_id := ""
var water: MeshInstance3D
var charges := 1             # Ladungen, die man auf dieser Fahrt noch hat
var charge: Node3D
var fuse := 0.0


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
	if spot:
		spot.position.y = Game.world_y(Game.depth)
	if water:
		water.position.y = Game.world_y(Game.depth) + 0.05
		water.visible = Game.site_x("wet") > 0.0 and not Game.site.is_empty()
	# Nach dem Laden liegt die Stelle noch nicht in der Sohle
	if not Game.site.is_empty() and spot == null:
		_lay_spot(Game.site["id"], float(Game.site.get("angle", 2.0)))
	elif Game.site.is_empty() and spot:
		spot.queue_free()
		spot = null
	if not Game.site.is_empty() and not signs.is_empty():
		_drop_signs()   # der Vorarbeiter war schneller
	for s in signs:
		s.position = _beside(s.get_meta("at"))
	if not at_work:
		if player.state != "bottom":
			_drop_signs()
			sign_wait = SIGN_PAUSE
		return
	if Game.site.is_empty() and signs.is_empty() and charge == null:
		sign_wait -= delta
		if sign_wait <= 0.0:
			_hang_signs()


## Nach der Fahrt gibt es eine neue Ladung.
func end_trip() -> void:
	charges = 1
	_drop_signs()
	if charge:
		charge.queue_free()
		charge = null


# ---------- Schilder ----------
func _drop_signs() -> void:
	for s in signs:
		s.queue_free()
	signs.clear()


## Drei Pappschilder kommen am Seil herunter, nebeneinander im Blick. Wer nach unten schaut,
## bekommt sie tiefer, knapp über dem Fadenkreuz: Dort stören sie das Graben nicht.
func _hang_signs() -> void:
	if Game.offers.is_empty():
		Game.roll_sites()
	var here := Vector2(player.position.x, player.position.z)
	var ahead := Vector2(-sin(player.yaw), -cos(player.yaw))
	if here.dot(ahead) > Game.R - 0.7:
		ahead = -ahead   # an der Wand ist kein Platz, dann hängen sie hinter einem
	var tilt := clampf(player.pitch + 0.21, -1.1, 0.1)
	for i in Game.offers.size():
		var at := here + ahead.rotated((i - 1) * 0.31 / cos(tilt)) * SIGN_NEAR * cos(tilt)
		at = at.limit_length(Game.R - 0.2)
		var s := _make_sign(Game.offers[i], i, tilt)
		s.set_meta("at", Vector3(at.x, Game.EYE + sin(tilt) * SIGN_NEAR, at.y))
		s.position = _beside(s.get_meta("at"))
		s.rotation.y = atan2(here.x - at.x, here.y - at.y)
		player.add_child(s)
		signs.append(s)
		var board: Node3D = s.get_child(0)
		board.position.y = 2.5
		board.create_tween().tween_property(board, "position:y", 0.0, 0.5 + 0.12 * i).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	sign_wait = SIGN_PAUSE
	signs_up.emit()


## Die Schilder hängen am Spieler, damit sie mit ihm sinken: Bei schneller Kolonne wären sie
## sonst ein Bild und damit einen halben Meter hinterher. Zur Seite bleiben sie, wo sie sind.
func _beside(at: Vector3) -> Vector3:
	return at - Vector3(player.position.x, 0, player.position.z)


func _make_sign(o: Dictionary, i: int, tilt: float) -> Node3D:
	var s := Node3D.new()
	s.scale = Vector3.ONE * 0.42
	var hang := Node3D.new()
	s.add_child(hang)
	var ropes := Node3D.new()
	var b := Node3D.new()
	b.rotation.x = tilt
	hang.add_child(b)
	var card := StandardMaterial3D.new()
	card.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	card.vertex_color_use_as_albedo = true
	card.vertex_color_is_srgb = true
	card.albedo_color = Color(0.85, 0.85, 0.85)
	var wood := Node3D.new()
	Craft.box(wood, Vector3(0.6, 0.44, 0.02), Color("#c79a63"), Vector3.ZERO)
	Craft.box(wood, Vector3(0.56, 0.13, 0.024), {"erz": Color("#f2c14e"), "weich": Color("#8fb86a"), "hohl": Color("#b79ae0")}[o["id"]], Vector3(0, 0.135, 0.002))
	for x in [-0.25, 0.25]:
		Craft.cyl(ropes, 0.006, 0.006, 4.0, Color("#c9b78f"), Vector3(x, 2.0 + 0.21 * cos(tilt), 0.21 * sin(tilt)), Vector3.ZERO, 4)
	hang.add_child(Craft.bake(ropes))
	Craft.bake(wood)
	for mi in wood.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = card   # ohne Licht, sonst überstrahlt die Lampe die Schrift
	b.add_child(wood)
	Craft.text3d(b, "%d  %s%s" % [i + 1, tr(o["name"]), " XXL" if o.has("xxl") else ""], 0.58, 0.05, Paper.INK, Vector3(0, 0.135, 0.018), Paper.FAT)
	for k in 2:
		Craft.text3d(b, lines(o)[k], 0.56, 0.08, Paper.INK, Vector3(0, 0.005 - 0.115 * k, 0.014))
	return s


## Was auf dem Schild steht. Das Gute zuerst.
func lines(o: Dictionary) -> Array:
	var money: String = tr("Geld ×%s") % Game.fmt_num(Game.spot_x(o, "price"), 2 if Game.spot_x(o, "price") < 1.0 else 1)
	var pace: String = tr("Tempo ×%s") % Game.fmt_num(Game.spot_x(o, "speed"), 1)
	match o["id"]:
		"erz":
			return [money, pace]
		"weich":
			return [pace, money]
	if Game.has_team("probe"):
		return [tr("Fund: %s") % Game.fmt_eur(o["fund"]), tr("Probe: trocken")] if not o.get("nass", false) else [tr("Probe: nass!"), tr("Kein Fund, nur Wasser")]
	return [tr("Fund: %s") % Game.fmt_eur(o["fund"]), tr("Wassergefahr %d %%") % roundi(float(o["risk"]) * 100.0)]


## Auf welches Schild zielt man? -1 = auf keins.
func aimed_sign() -> int:
	if player.state != "bottom":
		return -1
	var cam: Camera3D = player.cam
	var best := -1
	var off := 0.14
	for i in signs.size():
		var to: Vector3 = signs[i].global_position - cam.global_position
		var ahead := -cam.global_transform.basis.z
		var t := to.dot(ahead)
		if t > 0.0 and (ahead * t - to).length() < off:
			off = (ahead * t - to).length()
			best = i
	return best


func pick(i: int) -> void:
	var at: Vector3 = signs[i].get_meta("at")
	Game.choose_site(i)
	Game.site["angle"] = atan2(at.z, at.x)
	_drop_signs()


# ---------- Die Stelle ----------
## Wo die Kolonne hin soll, auf der Sohle gemessen. Ohne Stelle: Vector3.INF.
func spot_at() -> Vector3:
	return Vector3(spot.position.x, 0, spot.position.z) if spot else Vector3.INF


func _lay_spot(id: String, angle: float) -> void:
	spot_id = id
	spot = Node3D.new()
	spot.position = Vector3(cos(angle), 0, sin(angle)) * (Game.R - 0.75) + Vector3(0, Game.world_y(Game.depth), 0)
	var g := Node3D.new()
	var tone: Color = {"erz": Color("#5d4a2a"), "weich": Color("#a07a4c"), "hohl": Color("#120d18")}[id]
	Craft.cyl(g, 0.6, 0.64, 0.02, tone, Vector3(0, 0.008, 0), Vector3.ZERO, 11)
	for i in 14:
		var a := i * 2.4
		var r := 0.6 if id == "hohl" else 0.14 * sqrt(i + 0.5)
		var at := Vector3(cos(a) * r, 0.02, sin(a) * r)
		match id:
			"erz":
				Craft.ball(g, 0.045 + 0.012 * (i % 3), Color("#f2b92e") if i % 3 else Color("#ffe08a"), at, Vector3(1.3, 0.6, 1.0))
			"weich":
				Craft.ball(g, 0.12, tone.lightened(0.05 * (i % 4)), at, Vector3(1.2, 0.3, 1.0))
			"hohl":
				Craft.cyl(g, 0.0, 0.04, 0.12 + 0.03 * (i % 3), Color("#b78bff") if i % 2 else Color("#8fd8ff"), at + Vector3(0, 0.05, 0), Vector3(sin(a) * 0.5, 0, -cos(a) * 0.5), 6)
	spot.add_child(Craft.bake(g))
	if id != "weich":
		var light := OmniLight3D.new()
		light.light_color = Color("#ffcf5a") if id == "erz" else Color("#b99bff")
		light.omni_range = 1.8
		light.light_energy = 0.6
		light.position.y = 0.4
		spot.add_child(light)
	add_child(spot)
	spot.scale = Vector3(0.1, 1, 0.1)
	spot.create_tween().tween_property(spot, "scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if id == "hohl" and water == null:
		water = Craft.cyl(self, Game.R - 0.03, Game.R - 0.03, 0.02, Color.WHITE, Vector3.ZERO, Vector3.ZERO, 32)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.25, 0.5, 0.62, 0.65)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.1
		water.material_override = mat
		water.visible = false


# ---------- Sprengladung ----------
func can_place() -> bool:
	return charges > 0 and charge == null

func burning() -> bool:
	return charge != null

func place_charge(at: Vector3) -> void:
	charges -= 1
	fuse = FUSE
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
	blasted.emit()
