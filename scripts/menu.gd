extends CanvasLayer
## Startbildschirm und Pausenmenü. Hält das Spiel an, solange es offen ist.

var title_l: Label
var text_l: Label
var go_b: Button
var reset_box: HBoxContainer
var start_screen := false   # Startbildschirm oder Pause
var has_save := false


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.03, 0.02, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(660, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#211913")
	sb.border_color = Color("#3d2f25")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(16)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 24
	sb.content_margin_bottom = 24
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)

	title_l = Label.new()
	title_l.add_theme_font_size_override("font_size", 46)
	title_l.add_theme_color_override("font_color", Color("#f2e7d9"))
	v.add_child(title_l)
	text_l = Label.new()
	text_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_l.custom_minimum_size = Vector2(600, 0)
	text_l.add_theme_font_size_override("font_size", 16)
	text_l.add_theme_color_override("font_color", Color("#d8cbbd"))
	v.add_child(text_l)

	var keys := GridContainer.new()
	keys.columns = 2
	keys.add_theme_constant_override("h_separation", 24)
	keys.add_theme_constant_override("v_separation", 4)
	for row in [
		["Linksklick", "Graben, im Rhythmus für den Takt"], ["F", "Leiter hoch oder runter"],
		["E", "Werkbank, Gespräche"], ["1 / 2", "Antworten im Gespräch"],
		["W A S D, Maus", "Laufen und umschauen"], ["M / Esc", "Ton an oder aus / Pause"],
	]:
		var k := Label.new()
		k.text = row[0]
		k.add_theme_color_override("font_color", Color("#ff8a3d"))
		keys.add_child(k)
		var d := Label.new()
		d.text = row[1]
		d.add_theme_color_override("font_color", Color("#d8cbbd"))
		keys.add_child(d)
	v.add_child(keys)

	go_b = Button.new()
	go_b.custom_minimum_size = Vector2(0, 52)
	go_b.add_theme_font_size_override("font_size", 22)
	go_b.pressed.connect(close)
	v.add_child(go_b)

	var sound := GridContainer.new()
	sound.columns = 2
	sound.add_theme_constant_override("h_separation", 24)
	sound.add_theme_constant_override("v_separation", 6)
	_add_volume(sound, "Musik", Music.BUS_MUSIC)
	_add_volume(sound, "Geräusche", Music.BUS_SFX)
	v.add_child(sound)

	var lang_b := Button.new()
	lang_b.text = "Sprache / Language: Deutsch"
	lang_b.custom_minimum_size = Vector2(0, 38)
	lang_b.pressed.connect(_toggle_lang)
	v.add_child(lang_b)

	reset_box = HBoxContainer.new()
	reset_box.add_theme_constant_override("separation", 10)
	v.add_child(reset_box)
	_reset_idle()


func _add_volume(parent: Control, text: String, bus: String) -> void:
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(110, 0)
	l.add_theme_color_override("font_color", Color("#d8cbbd"))
	parent.add_child(l)
	var s := HSlider.new()
	s.max_value = 1.0
	s.step = 0.05
	s.value = Music.volumes[bus]
	s.custom_minimum_size = Vector2(0, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(_on_volume.bind(bus))
	parent.add_child(s)


func _on_volume(value: float, bus: String) -> void:
	Music.set_volume(bus, value)
	if bus == Music.BUS_SFX:
		Sfx.play("pick")   # Hörprobe


func open_start(save_found: bool) -> void:
	start_screen = true
	has_save = save_found
	_show()


func open_pause() -> void:
	start_screen = false
	_show()


func _update_text() -> void:
	if not start_screen:
		title_l.text = "Pause"
		text_l.text = "Der Spielstand wird automatisch gespeichert."
		go_b.text = "WEITER"
		return
	title_l.text = "Ab durch die Mitte"
	if has_save:
		text_l.text = tr("Spielstand gefunden: %s tief, %s in der Kasse, %d von %d Seiten im Sammelbuch.") % [
			Game.fmt_depth(Game.depth), Game.fmt_eur(Game.eur), Game.book.size(), Game.FINDS.size()]
		go_b.text = "WEITERGRABEN"
	else:
		text_l.text = "Hinter dem Haus fängst du mit einer Kinderschaufel an. Ziel ist der Südpazifik, 12.738 km quer durch die Erde. Grab, bis der Eimer voll ist, kletter hoch, bevor die Lampe ausgeht, und rüste an der Werkbank auf."
		go_b.text = "LOSGRABEN"


## Feste Texte übersetzt Godot selbst, nur der Text mit Werten muss neu gesetzt werden.
func _toggle_lang() -> void:
	Lang.toggle()
	_update_text()


func _show() -> void:
	_update_text()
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


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


## „Neu anfangen" mit Sicherheitsabfrage
func _reset_idle() -> void:
	_clear_reset()
	var b := Button.new()
	b.text = "Neu anfangen"
	b.flat = true
	b.pressed.connect(_reset_confirm)
	reset_box.add_child(b)


func _reset_confirm() -> void:
	_clear_reset()
	var l := Label.new()
	l.text = "Loch zuschütten und alles verlieren?"
	l.add_theme_color_override("font_color", Color("#ff5d4f"))
	reset_box.add_child(l)
	var yes := Button.new()
	yes.text = "Ja, neu anfangen"
	yes.pressed.connect(_reset_do)
	reset_box.add_child(yes)
	var no := Button.new()
	no.text = "Abbrechen"
	no.pressed.connect(_reset_idle)
	reset_box.add_child(no)


func _reset_do() -> void:
	Music.save_volumes()
	Game.reset_game()
	get_tree().paused = false
	get_tree().reload_current_scene()


func _clear_reset() -> void:
	for c in reset_box.get_children():
		reset_box.remove_child(c)
		c.queue_free()
