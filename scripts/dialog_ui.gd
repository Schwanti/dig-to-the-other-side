extends CanvasLayer
## Gesprächsfenster unten in der Mitte. E oder Klick: weiter. Taste 1 oder 2: antworten.

signal finished(enc_id: String)

var active := false
var enc_data: Dictionary = {}
var lines: Array = []
var idx := 0
var stage := "lines"     # lines, choose, reply

const Paper := preload("res://scripts/paper.gd")
const Doodle := preload("res://scripts/doodle.gd")

var panel: HBoxContainer
var face: Control
var who_l: Label
var text_l: Label
var choice_box: VBoxContainer
var hint_l: Label


## Links ein gekritzeltes Porträt, rechts der Zettel mit dem Gesagten.
func _ready() -> void:
	layer = 5
	panel = HBoxContainer.new()
	panel.add_theme_constant_override("separation", 12)
	add_child(panel)
	var photo := PanelContainer.new()
	photo.add_theme_stylebox_override("panel", Paper.box("karte", 14.0))
	photo.size_flags_vertical = Control.SIZE_SHRINK_END
	panel.add_child(photo)
	face = Doodle.make("kruger", 140, photo)
	face.weight = 3.0
	var sheet := PanelContainer.new()
	var sb := Paper.box("papier", 20.0)
	sb.tape = true
	sheet.add_theme_stylebox_override("panel", sb)
	panel.add_child(sheet)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	sheet.add_child(v)
	who_l = Paper.label(v, "", 19, Paper.RED, Paper.FAT)
	text_l = Paper.wrap(Paper.label(v, "", 27), 600)
	choice_box = VBoxContainer.new()
	choice_box.add_theme_constant_override("separation", 8)
	v.add_child(choice_box)
	hint_l = Paper.label(v, "", 17, Paper.FADED)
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
	face.kind = Game.NPCS[enc_data["npc"]].get("face", enc_data["npc"])
	face.pivot_offset = face.size / 2.0
	face.rotation = 0.05 if idx % 2 == 0 else -0.05   # wackelt bei jedem Satz ein bisschen
	for c in choice_box.get_children():
		choice_box.remove_child(c)
		c.queue_free()
	if stage == "choose":
		text_l.text = lines[lines.size() - 1]
		var choices: Array = enc_data["choices"]
		for i in choices.size():
			var b := Paper.button(choice_box, "%d   %s" % [i + 1, tr(choices[i])], 22)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.pressed.connect(choose.bind(i))
		hint_l.text = "Wähle mit Taste 1 oder 2."
	else:
		text_l.text = lines[idx]
		hint_l.text = "E oder Klick: weiter"
	panel.reset_size()


func _process(_delta: float) -> void:
	if not visible:
		return
	var vp := get_viewport().get_visible_rect().size
	panel.position = Vector2((vp.x - panel.size.x) / 2.0, vp.y - panel.size.y - 60.0)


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
