extends Control
## Kleine Kritzelzeichnungen für HUD, Prospekt, Sammelalbum und Gespräche.
## Jede Zeichnung ist eine Liste von Strichen in einem Feld von 100 × 100:
##   P#farbe x,y x,y …   Fläche mit geraden Kanten      p#farbe …  Fläche mit runden Kanten
##   L x,y x,y …         gerader Strich                  l …        geschwungener Strich
##   C#farbe x,y,r       Kreis                           D x,y,r    ausgemalter Punkt
## Die Farbe sitzt absichtlich etwas neben der Linie, wie bei billigem Druck.

const INK := Color("#2b2a33")
const ART := {
	# HUD
	"schwein": "p#f0a3a0 20,50 34,32 62,30 82,44 84,60 70,74 34,74 22,64|P#f0a3a0 34,72 34,86 44,86 44,74|P#f0a3a0 62,74 62,86 72,86 72,72|C#e88a88 18,56,9|D 15,55,1.6|D 21,55,1.6|D 33,48,2.4|P#e88a88 38,34 34,20 50,31|L 50,30 64,30|l 84,50 93,46 90,56 96,54",
	"ring": "C#f2b61f 50,60,26|C#f4ecd8 50,60,18|P#bfe6f5 40,34 46,22 56,22 61,34 50,42",
	# Fundstücke
	"kiesel": "p#b3aca0 18,62 28,38 54,30 80,44 84,64 62,78 32,76|l 34,50 44,44 54,46|l 58,64 68,62",
	"scherbe": "P#9fd3b4 28,80 22,36 46,18 60,42 80,50 62,78|L 38,66 42,40|L 48,66 50,52",
	"muenze": "C#c9924a 50,50,32|C#dba75e 50,50,25|L 44,38 52,34 52,66|L 43,66 61,66",
	"hufeisen": "p#8b8f96 30,82 18,58 24,28 50,14 76,28 82,58 70,82 60,78 66,56 62,38 50,30 38,38 34,56 40,78|D 27,52,2.2|D 32,32,2.2|D 50,22,2.2|D 68,32,2.2|D 73,52,2.2",
	"achat": "p#b5573c 18,56 28,28 58,20 82,42 78,72 48,82 24,74|p#e0956b 28,54 36,36 58,30 72,46 68,64 48,72 32,66|p#f4d9c0 40,52 46,42 58,42 62,52 56,60 46,60",
	"haizahn": "P#efe9d8 50,86 34,50 26,28 50,36 74,28 66,50|P#8d7a66 24,30 22,16 50,24 78,16 76,30 50,38",
	"ammonit": "p#c48a57 50,14 78,24 86,52 74,78 46,86 20,72 14,44 26,22|l 50,50 56,46 58,54 48,60 38,52 42,38 60,34 72,48 66,68 46,74 26,60 26,38 42,22 66,22|L 72,28 64,36|L 82,52 72,52|L 72,74 64,66|L 44,84 45,74|L 20,68 29,62",
	"kristall": "P#b9dff0 38,84 30,44 42,18 54,44 52,84|P#d9eff8 54,84 56,50 68,34 78,52 70,84|P#9ccbe2 22,84 18,62 28,52 36,66 36,84|L 42,20 42,82|L 68,36 64,82",
	"gold": "p#f2b61f 18,60 30,36 52,40 62,24 80,36 84,62 64,78 34,78|l 34,52 44,50|l 60,42 70,42|L 88,18 88,30|L 82,24 94,24",
	"dino": "p#f0e8d2 14,42 22,30 32,36 34,44 66,52 74,44 86,48 84,60 90,70 78,78 70,66 34,58 26,64 16,58 22,50",
	# Werkzeug
	"tool0": "P#f2c23a 46,10 54,10 55,50 45,50|P#d8402c 30,46 70,46 68,76 50,92 32,76|L 40,10 60,10|l 42,58 42,72",
	"tool1": "P#a0763f 46,18 54,18 55,56 45,56|P#9aa4ab 32,54 68,54 64,80 50,92 36,80|P#a0763f 34,8 66,8 60,20 40,20",
	"tool2": "P#a0763f 46,20 55,20 58,92 48,92|p#8b8f96 10,40 30,20 50,14 72,20 92,42 70,32 50,28 30,32",
	"tool3": "P#f2b61f 36,24 64,24 62,60 38,60|L 18,24 82,24|L 18,16 18,32|L 82,16 82,32|P#8b8f96 46,60 54,60 52,94 48,94|L 12,80 24,84|L 88,80 76,84|L 16,92 28,92|L 84,92 72,92",
	# Behälter
	"cap0": "P#3c8dde 24,40 76,40 68,86 32,86|l 24,40 34,12 66,12 76,40|C#f8f1de 50,62,10|D 47,60,1.5|D 53,60,1.5|l 46,65 50,68 54,65",
	"cap1": "P#b4bcc2 22,38 78,38 68,86 32,86|l 22,38 36,14 64,14 78,38|L 28,56 73,56|L 30,70 70,70",
	"cap2": "P#4a8a52 22,36 80,36 66,66 36,66|C#55504a 30,80,10|L 66,62 96,42|L 62,66 72,88|p#7a5436 28,36 44,20 62,22 74,36",
	"cap3": "P#e8e2d0 20,30 80,30 84,86 16,86|L 20,30 30,10|L 80,30 70,10|L 30,50 70,50|L 34,60 66,60|p#7a5436 24,30 46,16 76,30",
	"cap4": "P#f2b61f 24,30 76,30 76,88 24,88|L 50,30 50,4|L 24,30 50,12 76,30|L 24,58 76,58|L 42,30 42,88|L 58,30 58,88",
	# Lampen
	"lamp0": "P#d8402c 12,44 52,44 52,62 12,62|P#8b8f96 52,44 68,34 68,72 52,62|P#fbe98a 72,36 96,22 96,84 72,70|L 26,44 34,44",
	"lamp1": "l 14,64 22,26 50,14 78,26 86,64|P#55504a 36,34 64,34 64,58 36,58|C#fbe98a 50,46,9|L 50,64 50,80|L 34,64 24,78|L 66,64 76,78",
	"lamp2": "P#8a5a32 34,30 66,30 70,86 30,86|P#fbe98a 40,42 60,42 62,74 38,74|l 38,30 40,10 60,10 62,30|L 50,42 50,74",
	"lamp3": "P#f2b61f 22,26 78,26 78,62 22,62|P#fffbe0 30,32 70,32 70,56 30,56|L 34,62 24,90|L 66,62 76,90|L 18,12 26,20|L 50,6 50,16|L 82,12 74,20",
	# Aufstieg
	"climb0": "L 32,6 28,94|L 68,6 72,94|L 31,20 69,20|L 30,38 70,38|L 30,56 70,56|L 29,74 71,74|L 34,38 40,46",
	"climb1": "p#c98d4e 30,90 26,52 18,38 26,34 36,46 36,14 46,14 48,40 52,10 62,12 60,42 70,20 78,26 70,56 68,90|L 30,76 68,76",
	"climb2": "C#8b8f96 50,40,24|C#d8402c 50,40,8|L 74,40 90,40 90,26|L 34,58 34,94|P#8b8f96 28,84 40,84 34,96|L 14,70 26,64",
	"climb3": "P#d8402c 30,40 70,40 70,86 30,86|L 22,4 22,96|L 78,4 78,96|L 22,20 78,36|L 22,36 78,20|P#f8f1de 38,50 62,50 62,72 38,72",
	# Helfer und Extras
	"mole": "p#5a4438 14,76 24,44 50,32 78,46 88,76|C#e79aa0 50,60,7|C#f8f1de 38,50,8|C#f8f1de 62,50,8|D 39,51,2.5|D 61,51,2.5|L 46,50 54,50|P#e7b0a0 12,78 20,68 30,80|P#e7b0a0 88,78 80,68 70,80",
	"kid": "C#f0c9a0 50,40,20|p#3c8dde 30,34 34,16 66,16 70,34|L 66,32 84,34|D 43,42,2|D 57,42,2|l 42,50 50,55 58,50|P#e0533d 34,62 66,62 70,92 30,92|L 46,54 48,57",
	"coffee": "P#d8402c 26,12 76,12 76,30 40,30 40,70 76,70 76,88 26,88|P#5a3a24 46,48 68,48 66,68 48,68|L 46,40 68,40 68,48|l 52,38 50,32|l 76,52 84,56 68,62",
	"leer": "l 26,60 40,52 60,52 74,60|D 38,40,3|D 62,40,3",
	# Porträts
	"kruger": "C#e8c4a0 50,52,27|P#6b5338 22,36 78,36 70,28 66,14 34,14 30,28|C#e3a888 50,56,7|p#d9d6cc 34,66 50,62 66,66 60,72 50,68 40,72|D 40,48,2.2|D 60,48,2.2|L 34,42 44,44|L 66,42 56,44|P#b9a27e 22,96 34,80 66,80 78,96",
	"post": "C#c99772 50,52,26|P#2e3d63 24,38 28,20 72,20 76,38|P#2e3d63 22,38 78,38 70,44 30,44|C#b98058 50,57,5|D 40,52,2.2|D 60,52,2.2|l 40,66 50,71 60,66|P#f2c14e 22,96 34,79 66,79 78,96|l 25,44 20,62 26,74|l 75,44 80,62 74,74",
	"geo": "C#f0cfae 50,54,26|p#f4f4f0 20,42 28,18 50,10 72,18 80,42|C#e8f2f5 39,52,9|C#e8f2f5 61,52,9|L 48,52 52,52|D 39,52,2.2|D 61,52,2.2|C#e0b592 50,62,4|l 42,70 50,73 58,69|P#3f6b4a 22,97 34,81 66,81 78,97",
	"amt": "C#e3b894 50,50,27|l 24,42 34,24 50,28|l 40,26 60,22 75,40|P#f8f1de 30,44 47,44 47,56 30,56|P#f8f1de 53,44 70,44 70,56 53,56|L 47,48 53,48|D 39,50,2|D 61,50,2|C#d49f7c 50,60,5|L 41,70 59,70|P#6b7078 22,97 34,79 66,79 78,97|P#c8321f 47,80 53,80 55,95 50,98 45,95",
	"press": "p#2a1a12 20,70 20,30 50,12 80,30 80,70 70,74 30,74|C#c9946b 50,52,22|D 42,50,2.4|D 58,50,2.4|L 37,44 46,42|L 63,44 54,42|C#b87f55 50,57,4|p#c8321f 41,64 50,62 59,64 50,70|P#c0392b 22,97 34,80 66,80 78,97|P#55504a 62,78 90,78 90,96 62,96|C#b9dff0 76,87,6",
}

var kind := "":
	set(v):
		kind = v
		queue_redraw()
var value := 1.0:            # Füllstand für "eimer", "batterie" und "balken"
	set(v):
		if absf(v - value) > 0.004 or (v != value and (v <= 0.0 or v >= 1.0)):
			value = v
			queue_redraw()
var tone := Color("#7a5436"):
	set(v):
		if v != tone:
			tone = v
			queue_redraw()
var ghost := false            # nur blasser Umriss, für fehlende Stücke
var weight := 2.2


static func make(k: String, s: float, parent: Node = null) -> Control:
	var d = load("res://scripts/doodle.gd").new()
	d.kind = k
	d.custom_minimum_size = Vector2(s, s)
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if parent != null:
		parent.add_child(d)
	return d


func _draw() -> void:
	var s := minf(size.x, size.y) / 100.0
	match kind:
		"balken":
			_bar()
			return
		"eimer":
			var t := 84.0 - 44.0 * clampf(value, 0.0, 1.0)
			_stroke("P#e9e2d2 22,38 78,38 68,86 32,86", s)
			if value > 0.01:
				var w := lerpf(18.0, 27.0, (84.0 - t) / 44.0)
				_fill(PackedVector2Array([Vector2(50 - w, t), Vector2(50 - w * 0.4, t - 4), Vector2(50 + w * 0.5, t - 3), Vector2(50 + w, t), Vector2(67, 84), Vector2(33, 84)]), tone, s)
			_stroke("L 22,38 32,86 68,86 78,38 22,38", s)
			_stroke("l 22,38 36,14 64,14 78,38", s)
			return
		"batterie":
			_stroke("P#e9e2d2 12,32 82,32 82,70 12,70", s)
			var cells := ceili(clampf(value, 0.0, 1.0) * 4.0)
			for i in cells:
				var x := 17.0 + i * 16.0
				_fill(PackedVector2Array([Vector2(x, 38), Vector2(x + 12, 37), Vector2(x + 11, 65), Vector2(x + 1, 64)]), tone, s)
			_stroke("P#8b8f96 82,44 90,44 90,58 82,58", s)
			return
		"stern":
			# Preisstern aus dem Prospekt
			var p := PackedVector2Array()
			for i in 28:
				var r := 49.0 if i % 2 == 0 else 40.0
				p.append(Vector2(50, 50) + Vector2.from_angle(i * TAU / 28.0 + 0.1) * r)
			_fill(p, tone, s)
			return
	for part in str(ART.get(kind, "")).split("|", false):
		_stroke(part, s)


## Balken, mit dem Stift umrandet und schraffiert ausgemalt.
func _bar() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(1, 1, w - 2, h - 2), Color(1, 1, 1, 0.45))
	var end := (w - 4.0) * clampf(value, 0.0, 1.0)
	if end > 2.0:
		draw_rect(Rect2(2, 3, end, h - 5), Color(tone, 0.55))
		var x := 4.0
		while x < end:
			draw_line(Vector2(x, h - 3), Vector2(minf(x + 6.0, end + 1.0), 3), tone, 2.0, true)
			x += 5.0
	draw_polyline(PackedVector2Array([Vector2(1, 2), Vector2(w * 0.4, 1), Vector2(w - 2, 2), Vector2(w - 1, h - 2), Vector2(w * 0.6, h - 1), Vector2(2, h - 2), Vector2(1, 1)]), INK, 1.8, true)


func _fill(p: PackedVector2Array, c: Color, s: float) -> void:
	if ghost:
		return
	var q := PackedVector2Array()
	for v in p:
		q.append((v + Vector2(2.0, 1.6)) * s)
	draw_colored_polygon(q, c)


func _stroke(part: String, s: float) -> void:
	var bits := part.split(" ", false)
	var op := bits[0].left(1)
	var col := Color(bits[0].substr(1)) if bits[0].length() > 1 else Color.WHITE
	var line := Color(INK, 0.22) if ghost else INK
	if op in ["C", "D"]:
		var v := bits[1].split(",")
		var c := Vector2(float(v[0]), float(v[1]))
		var r := float(v[2])
		if op == "D":
			draw_circle(c * s, r * s, line, true, -1.0, true)
			return
		var ring := PackedVector2Array()
		for i in 25:
			ring.append(c + Vector2.from_angle(i * TAU / 24.0 - 1.2) * (r + sin(i * 1.7 + r) * r * 0.025))
		_fill(ring.slice(0, 24), col, s)
		ring.append(c + Vector2.from_angle(TAU * 25.0 / 24.0 - 1.2) * r * 1.03)   # Strich läuft etwas über
		draw_polyline(_scaled(ring, s), line, weight, true)
		return
	var pts := PackedVector2Array()
	for i in range(1, bits.size()):
		var v := bits[i].split(",")
		pts.append(Vector2(float(v[0]), float(v[1])))
	var closed := op in ["P", "p"]
	if op in ["p", "l"]:
		pts = _smooth(pts, closed)
	if closed:
		_fill(pts, col, s)
		pts.append(pts[0])
	draw_polyline(_scaled(pts, s), line, weight, true)


func _scaled(p: PackedVector2Array, s: float) -> PackedVector2Array:
	var q := PackedVector2Array()
	for v in p:
		q.append(v * s)
	return q


func _smooth(p: PackedVector2Array, closed: bool) -> PackedVector2Array:
	var n := p.size()
	var q := PackedVector2Array()
	for i in (n if closed else n - 1):
		var a := p[(i - 1 + n) % n] if closed else p[maxi(i - 1, 0)]
		var d := p[(i + 2) % n] if closed else p[mini(i + 2, n - 1)]
		for k in 6:
			q.append(p[i].cubic_interpolate(p[(i + 1) % n], a, d, k / 6.0))
	if not closed:
		q.append(p[n - 1])
	return q
