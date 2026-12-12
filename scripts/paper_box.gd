extends StyleBox
## Untergrund für die Oberfläche: Papier, Pappe, Klebezettel oder Bauschild.
## Alles wird mit leicht zittrigen Kanten gezeichnet, jedes Stück sieht etwas anders aus.

var kind := "papier"
var fill := Color("#f4ecd8")
var ink := Color("#2b2a33")
var rnd := 0          # bestimmt, wie genau die Kanten zittern
var tape := false     # Klebestreifen oben
var shadow := true


func _j(i: int, amp: float) -> float:
	return (float(hash(Vector2i(i, rnd)) % 1000) / 499.5 - 1.0) * amp


## Umriss mit zittrigen Kanten. step = Abstand der Punkte, amp = Ausschlag in Pixeln.
func _outline(r: Rect2, step: float, amp: float, zigzag := false) -> PackedVector2Array:
	var p := PackedVector2Array()
	var c := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	var k := 0
	for side in 4:
		var a: Vector2 = c[side]
		var b: Vector2 = c[(side + 1) % 4]
		var fine := zigzag and side == 2
		var n := maxi(1, int(a.distance_to(b) / (7.0 if fine else step)))
		var out := (b - a).normalized().orthogonal()
		for i in n:
			k += 1
			var off := (5.0 if i % 2 == 0 else 0.0) if fine else _j(k, amp)
			p.append(a.lerp(b, float(i) / n) + out * off)
	return p


func _poly(ci: RID, p: PackedVector2Array, c: Color) -> void:
	RenderingServer.canvas_item_add_polygon(ci, p, PackedColorArray([c]))


func _line(ci: RID, p: PackedVector2Array, c: Color, w: float) -> void:
	RenderingServer.canvas_item_add_polyline(ci, p, PackedColorArray([c]), w, true)


func _draw(ci: RID, r: Rect2) -> void:
	if r.size.x < 12.0 or r.size.y < 12.0:
		return
	var torn := kind == "kariert"
	var p := _outline(r, 8.0 if torn else 34.0, 1.6 if torn else 1.3, kind == "bon")
	if shadow:
		var s := PackedVector2Array()
		for v in p:
			s.append(v + Vector2(3, 5))
		_poly(ci, s, Color(0.08, 0.05, 0.02, 0.35))
	_poly(ci, p, fill)
	match kind:
		"kariert":
			var g := Color(0.35, 0.55, 0.75, 0.28)
			var x := r.position.x + 12.0
			while x < r.end.x - 4.0:
				_line(ci, PackedVector2Array([Vector2(x, r.position.y + 3), Vector2(x, r.end.y - 3)]), g, 1.0)
				x += 15.0
			var y := r.position.y + 12.0
			while y < r.end.y - 4.0:
				_line(ci, PackedVector2Array([Vector2(r.position.x + 3, y), Vector2(r.end.x - 3, y)]), g, 1.0)
				y += 15.0
		"pappe":
			# Wellen im Karton
			var y := r.position.y + 9.0
			while y < r.end.y - 5.0:
				_line(ci, PackedVector2Array([Vector2(r.position.x + 4, y), Vector2(r.end.x - 4, y + _j(int(y), 1.0))]), Color(0.35, 0.2, 0.08, 0.07), 2.0)
				y += 9.0
		"zettel":
			# Klebestreifen des Haftzettels und umgeknickte Ecke
			RenderingServer.canvas_item_add_rect(ci, Rect2(r.position + Vector2(2, 2), Vector2(r.size.x - 4, 12)), Color(0, 0, 0, 0.05))
			var e := r.end
			_poly(ci, PackedVector2Array([e, e + Vector2(-17, 1), e + Vector2(-13, -13), e + Vector2(1, -17)]), fill.darkened(0.16))
		"warnung":
			# Absperrung: schräge Streifen oben
			var w := 18.0
			var x := r.position.x
			while x < r.end.x - w:
				_poly(ci, PackedVector2Array([Vector2(x + 8, r.position.y + 2), Vector2(minf(x + 8 + w * 0.6, r.end.x), r.position.y + 2), Vector2(x + w * 0.6, r.position.y + 11), Vector2(x, r.position.y + 11)]), ink)
				x += w
	if kind in ["stift", "knopf", "warnung", "karte", "taste"]:
		var o := _outline(r.grow(-2.0 if kind != "karte" else -7.0), 30.0, 1.2)
		o.append(o[0])
		_line(ci, o, ink, 2.0 if kind != "karte" else 3.0)
	if kind == "taste":
		_line(ci, PackedVector2Array([Vector2(r.position.x + 4, r.end.y + 1), Vector2(r.end.x - 3, r.end.y + 1)]), ink, 3.5)
	if tape:
		var m := Vector2(r.get_center().x + _j(3, 24.0), r.position.y)
		_poly(ci, PackedVector2Array([m + Vector2(-38, -9), m + Vector2(37, -13), m + Vector2(39, 8), m + Vector2(-36, 12)]), Color(0.93, 0.87, 0.66, 0.78))
