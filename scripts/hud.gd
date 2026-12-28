extends CanvasLayer
## Anzeige über dem Spiel. Alles sieht aus wie Dinge, die auf einer Baustelle herumliegen:
## ein Pappschild mit Tiefe und Kasse, ein karierter Zettel mit Aufträgen, ein Zollstock
## als Tiefenleiste, Haftzettel und Kassenbons als Meldungen.

const Paper := preload("res://scripts/paper.gd")
const Doodle := preload("res://scripts/doodle.gd")
const C_GOOD := Color("#5f9a3c")
const C_WARN := Color("#c8321f")
const C_CAUTION := Color("#e08a1e")
const TOAST_W := 320.0

var tag: PanelContainer
var depth_l: Label
var layer_l: Label
var next_l: Label
var goal_l: Label            # wofür man gerade spart, ab Kapitel 2
var money_l: Label
var pig: Control
var load_l: Label
var load_icon: Control
var load_bar: Control
var lamp_l: Label
var lamp_icon: Control
var lamp_bar: Control
var journey_l: Label
var sonar_l: Label
var bag_l: Label
var boost_l: Label
var helper_l: Label
var note: PanelContainer
var quest_box: VBoxContainer
var quest_key := ""
var reveal_panel: PanelContainer
var reveal_k: Label
var reveal_n: Label
var reveal_v: Label
var reveal_d: Control
var takt_l: Label
var takt_bar: Control
var prompt_box: HBoxContainer
var prompt_key := "-"
var gain_l: Label
var cross: Control
var cross_gold := false
var toasts: Array = []        # sichtbare Meldungen, älteste zuerst
var gauge     # gauge.gd, ohne festen Typ wegen der eigenen Eigenschaften
var shown_eur := -1.0


func _ready() -> void:
	# Pappschild oben links
	tag = PanelContainer.new()
	tag.position = Vector2(18, 16)
	tag.rotation = -0.012
	var sb := Paper.box("pappe", 16.0)
	sb.tape = true
	sb.content_margin_top = 18.0
	tag.add_theme_stylebox_override("panel", sb)
	add_child(tag)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(258, 0)
	v.add_theme_constant_override("separation", 3)
	tag.add_child(v)
	depth_l = Paper.label(v, "", 32, Paper.INK, Paper.FAT)
	depth_l.add_theme_constant_override("line_spacing", -8)
	layer_l = Paper.label(v, "", 20, Paper.INK)
	next_l = Paper.wrap(Paper.label(v, "", 18, Paper.RED), 258)
	goal_l = Paper.wrap(Paper.label(v, "", 18, Paper.GREEN), 258)
	var row := _row(v, "schwein")
	pig = row[0]
	money_l = Paper.label(row[1], "", 24, Paper.GREEN, Paper.FAT)
	row = _row(v, "eimer")
	load_icon = row[0]
	load_l = Paper.label(row[1], "", 18)
	load_bar = _bar(row[1])
	row = _row(v, "batterie")
	lamp_icon = row[0]
	lamp_l = Paper.label(row[1], "", 18)
	lamp_bar = _bar(row[1])
	sonar_l = Paper.wrap(Paper.label(v, "", 17, Paper.PEN), 258)
	bag_l = Paper.label(v, "", 17)
	boost_l = Paper.wrap(Paper.label(v, "", 17, Color("#8a2f12")), 258)
	helper_l = Paper.label(v, "", 17, Color("#5c4a33"))
	journey_l = Paper.label(v, "", 16, Color("#5c4a33"))

	# Aufträge auf kariertem Papier
	note = PanelContainer.new()
	note.rotation = 0.016
	var nb := Paper.box("kariert", 14.0)
	nb.tape = true
	nb.content_margin_top = 16.0
	note.add_theme_stylebox_override("panel", nb)
	add_child(note)
	quest_box = VBoxContainer.new()
	quest_box.custom_minimum_size = Vector2(246, 0)
	quest_box.add_theme_constant_override("separation", 1)
	note.add_child(quest_box)

	# Takt unter dem Fadenkreuz
	takt_l = Paper.label(self, "", 22, Color("#ffd84a"), Paper.FAT)
	_outline(takt_l, 8)
	takt_bar = Doodle.make("balken", 10, self)
	takt_bar.size = Vector2(110, 10)
	takt_bar.tone = Color("#e0702a")

	# Aufklopfen: Karte oben in der Mitte
	reveal_panel = PanelContainer.new()
	reveal_panel.rotation = -0.02
	reveal_panel.add_theme_stylebox_override("panel", Paper.box("karte", 24.0))
	var rv := VBoxContainer.new()
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	reveal_panel.add_child(rv)
	reveal_k = Paper.label(rv, "", 18, Paper.FADED)
	reveal_d = Doodle.make("kiesel", 110, rv)
	reveal_d.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	reveal_n = Paper.label(rv, "", 26, Paper.INK, Paper.FAT)
	reveal_v = Paper.label(rv, "", 20)
	for l in [reveal_k, reveal_n, reveal_v]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reveal_panel.visible = false
	add_child(reveal_panel)

	prompt_box = HBoxContainer.new()
	prompt_box.add_theme_constant_override("separation", 9)
	add_child(prompt_box)

	cross = Control.new()
	cross.draw.connect(_draw_cross)
	add_child(cross)

	gain_l = Paper.label(self, "", 22, Color("#fff3d6"))
	_outline(gain_l, 6)
	gain_l.modulate.a = 0.0

	gauge = preload("res://scripts/gauge.gd").new()
	add_child(gauge)

	Game.toast.connect(show_toast)

	# Das HUD zeigt nur an. Keine Anzeige darf Mausklicks schlucken, sonst landet
	# ein Klick bei eingefangener Maus auf dem Fadenkreuz statt beim Graben.
	for c in find_children("*", "Control", true, false):
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(n: Node) -> void:
	if n is Control and is_ancestor_of(n):
		(n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE


func _outline(l: Label, w: int) -> void:
	l.add_theme_color_override("font_outline_color", Color("#2b1a10"))
	l.add_theme_constant_override("outline_size", w)


## Zeile mit Kritzelbild links, gibt [Bild, Spalte rechts] zurück.
func _row(parent: Control, icon: String) -> Array:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 9)
	parent.add_child(h)
	var d := Doodle.make(icon, 42, h)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 0)
	h.add_child(col)
	return [d, col]


func _bar(parent: Control) -> Control:
	var b := Doodle.make("balken", 13, parent)
	b.size_flags_horizontal = Control.SIZE_FILL
	return b


func _draw_cross() -> void:
	if cross_gold:
		cross.draw_arc(Vector2.ZERO, 12.0, 0.3, TAU + 0.1, 20, Color("#2b1a10"), 5.0, true)
		cross.draw_arc(Vector2.ZERO, 12.0, 0.3, TAU + 0.1, 20, Color("#ffcf3f"), 2.5, true)
	else:
		cross.draw_circle(Vector2.ZERO, 4.0, Color(0.15, 0.1, 0.06, 0.7), true, -1.0, true)
		cross.draw_circle(Vector2.ZERO, 2.4, Color("#fff3d6"), true, -1.0, true)


## Wird jedes Bild von main.gd aufgerufen.
func refresh(zone: String, prompt: String, urgent: bool, extra: Dictionary = {}) -> void:
	var vp := get_viewport().get_visible_rect().size
	depth_l.text = Game.fmt_depth(Game.depth)
	layer_l.text = tr("tief, im Bereich %s") % tr(Game.current_layer()["name"])
	_money()
	var cap := Game.cap_kg()
	var full := Game.load_kg >= cap - 0.000001
	load_l.text = tr("Randvoll!") if full else tr("%s von %s kg") % [Game.fmt_num(Game.load_kg, 1), Game.fmt_num(cap)]
	load_l.add_theme_color_override("font_color", Paper.RED if full else Paper.INK)
	load_icon.value = Game.load_kg / cap
	load_icon.tone = Game.current_layer()["base"]
	load_bar.value = Game.load_kg / cap
	load_bar.tone = C_CAUTION if full else Color("#7a5436")
	# Lampe: bewusst keine Sekunden, nur eine Einschätzung des Rückwegs
	lamp_l.text = Game.text("light_full") if zone == "bereit" else Game.text("light") % tr(Game.ch["texts"]["zones"][zone])
	var lamp_color: Color = {"knapp": C_CAUTION, "riskant": C_WARN}.get(zone, C_GOOD)
	lamp_l.add_theme_color_override("font_color", Paper.RED if zone == "riskant" else Paper.INK)
	lamp_icon.value = Game.batt / Game.lamp_max()
	lamp_icon.tone = lamp_color
	lamp_bar.value = lamp_icon.value
	lamp_bar.tone = lamp_color
	var pct := Game.depth / Game.EARTH_PATH * 100.0
	journey_l.text = tr("%s %% bis zum Südpazifik") % Game.fmt_num(pct, 6 if pct < 0.001 else 4)
	_optional(boost_l, extra.get("boosts", ""))
	_optional(sonar_l, extra.get("sonar", ""))
	var below := Game.next_below()
	_optional(next_l, "" if below.is_empty() else tr("Noch %s bis: %s") % [Game.fmt_len(below[0]), below[1]])
	var rate: float = extra.get("helpers", 0.0)
	var sort: float = Game.sort_rate() * 60.0
	var goal := Game.goal() if Game.in_capsule() else []
	_optional(goal_l, "" if goal.is_empty() else (tr("Geld reicht für: %s") % tr(goal[0]) if goal[2] else tr("Noch %s bis: %s") % [Game.fmt_eur(goal[1] - Game.eur), tr(goal[0])]))
	if Game.in_capsule() and rate > 0.0:
		_optional(helper_l, tr("Kolonne: %s pro Sekunde, %s pro Minute") % [Game.fmt_len(Game.crew_speed()), Game.fmt_eur(roundf(Game.crew_eur() * 60.0 + sort))])
	elif Game.in_capsule() and not Game.site.is_empty() and Game.site_x("wet") > 0.0:
		_optional(helper_l, tr("Kolonne schöpft Wasser, noch %d s") % ceili(Game.site_x("wet")))
	elif sort > 0.0:
		_optional(helper_l, tr("Helfer im Garten: %s pro Minute") % Game.fmt_eur(roundf(sort)))
	else:
		_optional(helper_l, "" if rate <= 0.0 else tr("Helfer schaffen %s pro Sekunde") % Game.fmt_len(rate))
	var bag_n: int = extra.get("bag", 0)
	_optional(bag_l, "" if bag_n == 0 else tr("Klumpen in der Hosentasche: %d") % bag_n)
	tag.reset_size()

	_quests(extra.get("quests", []))
	note.position = Vector2(24, tag.position.y + tag.size.y + 20)

	_prompt(tr(prompt), urgent)
	prompt_box.reset_size()
	prompt_box.position = Vector2((vp.x - prompt_box.size.x) / 2.0, vp.y - prompt_box.size.y - 24.0)
	var gold: bool = extra.get("aim_find", false)
	if gold != cross_gold:
		cross_gold = gold
		cross.queue_redraw()
	cross.position = vp / 2.0
	cross.visible = Game.mouse_captured
	gain_l.position = vp / 2.0 + Vector2(18, -44)

	# Zollstock rechts: Höhe passt sich dem Fenster an
	gauge.size = Vector2(190, maxf(220.0, vp.y * 0.56))
	gauge.position = Vector2(vp.x - 200.0, vp.y - gauge.size.y - 18.0)
	gauge.player_depth = extra.get("player_depth", 0.0)
	gauge.show_player = extra.get("show_player", false)
	gauge.queue_redraw()

	if reveal_panel.visible:
		reveal_panel.reset_size()
		reveal_panel.position = Vector2((vp.x - reveal_panel.size.x) / 2.0, vp.y * 0.1)
	var c: int = extra.get("combo", 0)
	var cm: float = extra.get("combo_mult", 1.0)
	var show_takt := c > 2 and Game.mouse_captured
	takt_l.visible = show_takt
	takt_bar.visible = show_takt
	if show_takt:
		takt_l.text = tr("TAKT") + " ×" + Game.fmt_num(cm, 1)
		takt_l.reset_size()
		takt_l.pivot_offset = takt_l.size / 2.0
		takt_l.rotation = -0.04 if c % 2 == 0 else 0.04   # wippt im Rhythmus der Schläge
		takt_l.position = Vector2((vp.x - takt_l.size.x) / 2.0, vp.y / 2.0 + 20.0)
		takt_bar.value = minf(float(c), 30.0) / 30.0
		takt_bar.position = Vector2((vp.x - 110.0) / 2.0, vp.y / 2.0 + 24.0 + takt_l.size.y)
	_layout_toasts(vp)


func _optional(l: Label, text: String) -> void:
	l.text = text
	l.visible = text != ""


## Der Kontostand zählt hoch, und das Sparschwein hüpft bei größeren Beträgen.
func _money() -> void:
	if shown_eur < 0.0:
		shown_eur = Game.eur
	if Game.eur - shown_eur > 10.0 and pig.scale == Vector2.ONE:
		pig.pivot_offset = pig.size / 2.0
		var tw := create_tween()
		tw.tween_property(pig, "scale", Vector2(1.25, 0.8), 0.08)
		tw.tween_property(pig, "scale", Vector2(0.9, 1.2), 0.1)
		tw.tween_property(pig, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var k := 1.0 - exp(-get_process_delta_time() * 9.0)
	shown_eur = Game.eur if absf(Game.eur - shown_eur) < 1.0 else lerpf(shown_eur, Game.eur, k)
	money_l.text = Game.fmt_eur(shown_eur)


func _quests(ql: Array) -> void:
	var key := "|".join(ql)
	note.visible = not ql.is_empty()
	if key == quest_key:
		return
	quest_key = key
	for c in quest_box.get_children():
		quest_box.remove_child(c)
		c.queue_free()
	Paper.label(quest_box, "Zu erledigen:", 22, Paper.PEN)
	for q in ql:
		var t := str(q)
		var side := t.begins_with("★ ")
		Paper.wrap(Paper.label(quest_box, ("! " if side else "- ") + t.trim_prefix("★ "), 18, Paper.RED if side else Paper.PEN), 246)
	note.reset_size()


## Hinweis unten: "F  hochklettern" wird zu einer gezeichneten Taste mit Text daneben.
func _prompt(text: String, urgent: bool) -> void:
	var key := text + str(urgent)
	if key == prompt_key:
		return
	prompt_key = key
	for c in prompt_box.get_children():
		prompt_box.remove_child(c)
		c.queue_free()
	if text == "":
		return
	for part in text.split("   ·   "):
		var cut := part.find("  ")
		var words := part
		if cut > 0 and cut < 8:
			var cap := Paper.label(prompt_box, part.left(cut), 19, Paper.INK)
			var kb := Paper.box("taste", 5.0)
			kb.content_margin_left = 11.0
			kb.content_margin_right = 11.0
			cap.add_theme_stylebox_override("normal", kb)
			words = part.substr(cut).strip_edges()
		var l := Paper.label(prompt_box, words, 24, Color("#ffd84a") if urgent else Color("#fff3d6"))
		_outline(l, 8)


# ---------- Aufklopfen ----------
## Teil 1: Seltenheit zeigen, Inhalt noch geheim.
func show_reveal_start(rarity: Dictionary, left: int) -> void:
	reveal_panel.visible = true
	reveal_k.text = tr("Klumpen aufklopfen (noch %d)") % left
	reveal_n.text = "???"
	reveal_d.kind = "kiesel"
	reveal_d.ghost = true
	reveal_v.text = rarity["name"]
	reveal_v.add_theme_color_override("font_color", (rarity["color"] as Color).darkened(0.45))
	var tw := create_tween()
	reveal_d.pivot_offset = reveal_d.size / 2.0
	for i in 3:
		tw.tween_property(reveal_d, "rotation", 0.14 * (1 if i % 2 == 0 else -1), 0.07)
		tw.tween_property(reveal_d, "rotation", 0.0, 0.12)


## Teil 2: der Inhalt.
func show_reveal_result(res: Dictionary, rarity: Dictionary) -> void:
	var F: Dictionary = res["F"]
	reveal_n.text = F["name"]
	reveal_d.kind = F["id"]
	reveal_d.ghost = false
	reveal_d.queue_redraw()
	reveal_v.text = "%s, %s%s" % [tr(rarity["name"]), Game.fmt_eur(res["val"]), tr("\nNeu im Album, zählt doppelt!") if res["first"] else ""]
	reveal_d.pivot_offset = reveal_d.size / 2.0
	reveal_d.scale = Vector2(1.5, 0.6)
	create_tween().tween_property(reveal_d, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func hide_reveal() -> void:
	reveal_panel.visible = false


func show_takt_level(_mult: float) -> void:
	takt_l.scale = Vector2(1.5, 1.5)
	create_tween().tween_property(takt_l, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Gang-Karte: wird auf den Tisch geworfen und wieder weggezogen.
func show_mod_card(kicker: String, title: String, desc: String) -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Paper.box("karte", 30.0))
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(v)
	for row in [[kicker, 19, Paper.FADED, Paper.HAND], [title, 30, Paper.RED, Paper.FAT], [desc, 22, Paper.INK, Paper.HAND]]:
		Paper.label(v, row[0], row[1], row[2], row[3]).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(p)
	p.reset_size()
	var vp := get_viewport().get_visible_rect().size
	var at := Vector2((vp.x - p.size.x) / 2.0, vp.y * 0.3)
	p.pivot_offset = p.size / 2.0
	p.position = at + Vector2(120, vp.y * 0.8)
	p.rotation = 0.6
	var tw := create_tween()
	tw.tween_property(p, "position", at, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(p, "rotation", randf_range(-0.05, 0.05), 0.35)
	tw.tween_interval(2.2)
	tw.tween_property(p, "position", at + Vector2(-60, -vp.y * 0.8), 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_callback(p.queue_free)


func show_gain(text: String, color: Color = Color("#fff3d6")) -> void:
	gain_l.text = text
	gain_l.add_theme_color_override("font_color", color)
	gain_l.modulate.a = 1.0
	gain_l.rotation = randf_range(-0.06, 0.06)
	var tw := create_tween()
	tw.tween_interval(0.15)
	tw.tween_property(gain_l, "modulate:a", 0.0, 0.5)


# ---------- Meldungen ----------
func show_toast(text: String, kind: String = "") -> void:
	# Die Bilanz zum Kapitelende sieht aus wie ein Kassenbon, bleibt aber länger hängen
	var keep := kind == "bilanz"
	if keep:
		kind = "bon"
	var p := PanelContainer.new()
	var paper: String = {"warn": "warnung", "bon": "bon", "gold": "zettel", "": "papier"}.get(kind, "zettel")
	var fills := {"gold": Color("#ffd23e"), "money": Color("#bfe0a0"), "big": Color("#f7dd62")}
	var sb := Paper.box(paper, 14.0, fills.get(kind))
	if kind == "warn":
		sb.content_margin_top = 20.0
	if kind == "bon":
		sb.content_margin_bottom = 20.0
	p.add_theme_stylebox_override("panel", sb)
	var l := Paper.label(p, text, 14 if kind == "bon" else 20, Paper.INK, Paper.TILL if kind == "bon" else Paper.HAND)
	if kind != "bon":
		Paper.wrap(l, TOAST_W - 28.0)
	add_child(p)
	p.size = Vector2(TOAST_W, 10)
	p.rotation = randf_range(-0.02, 0.02)
	p.position = Vector2(get_viewport().get_visible_rect().size.x + 40.0, 18.0)
	_drop_expired()
	toasts.append(p)
	if keep:
		p.set_meta("keep", true)
	while toasts.size() > 4:
		toasts.pop_at(1 if toasts[0].has_meta("keep") else 0).queue_free()
	# Direkt mit dem Hinweis verbinden: Wird er vorher gelöscht, löst Godot die Verbindung selbst
	get_tree().create_timer(16.0 if keep else 6.5 if kind in ["big", "bon"] else 4.8).timeout.connect(p.queue_free)


## Abgelaufene Zettel löscht ihr eigener Timer. Bevor jemand die Liste anfasst, müssen sie
## raus: Der Zugriff auf einen gelöschten Zettel gibt einen Fehler und kann das Spiel abstürzen lassen.
func _drop_expired() -> void:
	toasts = toasts.filter(func(p): return is_instance_valid(p) and not p.is_queued_for_deletion())


func _layout_toasts(vp: Vector2) -> void:
	_drop_expired()
	var y := 18.0
	var k := 1.0 - exp(-get_process_delta_time() * 12.0)
	for p in toasts:
		p.reset_size()
		p.position = p.position.lerp(Vector2(vp.x - p.size.x - 22.0, y), k)
		y += p.size.y + 12.0
