extends CanvasLayer
## Werkbank: links der Prospekt vom Baumarkt (Ausrüstung kaufen), rechts das Sammelalbum.
## Öffnet sich mit E in der Nähe der Werkbank.

signal closed
signal capsule_chosen      # Kapitel 2 kaufen, main.gd baut dann um
signal move_chosen         # Bohrlager verlegen

const Paper := preload("res://scripts/paper.gd")
const Doodle := preload("res://scripts/doodle.gd")
const CARD := Vector2(346, 132)

var sheet: HBoxContainer
var grid: GridContainer
var money_l: Label
var shop_l: Label
var shop_sub_l: Label
var close_b: Button
var book_title: Label
var book_grid: GridContainer
var fact_l: Label
var tabs: HBoxContainer
var page := -1            # Seite im Album, -1 = die des Kapitels
var crew_box: VBoxContainer
const CREW_PAGE := 2      # der Aushang mit den Trupps


func _ready() -> void:
	layer = 10
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.1, 0.07, 0.04, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	sheet = HBoxContainer.new()
	sheet.add_theme_constant_override("separation", 14)
	add_child(sheet)

	# Prospekt
	var v := _page("papier", Color("#fdf3cf"))
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	v.add_child(head)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override("separation", -4)
	head.add_child(names)
	shop_l = Paper.label(names, "", 30, Paper.RED, Paper.FAT)
	shop_sub_l = Paper.label(names, "", 20)
	var purse := VBoxContainer.new()
	purse.add_theme_constant_override("separation", -4)
	head.add_child(purse)
	Paper.label(purse, "In deiner Kasse:", 17, Paper.FADED)
	money_l = Paper.label(purse, "", 28, Paper.GREEN, Paper.FAT)
	grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	Paper.label(v, "Preise inkl. MwSt. Umtausch nur mit Kassenbon und sauberen Schuhen.", 15, Paper.FADED)

	# Album
	var b := _page("papier", Color("#dfe7dc"))
	book_title = Paper.label(b, "", 24, Paper.INK, Paper.FAT)
	tabs = HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	b.add_child(tabs)
	book_grid = GridContainer.new()
	book_grid.columns = 3
	book_grid.add_theme_constant_override("h_separation", 8)
	book_grid.add_theme_constant_override("v_separation", 8)
	b.add_child(book_grid)
	crew_box = VBoxContainer.new()
	crew_box.add_theme_constant_override("separation", 5)
	b.add_child(crew_box)
	fact_l = Paper.wrap(Paper.label(b, "", 19, Paper.PEN), 396)
	fact_l.custom_minimum_size.y = 54
	close_b = Paper.button(b, "", 20, "knopf", null, Paper.FAT)
	close_b.custom_minimum_size = Vector2(0, 54)
	close_b.pressed.connect(close_ui)


func _page(kind: String, fill: Color) -> VBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Paper.box(kind, 22.0, fill))
	sheet.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	return v


func _process(_delta: float) -> void:
	if visible:
		Paper.fit(sheet)


func open() -> void:
	visible = true
	page = CREW_PAGE if Game.teams_waiting() > 0 else Game.chapter
	Game.capture_mouse(false)
	Sfx.play("card")
	_rebuild()


func close_ui() -> void:
	visible = false
	Game.capture_mouse(true)
	closed.emit()


func _clear(box: Node) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


func _rebuild() -> void:
	_clear(grid)
	_rebuild_book()
	shop_l.text = Game.ch["texts"]["shop"]
	shop_sub_l.text = Game.ch["texts"]["shop_sub"]
	close_b.text = Game.ch["texts"]["shop_close"]
	money_l.text = Game.fmt_eur(Game.eur)
	for k in Game.TRACKS.keys():
		var T: Dictionary = Game.TRACKS[k]
		var n := Game.next_tier(k)
		if n.is_empty():
			var cur: Dictionary = T["tiers"][Game.lv[k]]
			_card("%s%d" % [k, Game.lv[k]], cur["name"], "Hast du. Besser wird es nicht.", "", -1.0, Callable())
		else:
			_card("%s%d" % [k, Game.lv[k] + 1], n["name"], n["ad"], tr(T["unit"]) % Game.fmt_num(float(n["v"]), 0 if fmod(float(n["v"]), 1.0) == 0.0 else 1) + ((", " + tr("Kolonne ×%s") % Game.fmt_num(float(n["crew"]), 2)) if n.has("crew") else ""), float(n["cost"]), _buy.bind(k))
	# Helfer: mehrfach kaufbar, jeder weitere wird teurer
	for h in Game.HELPERS:
		if not Game.unlocked(h):
			continue
		var have := tr("Schon dabei: %d") % Game.n[h["id"]]
		var at := Game.next_double(h)
		if at > 0:
			have = tr("%d dabei, ×2 ab %d") % [Game.n[h["id"]], at]
		_card(h["id"], h["name"], h["desc"], have, Game.helper_cost(h), _buy_helper.bind(h))
	for e in Game.EXTRAS:
		if not Game.unlocked(e):
			continue
		var has := Game.ex.has(e["id"])
		_card(e["id"], e["name"], e.get("have", "Läuft. Riecht man bis zum Gartenzaun.") if has else e["desc"], "", -1.0 if has else float(e["cost"]), _buy_extra.bind(e))
	if Game.in_capsule() and not Game.ex.has("boss"):
		var far := Game.move_way() >= Game.MOVE_MIN
		_card("lager", "Lager verlegen", "Wir packen ein. Die Tassen bitte einzeln.",
			tr("%s tiefer") % Game.fmt_len(Game.move_way()) if far else "Lohnt sich ab 20 m Abstand.", Game.move_cost(), move_chosen.emit, not far)
	elif not Game.in_capsule() and Game.depth >= 400.0:
		# Das Ziel des Kapitels liegt schon im Prospekt, bevor man es kaufen kann
		var missing := Game.capsule_missing()
		_card("kapsel", "Förderkapsel", "Samt Bohrlager und Aufzug in den Garten.", missing, Game.CAPSULE_COST, capsule_chosen.emit, missing != "")
		return
	if grid.get_child_count() < 11:
		_card("kiesel", "Sand, gebraucht", "1 kg, aus erster Hand. Leider nur bis gestern im Angebot.", "", -2.0, Callable())
	grid.columns = 3 if grid.get_child_count() > 10 else 2


## Ein Angebot. cost: -1 = schon gekauft, -2 = ausverkauft.
func _card(icon: String, title: String, ad: String, effect: String, cost: float, buy: Callable, locked := false) -> void:
	var can := cost >= 0.0 and Game.eur >= cost and not locked
	var b := Paper.button(grid, "", 18, "stift")
	b.custom_minimum_size = CARD
	b.disabled = not can
	if can:
		b.pressed.connect(buy)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10)
	b.add_child(m)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	m.add_child(h)
	Doodle.make(icon, 78, h)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", -1)
	h.add_child(v)
	Paper.label(v, title, 17, Paper.INK, Paper.FAT)
	Paper.wrap(Paper.label(v, ad, 17, Color("#55493a")), 156 if cost >= 0.0 else 226).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if effect != "":
		Paper.label(v, effect, 18, Paper.PEN)

	if cost >= 0.0:
		# Preisstern unten rechts
		var star := Doodle.make("stern", 88, b)
		star.tone = Color("#f2c21f") if can else Color("#c9bfa8")
		star.set_deferred("size", Vector2(88, 88))
		star.position = CARD - Vector2(92, 98)
		var price := Game.fmt_eur(cost)
		var pl := Paper.label(star, price, 19 if price.length() < 6 else (16 if price.length() < 8 else 12), Paper.RED if can else Color("#6b6050"), Paper.FAT)
		pl.custom_minimum_size = Vector2(88, 88)
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		pl.pivot_offset = Vector2(44, 44)
		pl.rotation = -0.14
	elif cost < -1.5:
		var sold := Paper.label(b, "AUSVERKAUFT", 20, Paper.RED, Paper.FAT)
		sold.position = Vector2(140, 88)
		sold.rotation = -0.1
	for c in b.find_children("*", "Control", true, false):
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE


## Sammelalbum: eingeklebte Bilder mit Anzahl, fehlende als blasser Umriss.
func _rebuild_book() -> void:
	_clear(book_grid)
	_clear(crew_box)
	crew_box.visible = page == CREW_PAGE
	book_grid.visible = not crew_box.visible
	book_title.text = tr("Mein Album, %d von %d") % [Game.book.size(), Game.album_size()]
	fact_l.text = "Zeig mit der Maus auf ein Bild."
	# Die zweite Seite gibt es, sobald man im zweiten Kapitel ist
	_clear(tabs)
	tabs.visible = Game.chapter > 0
	if tabs.visible:
		for p in 2:
			var t := Paper.button(tabs, tr(["Garten, %d", "Tiefe, %d"][p]) % Game.book_count(p), 17)
			t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			t.modulate = Color.WHITE if p == page else Color(0.78, 0.8, 0.76)
			t.pressed.connect(_turn.bind(p))
		var wait := Game.teams_waiting()
		var c := Paper.button(tabs, tr("Trupps, %d offen") % wait if wait > 0 else "Trupps", 17)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.modulate = Color.WHITE if page == CREW_PAGE else Color(0.78, 0.8, 0.76)
		c.pressed.connect(_turn.bind(CREW_PAGE))
	if page == CREW_PAGE:
		_rebuild_crew()
		return
	var i := 0
	for F in Game.FINDS:
		i += 1
		if tabs.visible and int(F.get("ch", 0)) != page or not tabs.visible and F.has("ch"):
			continue
		var rarity: Dictionary = Game.RARITY[F["r"]]
		var has := Game.book.has(F["id"])
		_sticker(F["id"], tr(F["name"]) if has else tr("Nr. %d fehlt") % i, int(Game.book.get(F["id"], 0)), rarity["color"],
			F["fact"] if has else tr("Seltenheit: %s. Liegt irgendwo da unten.") % tr(rarity["name"]))
	if Game.flag("ringFound") and page == 0:
		_sticker("ring", tr("Krügers Ring"), 1, Color("#ffcf3f"), "Wieder am richtigen Finger. Das Bild durftest du behalten." if Game.flag("ringGiven") else "Gehört dir nicht. Bring ihn rüber.")


## Aushang: je Helfergruppe drei Entscheidungen. Was gewählt ist, hat ein Kreuz.
func _rebuild_crew() -> void:
	book_title.text = "Wer macht was?"
	fact_l.text = tr("Die erste Wahl ist frei. Umschulen kostet %s.") % Game.fmt_eur(Game.retrain_cost())
	for h in Game.HELPERS:
		var pairs := Game.team_pairs(h["id"])
		if pairs.is_empty() or not Game.unlocked(h):
			continue
		Paper.label(crew_box, tr("%s, %d dabei") % [tr(h["name"]), Game.n[h["id"]]], 18, Paper.INK, Paper.FAT)
		for i in pairs.size():
			if not Game.team_open(h, i):
				Paper.label(crew_box, tr("Nächste Entscheidung ab %d") % int(h["double"][i]), 17, Paper.FADED)
				break
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			crew_box.add_child(row)
			var now := int(Game.teams.get(h["id"] + str(i), -1))
			for k in 2:
				_team_button(row, h, i, k, now)


func _team_button(row: Control, h: Dictionary, i: int, k: int, now: int) -> void:
	var team: Dictionary = Game.team_pairs(h["id"])[i][k]
	var b := Paper.button(row, "", 17, "stift", Color("#ffe58a") if now == k else null)
	b.custom_minimum_size = Vector2(194, 58)
	b.disabled = now >= 0 and now != k and Game.eur < Game.retrain_cost()
	b.modulate = Color(0.8, 0.8, 0.78) if now >= 0 and now != k else Color.WHITE
	b.pressed.connect(func():
		if Game.pick_team(h, i, k):
			Sfx.play("stamp")
			_rebuild())
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 10
	v.offset_top = 5
	v.offset_right = -6
	v.add_theme_constant_override("separation", -3)
	b.add_child(v)
	Paper.label(v, ("x  " if now == k else "") + tr(team["name"]), 16, Paper.RED if now == k else Paper.INK, Paper.FAT)
	Paper.wrap(Paper.label(v, team["desc"], 16, Color("#55493a")), 176)
	for c in b.find_children("*", "Control", true, false):
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE


func _turn(p: int) -> void:
	page = p
	Sfx.play("card")
	_rebuild_book()


func _sticker(icon: String, title: String, count: int, color: Color, fact: String) -> void:
	var cell := PanelContainer.new()
	cell.custom_minimum_size = Vector2(126, 118)
	var sb := Paper.box("papier", 6.0, color.lerp(Color("#fffdf6"), 0.72) if count > 0 else Color("#d2dbcf"))
	sb.shadow = count > 0
	cell.add_theme_stylebox_override("panel", sb)
	book_grid.add_child(cell)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	cell.add_child(v)
	var d := Doodle.make(icon, 66, v)
	d.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	d.ghost = count == 0
	d.rotation = 0.05 if book_grid.get_child_count() % 2 == 0 else -0.04
	var l := Paper.label(v, title + (" ×%d" % count if count > 1 else ""), 15, Paper.INK if count > 0 else Paper.FADED)
	Paper.wrap(l, 112).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.mouse_entered.connect(func(): fact_l.text = fact)
	for c in [v, l]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _buy_helper(h: Dictionary) -> void:
	var before := Game.teams_waiting()
	if Game.buy_helper(h):
		if Game.teams_waiting() > before:
			page = CREW_PAGE   # gerade ist eine Entscheidung dazugekommen
		_rebuild()


func _buy_extra(e: Dictionary) -> void:
	if Game.buy_extra(e):
		_rebuild()


func _buy(k: String) -> void:
	if Game.buy(k):
		_rebuild()


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("use") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		close_ui()
