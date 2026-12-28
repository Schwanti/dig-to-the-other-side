extends CanvasLayer
## Startbildschirm und Pausenmenü: ein Bauantrag für das Loch, daneben ein Haftzettel
## mit der Steuerung. Hält das Spiel an, solange es offen ist.

signal closed

const Paper := preload("res://scripts/paper.gd")

var dim: ColorRect
var sheet: HBoxContainer
var title_l: Label
var sub_l: Label
var fields: GridContainer
var text_l: Label
var stamp: PanelContainer
var stamp_l: Label
var go_b: Button
var reset_box: HBoxContainer
var start_screen := false   # Startbildschirm oder Pause
var has_save := false


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	dim = ColorRect.new()
	dim.color = Color(0.1, 0.07, 0.04, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	sheet = HBoxContainer.new()
	sheet.add_theme_constant_override("separation", 26)
	add_child(sheet)

	# Das Formular
	var panel := PanelContainer.new()
	var sb := Paper.box("papier", 34.0)
	panel.add_theme_stylebox_override("panel", sb)
	sheet.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 11)
	panel.add_child(v)
	Paper.label(v, "Formular L-12738, bitte in Blockschrift", 14, Paper.FADED, Paper.TILL)
	title_l = Paper.label(v, "", 40, Paper.INK, Paper.FAT)
	sub_l = Paper.label(v, "", 17, Paper.INK, Paper.TILL)
	fields = GridContainer.new()
	fields.columns = 2
	fields.add_theme_constant_override("h_separation", 18)
	fields.add_theme_constant_override("v_separation", 2)
	v.add_child(fields)
	text_l = Paper.wrap(Paper.label(v, "", 21, Paper.PEN), 540)

	go_b = Paper.button(v, "", 28, "knopf", null, Paper.FAT)
	go_b.custom_minimum_size = Vector2(0, 66)
	go_b.pressed.connect(close)

	var sound := GridContainer.new()
	sound.columns = 2
	sound.add_theme_constant_override("h_separation", 18)
	sound.add_theme_constant_override("v_separation", 4)
	v.add_child(sound)
	_add_volume(sound, "Musik", Music.BUS_MUSIC)
	_add_volume(sound, "Geräusche", Music.BUS_SFX)

	var lang_b := Paper.button(v, "Sprache / Language: Deutsch", 19)
	lang_b.pressed.connect(_toggle_lang)
	reset_box = HBoxContainer.new()
	reset_box.add_theme_constant_override("separation", 10)
	v.add_child(reset_box)

	# Stempel, schräg über dem Formular
	stamp = PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.draw_center = false
	st.border_color = Paper.RED
	st.set_border_width_all(4)
	st.set_corner_radius_all(6)
	st.set_content_margin_all(8)
	stamp.add_theme_stylebox_override("panel", st)
	stamp.rotation = -0.16
	stamp.modulate.a = 0.78
	stamp_l = Paper.label(stamp, "", 22, Paper.RED, Paper.FAT)
	var holder := Control.new()      # freier Platz, damit der Stempel nicht einsortiert wird
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(holder)
	holder.add_child(stamp)

	# Haftzettel mit der Steuerung
	var side := VBoxContainer.new()
	side.alignment = BoxContainer.ALIGNMENT_END
	sheet.add_child(side)
	var note := PanelContainer.new()
	var nb := Paper.box("zettel", 20.0)
	nb.tape = true
	nb.content_margin_top = 26.0
	note.add_theme_stylebox_override("panel", nb)
	side.add_child(note)
	var nv := VBoxContainer.new()
	nv.add_theme_constant_override("separation", 6)
	note.add_child(nv)
	Paper.label(nv, "Nicht vergessen:", 24, Paper.RED)
	var keys := GridContainer.new()
	keys.columns = 2
	keys.add_theme_constant_override("h_separation", 14)
	keys.add_theme_constant_override("v_separation", 3)
	nv.add_child(keys)
	for row in [
		["Linksklick", "Graben, am besten im Takt"], ["F", "Hoch oder runter"],
		["E", "Werkbank und Leute"], ["R", "Sprengen, ab 800 m"], ["1 / 2", "Antworten"],
		["W A S D", "Laufen"], ["M", "Ruhe!"], ["Esc", "Pause"],
	]:
		Paper.label(keys, row[0], 20, Paper.PEN)
		Paper.label(keys, row[1], 20)
	_reset_idle()


func _add_volume(parent: Control, text: String, bus: String) -> void:
	Paper.label(parent, text, 16, Paper.INK, Paper.TILL).custom_minimum_size = Vector2(120, 0)
	var s := Paper.slider(parent)
	s.max_value = 1.0
	s.step = 0.05
	s.value = Music.volumes[bus]
	s.value_changed.connect(_on_volume.bind(bus))


func _on_volume(value: float, bus: String) -> void:
	Music.set_volume(bus, value)
	if bus == Music.BUS_SFX:
		Sfx.play("pick")   # Hörprobe


func _process(_delta: float) -> void:
	if not visible:
		return
	Paper.fit(sheet, Vector2(0.14 if start_screen else 0.5, 0.5))
	stamp.reset_size()
	stamp.position = Vector2(540.0 - stamp.size.x + 18.0, 176.0)


func open_start(save_found: bool) -> void:
	start_screen = true
	has_save = save_found
	_show()


func open_pause() -> void:
	start_screen = false
	_show()


func _update_text() -> void:
	for c in fields.get_children():
		fields.remove_child(c)
		c.queue_free()
	var rows: Array = []
	if start_screen:
		title_l.text = "Ab durch die Mitte"
		sub_l.text = "Antrag auf ein Loch im eigenen Garten"
		stamp_l.text = "GENEHMIGT" if Game.flag("permit") else "IN BEARBEITUNG"
		rows = [["Ort:", tr("hinter dem Haus")], ["Ziel:", tr("Südpazifik, 12.738 km")]]
	else:
		title_l.text = "Pause"
		sub_l.text = "Das Loch läuft nicht weg."
		stamp_l.text = "BIN GLEICH ZURÜCK"
	if has_save or not start_screen:
		rows.append_array([["Stand:", tr("%s tief") % Game.fmt_depth(Game.depth)], ["Kasse:", Game.fmt_eur(Game.eur)],
			["Album:", tr("%d von %d Bildern") % [Game.book.size(), Game.album_size()]]])
		text_l.visible = not start_screen
		text_l.text = "Gespeichert wird von allein."
		go_b.text = "WEITERGRABEN"
	else:
		rows.append(["Gerät:", tr("eine Kinderschaufel")])
		text_l.visible = true
		text_l.text = "Grab, bis der Eimer voll ist. Kletter hoch, bevor die Lampe ausgeht. Oben gibt es Geld für die Erde und an der Werkbank besseres Werkzeug."
		go_b.text = "LOSGRABEN"
	for r in rows:
		Paper.label(fields, r[0], 17, Paper.INK, Paper.TILL)
		Paper.label(fields, r[1], 24, Paper.PEN)


## Feste Texte übersetzt Godot selbst, nur die Texte mit Werten müssen neu gesetzt werden.
func _toggle_lang() -> void:
	Lang.toggle()
	_update_text()


func _show() -> void:
	_update_text()
	dim.visible = not start_screen
	visible = true
	get_tree().paused = true
	Game.capture_mouse(false)
	_reset_idle()
	go_b.grab_focus()


func close() -> void:
	Music.save_volumes()
	visible = false
	get_tree().paused = false
	Game.capture_mouse(true)
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


## „Neu anfangen" mit Sicherheitsabfrage
func _reset_idle() -> void:
	_clear_reset()
	Paper.button(reset_box, "Neu anfangen", 18).pressed.connect(_reset_confirm)


func _reset_confirm() -> void:
	_clear_reset()
	Paper.label(reset_box, "Loch zuschütten, alles weg?", 20, Paper.RED)
	Paper.button(reset_box, "Ja, zuschütten", 18).pressed.connect(_reset_do)
	Paper.button(reset_box, "Bloß nicht", 18).pressed.connect(_reset_idle)


func _reset_do() -> void:
	Music.save_volumes()
	Game.reset_game()
	get_tree().paused = false
	get_tree().reload_current_scene()


func _clear_reset() -> void:
	for c in reset_box.get_children():
		reset_box.remove_child(c)
		c.queue_free()
