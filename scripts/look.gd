extends RefCounted
## Hilfen für den Look: Modelle laden und umfärben, stilisierte Bodenmaterialien bauen.
## Einbinden mit: const Look := preload("res://scripts/look.gd")
##
## Modelle: Kenney (kenney.nl), Texturen: Poly Haven (polyhaven.com), beide CC0.

const SHADER := preload("res://shaders/stylized_ground.gdshader")
const TEX := "res://assets/textures/"
const MODELS := "res://assets/models/"

## Farben für die Nature-Kit-Modelle: aus Türkis wird ein deutscher Garten
const GARDEN_PALETTE := {
	"grass": Color("#6f8f42"),
	"leafsGreen": Color("#5a7c36"),
	"leafsFall": Color("#e08a2e"),
	"woodBark": Color("#6e4a2c"),
	"woodInner": Color("#d9b98c"),
	"dirt": Color("#7a5436"),
	"dirtDark": Color("#5c3d27"),
	"stone": Color("#9b9890"),
}

static var _avg_cache: Dictionary = {}


static var _graded: Dictionary = {}


## Die Bausätze teilen sich je eine Farbkarte mit Türkis und Lavendel. Hier wird daraus
## Laubgrün und warmes Grau, damit alles aus demselben Garten kommt.
static func _regrade(root: Node) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for i in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(i) as StandardMaterial3D
			if mat == null or mat.albedo_texture == null:
				continue
			var id := mat.albedo_texture.get_rid()
			if not _graded.has(id):
				var img := mat.albedo_texture.get_image()
				if img.is_compressed():
					img.decompress()
				img.clear_mipmaps()
				img.resize(256, 256, Image.INTERPOLATE_NEAREST)
				for y in 256:
					for x in 256:
						var c := img.get_pixel(x, y)
						if c.h > 0.36 and c.h < 0.53 and c.s > 0.15:
							img.set_pixel(x, y, Color.from_hsv(0.24, c.s * 0.75, c.v * 0.72, c.a))
						elif c.h >= 0.53 and c.h < 0.8:
							img.set_pixel(x, y, Color.from_hsv(0.1, c.s * 0.3, c.v * 0.86, c.a))
						elif c.s > 0.5:
							img.set_pixel(x, y, Color.from_hsv(c.h, c.s * 0.82, c.v * 0.92, c.a))
				var copy := mat.duplicate() as StandardMaterial3D
				copy.albedo_texture = ImageTexture.create_from_image(img)
				copy.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				_graded[id] = copy
			m.set_surface_override_material(i, _graded[id])


## Lädt ein Modell, z. B. model("survival/tool-shovel", 3.0)
static func model(path: String, scale := 1.0, palette: Dictionary = {}) -> Node3D:
	var scene: PackedScene = load(MODELS + path + ".glb")
	var n: Node3D = scene.instantiate()
	n.scale = Vector3.ONE * scale
	if not path.begins_with("nature/"):
		_regrade(n)
	if not palette.is_empty():
		tint(n, palette)
	return n


## Färbt alle Flächen um, deren Material einen Namen aus der Palette trägt.
static func tint(root: Node, palette: Dictionary) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for i in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(i) as StandardMaterial3D
			if mat == null or not palette.has(mat.resource_name):
				continue
			var copy := mat.duplicate() as StandardMaterial3D
			copy.albedo_color = palette[mat.resource_name]
			m.set_surface_override_material(i, copy)


static var _grounds: Array[ShaderMaterial] = []
static var _ground_origin := 0.0


static func forget_grounds() -> void:
	_grounds.clear()
	_ground_origin = 0.0


## Der Nullpunkt der Welt liegt jetzt in der Tiefe o (siehe Game.origin). Das Muster der Wände
## soll dabei stehen bleiben. Übergeben wird nur der Rest innerhalb einer Wiederholung,
## damit der Shader mit kleinen Zahlen rechnet.
static func set_origin(o: float) -> void:
	_ground_origin = o
	for m in _grounds:
		_apply_origin(m)


static func _apply_origin(m: ShaderMaterial) -> void:
	m.set_shader_parameter("tex_shift", fposmod(_ground_origin * float(m.get_shader_parameter("tex_scale")), 1.0))
	m.set_shader_parameter("band_shift", fposmod(_ground_origin * 2.3, TAU))


## Stilisiertes Bodenmaterial aus einem Poly-Haven-Texturpaar.
static func ground(tex_id: String, dark: Color, base: Color, light: Color, scale := 0.5) -> ShaderMaterial:
	var albedo: Texture2D = load(TEX + tex_id + "_diff_1k.jpg")
	var nrm: Texture2D = load(TEX + tex_id + "_nor_gl_1k.jpg")
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("albedo_tex", albedo)
	m.set_shader_parameter("normal_tex", nrm)
	m.set_shader_parameter("col_dark", dark)
	m.set_shader_parameter("col_base", base)
	m.set_shader_parameter("col_light", light)
	m.set_shader_parameter("tex_scale", scale)
	m.set_shader_parameter("lum_mid", _avg_lum(tex_id, albedo))
	_grounds.append(m)
	_apply_origin(m)
	return m


## Mittlere Helligkeit des Fotos, damit jede Textur gleich auf die Farbstufen verteilt wird.
static func _avg_lum(id: String, tex: Texture2D) -> float:
	if _avg_cache.has(id):
		return _avg_cache[id]
	var v := 0.4
	var img := tex.get_image()
	if img != null:
		if img.is_compressed():
			img.decompress()
		img.resize(32, 32, Image.INTERPOLATE_LANCZOS)
		var sum := 0.0
		for y in 32:
			for x in 32:
				var c := img.get_pixel(x, y)
				sum += c.r * 0.299 + c.g * 0.587 + c.b * 0.114
		v = sum / 1024.0
	_avg_cache[id] = v
	return v


## Einfaches Material in einer Farbe, passend zum Low-Poly-Stil
static func flat(color: Color, rough := 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m
