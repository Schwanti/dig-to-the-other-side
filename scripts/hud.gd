extends CanvasLayer
## Anzeige über dem Spiel: Tiefe, Kasse, Eimer, Lampe, Hinweise und Meldungen.

const C_TEXT := Color("#f2e7d9")
const C_MUTED := Color("#a99686")
const C_ACCENT := Color("#ff8a3d")
const C_GOOD := Color("#a8d672")
const C_WARN := Color("#ff5d4f")
const C_CAUTION := Color("#f2c14e")
const C_SKY := Color("#7fd0ff")

var depth_l: Label
var layer_l: Label
var money_l: Label
var load_l: Label
var load_bar: ProgressBar
var lamp_l: Label
var lamp_bar: ProgressBar
var journey_l: Label
var sonar_l: Label
var bag_l: Label
var reveal_panel: PanelContainer
var reveal_sb: StyleBoxFlat
var reveal_k: Label
var reveal_n: Label
var reveal_v: Label
var boost_l: Label
var helper_l: Label
var quest_l: Label
var takt_l: Label
var takt_bar: ProgressBar
var prompt_l: Label
var gain_l: Label
var cross: ColorRect
var toast_box: VBoxContainer
var gauge     # gauge.gd, ohne festen Typ wegen der eigenen Eigenschaften
var gauge_panel: PanelContainer
var next_l: Label


func _ready() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	panel.add_theme_stylebox_override("panel", _plate())
	add_child(panel)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(250, 0)
	v.add_theme_constant_override("separation", 4)
	panel.add_child(v)
	depth_l = _label(v, 30, C_TEXT)
	layer_l = _label(v, 15, C_TEXT)
	next_l = _label(v, 13, C_ACCENT)
	money_l = _label(v, 22, C_GOOD)
	load_l = _label(v, 13, C_MUTED)
	load_bar = _bar(v, C_ACCENT)
	lamp_l = _label(v, 13, C_MUTED)
	lamp_bar = _bar(v, C_GOOD)
	journey_l = _label(v, 12, C_SKY)
	sonar_l = _label(v, 13, C_SKY)
	bag_l = _label(v, 13, C_MUTED)
	boost_l = _label(v, 13, C_CAUTION)
	boost_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	boost_l.custom_minimum_size = Vector2(250, 0)
	helper_l = _label(v, 13, C_MUTED)

	# Aufträge unter der Hauptanzeige
	var qpanel := PanelContainer.new()
	qpanel.add_theme_stylebox_override("panel", _plate())
	qpanel.position = Vector2(16, 0)
	qpanel.name = "Quests"
	add_child(qpanel)
	var qv := VBoxContainer.new()
	qv.custom_minimum_size = Vector2(250, 0)
	qpanel.add_child(qv)
	var qt := _label(qv, 12, C_MUTED)
	qt.text = "AUFTRÄGE"
	quest_l = _label(qv, 13, C_TEXT)
	quest_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quest_l.custom_minimum_size = Vector2(250, 0)
	set_meta("main_panel", panel)
	set_meta("quest_panel", qpanel)

	# Takt unter dem Fadenkreuz
	takt_l = Label.new()
	takt_l.add_theme_font_size_override("font_size", 20)
	takt_l.add_theme_color_override("font_color", C_ACCENT)
	takt_l.add_theme_color_override("font_outline_color", Color.BLACK)
	takt_l.add_theme_constant_override("outline_size", 6)
	add_child(takt_l)
	takt_bar = ProgressBar.new()
	takt_bar.custom_minimum_size = Vector2(100, 5)
	takt_bar.show_percentage = false
	takt_bar.max_value = 1.0
	var tfill := StyleBoxFlat.new()
	tfill.bg_color = C_ACCENT
	var tbg := StyleBoxFlat.new()
	tbg.bg_color = Color(0, 0, 0, 0.5)
	takt_bar.add_theme_stylebox_override("fill", tfill)
	takt_bar.add_theme_stylebox_override("background", tbg)
	add_child(takt_bar)

	# Aufklopf-Anzeige oben in der Mitte
	reveal_panel = PanelContainer.new()
	reveal_sb = _plate()
	reveal_sb.set_border_width_all(2)
	reveal_sb.content_margin_left = 26
	reveal_sb.content_margin_right = 26
	reveal_panel.add_theme_stylebox_override("panel", reveal_sb)
	var rv := VBoxContainer.new()
	reveal_panel.add_child(rv)
	reveal_k = _label(rv, 13, C_MUTED)
	reveal_n = _label(rv, 28, C_TEXT)
	reveal_v = _label(rv, 16, C_TEXT)
	for l in [reveal_k, reveal_n, reveal_v]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reveal_panel.visible = false
	add_child(reveal_panel)

	prompt_l = Label.new()
	prompt_l.add_theme_font_size_override("font_size", 17)
	prompt_l.add_theme_stylebox_override("normal", _plate())
	add_child(prompt_l)

	cross = ColorRect.new()
	cross.color = Color.WHITE
	cross.size = Vector2(6, 6)
	add_child(cross)

	gain_l = Label.new()
	gain_l.add_theme_font_size_override("font_size", 16)
	gain_l.add_theme_color_override("font_color", C_ACCENT)
	gain_l.modulate.a = 0.0
	add_child(gain_l)

	toast_box = VBoxContainer.new()
	toast_box.add_theme_constant_override("separation", 8)
	add_child(toast_box)

	# Tiefenleiste rechts
	gauge_panel = PanelContainer.new()
	gauge_panel.add_theme_stylebox_override("panel", _plate())
	add_child(gauge_panel)
	var gv := VBoxContainer.new()
	gauge_panel.add_child(gv)
	var gt := _label(gv, 12, C_MUTED)
	gt.text = "DEIN LOCH"
	gauge = preload("res://scripts/gauge.gd").new()
	gauge.custom_minimum_size = Vector2(150, 300)
	gv.add_child(gauge)
	var gf := _label(gv, 11, C_MUTED)
	gf.text = "bis 800 m, logarithmisch"

	Game.toast.connect(show_toast)

	# Das HUD zeigt nur an. Keine Anzeige darf Mausklicks schlucken, sonst landet
	# ein Klick bei eingefangener Maus auf dem Fadenkreuz statt beim Graben.
	for c in find_children("*", "Control", true, false):
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(n: Node) -> void:
	if n is Control and is_ancestor_of(n):
		(n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE


func _plate() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.055, 0.045, 0.82)
	sb.border_color = Color("#3d2f25")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


func _label(parent: Control, size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _bar(parent: Control, color: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(250, 8)
	b.show_percentage = false
	b.max_value = 1.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(4)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#2b2119")
	bg.set_corner_radius_all(4)
	b.add_theme_stylebox_override("fill", fill)
	b.add_theme_stylebox_override("background", bg)
	b.set_meta("fill", fill)
	parent.add_child(b)
	return b


## Wird jedes Bild von main.gd aufgerufen.
func refresh(zone: String, prompt: String, urgent: bool, extra: Dictionary = {}) -> void:
	var L := Game.current_layer()
	depth_l.text = Game.fmt_depth(Game.depth)
	layer_l.text = L["name"]
	money_l.text = Game.fmt_eur(Game.eur)
	var cap := Game.cap_kg()
	load_l.text = tr("Eimer  %s / %s kg") % [Game.fmt_num(Game.load_kg, 1), Game.fmt_num(cap)]
	load_bar.value = clampf(Game.load_kg / cap, 0.0, 1.0)
	var load_fill: StyleBoxFlat = load_bar.get_meta("fill")
	load_fill.bg_color = C_CAUTION if Game.load_kg >= cap - 0.000001 else C_ACCENT
	# Lampe: bewusst keine Sekunden, nur eine Einschätzung des Rückwegs
	lamp_l.text = tr("Lampe  voll") if zone == "bereit" else tr("Lampe  Rückweg %s") % tr(zone)
	lamp_bar.value = clampf(Game.batt / Game.lamp_max(), 0.0, 1.0)
	var lamp_color := C_GOOD
	if zone == "knapp":
		lamp_color = C_CAUTION
	elif zone == "riskant":
		lamp_color = C_WARN
	var lamp_fill: StyleBoxFlat = lamp_bar.get_meta("fill")
	lamp_fill.bg_color = lamp_color
	lamp_l.add_theme_color_override("font_color", lamp_color if zone != "bereit" else C_MUTED)
	var pct := Game.depth / Game.EARTH_PATH * 100.0
	journey_l.text = tr("Bis zum Südpazifik: %s %%") % Game.fmt_num(pct, 6 if pct < 0.001 else 4)

	var vp := get_viewport().get_visible_rect().size
	prompt_l.text = prompt
	prompt_l.visible = prompt != ""
	prompt_l.add_theme_color_override("font_color", C_CAUTION if urgent else C_TEXT)
	prompt_l.reset_size()
	prompt_l.position = Vector2((vp.x - prompt_l.size.x) / 2.0, vp.y - prompt_l.size.y - 22.0)
	cross.position = vp / 2.0 - Vector2(3, 3)
	cross.visible = Game.mouse_captured
	gain_l.position = vp / 2.0 + Vector2(14, -34)
	toast_box.position = Vector2(vp.x - 396.0, 16.0)

	boost_l.text = extra.get("boosts", "")
	boost_l.visible = boost_l.text != ""
	var nm := Game.next_milestone()
	next_l.text = "" if nm.is_empty() else tr("Nächstes Ziel: %s · noch %s") % [tr(nm["name"]), Game.fmt_len(float(nm["d"]) - Game.depth)]
	next_l.visible = not nm.is_empty()
	# Tiefenleiste: Höhe passt sich dem Fenster an
	gauge.custom_minimum_size = Vector2(150, maxf(160.0, vp.y * 0.45))
	gauge_panel.reset_size()
	gauge_panel.position = Vector2(vp.x - gauge_panel.size.x - 16.0, vp.y - gauge_panel.size.y - 24.0)
	gauge.player_depth = extra.get("player_depth", 0.0)
	gauge.show_player = extra.get("show_player", false)
	gauge.queue_redraw()
	sonar_l.text = extra.get("sonar", "")
	sonar_l.visible = sonar_l.text != ""
	var rate: float = extra.get("helpers", 0.0)
	helper_l.text = tr("Helfer graben %s/s") % Game.fmt_len(rate)
	helper_l.visible = rate > 0.0
	var ql: Array = extra.get("quests", [])
	var qtext := ""
	for q in ql:
		qtext += "□ " + str(q) + "\n"
	quest_l.text = qtext.strip_edges()
	var main_panel: Control = get_meta("main_panel")
	var quest_panel: Control = get_meta("quest_panel")
	quest_panel.visible = not ql.is_empty()
	quest_panel.position = Vector2(16, main_panel.position.y + main_panel.size.y + 8)
	var bag_n: int = extra.get("bag", 0)
	bag_l.text = tr("Rucksack: %d Klumpen") % bag_n
	bag_l.visible = bag_n > 0
	# Fadenkreuz wird zum goldenen Ring, wenn ein Klumpen anvisiert ist
	if extra.get("aim_find", false):
		cross.color = Color("#ffcf3f")
		cross.size = Vector2(12, 12)
	else:
		cross.color = Color.WHITE
		cross.size = Vector2(6, 6)
	cross.position = vp / 2.0 - cross.size / 2.0
	if reveal_panel.visible:
		reveal_panel.reset_size()
		reveal_panel.position = Vector2((vp.x - reveal_panel.size.x) / 2.0, vp.y * 0.14)
	var c: int = extra.get("combo", 0)
	var cm: float = extra.get("combo_mult", 1.0)
	var show_takt := c > 2 and Game.mouse_captured
	takt_l.visible = show_takt
	takt_bar.visible = show_takt
	if show_takt:
		takt_l.text = tr("TAKT") + " ×" + Game.fmt_num(cm, 1)
		takt_l.add_theme_color_override("font_color", Color("#ffcf3f") if cm >= 2.5 else C_ACCENT)
		takt_l.reset_size()
		takt_l.position = Vector2((vp.x - takt_l.size.x) / 2.0, vp.y / 2.0 + 18.0)
		takt_bar.value = minf(float(c), 30.0) / 30.0
		takt_bar.position = Vector2((vp.x - 100.0) / 2.0, vp.y / 2.0 + 18.0 + takt_l.size.y)


## Aufklopfen, Teil 1: Seltenheit zeigen, Inhalt noch geheim.
func show_reveal_start(rarity: Dictionary, left: int) -> void:
	reveal_panel.visible = true
	reveal_sb.border_color = rarity["color"]
	reveal_k.text = tr("KLUMPEN AUFKLOPFEN  ·  %d ÜBRIG") % left
	reveal_n.text = "? ? ?"
	reveal_n.add_theme_color_override("font_color", rarity["color"])
	reveal_v.text = rarity["name"]
	var tw := create_tween()
	reveal_n.pivot_offset = reveal_n.size / 2.0
	for i in 3:
		tw.tween_property(reveal_n, "scale", Vector2(1.12, 1.12), 0.08)
		tw.tween_property(reveal_n, "scale", Vector2.ONE, 0.12)


## Aufklopfen, Teil 2: der Inhalt.
func show_reveal_result(res: Dictionary, rarity: Dictionary) -> void:
	var F: Dictionary = res["F"]
	reveal_n.text = F["name"]
	reveal_v.text = "%s  ·  +%s%s" % [tr(rarity["name"]), Game.fmt_eur(res["val"]), tr("  ·  NEU im Sammelbuch, Wert ×2") if res["first"] else ""]
	reveal_n.pivot_offset = reveal_n.size / 2.0
	reveal_n.scale = Vector2(1.3, 1.3)
	create_tween().tween_property(reveal_n, "scale", Vector2.ONE, 0.3)


func hide_reveal() -> void:
	reveal_panel.visible = false


func show_takt_level(_mult: float) -> void:
	var tw := create_tween()
	takt_l.scale = Vector2(1.3, 1.3)
	tw.tween_property(takt_l, "scale", Vector2.ONE, 0.25)


## Gang-Karte in der Bildmitte, blendet sich selbst wieder aus.
func show_mod_card(kicker: String, title: String, desc: String) -> void:
	var p := PanelContainer.new()
	var sb := _plate()
	sb.border_color = C_SKY
	sb.set_border_width_all(2)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	p.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(v)
	for row in [[kicker, 13, C_MUTED], [title, 28, C_SKY], [desc, 16, C_TEXT]]:
		var l := Label.new()
		l.text = row[0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", row[1])
		l.add_theme_color_override("font_color", row[2])
		v.add_child(l)
	add_child(p)
	p.reset_size()
	var vp := get_viewport().get_visible_rect().size
	p.position = Vector2((vp.x - p.size.x) / 2.0, vp.y * 0.36)
	p.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.2)
	tw.tween_interval(2.2)
	tw.tween_property(p, "modulate:a", 0.0, 0.5)
	tw.tween_callback(p.queue_free)


func show_gain(text: String, color: Color = C_ACCENT) -> void:
	gain_l.text = text
	gain_l.add_theme_color_override("font_color", color)
	gain_l.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_property(gain_l, "modulate:a", 0.0, 0.6)


func show_toast(text: String, kind: String = "") -> void:
	var p := PanelContainer.new()
	var sb := _plate()
	sb.border_width_left = 3
	match kind:
		"money": sb.border_color = C_GOOD
		"warn": sb.border_color = C_WARN
		"big": sb.border_color = C_SKY
		"gold": sb.border_color = Color("#ffcf3f")
		_: sb.border_color = C_ACCENT
	p.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(350, 0)
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", C_TEXT)
	p.add_child(l)
	toast_box.add_child(p)
	while toast_box.get_child_count() > 4:
		var old := toast_box.get_child(0)
		toast_box.remove_child(old)
		old.queue_free()
	# Direkt mit dem Hinweis verbinden: Wird er vorher gelöscht, löst Godot die Verbindung selbst
	get_tree().create_timer(6.0 if kind == "big" else 4.5).timeout.connect(p.queue_free)
