extends RefCounted
## Baukasten für die Oberfläche: Schriften, Papiersorten, Beschriftungen und Knöpfe.
## Einbinden mit: const Paper := preload("res://scripts/paper.gd")

const Box := preload("res://scripts/paper_box.gd")
const HAND: FontFile = preload("res://assets/fonts/PatrickHand-Regular.ttf")   # Handschrift
const FAT: FontFile = preload("res://assets/fonts/BowlbyOne-Regular.ttf")      # Werbung und Schilder
const TILL: FontFile = preload("res://assets/fonts/CourierPrime-Bold.ttf")     # Kassenbon

const INK := Color("#2b2a33")        # Bleistift
const PEN := Color("#23418a")        # Kugelschreiber
const RED := Color("#c8321f")        # Rotstift
const GREEN := Color("#2f6b2a")
const FADED := Color("#7a6c58")
const PAPER := Color("#f4ecd8")
const NOTE := Color("#f7dd62")       # Haftzettel
const CARD := Color("#d8b483")       # Karton

const FILLS := {"papier": PAPER, "kariert": Color("#f8f5ea"), "pappe": CARD, "zettel": NOTE, "bon": Color("#fbfaf5"),
	"warnung": Color("#f2b61f"), "karte": Color("#fbf4e2"), "knopf": Color("#f2b61f"), "stift": Color("#f8f1de"), "taste": Color("#fffdf6")}

static var _count := 0


## Zeichen, die in den Schriften fehlen, kommen aus der Godot-Schrift.
static func setup() -> void:
	for f in [HAND, FAT, TILL]:
		f.fallbacks = [ThemeDB.fallback_font]


static func box(kind: String, margin := 14.0, fill = null) -> StyleBox:
	var b := Box.new()
	_count += 1
	b.rnd = _count
	b.kind = kind
	b.fill = FILLS[kind] if fill == null else fill
	b.ink = INK
	b.set_content_margin_all(margin)
	return b


static func label(parent: Node, text: String, size: int, color := INK, font: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", HAND if font == null else font)
	if parent != null:
		parent.add_child(l)
	return l


static func wrap(l: Label, width: float) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = width
	return l


## Knopf, der sich beim Drüberfahren leicht schief legt.
static func button(parent: Node, text: String, size := 20, kind := "stift", fill = null, font: Font = null) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_font_override("font", HAND if font == null else font)
	var normal := box(kind, 10.0, fill)
	var base: Color = normal.fill
	var hover := box(kind, 10.0, base.lightened(0.25))
	hover.rnd = normal.rnd
	var off := box(kind, 10.0, Color("#d9d0bd"))
	off.shadow = false
	off.ink = Color("#a0937d")
	var focus := StyleBoxEmpty.new()
	for s in [["normal", normal], ["hover", hover], ["pressed", hover], ["disabled", off], ["focus", focus]]:
		b.add_theme_stylebox_override(s[0], s[1])
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, INK)
	b.add_theme_color_override("font_disabled_color", Color("#857963"))
	b.mouse_entered.connect(_tilt.bind(b, 0.012))
	b.mouse_exited.connect(_tilt.bind(b, 0.0))
	b.focus_entered.connect(_tilt.bind(b, 0.008))
	b.focus_exited.connect(_tilt.bind(b, 0.0))
	if parent != null:
		parent.add_child(b)
	return b


static func _tilt(b: Button, angle: float) -> void:
	if b.disabled or not b.is_inside_tree():
		return
	b.pivot_offset = b.size / 2.0
	b.create_tween().tween_property(b, "rotation", angle * (1.0 if b.get_index() % 2 == 0 else -1.0), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Lautstärkeregler: Bleistiftstrich mit rotem Knopf.
static func slider(parent: Node) -> HSlider:
	var s := HSlider.new()
	var line := StyleBoxLine.new()
	line.color = INK
	line.thickness = 3
	line.content_margin_top = 4.0
	s.add_theme_stylebox_override("slider", line)
	var img := Image.create_empty(22, 22, false, Image.FORMAT_RGBA8)
	for y in 22:
		for x in 22:
			var d := Vector2(x - 10.5, y - 10.5).length()
			img.set_pixel(x, y, Color(INK if d > 7.6 else RED, clampf(10.5 - d, 0.0, 1.0)))
	var tex := ImageTexture.create_from_image(img)
	for k in ["grabber", "grabber_highlight", "grabber_disabled"]:
		s.add_theme_icon_override(k, tex)
	for k in ["grabber_area", "grabber_area_highlight"]:
		s.add_theme_stylebox_override(k, StyleBoxEmpty.new())
	s.custom_minimum_size = Vector2(0, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(s)
	return s


## Setzt ein Blatt in die Mitte und verkleinert es, wenn das Fenster zu klein ist.
static func fit(c: Control, at := Vector2(0.5, 0.5)) -> void:
	c.reset_size()
	var vp := c.get_viewport_rect().size
	var k := minf(1.0, minf((vp.x - 40.0) / c.size.x, (vp.y - 40.0) / c.size.y))
	c.scale = Vector2.ONE * k
	c.position = ((vp - c.size * k) * at).max(Vector2(10, 10))
