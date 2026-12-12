extends Control
## Tiefenleiste als Zollstock mit Schichtfarben, Meilensteinen, Echolot-Ziel und der
## eigenen Position. Logarithmisch, damit sich auch die ersten Meter sichtbar bewegen.
## Die große Variante (big = true) ist das gemalte Plakat im Garten und zeigt dazu die ganze Erde.

const Paper := preload("res://scripts/paper.gd")
const WOOD := Color("#eec25a")
const FOLDS := 6

var big := false
var player_depth := 0.0      # wo der Spieler gerade ist (0 = Garten)
var show_player := false

var _top := 0.0
var _bot := 0.0
var _from := 0.0   # Ausschnitt in m, hängt am Kapitel
var _to := 800.0


func _y(d: float) -> float:
	var span: float = _to - _from
	return _top + (_bot - _top) * log(1.0 + clampf(d - _from, 0.0, span)) / log(1.0 + span)


func _draw() -> void:
	_from = Game.ch["gauge"][0]
	_to = Game.ch["gauge"][1]
	var s := 1.7 if big else 1.0
	_top = 130.0 if big else 14.0
	_bot = size.y - (30.0 if big else 12.0)
	var cx := 46.0 if big else 150.0
	var cw := 24.0 * s
	if big:
		draw_rect(Rect2(Vector2.ZERO, size), Paper.PAPER)
		draw_string(Paper.FAT, Vector2(24, 52), tr("DAS LOCH"), HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Paper.RED)
		draw_string(Paper.HAND, Vector2(26, 92), tr("Stand: %s. Wird fortgesetzt.") % Game.fmt_depth(Game.depth), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Paper.INK)

	# Zollstock: Glieder leicht versetzt, gegrabener Teil in den Farben der Schichten
	var yd := _y(Game.depth)
	var h := (_bot - _top) / FOLDS
	for i in FOLDS:
		var x := cx + (3.0 if i % 2 == 0 else 0.0) * s
		var y := _top + i * h
		draw_rect(Rect2(x + 3, y + 3, cw, h + 8 * s), Color(0.08, 0.05, 0.02, 0.35))
		draw_rect(Rect2(x, y - 3 * s, cw, h + 8 * s), WOOD if i % 2 == 0 else WOOD.darkened(0.07))
	for i in Game.LAYERS.size():
		var a := Game.layer_from(i)
		if a >= minf(_to, Game.depth):
			break
		if float(Game.LAYERS[i]["to"]) <= _from:
			continue
		var b := minf(minf(float(Game.LAYERS[i]["to"]), _to), Game.depth)
		draw_rect(Rect2(cx + cw * 0.62, _y(a), cw * 0.42, _y(b) - _y(a) + 0.5), Game.LAYERS[i]["base"])
	for i in 61:
		var y := lerpf(_top, _bot, i / 60.0)
		draw_line(Vector2(cx + 3 * s, y), Vector2(cx + (14.0 if i % 5 == 0 else 8.0) * s, y), Paper.INK, 1.2 * s)
	for i in range(1, FOLDS):
		var c := Vector2(cx + cw * 0.5 + 1.5 * s, _top + i * h + 1)
		draw_circle(c, 5.0 * s, Color("#8b8f96"), true, -1.0, true)
		draw_circle(c, 1.8 * s, Color("#55504a"), true, -1.0, true)

	# Meilensteine auf Papierstreifen: erreichte mit Haken, das nächste in Rot
	var nm := Game.next_milestone()
	var last_y := -1000.0
	var fs := int(17 * s)
	for m in Game.MILESTONES:
		if not m.has("name") or float(m["d"]) < _from or float(m["d"]) > _to:
			continue
		var y := _y(float(m["d"]))
		var reached := Game.depth >= float(m["d"])
		var is_next: bool = not nm.is_empty() and nm["d"] == m["d"]
		if is_next and absf(y - yd) < 23 * s:
			y = yd + 23 * s   # Platz lassen für den Streifen mit der aktuellen Tiefe
		if is_next or (y - last_y > 21 * s and absf(y - yd) > 22 * s):
			_strip(y, tr(m["name"]), fs, Paper.RED if is_next else (Paper.INK if reached else Paper.FADED), Color("#fbf4e2") if reached or is_next else Color("#e0d6bf"), s, cx, cw, reached)
			last_y = y

	# Echolot-Ziel: Kreuz wie auf einer Schatzkarte
	if not Game.sonar.is_empty():
		var c := Vector2(cx + cw * 0.5, _y(float(Game.sonar["d"])))
		for dx in [-1.0, 1.0]:
			draw_line(c + Vector2(-6 * dx, -6) * s, c + Vector2(6 * dx, 6) * s, Paper.PEN, 3.0 * s, true)

	_strip(yd, Game.fmt_depth(Game.depth), int(18 * s), Color.WHITE, Paper.RED, s, cx, cw, false)

	# Wo bist du gerade? Ein kleines Männchen mit Helm
	if show_player:
		var c := Vector2(cx + cw + 10 * s, _y(player_depth))
		draw_circle(c, 6.0 * s, Paper.INK, true, -1.0, true)
		draw_circle(c, 4.6 * s, Color("#f0c9a0"), true, -1.0, true)
		draw_rect(Rect2(c + Vector2(-7, -6) * s, Vector2(14, 4) * s), Color("#f2b61f"))

	if big:
		_draw_earth()


## Beschrifteter Papierstreifen neben dem Zollstock (im HUD links davon, auf dem Plakat rechts).
func _strip(y: float, text: String, fs: int, col: Color, back: Color, s: float, cx: float, cw: float, tick: bool) -> void:
	var w := Paper.HAND.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + (30.0 if tick else 14.0) * s
	var x := cx + cw + 12 * s if big else cx - w - 8 * s
	var hh := fs * 0.62
	var tilt := sin(y) * 1.5
	var p := PackedVector2Array([Vector2(x, y - hh + tilt), Vector2(x + w, y - hh - tilt), Vector2(x + w - 2, y + hh - tilt), Vector2(x + 2, y + hh + tilt)])
	var sh := PackedVector2Array()
	for v in p:
		sh.append(v + Vector2(2, 3))
	draw_colored_polygon(sh, Color(0.08, 0.05, 0.02, 0.3))
	draw_colored_polygon(p, back)
	draw_string(Paper.HAND, Vector2(x + 7 * s, y + fs * 0.33), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	if tick:
		var q := Vector2(x + w - 17 * s, y)
		draw_polyline(PackedVector2Array([q, q + Vector2(4, 5) * s, q + Vector2(13, -9) * s]), Paper.GREEN, 2.4 * s, true)


## Die ganze Erde: dein Loch ist darauf nur ein Punkt.
func _draw_earth() -> void:
	var c := Vector2(410, 440)
	var r := 70.0
	for ring in [[0.0, "#6d8f4e"], [35.0, "#b4492c"], [660.0, "#8e2a20"], [2890.0, "#e98a2e"], [5150.0, "#f7d774"]]:
		var rr := r * (1.0 - float(ring[0]) / 6371.0)
		draw_circle(c + Vector2(2, 1), rr, Color(ring[1]), true, -1.0, true)
		draw_arc(c, rr, -1.4, TAU - 1.3, 40, Paper.INK, 2.2, true)
	draw_line(c + Vector2(26, -112), c + Vector2(4, -r - 6), Paper.RED, 3.0, true)
	draw_line(c + Vector2(4, -r - 6), c + Vector2(16, -r - 12), Paper.RED, 3.0, true)
	draw_line(c + Vector2(4, -r - 6), c + Vector2(6, -r - 20), Paper.RED, 3.0, true)
	var pct := Game.depth / Game.EARTH_PATH * 100.0
	_right(tr("wir sind hier"), 316, 26, Paper.RED)
	_right(tr("%s %% geschafft") % Game.fmt_num(pct, 6 if pct < 0.001 else 4), 538, 22, Paper.PEN)
	_right(tr("Noch %s km") % Game.fmt_num((Game.EARTH_PATH - Game.depth) / 1000.0), 258, 24, Paper.INK)


func _right(t: String, y: float, fs: int, col: Color) -> void:
	var w := Paper.HAND.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(Paper.HAND, Vector2(size.x - 16.0 - w, y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
