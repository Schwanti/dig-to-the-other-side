extends RefCounted
## Bastelkiste: leicht schiefe, wie geschnitzt wirkende Formen und daraus gebaute
## Figuren, Gartenzwerge, Schilder und Gartenkram.
## Einbinden mit: const Craft := preload("res://scripts/craft.gd")

const Paper := preload("res://scripts/paper.gd")
const WOOD := Color("#8a6238")

static var _mat: StandardMaterial3D
static var _cache: Dictionary = {}


# ---------- Formen ----------
## Verschiebt alle Ecken ein wenig und tönt jede Fläche minimal anders.
## Gleiche Ecken wandern gleich weit, deshalb entstehen keine Lücken.
static func wonky(mesh: PrimitiveMesh, color: Color, amount: float) -> ArrayMesh:
	var a := mesh.get_mesh_arrays()
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)   # kantige Flächen
	for t in range(0, idx.size(), 3):
		var shade := (float(hash(t * 7 + int(color.r * 255.0)) % 100) / 100.0 - 0.5) * 0.07
		st.set_color(color.lightened(shade) if shade > 0.0 else color.darkened(-shade))
		for k in 3:
			var p := v[idx[t + k]]
			var h := hash(Vector3i((p * 500.0).round()))
			st.add_vertex(p + Vector3(h % 101 - 50, (h / 101) % 101 - 50, (h / 10201) % 101 - 50) / 50.0 * amount)
	st.generate_normals()
	return st.commit()


static func _part(mesh: PrimitiveMesh, key: Array, color: Color, pos: Vector3, parent: Node3D, amount: float) -> MeshInstance3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.vertex_color_is_srgb = true
		_mat.roughness = 0.92
	key.append(color)
	if not _cache.has(key):
		_cache[key] = wonky(mesh, color, amount)
	var mi := MeshInstance3D.new()
	mi.mesh = _cache[key]
	mi.material_override = _mat
	mi.position = pos
	if parent != null:
		parent.add_child(mi)
	return mi


static func box(parent: Node3D, size: Vector3, color: Color, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	var small := minf(size.x, minf(size.y, size.z))
	m.subdivide_width = mini(3, int(size.x / 0.5))
	m.subdivide_height = mini(3, int(size.y / 0.5))
	m.subdivide_depth = mini(3, int(size.z / 0.5))
	var mi := _part(m, ["b", size], color, pos, parent, minf(0.03, small * 0.12))
	mi.rotation = rot
	return mi


static func cyl(parent: Node3D, top: float, bottom: float, h: float, color: Color, pos: Vector3, rot := Vector3.ZERO, sides := 9) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = sides
	m.rings = 1 if h > 0.2 else 0
	var mi := _part(m, ["c", top, bottom, h, sides], color, pos, parent, minf(0.03, minf(maxf(top, bottom), h) * 0.1))
	mi.rotation = rot
	return mi


static func ball(parent: Node3D, r: float, color: Color, pos: Vector3, stretch := Vector3.ONE, half := false) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r if half else r * 2.0
	m.is_hemisphere = half
	m.radial_segments = 10 if r > 0.05 else 6
	m.rings = 6 if r > 0.05 else 3
	var mi := _part(m, ["s", r, half], color, pos, parent, r * 0.06)
	mi.scale = stretch
	return mi


## Verschmilzt alle Teile, die am selben Gelenk hängen, zu je einem Netz. Das spart
## Zeichenaufrufe. Erst aufrufen, wenn die Figur fertig ist.
static func bake(node: Node3D) -> Node3D:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var parts: Array = []
	for c in node.get_children():
		var mi := c as MeshInstance3D
		if mi != null and mi.material_override == _mat and mi.get_child_count() == 0:
			var a: Array = mi.mesh.surface_get_arrays(0)
			var nb := mi.transform.basis.inverse().transposed()   # Flächenrichtung bei gestreckten Teilen
			verts.append_array(mi.transform * (a[Mesh.ARRAY_VERTEX] as PackedVector3Array))
			for n: Vector3 in a[Mesh.ARRAY_NORMAL]:
				norms.append((nb * n).normalized())
			cols.append_array(a[Mesh.ARRAY_COLOR])
			parts.append(mi)
		elif c is Node3D:
			bake(c)
	if parts.size() > 1:
		for mi in parts:
			node.remove_child(mi)
			mi.free()
		var merged := MeshInstance3D.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_COLOR] = cols
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		merged.mesh = am
		merged.material_override = _mat
		node.add_child(merged)
	return node


## Wie bake(), aber über alle Gelenke hinweg: Die Figur wird starr und besteht aus einem
## einzigen Netz. Für Gruppen, in denen viele gleiche Figuren stehen.
static func melt(node: Node3D) -> Mesh:
	var flat_parts := Node3D.new()
	_gather(node, Transform3D.IDENTITY, flat_parts)
	bake(flat_parts)
	var mesh: Mesh = (flat_parts.get_child(0) as MeshInstance3D).mesh
	flat_parts.free()
	node.free()
	return mesh


static func _gather(node: Node3D, at: Transform3D, into: Node3D) -> void:
	var here := at * node.transform
	if node is MeshInstance3D and node.material_override == _mat:
		var mi := MeshInstance3D.new()
		mi.mesh = node.mesh
		mi.material_override = _mat
		mi.transform = here
		into.add_child(mi)
	for ch in node.get_children():
		if ch is Node3D:
			_gather(ch, here, into)


## Ein fertiges Netz aus melt() aufstellen.
static func place(parent: Node3D, mesh: Mesh) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat
	parent.add_child(mi)


static func flat(color: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	return m


# ---------- Schilder ----------
## Schrift auf einer Fläche. w = Breite in Metern, danach wird umgebrochen.
static func text3d(parent: Node3D, text: String, w: float, height: float, color: Color, pos: Vector3, font: Font = null) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = Paper.HAND if font == null else font
	l.font_size = 64
	l.pixel_size = height / 64.0
	l.width = w / l.pixel_size
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.line_spacing = -8.0
	l.modulate = color
	l.outline_size = 0
	l.double_sided = false
	l.position = pos
	parent.add_child(l)
	return l


static func _fits(text: String, font: Font, size: Vector2, height: float) -> bool:
	var k := height / 64.0
	for word in text.replace("\n", " ").split(" "):
		if font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x * k > size.x:
			return false
	return (font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, size.x / k, 64).y) * k <= size.y


## Schild mit oder ohne Pfosten. style: holz, pappe, amtlich, gelb, gruen, blech
static func sign_board(text: String, size: Vector2, height := 0.12, style := "holz", post := 0.0, font: Font = null) -> Node3D:
	var g := Node3D.new()
	var S: Array = {
		"holz": [Color("#a97b48"), Color("#33210f"), Paper.HAND],
		"pappe": [Color("#cfa873"), Color("#33210f"), Paper.HAND],
		"amtlich": [Color("#f1efe6"), Color("#1d1d1d"), Paper.TILL],
		"gelb": [Color("#efb41c"), Color("#1d1d1d"), Paper.FAT],
		"gruen": [Color("#12784a"), Color("#f4fff6"), Paper.FAT],
		"blech": [Color("#33526e"), Color("#f1efe6"), Paper.FAT],
	}[style]
	if font != null:
		S[2] = font
	if style == "holz":
		# Zwei bis drei Bretter übereinander, keins ganz gerade
		var n := maxi(2, roundi(size.y / 0.2))
		for i in n:
			var bh := size.y / n
			box(g, Vector3(size.x + (i % 2) * 0.05, bh * 0.96, 0.03), (S[0] as Color).darkened(0.07 * (i % 2)),
				Vector3(0.012 * (i % 3), post + size.y / 2.0 - (i + 0.5) * bh, 0), Vector3(0, 0, 0.012 * (1 - i % 3)))
	else:
		box(g, Vector3(size.x, size.y, 0.02), S[0], Vector3(0, post, 0))
	for x in [-1.0, 1.0]:
		ball(g, 0.012, Color("#5a5f66"), Vector3(x * (size.x / 2.0 - 0.04), post + size.y / 2.0 - 0.04, 0.02))
	# Schrift so weit verkleinern, bis beide Sprachen auf das Schild passen
	for lang in [text, str(Lang.EN.TEXTS.get(text, text))]:
		while height > 0.04 and not _fits(lang, S[2], size * Vector2(0.9, 0.94), height):
			height *= 0.95
	g.set_meta("label", text3d(g, text, size.x * 0.9, height, S[1], Vector3(0, post, 0.034), S[2]))
	if post > 0.0:
		var ph := post - size.y / 2.0 + 0.16
		box(g, Vector3(0.06, ph, 0.05), WOOD.darkened(0.2), Vector3(0, ph / 2.0 - 0.1, -0.04))
		# Pfostenschilder kann man von beiden Seiten lesen
		text3d(g, text, size.x * 0.9, height, S[1], Vector3(0, post, -0.075), S[2]).rotation.y = PI
	return bake(g)


# ---------- Menschen ----------
## Figur mit Gesicht, +Z ist vorne. meta "head" ist das Gelenk für den Kopf.
static func person(look: Dictionary) -> Node3D:
	var g := Node3D.new()
	var skin := Color(look["skin"])
	var shirt := Color(look["shirt"])
	var pants := Color(look["pants"])
	var belly: float = look.get("belly", 1.0)
	for x in [-0.1, 0.1]:
		cyl(g, 0.085, 0.07, 0.78, pants, Vector3(x, 0.44, 0))
		ball(g, 0.1, Color(look.get("shoes", "#3a2c22")), Vector3(x * 1.1, 0.04, 0.06), Vector3(0.85, 0.75, 1.5))
	ball(g, 0.23, shirt, Vector3(0, 1.1, 0.0), Vector3(belly, 1.45, 0.82 * belly))
	cyl(g, 0.2 * belly, 0.2 * belly, 0.08, pants.darkened(0.2), Vector3(0, 0.84, 0))
	cyl(g, 0.065, 0.075, 0.12, skin, Vector3(0, 1.44, 0))
	var arms: Array = look.get("arms", [0.15, 0.15])
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var arm := Node3D.new()
		arm.position = Vector3(side * 0.21 * belly, 1.32, 0)
		arm.rotation = Vector3(-float(arms[i]), 0, side * 0.2)
		g.add_child(arm)
		cyl(arm, 0.06, 0.05, 0.34, shirt.darkened(0.06), Vector3(0, -0.15, 0))
		var fore := Node3D.new()
		fore.position.y = -0.31
		fore.rotation.x = -float(arms[i]) * 1.3
		arm.add_child(fore)
		cyl(fore, 0.045, 0.04, 0.24, skin if look.has("short") else shirt.darkened(0.06), Vector3(0, -0.1, 0))
		ball(fore, 0.058, skin, Vector3(0, -0.25, 0))
		g.set_meta("hand%d" % i, fore)
	if look.has("tie"):
		box(g, Vector3(0.07, 0.34, 0.015), Color(look["tie"]), Vector3(0, 1.2, 0.2), Vector3(-0.12, 0, 0.04))
	if look.has("braces"):
		for x in [-0.1, 0.1]:
			box(g, Vector3(0.035, 0.5, 0.02), Color(look["braces"]), Vector3(x, 1.12, 0.19 * belly), Vector3(0.0, 0, -x * 0.5))

	var head := Node3D.new()
	head.position.y = 1.64
	g.add_child(head)
	g.set_meta("head", head)
	ball(head, 0.18, skin, Vector3.ZERO, Vector3(0.95, 1.12, 0.98))
	ball(head, 0.045, skin.darkened(0.12), Vector3(0, -0.01, 0.19), Vector3(0.9, 1.1, 1.0))
	for x in [-1.0, 1.0]:
		ball(head, 0.035, skin.darkened(0.06), Vector3(x * 0.175, 0.0, 0.0), Vector3(0.5, 1.2, 0.9))
		ball(head, 0.036, Color("#fbfaf5"), Vector3(x * 0.066, 0.045, 0.15), Vector3(1, 1.15, 0.6))
		ball(head, 0.016, Color("#1b1b1b"), Vector3(x * 0.062, 0.043, 0.173))
		box(head, Vector3(0.07, 0.016, 0.02), Color(look.get("brow", "#3a2a1c")), Vector3(x * 0.07, 0.108, 0.16), Vector3(0, 0, x * float(look.get("mood", 0.1))))
		if look.has("glasses"):
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.042
			tm.outer_radius = 0.052
			tm.rings = 10
			tm.ring_segments = 4
			ring.mesh = tm
			ring.material_override = flat(Color(look["glasses"]))
			ring.rotation.x = PI / 2.0
			ring.position = Vector3(x * 0.066, 0.045, 0.186)
			head.add_child(ring)
	if look.has("stache"):
		for x in [-1.0, 1.0]:
			ball(head, 0.045, Color(look["stache"]), Vector3(x * 0.04, -0.06, 0.172), Vector3(1.4, 0.6, 0.6)).rotation.z = -x * 0.35
	else:
		box(head, Vector3(0.075, 0.014, 0.02), Color("#7d3b32"), Vector3(0.008, -0.088, 0.162), Vector3(0, 0, float(look.get("smile", 0.08))))
	if look.has("hair"):
		var hair := Color(look["hair"])
		ball(head, 0.195, hair, Vector3(0, 0.035, -0.035), Vector3(1.02, 1.08, 1.0), true)
		ball(head, 0.17, hair, Vector3(0, 0.02, -0.07), Vector3(1.05, 1.0, 0.8))
		match look.get("style", ""):
			"locken":
				for i in 9:
					var a := i * TAU / 9.0
					ball(head, 0.085, hair.lightened(0.05 * (i % 2)), Vector3(cos(a) * 0.16, 0.07 + 0.06 * (i % 2), sin(a) * 0.14 - 0.06))
			"zopf":
				ball(head, 0.07, hair, Vector3(0, -0.02, -0.22), Vector3(0.9, 1.0, 1.0))
				ball(head, 0.055, hair, Vector3(0.01, -0.14, -0.24), Vector3(0.9, 1.6, 0.9))
	if look.has("hat"):
		var hat := Color(look["hat"])
		cyl(head, 0.15, 0.185, 0.12, hat, Vector3(0, 0.17, -0.01), Vector3(-0.06, 0, 0.05))
		if look.get("hat_style", "") == "brim":
			cyl(head, 0.27, 0.28, 0.02, hat.darkened(0.08), Vector3(0, 0.115, 0), Vector3(-0.06, 0, 0.05), 11)
			cyl(head, 0.187, 0.19, 0.03, hat.darkened(0.45), Vector3(0, 0.135, -0.005), Vector3(-0.06, 0, 0.05))
		else:
			box(head, Vector3(0.22, 0.02, 0.14), hat.darkened(0.15), Vector3(0, 0.115, 0.2), Vector3(0.12, 0, 0))
	if look.has("hard"):
		var hard := Color(look["hard"])
		ball(head, 0.205, hard, Vector3(0, 0.07, 0), Vector3.ONE, true)
		cyl(head, 0.235, 0.24, 0.02, hard, Vector3(0, 0.075, 0.02))
		box(head, Vector3(0.05, 0.02, 0.2), hard.darkened(0.12), Vector3(0, 0.272, 0))
	var right: Node3D = g.get_meta("hand1")
	match look.get("prop", ""):
		"bag":
			box(g, Vector3(0.14, 0.28, 0.36), Color("#b8862c"), Vector3(0.33, 0.86, -0.08), Vector3(0, 0, 0.06))
			box(g, Vector3(0.05, 0.75, 0.02), Color("#4a3a20"), Vector3(0.02, 1.16, 0.2), Vector3(0, 0, 0.62))
			box(right, Vector3(0.2, 0.13, 0.01), Color("#fbfaf5"), Vector3(0, -0.28, 0.06), Vector3(1.2, 0, 0.1))
		"hammer":
			cyl(right, 0.014, 0.016, 0.34, Color("#8c6235"), Vector3(0, -0.28, 0.08), Vector3(1.4, 0, 0))
			box(right, Vector3(0.16, 0.05, 0.05), Color("#777c82"), Vector3(0, -0.3, 0.25))
		"clipboard":
			box(right, Vector3(0.24, 0.32, 0.015), Color("#8f6336"), Vector3(-0.08, -0.27, 0.06), Vector3(0.95, 0, 0))
			box(right, Vector3(0.2, 0.26, 0.015), Color("#fbfaf5"), Vector3(-0.08, -0.262, 0.072), Vector3(0.95, 0, 0.04))
		"camera":
			box(g, Vector3(0.2, 0.13, 0.09), Color("#2a2a2c"), Vector3(0, 1.14, 0.27))
			cyl(g, 0.045, 0.05, 0.1, Color("#4a4a50"), Vector3(0, 1.14, 0.35), Vector3(PI / 2.0, 0, 0))
			for x in [-1.0, 1.0]:
				box(g, Vector3(0.018, 0.3, 0.012), Color("#2a2a2c"), Vector3(x * 0.1, 1.31, 0.2), Vector3(-0.25, 0, x * -0.12))
		"cup":
			cyl(right, 0.045, 0.038, 0.1, Color("#e9e4d6"), Vector3(0, -0.28, 0.05), Vector3(1.5, 0, 0))
	g.scale = Vector3.ONE * float(look.get("h", 1.0))
	return bake(g)


# ---------- Gartenzwerge ----------
## kind: schaufel, angel, helm, fernglas, sonne, laterne
static func gnome(kind: String, coat: Color) -> Node3D:
	var g := Node3D.new()
	var skin := Color("#eab48c")
	var white := Color("#f3eee2")
	for x in [-0.06, 0.06]:
		ball(g, 0.055, Color("#4a3323"), Vector3(x, 0.03, 0.04), Vector3(0.9, 0.75, 1.4))
		cyl(g, 0.05, 0.05, 0.1, Color("#3f5a7a"), Vector3(x, 0.09, 0))
	ball(g, 0.13, coat, Vector3(0, 0.22, 0), Vector3(1.0, 1.1, 0.9))
	cyl(g, 0.125, 0.13, 0.03, Color("#33261a"), Vector3(0, 0.18, 0))
	box(g, Vector3(0.05, 0.04, 0.02), Color("#e8c04a"), Vector3(0, 0.18, 0.125))
	ball(g, 0.095, skin, Vector3(0, 0.4, 0))
	ball(g, 0.1, white, Vector3(0, 0.33, 0.045), Vector3(0.95, 1.15, 0.7))
	ball(g, 0.03, Color("#d98565"), Vector3(0, 0.4, 0.1))
	for x in [-0.035, 0.035]:
		ball(g, 0.011, Color("#1b1b1b"), Vector3(x, 0.425, 0.088))
	if kind == "helm":
		ball(g, 0.115, Color("#f2b61f"), Vector3(0, 0.43, 0), Vector3.ONE, true)
		cyl(g, 0.13, 0.13, 0.012, Color("#f2b61f"), Vector3(0, 0.435, 0.01))
	else:
		cyl(g, 0.045, 0.105, 0.16, Color("#c8321f"), Vector3(0, 0.52, -0.005), Vector3(-0.08, 0, 0.03))
		cyl(g, 0.004, 0.045, 0.14, Color("#c8321f"), Vector3(0.008, 0.66, -0.03), Vector3(-0.35, 0, -0.18))
	for x in [-1.0, 1.0]:
		cyl(g, 0.035, 0.03, 0.15, coat.darkened(0.08), Vector3(x * 0.135, 0.24, 0.04), Vector3(-0.7, 0, x * 0.25))
		ball(g, 0.03, skin, Vector3(x * 0.145, 0.19, 0.1))
	match kind:
		"schaufel", "helm":
			cyl(g, 0.01, 0.01, 0.42, Color("#a0763f"), Vector3(0.15, 0.24, 0.11))
			box(g, Vector3(0.09, 0.1, 0.012), Color("#8b9299"), Vector3(0.15, 0.05, 0.11))
		"angel":
			# Am Haken hängt ein alter Schuh
			cyl(g, 0.005, 0.009, 0.8, Color("#a0763f"), Vector3(0.14, 0.42, 0.38), Vector3(0.95, 0, 0))
			box(g, Vector3(0.004, 0.7, 0.004), Color("#e9e4d6"), Vector3(0.14, 0.3, 0.7))
			box(g, Vector3(0.06, 0.1, 0.06), Color("#6e4a2c"), Vector3(0.14, -0.06, 0.7))
			box(g, Vector3(0.06, 0.05, 0.14), Color("#6e4a2c"), Vector3(0.14, -0.11, 0.74))
		"fernglas":
			for x in [-0.03, 0.03]:
				cyl(g, 0.022, 0.028, 0.08, Color("#26262a"), Vector3(x, 0.425, 0.13), Vector3(PI / 2.0, 0, 0))
		"laterne":
			box(g, Vector3(0.06, 0.08, 0.06), Color("#ffd76a"), Vector3(0.15, 0.13, 0.13)).material_override = flat(Color("#ffd76a"), 1.2)
			box(g, Vector3(0.075, 0.015, 0.075), Color("#33261a"), Vector3(0.15, 0.18, 0.13))
		"sonne":
			for x in [-0.035, 0.035]:
				box(g, Vector3(0.055, 0.035, 0.015), Color("#1b1b1b"), Vector3(x, 0.425, 0.1))
	g.scale = Vector3.ONE * 1.25
	return bake(g)


# ---------- Gartenkram ----------
## Wäscheleine. meta "cloth" = Gelenke, die im Wind schwingen,
## meta "socks" = nasse Socken, hängen erst nach dem Grundwasser.
static func clothesline() -> Node3D:
	var g := Node3D.new()
	var cloth: Array = []
	for x in [-1.7, 1.7]:
		cyl(g, 0.04, 0.05, 1.9, WOOD, Vector3(x, 0.95, 0), Vector3(0, 0, x * 0.03))
		box(g, Vector3(0.06, 0.06, 0.7), WOOD, Vector3(x, 1.85, 0))
	box(g, Vector3(3.4, 0.012, 0.012), Color("#e9e4d6"), Vector3(0, 1.86, 0))
	var hang := func(x: float) -> Node3D:
		var n := Node3D.new()
		n.position = Vector3(x, 1.86, 0)
		g.add_child(n)
		for dx in [-0.1, 0.1]:
			box(n, Vector3(0.018, 0.06, 0.03), Color("#d9a441"), Vector3(dx, 0.0, 0))
		cloth.append(n)
		return n
	# Feinripp-Unterhemd
	var a: Node3D = hang.call(-1.2)
	box(a, Vector3(0.42, 0.5, 0.02), Color("#f3f1e8"), Vector3(0, -0.36, 0))
	for x in [-0.13, 0.13]:
		box(a, Vector3(0.07, 0.14, 0.02), Color("#f3f1e8"), Vector3(x, -0.06, 0))
	# Unterhose mit Punkten
	var b: Node3D = hang.call(-0.45)
	box(b, Vector3(0.46, 0.2, 0.02), Color("#c8321f"), Vector3(0, -0.12, 0))
	for x in [-0.13, 0.13]:
		box(b, Vector3(0.2, 0.18, 0.02), Color("#c8321f"), Vector3(x, -0.28, 0))
	for p in [Vector2(-0.14, -0.1), Vector2(0.05, -0.13), Vector2(0.16, -0.28), Vector2(-0.1, -0.3)]:
		ball(b, 0.025, Color("#fbf4e2"), Vector3(p.x, p.y, 0.01), Vector3(1, 1, 0.4))
	# Geschirrtuch
	var c: Node3D = hang.call(0.3)
	box(c, Vector3(0.5, 0.6, 0.015), Color("#e6e2d2"), Vector3(0, -0.31, 0))
	for y in [-0.12, -0.5]:
		box(c, Vector3(0.505, 0.05, 0.018), Color("#3c6fa8"), Vector3(0, y, 0))
	var d: Node3D = hang.call(1.05)
	for x in [-0.1, 0.1]:
		box(d, Vector3(0.1, 0.3, 0.05), Color("#7f8c99"), Vector3(x, -0.17, 0))
		box(d, Vector3(0.1, 0.09, 0.17), Color("#5c4636"), Vector3(x, -0.33, 0.05))
	d.visible = false
	g.set_meta("cloth", cloth)
	g.set_meta("socks", d)
	return bake(g)


## Liegestuhl, Sonnenschirm, Bierkiste als Tisch und ein Grill, auf dem eine Wurst zu lange liegt.
static func lounge() -> Node3D:
	var g := Node3D.new()
	var red := Color("#d8503c")
	var cream := Color("#f3eee2")
	for x in [-0.28, 0.28]:
		box(g, Vector3(0.05, 0.05, 1.3), WOOD, Vector3(x, 0.3, 0), Vector3(0.1, 0, 0))
		box(g, Vector3(0.05, 0.95, 0.05), WOOD, Vector3(x, 0.62, -0.62), Vector3(-0.6, 0, 0))
		for z in [-0.45, 0.5]:
			box(g, Vector3(0.05, 0.32, 0.05), WOOD, Vector3(x, 0.15, z))
	for i in 7:
		box(g, Vector3(0.52, 0.02, 0.16), red if i % 2 == 0 else cream, Vector3(0, 0.34 - i * 0.016, -0.35 + i * 0.155), Vector3(0.1, 0, 0))
	for i in 5:
		box(g, Vector3(0.52, 0.16, 0.02), cream if i % 2 == 0 else red, Vector3(0, 0.42 + i * 0.13, -0.47 - i * 0.09), Vector3(-0.6, 0, 0))
	# Sonnenschirm aus acht Feldern
	cyl(g, 0.025, 0.03, 2.3, Color("#e9e4d6"), Vector3(0.75, 1.1, -0.5), Vector3(0, 0, -0.06))
	for i in 8:
		var a := i * TAU / 8.0
		var m := CylinderMesh.new()
		m.top_radius = 0.02
		m.bottom_radius = 1.05
		m.height = 0.42
		var b0 := Vector3(sin(a), 0, cos(a)) * 1.05
		var b1 := Vector3(sin(a + TAU / 8.0), 0, cos(a + TAU / 8.0)) * 1.05
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for p in [Vector3(0, 0.42, 0), b1, b0]:
			st.add_vertex(p)
		st.generate_normals()
		var seg := MeshInstance3D.new()
		seg.mesh = st.commit()
		var sm := flat(Color("#e8b62c") if i % 2 == 0 else cream)
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		seg.material_override = sm
		seg.position = Vector3(0.82, 1.95, -0.5)
		g.add_child(seg)
	box(g, Vector3(0.42, 0.3, 0.32), Color("#7a3b22"), Vector3(0.75, 0.15, 0.25), Vector3(0, 0.2, 0))
	for i in 5:
		cyl(g, 0.03, 0.035, 0.12, Color("#5a3a1a"), Vector3(0.62 + (i % 3) * 0.12, 0.35, 0.18 + (i / 3) * 0.13))
	# Kugelgrill
	var r := Node3D.new()
	r.position = Vector3(1.9, 0, 0.4)
	g.add_child(r)
	for i in 3:
		var a := i * TAU / 3.0
		cyl(r, 0.018, 0.018, 0.7, Color("#6b7078"), Vector3(cos(a) * 0.17, 0.33, sin(a) * 0.17), Vector3(-sin(a) * 0.25, 0, cos(a) * 0.25))
	ball(r, 0.3, Color("#2d2f33"), Vector3(0, 0.82, 0), Vector3.ONE, true).rotation.x = PI
	cyl(r, 0.28, 0.28, 0.015, Color("#8b9299"), Vector3(0, 0.83, 0))
	for x in [-0.1, 0.0, 0.11]:
		cyl(r, 0.025, 0.025, 0.2, Color("#8a4526") if x < 0.1 else Color("#1d1512"), Vector3(x, 0.86, 0), Vector3(PI / 2.0, 0.15, 0))
	return bake(g)


## Mülltrennung. Die vierte Tonne ist eine Eigeninitiative.
static func bins() -> Node3D:
	var g := Node3D.new()
	var i := 0
	for b in [["PAPIER", "#2f5f96"], ["BIO", "#5b4632"], ["REST", "#4a4e52"], ["ERDE", "#d8a71c"]]:
		var n := Node3D.new()
		n.position = Vector3(i * 0.78, 0, 0.06 * (i % 2))
		n.rotation.y = [0.05, -0.08, 0.03, 0.2][i]
		g.add_child(n)
		var c := Color(b[1])
		box(n, Vector3(0.56, 0.9, 0.6), c, Vector3(0, 0.52, 0))
		for x in [-0.2, 0.2]:
			cyl(n, 0.09, 0.09, 0.06, Color("#1f1f22"), Vector3(x, 0.09, -0.26), Vector3(0, 0, PI / 2.0))
		if i == 3:
			ball(n, 0.3, Color("#6e4a30"), Vector3(0, 0.95, 0), Vector3(0.95, 0.9, 1.0), true)
			box(n, Vector3(0.6, 0.05, 0.64), c.darkened(0.12), Vector3(0, 1.0, -0.42), Vector3(-1.9, 0, 0))
			ball(n, 0.1, Color("#5c3d27"), Vector3(0.36, 0.05, 0.28))
			ball(n, 0.07, Color("#6e4a30"), Vector3(0.25, 0.03, 0.42))
		else:
			box(n, Vector3(0.6, 0.06, 0.66), c.darkened(0.12), Vector3(0, 1.0, 0.01))
		text3d(n, b[0], 0.55, 0.12, Color("#f3eee2"), Vector3(0, 0.62, 0.335), Paper.FAT)
		i += 1
	return bake(g)


## Geräteschuppen aus Brettern mit Herz in der Tür und geflicktem Dach.
static func shed() -> Node3D:
	var g := Node3D.new()
	var base := Color("#9a6d42")
	for i in 14:
		var x := -1.3 + i * 0.2
		var c := base.darkened([0.0, 0.1, 0.04, 0.15, 0.07][i % 5])
		box(g, Vector3(0.19, 2.25 - (i % 3) * 0.03, 0.05), c, Vector3(x, 1.14, 0.8), Vector3(0, 0, [0.008, -0.01, 0.0][i % 3]))
		box(g, Vector3(0.19, 2.25, 0.05), c, Vector3(x, 1.14, -0.8))
	for s in [-1.0, 1.0]:
		for i in 8:
			box(g, Vector3(0.05, 2.25 + (i % 2) * 0.04, 0.19), base.darkened([0.12, 0.03, 0.08][i % 3]), Vector3(s * 1.4, 1.14, -0.7 + i * 0.2))
	box(g, Vector3(1.75, 0.07, 2.2), Color("#4a5560"), Vector3(-0.78, 2.5, 0.05), Vector3(0.02, 0, 0.16))
	box(g, Vector3(1.75, 0.07, 2.2), Color("#55616d"), Vector3(0.78, 2.5, 0.05), Vector3(-0.01, 0, -0.16))
	box(g, Vector3(0.5, 0.03, 0.6), Color("#7c4a35"), Vector3(0.7, 2.56, 0.5), Vector3(0, 0.2, -0.16))
	box(g, Vector3(0.85, 1.75, 0.05), Color("#5f7d5a"), Vector3(0.75, 0.9, 0.84), Vector3(0, 0, 0.006))
	for y in [0.4, 1.4]:
		box(g, Vector3(0.8, 0.1, 0.03), Color("#4c6648"), Vector3(0.75, y, 0.875))
	for x in [-0.035, 0.035]:
		ball(g, 0.05, Color("#1a1410"), Vector3(0.75 + x, 1.64, 0.868), Vector3(1, 1, 0.2))
	box(g, Vector3(0.075, 0.075, 0.015), Color("#1a1410"), Vector3(0.75, 1.605, 0.868), Vector3(0, 0, PI / 4.0))
	ball(g, 0.03, Color("#c9a24a"), Vector3(0.42, 0.95, 0.89))
	return bake(g)


## Bauschuttmulde mit schrägen Wänden, Rippen und Füllung.
static func skip() -> Node3D:
	var g := Node3D.new()
	var y := Color("#d99a1b")
	box(g, Vector3(1.9, 0.08, 1.3), y.darkened(0.2), Vector3(0, 0.12, 0))
	for s in [-1.0, 1.0]:
		box(g, Vector3(2.5, 0.95, 0.06), y, Vector3(0, 0.6, s * 0.7))
		box(g, Vector3(0.06, 1.08, 1.4), y.darkened(0.06), Vector3(s * 1.13, 0.6, 0), Vector3(0, 0, -s * 0.4))
		for x in [-1.0, 1.0]:
			box(g, Vector3(0.07, 0.9, 0.06), y.darkened(0.12), Vector3(x * 0.85, 0.6, s * 0.76))
		box(g, Vector3(2.85, 0.08, 0.1), y.darkened(0.18), Vector3(0, 1.09, s * 0.71))
		cyl(g, 0.05, 0.05, 0.14, Color("#55504a"), Vector3(s * 0.97, 0.85, 0.8), Vector3(PI / 2.0, 0, 0))
	box(g, Vector3(0.5, 0.14, 0.01), Color("#8a5a2a"), Vector3(0.4, 0.24, 0.735), Vector3(0, 0, 0.1))
	for p in [[0.55, -0.45, 0.0], [0.62, 0.2, 0.1], [0.45, 0.75, -0.15]]:
		ball(g, p[0], Color("#6e4a30"), Vector3(p[1], 0.68, p[2]), Vector3(1.0, 0.75, 0.95), true)
	box(g, Vector3(0.09, 1.0, 0.04), WOOD, Vector3(-0.7, 1.15, 0.15), Vector3(0.2, 0.3, 0.5))
	return bake(g)


## Wolke aus ein paar Kugeln mit dunklerer Unterseite.
static func cloud(seed_v: int) -> Node3D:
	var g := Node3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var top := StandardMaterial3D.new()
	top.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	top.albedo_color = Color("#fff8ea")
	var under := top.duplicate() as StandardMaterial3D
	under.albedo_color = Color("#d6e0e4")
	for i in 6:
		var r := rng.randf_range(3.5, 6.5) * (1.0 - absf(i - 2.5) * 0.15)
		for k in 2:
			var b := ball(g, 1.0, Color.WHITE, Vector3((i - 2.5) * 4.2, r * 0.3 - k * 0.9, rng.randf_range(-1.5, 1.5)), Vector3(r, r * 0.62, r * 0.7))
			b.material_override = top if k == 0 else under
			b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return g
