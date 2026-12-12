extends Control
## Tiefenleiste: Querschnitt des Lochs mit Schichtfarben, Meilensteinen, Echolot-Ziel
## und der eigenen Position. Logarithmisch, damit sich auch die ersten Meter sichtbar bewegen.
## Die große Variante (big = true) steht als Tafel im Garten und zeigt dazu die ganze Erde.

var big := false
var player_depth := 0.0      # wo der Spieler gerade ist (0 = Garten)
var show_player := false

var _top := 0.0
var _bot := 0.0


func _y(d: float) -> float:
	var logmax := log(1.0 + Game.GAUGE_MAX)
	return _top + (_bot - _top) * log(1.0 + clampf(d, 0.0, Game.GAUGE_MAX)) / logmax


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var s := 1.6 if big else 1.0
	var w := size.x
	var h := size.y
	if big:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#1c1612"))
		draw_string(font, Vector2(24, 50), tr("DEIN LOCH"), HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color("#f2e7d9"))
		draw_string(font, Vector2(24, 92), Game.fmt_depth(Game.depth), HORIZONTAL_ALIGNMENT_LEFT, -1, 32, Color("#ff8a3d"))
	_top = 120.0 if big else 6.0
	_bot = h - (20.0 if big else 6.0)
	var cx := 30.0 if big else 6.0
	var cw := 40.0 if big else (22.0 if w < 100.0 else 14.0)
	var labels := big or w >= 100.0

	# Rasen, Schichten, ungegrabener Teil dunkel, das Loch
	draw_rect(Rect2(cx - 3 * s, _top - 4 * s, cw + 6 * s, 4 * s), Color("#4f7a35"))
	for i in Game.LAYERS.size():
		var a := Game.layer_from(i)
		if a >= Game.GAUGE_MAX:
			break
		var b := minf(float(Game.LAYERS[i]["to"]), Game.GAUGE_MAX)
		draw_rect(Rect2(cx, _y(a), cw, _y(b) - _y(a) + 0.5), Game.LAYERS[i]["base"])
	var yd := _y(Game.depth)
	draw_rect(Rect2(cx, yd, cw, _bot - yd), Color(0, 0, 0, 0.55))
	draw_rect(Rect2(cx + cw * 0.28, _top, cw * 0.44, yd - _top), Color("#0d0907"))

	# Meilensteine: erreichte grün abgehakt, das nächste orange
	var nm := Game.next_milestone()
	var last_y := -1000.0
	var fs := int(11 * s)
	for m in Game.MILESTONES:
		if not m.has("name"):
			continue
		var y := _y(float(m["d"]))
		var reached := Game.depth >= float(m["d"])
		var is_next: bool = not nm.is_empty() and nm["d"] == m["d"]
		var col := Color("#ff8a3d") if is_next else (Color("#a8d672") if reached else Color(0.95, 0.9, 0.85, 0.4))
		draw_rect(Rect2(cx + cw, y - 0.75 * s, 5 * s, 1.5 * s), col)
		if labels and (is_next or (y - last_y > 13 * s and absf(y - yd) > 12 * s)):
			draw_string(font, Vector2(cx + cw + 8 * s, y + 4 * s), tr(m["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
			last_y = y

	# Echolot-Ziel als blaue Raute
	if not Game.sonar.is_empty():
		var ys := _y(float(Game.sonar["d"]))
		var mx := cx + cw / 2.0
		draw_colored_polygon(PackedVector2Array([Vector2(mx, ys - 5 * s), Vector2(mx + 5 * s, ys), Vector2(mx, ys + 5 * s), Vector2(mx - 5 * s, ys)]), Color("#7fd0ff"))

	# Lochsohle mit Tiefe
	draw_rect(Rect2(cx - 3 * s, yd - 1.5 * s, cw + 6 * s, 3 * s), Color("#ff8a3d"))
	if labels:
		var t := Game.fmt_depth(Game.depth)
		var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, int(12 * s)).x + 8 * s
		var x := cx + cw + 6 * s
		draw_rect(Rect2(x, yd - 8 * s, tw, 16 * s), Color("#ff8a3d"))
		draw_string(font, Vector2(x + 4 * s, yd + 4 * s), t, HORIZONTAL_ALIGNMENT_LEFT, -1, int(12 * s), Color("#1d1007"))

	# Wo bist du gerade?
	if show_player:
		draw_circle(Vector2(cx + cw / 2.0, _y(player_depth)), 3.5 * s, Color.WHITE)

	if big:
		_draw_earth(font, w)


## Die ganze Erde: dein Loch ist darauf nur ein Punkt.
func _draw_earth(font: Font, w: float) -> void:
	var c := Vector2(420, 440)
	var r := 66.0
	for ring in [[0.0, "#6d5136"], [35.0, "#b4492c"], [660.0, "#8e2a20"], [2890.0, "#e98a2e"], [5150.0, "#f7d774"]]:
		draw_circle(c, r * (1.0 - float(ring[0]) / 6371.0), Color(ring[1]))
	draw_circle(c + Vector2(0, -r), 5.0, Color("#ff5d4f"))
	var pct := Game.depth / Game.EARTH_PATH * 100.0
	var right := w - 16.0
	_text_right(font, tr("Die ganze Erde"), right, 330, 17, Color("#a99686"))
	_text_right(font, tr("%s %% geschafft") % Game.fmt_num(pct, 6 if pct < 0.001 else 4), right, 355, 18, Color("#7fd0ff"))
	_text_right(font, tr("Noch %s km") % Game.fmt_num((Game.EARTH_PATH - Game.depth) / 1000.0), right, 530, 15, Color("#a99686"))


func _text_right(font: Font, t: String, right: float, y: float, fs: int, col: Color) -> void:
	var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2(right - tw, y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
