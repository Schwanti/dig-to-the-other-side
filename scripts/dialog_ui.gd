extends CanvasLayer
## Gesprächsfenster unten in der Mitte. E oder Klick: weiter. Taste 1 oder 2: antworten.

signal finished(enc_id: String)

var active := false
var enc_data: Dictionary = {}
var lines: Array = []
var idx := 0
var stage := "lines"     # lines, choose, reply

var panel: PanelContainer
var who_l: Label
var text_l: Label
var choice_box: VBoxContainer
var hint_l: Label


func _ready() -> void:
	layer = 5
	panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#211913")
	sb.border_color = Color("#f2c14e")
	sb.border_width_top = 3
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(620, 0)
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	who_l = Label.new()
	who_l.add_theme_font_size_override("font_size", 14)
	who_l.add_theme_color_override("font_color", Color("#f2c14e"))
	v.add_child(who_l)
	text_l = Label.new()
	text_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_l.custom_minimum_size = Vector2(584, 0)
	text_l.add_theme_font_size_override("font_size", 18)
	text_l.add_theme_color_override("font_color", Color("#f2e7d9"))
	v.add_child(text_l)
	choice_box = VBoxContainer.new()
	choice_box.add_theme_constant_override("separation", 6)
	v.add_child(choice_box)
	hint_l = Label.new()
	hint_l.add_theme_font_size_override("font_size", 12)
	hint_l.add_theme_color_override("font_color", Color("#a99686"))
	v.add_child(hint_l)
	visible = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and active:
		_render()


func start(e: Dictionary) -> void:
	enc_data = e
	lines = Game.enc_lines(e["id"])
	idx = 0
	stage = "lines"
	active = true
	visible = true
	Sfx.play("card")
	_render()


func advance() -> void:
	if not active or stage == "choose":
		return
	Sfx.play("blip", randf_range(0.95, 1.1), -4.0)
	idx += 1
	if idx < lines.size():
		_render()
		return
	if stage == "lines" and enc_data.has("choices"):
		stage = "choose"
		_render()
		return
	_finish()


func choose(i: int) -> void:
	if not active or stage != "choose":
		return
	var choices: Array = enc_data["choices"]
	if i < 0 or i >= choices.size():
		return
	var need: Array = enc_data.get("need", [])
	if i < need.size() and Game.eur < float(need[i]):
		Game.toast.emit("Dafür reicht das Geld nicht.", "warn")
		return
	Game.enc_apply(enc_data["id"], i)
	var reply := Game.enc_reply(enc_data["id"], i)
	if reply.is_empty():
		_finish()
		return
	lines = reply
	idx = 0
	stage = "reply"
	_render()


func _finish() -> void:
	var id: String = enc_data["id"]
	Game.enc[id] = true
	if not enc_data.has("choices"):
		Game.enc_apply(id, -1)
	active = false
	visible = false
	Game.save_game()
	finished.emit(id)


func _render() -> void:
	who_l.text = Game.NPCS[enc_data["npc"]]["name"]
	for c in choice_box.get_children():
		choice_box.remove_child(c)
		c.queue_free()
	if stage == "choose":
		text_l.text = lines[lines.size() - 1]
		var choices: Array = enc_data["choices"]
		for i in choices.size():
			var b := Button.new()
			b.text = "%d   %s" % [i + 1, tr(choices[i])]
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.custom_minimum_size = Vector2(0, 38)
			b.pressed.connect(choose.bind(i))
			choice_box.add_child(b)
		hint_l.text = "Wähle mit Taste 1 oder 2."
	else:
		text_l.text = lines[idx]
		hint_l.text = "E oder Klick: weiter"
	panel.reset_size()


func _process(_delta: float) -> void:
	if not visible:
		return
	var vp := get_viewport().get_visible_rect().size
	panel.position = Vector2((vp.x - panel.size.x) / 2.0, vp.y - panel.size.y - 70.0)


func _unhandled_input(event: InputEvent) -> void:
	if not active or not (event is InputEventKey) or not event.is_pressed():
		return
	var key := (event as InputEventKey).physical_keycode
	if key == KEY_1 or key == KEY_KP_1:
		choose(0)
		get_viewport().set_input_as_handled()
	elif key == KEY_2 or key == KEY_KP_2:
		choose(1)
		get_viewport().set_input_as_handled()
