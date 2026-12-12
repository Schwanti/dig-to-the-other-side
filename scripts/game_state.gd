extends Node
## Spielregeln und Spielstand. Als Autoload "Game" von überall erreichbar.
## Werte stammen aus dem Browser-Prototyp (Version 9) und dem Design-Dokument.

signal toast(text: String, kind: String)

const R := 1.6              # Radius des Lochs in m
const EYE := 1.7            # Augenhöhe in m
const KG_PER_M := 10.0      # so viel Aushub wiegt ein Meter Loch
const EARTH_PATH := 12738000.0
const SAVE_PATH := "user://spielstand.json"

# Schichten von oben nach unten. "to" = Ende der Schicht in m.
var LAYERS: Array = [
	{"name": "Mutterboden", "to": 1.0, "hard": 1.0, "price": 1.0, "base": Color("#4b3322"), "spot": Color("#6e4c31")},
	{"name": "Lehm & Kies", "to": 30.0, "hard": 1.5, "price": 1.5, "base": Color("#8a6943"), "spot": Color("#b9a184")},
	{"name": "Sandstein", "to": 800.0, "hard": 2.5, "price": 3.0, "base": Color("#c49a62"), "spot": Color("#e3c08a")},
	{"name": "Granit", "to": 1.0e9, "hard": 4.0, "price": 5.0, "base": Color("#8d8782"), "spot": Color("#e9e4dc")},
]

# Ausrüstung in Kapitel 1 (Garten). Stufe 0 besitzt man von Anfang an.
var TRACKS: Dictionary = {
	"tool": {"label": "Werkzeug", "unit": "Klickkraft ×%s", "tiers": [
		{"name": "Kinderschaufel", "v": 1.0},
		{"name": "Spaten", "ad": "Erwachsen graben. Mit Trittkante.", "cost": 25, "v": 3.0},
		{"name": "Spitzhacke", "ad": "Für Boden, der Widerworte gibt.", "cost": 220, "v": 7.5},
		{"name": "Presslufthammer", "ad": "Mittagsruhe beachten: 13 bis 15 Uhr.", "cost": 1200, "v": 15.0}]},
	"cap": {"label": "Behälter", "unit": "%s kg pro Gang", "tiers": [
		{"name": "Kindereimer", "v": 20.0},
		{"name": "Zinkeimer", "ad": "Klappert. Das muss so.", "cost": 40, "v": 40.0},
		{"name": "Schubkarre", "ad": "Das Rad dreht sich in fast jede Richtung.", "cost": 180, "v": 100.0},
		{"name": "Big Bag", "ad": "Heißt übersetzt auch nur großer Beutel.", "cost": 700, "v": 300.0},
		{"name": "Förderkorb", "ad": "Bitte nicht selbst einsteigen.", "cost": 2500, "v": 1000.0}]},
	"lamp": {"label": "Lampe", "unit": "%s s Licht", "tiers": [
		{"name": "Taschenlampe", "v": 60.0},
		{"name": "Stirnlampe", "ad": "Blendet zuverlässig jeden, mit dem du redest.", "cost": 70, "v": 150.0},
		{"name": "Grubenlampe", "ad": "Vom Opa. Riecht auch so.", "cost": 400, "v": 300.0},
		{"name": "Akku-Strahler", "ad": "Die Fledermäuse haben sich beschwert.", "cost": 1500, "v": 900.0}]},
	"climb": {"label": "Aufstieg", "unit": "%s m/s hoch", "tiers": [
		{"name": "Holzleiter", "v": 1.0},
		{"name": "Kletterhandschuhe", "ad": "Eine Nummer zu klein, dafür reduziert.", "cost": 90, "v": 1.8},
		{"name": "Seilwinde", "ad": "Zieht dich hoch. Meistens am Kragen.", "cost": 450, "v": 4.0},
		{"name": "Bauaufzug", "ad": "TÜV bis letzten März.", "cost": 2000, "v": 10.0}]},
}

# ---------- Spielstand ----------
var depth := 0.0
var eur := 0.0
var total_eur := 0.0
var load_kg := 0.0
var load_val := 0.0
var batt := 60.0
var lv: Dictionary = {"tool": 0, "cap": 0, "lamp": 0, "climb": 0}
var trips := 0
var sold_kg := 0.0
var streak := 0          # Gänge in Folge ohne Ohnmacht
var best_trip := 0.0

# Gang-Karte: jeder Gang hat einen eigenen Dreh (wird nicht gespeichert)
var mod: Dictionary = {}
var MODS: Array = [
	{"id": "soft", "name": "Weicher Boden", "desc": "Graben ×1,5"},
	{"id": "lamp", "name": "Frische Batterien", "desc": "Lampe +30 %"},
	{"id": "combo", "name": "Rhythmus im Blut", "desc": "Der Takt baut sich doppelt so schnell auf"},
	{"id": "gold", "name": "Goldene Stunde", "desc": "Eine Goldader nach 10 Sekunden"},
	{"id": "crit", "name": "Glückspilz", "desc": "Glückstreffer doppelt so oft"},
	{"id": "finds", "name": "Fundreiche Schicht", "desc": "Doppelt so viele Klumpen"},
	{"id": "mole", "name": "Maulwurf-Party", "desc": "Alle Helfer ×3"},
]

# ---------- Helfer ----------
# Sie graben selbstständig und bringen ihren Aushub selbst hoch.
var HELPERS: Array = [
	{"id": "mole", "name": "Maulwurf", "rate": 0.01, "cost": 15, "growth": 1.35, "desc": "Gräbt ganztags mit. Steuerlich schwierig."},
	{"id": "kid", "name": "Nachbarskind", "rate": 0.04, "cost": 80, "growth": 1.35, "desc": "Gräbt neben dir. Wird mit Eis bezahlt."},
]
var EXTRAS: Array = [
	{"id": "coffee", "name": "Kaffeemaschine", "cost": 300, "desc": "Alle Helfer graben 1,5× so schnell. Die Kinder kriegen Kakao."},
]
var n: Dictionary = {"mole": 0, "kid": 0}
var ex: Dictionary = {}

# ---------- Aufträge ----------
var best_mult := 1.0
var best_load := 0.0
var q_done: Dictionary = {}
var QUESTS: Array = [
	{"id": "d1", "t": "Grab 1 m tief", "r": 15},
	{"id": "trip", "t": "Bring den ersten Eimer hoch", "r": 15},
	{"id": "spade", "t": "Kauf einen Spaten", "r": 20},
	{"id": "finds3", "t": "Sammle 3 Klumpen", "r": 30},
	{"id": "takt2", "t": "Schaffe einen Takt von ×2", "r": 40},
	{"id": "d10", "t": "Erreiche 10 m Tiefe", "r": 60},
	{"id": "kid", "t": "Heuere ein Nachbarskind an", "r": 50},
	{"id": "load40", "t": "Bring 40 kg auf einmal hoch", "r": 80},
	{"id": "rare", "t": "Finde etwas Seltenes", "r": 80},
	{"id": "d30", "t": "Erreiche 30 m: Sandstein", "r": 150},
	{"id": "winch", "t": "Kauf die Seilwinde", "r": 150},
	{"id": "epic", "t": "Finde etwas Episches", "r": 250},
	{"id": "book5", "t": "Klebe 5 Bilder ins Album", "r": 300},
	{"id": "d100", "t": "Erreiche 100 m Tiefe", "r": 400},
]

# ---------- Meilensteine ----------
const GAUGE_MAX := 800.0   # Tiefenleiste in Kapitel 1 reicht bis zum Granit
var ms := 0                # nächster noch nicht erreichter Meilenstein
# name = Eintrag auf der Tiefenleiste und als Schild an der Wand
var MILESTONES: Array = [
	{"d": 0.4, "t": "Eine Wurzel. Der Apfelbaum tut so, als wäre nichts."},
	{"d": 1.0, "name": "Rasen durch", "t": "Ein Meter. Der Rasenmäher hat ab heute frei."},
	{"d": 5.0, "name": "Haushoch", "t": "So tief, wie das Haus hoch ist. Das Haus wirkt beleidigt."},
	{"d": 12.0, "name": "Grundwasser", "t": "Grundwasser. Deine Socken hängen schon auf der Leine.", "sound": "splash"},
	{"d": 20.0, "t": "Schau mal nach oben. Da warst du heute früh noch.", "big": true},
	{"d": 30.0, "name": "Sandstein", "t": "Sandstein. Hier liegen die richtig alten Sachen.", "big": true},
	{"d": 93.0, "name": "Freiheitsstatue", "t": "Die Freiheitsstatue passt samt Sockel ins Loch."},
	{"d": 157.0, "name": "Kölner Dom", "t": "Tiefer als der Kölner Dom hoch ist. Und schneller fertig."},
	{"d": 330.0, "name": "Eiffelturm", "t": "Der Eiffelturm passt jetzt kopfüber ins Loch."},
	{"d": 352.0, "name": "Mond", "t": "Der Ausgang über dir ist jetzt kleiner als der Vollmond am Himmel.", "big": true},
	{"d": 800.0, "name": "Granit", "t": "Granit. Ab hier wird es richtig hart.", "big": true},
]

func check_milestones() -> void:
	while ms < MILESTONES.size() and depth >= float(MILESTONES[ms]["d"]):
		var m: Dictionary = MILESTONES[ms]
		ms += 1
		toast.emit(m["t"], "big" if m.get("big", false) else "")
		Sfx.play(m.get("sound", "quest" if m.get("big", false) else "blip"))

func next_milestone() -> Dictionary:
	for m in MILESTONES:
		if m.has("name") and float(m["d"]) > depth:
			return m
	return {}


# ---------- Begegnungen ----------
var flags: Dictionary = {}     # Folgen von Gesprächen (Ring gefunden, Gebühr bezahlt …)
var enc: Dictionary = {}       # erledigte Gespräche
var RING: Dictionary = {"id": "ring", "name": "Herrn Krügers Ehering", "r": 3, "val": 0, "layers": [], "special": true}
var NPCS: Dictionary = {
	"kruger": {"name": "Herr Krüger, Nachbar", "short": "Herrn Krüger", "pos": Vector3(1.6, 0, 9.8),
		"look": {"shirt": "#b9a27e", "pants": "#4d4a44", "skin": "#e8c4a0", "hat": "#6b5338", "hat_style": "brim", "stache": "#d9d6cc", "brow": "#d9d6cc", "braces": "#7c2f22", "belly": 1.2, "h": 0.96, "mood": -0.25, "prop": "cup", "arms": [0.1, 0.75]}},
	"post": {"name": "Die Postbotin", "short": "der Postbotin", "pos": Vector3(-1.8, 0, 5.4),
		"look": {"shirt": "#f2c14e", "pants": "#2e3d63", "skin": "#c99772", "hat": "#2e3d63", "prop": "bag", "hair": "#2a1a12", "style": "zopf", "smile": 0.2, "short": true, "arms": [0.1, 0.8]}},
	"geo": {"name": "Dr. Weber, Geologin", "short": "Dr. Weber", "pos": Vector3(3.4, 0, 5.0),
		"look": {"shirt": "#3f6b4a", "pants": "#3a3a3a", "skin": "#f0cfae", "hard": "#f4f4f0", "prop": "hammer", "glasses": "#33506b", "hair": "#a5602f", "style": "zopf", "smile": 0.25, "h": 0.94, "arms": [0.2, 0.7]}},
	"amt": {"name": "Herr Schulz, Bauamt", "short": "Herrn Schulz", "pos": Vector3(0.2, 0, 5.9),
		"look": {"shirt": "#6b7078", "pants": "#3c3f44", "skin": "#e3b894", "prop": "clipboard", "glasses": "#26262a", "tie": "#a8321f", "mood": -0.1, "smile": 0.0, "h": 1.08, "belly": 0.9, "brow": "#8f8a80", "arms": [0.05, 0.8]}},
	"press": {"name": "Frau Aydın, Lokalzeitung", "short": "Frau Aydın", "pos": Vector3(-3.4, 0, 5.6),
		"look": {"shirt": "#c0392b", "pants": "#2b2b2b", "skin": "#c9946b", "hair": "#2a1a12", "style": "locken", "smile": 0.3, "prop": "camera", "arms": [0.75, 0.75]}},
	"mole": {"name": "Ein sehr alter Maulwurf", "short": "dem Maulwurf"},
}
# Sprüche, wenn es gerade nichts zu besprechen gibt
var SMALL_TALK: Dictionary = {
	"kruger": ["Herr Krüger: „Ich gieße nur die Rosen.“ Er hat keine Gießkanne dabei.", "Herr Krüger: „Früher gab es hier noch Boden.“", "Herr Krüger: „Wenn Sie Wasser finden: Meins ist das nicht.“",
		"Herr Krüger: „Ihr Zwerg guckt mich an.“", "Herr Krüger: „Meine Frau fragt, ob Sie auch Kompost nehmen.“", "Herr Krüger: „Mittagsruhe. Ich sag es nur.“"],
	"geo": ["Dr. Weber: „Ammonit. Rund, geriffelt, sehr alt. Wie mein Professor.“", "Dr. Weber: „Im Sandstein, ab 30 Metern. Ich warte hier und fasse nichts an.“"],
	"post": ["Die Postbotin: „Ich hab nichts mehr für Sie. Seien Sie froh.“"],
	"amt": ["Herr Schulz: „Ich bin gar nicht hier.“"],
	"press": ["Frau Aydın: „Kein Kommentar ist auch ein Kommentar.“"],
}
# Reihenfolge = Priorität pro Figur
var ENC: Array = [
	{"id": "kring", "npc": "kruger"},
	{"id": "k1", "npc": "kruger"},
	{"id": "k2", "npc": "kruger"},
	{"id": "kq", "npc": "kruger", "choices": ["Ich halte die Augen offen.", "Ich bin doch kein Fundbüro."]},
	{"id": "k3", "npc": "kruger"},
	{"id": "k4", "npc": "kruger"},
	{"id": "k5", "npc": "kruger"},
	{"id": "k6", "npc": "kruger"},
	{"id": "post", "npc": "post", "choices": ["Gebühr zahlen (50 €)", "Brief ins Loch werfen"], "need": [50, 0]},
	{"id": "geo", "npc": "geo"},
	{"id": "geodone", "npc": "geo"},
	{"id": "amt", "npc": "amt"},
	{"id": "press", "npc": "press", "choices": ["Ich grabe nach Neuseeland.", "Ich suche Herrn Krügers Teich."]},
	{"id": "mole", "npc": "mole"},
]

func flag(k: String) -> bool:
	return bool(flags.get(k, false))

func enc_when(id: String) -> bool:
	match id:
		"kring": return flag("ringFound") and not flag("ringGiven")
		"k1": return trips >= 1
		"k2": return depth >= 5.0
		"kq": return depth >= 8.0
		"k3": return depth >= 12.0
		"k4": return depth >= 30.0
		"k5": return depth >= 157.0
		"k6": return depth >= 250.0
		"post": return depth >= 20.0
		"geo": return depth >= 32.0
		"geodone": return flag("geoQuest") and book.has("ammonit") and not flag("geoDone")
		"amt": return depth >= 60.0 and enc.has("post")
		"press": return depth >= 100.0
		"mole": return depth >= 22.0
	return false

func enc_lines(id: String) -> Array:
	match id:
		"kring": return ["Ist das … mein Ring?", "Da steht es ja: „H & K 1962“. Hannelore wird weinen. Ich weine auch gleich.", "Hier, nehmen Sie das. Keine Widerrede."]
		"k1": return ["Na, Nachbar! Legen Sie einen Gartenteich an?", "Schön, schön. Meine Frau wollte auch immer einen. Ich hab ihr dann eine Schüssel hingestellt."]
		"k2": return ["Für einen Teich ist das aber ganz schön tief.", "Ich sag ja nichts. Ich stehe hier nur seit heute früh."]
		"kq": return ["Sagen Sie mal … 1987 ist mir beim Rosenschneiden mein Ehering über den Zaun gefallen.", "Wir haben nie wieder was gefunden. Wenn Sie da unten zufällig …?"]
		"k3": return ["Ist das Grundwasser da unten? Mein Keller ist seit Dienstag feucht.", "Die Forelle im Heizungskeller ist bestimmt Zufall."]
		"k4": return ["Ich habe die Stadt angerufen. Nur damit Sie es wissen.", "Die haben gelacht. Dann haben sie mich mit dem Grünflächenamt verbunden. Die haben auch gelacht."]
		"k5": return ["Mein Schwager wohnt in Köln. Ich hab ihm erzählt, Ihr Loch ist tiefer als der Dom hoch ist.", "Er sagt, das zählt nicht, weil Ihr Loch keine Glocken hat."]
		"k6": return ["Darf ich mal runterschauen?", "…", "……", "Mein Hut ist da unten. Behalten Sie ihn. Ich geh jetzt rein."]
		"post": return ["Einschreiben vom Bauamt. Unterschreiben Sie hier, hier und auf dem Zwerg.", "„Ihr Vorhaben ‚Gartenloch, Tiefe unbekannt‘ ist genehmigungspflichtig. Bearbeitungsgebühr: 50 €.“"]
		"geo": return ["Dr. Weber, Geologie. Ihr Loch geht gerade an der Uni herum!", "Sie sind bald im Sandstein, da liegen Ammoniten. Bringen Sie mir einen, dann zahle ich 600 €.", "Und ich zeige Ihnen, wie man Fossilien findet."]
		"geodone": return ["Ein Ammonit! Schauen Sie sich diese Windungen an.", "Hier sind 600 €. Und nehmen Sie meinen Geologenhammer: Ab jetzt finden Sie doppelt so oft etwas."]
		"amt":
			if flag("permit"):
				return ["Schulz, Bauamt. Routinekontrolle.", "Gebühr bezahlt. Absperrung: ein Gartenzwerg mit Helm. Na ja. Er trägt ihn vorschriftsmäßig.", "Für so viel Bürgerengagement gibt es sogar Fördergeld: 500 €."]
			return ["Schulz, Bauamt. Sie haben auf unser Schreiben nicht reagiert.", "Das Schreiben lag übrigens im Loch. Ich habe es gesehen. 200 € Ordnungsgeld, bitte."]
		"press": return ["Aydın, Lokalzeitung. Die ganze Straße redet über Ihr Loch.", "Was machen Sie hier eigentlich?"]
		"mole": return ["Ein sehr alter Maulwurf schiebt sich aus der Wand und blinzelt dich an.", "„Ihr Menschen grabt immer so laut.“", "„Aber ihr grabt tief. Das gefällt mir. Ich helfe dir.“"]
	return []

func enc_reply(id: String, choice: int) -> Array:
	match id:
		"kq": return ["Das wäre wunderbar. Er ist golden, innen steht „H & K 1962“.", "Der müsste so ab zehn Metern liegen. Der Boden hier wandert ja."] if choice == 0 else ["Na gut. Dann sag ich Hannelore eben weiter, er ist beim Juwelier. Seit 1987."]
		"post": return ["Ordnung muss sein. Schönen Tag noch!"] if choice == 0 else ["Das hab ich jetzt nicht gesehen. Das Bauamt sieht sowas immer."]
		"press": return ["… Nach Neuseeland. Das kommt auf die Titelseite!", "Unsere Leser werden Ihnen bestimmt etwas spenden."] if choice == 0 else ["Aha. Ich schreibe einfach „Anwohner gräbt“. Montags ist eh nie was los."]
	return []

## Folgen eines Gesprächs. choice = -1, wenn es keine Auswahl gab.
func enc_apply(id: String, choice: int) -> void:
	match id:
		"kring":
			flags["ringGiven"] = true
			_earn(400.0, "Herr Krüger gibt dir 400 €.")
		"kq":
			flags["ringQuest"] = true
		"post":
			if choice == 0:
				eur -= 50.0
				flags["permit"] = true
			else:
				flags["permit"] = false
		"geo":
			flags["geoQuest"] = true
		"geodone":
			flags["geoDone"] = true
			_earn(600.0, "Geologenhammer: Klumpen tauchen jetzt doppelt so oft auf.")
		"amt":
			if flag("permit"):
				_earn(500.0, "Fördergeld vom Bauamt: +500 €")
			else:
				eur = maxf(0.0, eur - 200.0)
				toast.emit("Ordnungsgeld: -200 €", "warn")
		"press":
			if choice == 0:
				flags["famous"] = true
		"mole":
			n["mole"] += 1
			toast.emit("Der alte Maulwurf gräbt jetzt mit.", "big")

func _earn(v: float, text: String) -> void:
	eur += v
	total_eur += v
	toast.emit(text, "money")

## Nächstes offenes Gespräch einer Figur, sonst leer.
func pending_for(npc: String) -> Dictionary:
	for e in ENC:
		if e["npc"] == npc and not enc.has(e["id"]) and enc_when(e["id"]):
			return e
	return {}

func npc_visible(npc: String) -> bool:
	if not pending_for(npc).is_empty():
		return true
	match npc:
		"kruger": return trips >= 1
		"geo": return flag("geoQuest") and not flag("geoDone")
	return false

## Nebenaufträge aus Gesprächen, erscheinen über den normalen Aufträgen.
func side_lines() -> Array:
	var out: Array = []
	if flag("ringQuest") and not flag("ringGiven"):
		out.append(tr("★ Ring zu Herrn Krüger bringen") if flag("ringFound") else tr("★ Krügers Ehering finden (ab 10 m)"))
	if flag("geoQuest") and not flag("geoDone"):
		out.append(tr("★ Dr. Weber den Ammoniten zeigen") if book.has("ammonit") else tr("★ Einen Ammoniten für Dr. Weber finden"))
	for npc in ["kruger", "post", "geo", "amt", "press"]:
		if not pending_for(npc).is_empty():
			out.append(tr("★ Jemand im Garten will mit dir reden"))
			break
	return out

func quest_ok(id: String) -> bool:
	match id:
		"d1": return depth >= 1.0
		"trip": return trips >= 1
		"spade": return lv["tool"] >= 1
		"finds3": return found_total >= 3
		"takt2": return best_mult >= 2.0
		"d10": return depth >= 10.0
		"kid": return n["kid"] >= 1
		"load40": return best_load >= 40.0
		"rare": return best_rarity >= 1
		"d30": return depth >= 30.0
		"winch": return lv["climb"] >= 2
		"epic": return best_rarity >= 2
		"book5": return book.size() >= 5
		"d100": return depth >= 100.0
	return false

# ---------- Fundstücke ----------
const FIND_CHANCE := 0.035   # pro Schlag
var RARITY: Array = [
	{"name": "Gewöhnlich", "color": Color("#c9c1b6"), "w": 70, "glow": "ist matt und schwer"},
	{"name": "Selten", "color": Color("#7fd0ff"), "w": 22, "glow": "schimmert blau"},
	{"name": "Episch", "color": Color("#c58bff"), "w": 7, "glow": "leuchtet violett"},
	{"name": "Legendär", "color": Color("#ffcf3f"), "w": 1, "glow": "glüht golden"},
]
# layers = in welchen Schichten (Index in LAYERS) das Stück vorkommt
var FINDS: Array = [
	{"id": "kiesel", "name": "Kieselstein", "fact": "Ein Stein. Herzlichen Glückwunsch.", "r": 0, "val": 3, "layers": [0, 1, 2, 3]},
	{"id": "scherbe", "name": "Glasscherbe", "fact": "War mal eine Pfandflasche. 8 Cent, verjährt.", "r": 0, "val": 4, "layers": [0, 1]},
	{"id": "muenze", "name": "Alte Münze", "fact": "Zehn Pfennig. Der Automat nimmt sie nicht.", "r": 1, "val": 25, "layers": [0, 1]},
	{"id": "hufeisen", "name": "Hufeisen", "fact": "Bringt Glück. Dem Pferd eher nicht.", "r": 1, "val": 30, "layers": [0, 1]},
	{"id": "achat", "name": "Achat", "fact": "Außen Kartoffel, innen Achat.", "r": 1, "val": 45, "layers": [1, 2]},
	{"id": "haizahn", "name": "Haizahn", "fact": "Hier war mal Meer. Der Hai ist umgezogen.", "r": 2, "val": 120, "layers": [1, 2]},
	{"id": "ammonit", "name": "Ammonit", "fact": "Sag vor Dr. Weber niemals „Schnecke“ dazu.", "r": 2, "val": 160, "layers": [2]},
	{"id": "kristall", "name": "Bergkristall", "fact": "Heilt laut Internet alles.", "r": 2, "val": 200, "layers": [2, 3]},
	{"id": "gold", "name": "Goldnugget", "fact": "Bitte nicht dem Finanzamt zeigen.", "r": 3, "val": 600, "layers": [1, 2, 3]},
	{"id": "dino", "name": "Dinosaurier-Knochen", "fact": "Krügers Dackel hat Interesse angemeldet.", "r": 3, "val": 900, "layers": [2]},
]
var SONAR_KINDS: Array = [
	{"id": "metall", "name": "Metallsignal", "pool": ["muenze", "hufeisen", "gold"]},
	{"id": "fossil", "name": "Fossilien-Echo", "pool": ["haizahn", "ammonit", "dino"]},
	{"id": "hohl", "name": "Kristall-Hohlraum", "pool": ["achat", "kristall", "gold"]},
]
var bag: Array = []            # eingesammelte, noch nicht aufgeklopfte Klumpen (IDs)
var book: Dictionary = {}      # Sammelbuch: ID -> Anzahl
var found_total := 0
var best_rarity := -1
var sonar: Dictionary = {}     # aktuelles Echolot-Ziel: {"d": Tiefe, "k": Art}


func _ready() -> void:
	_setup_input()
	batt = lamp_max()


## Ob gerade gespielt wird (Umschauen und Graben mit der Maus).
## Eigener Merker statt Input.mouse_mode, damit das Spiel auch dann steuerbar
## bleibt, wenn das Einfangen der Maus einmal nicht greift.
var mouse_captured := false


func capture_mouse(on: bool) -> void:
	mouse_captured = on
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


# ---------- Regeln ----------
func tier(k: String) -> float:
	return float(TRACKS[k]["tiers"][lv[k]]["v"])

func cap_kg() -> float:
	return tier("cap")

func lamp_max() -> float:
	return tier("lamp")

func climb_v() -> float:
	return tier("climb")

func layer_idx(d: float) -> int:
	for i in LAYERS.size():
		if d < float(LAYERS[i]["to"]):
			return i
	return LAYERS.size() - 1

func layer_from(i: int) -> float:
	return 0.0 if i == 0 else float(LAYERS[i - 1]["to"])

func current_layer() -> Dictionary:
	return LAYERS[layer_idx(depth)]

## Setzt Grabkraft in Tiefe um, auch über Schichtgrenzen hinweg.
## max_m begrenzt, wie viele Meter höchstens gegraben werden (Platz im Eimer).
func dig(power: float, max_m: float = INF) -> Dictionary:
	var rest := power
	var m := 0.0
	var val := 0.0
	while rest > 1e-9 and m < max_m - 1e-9:
		var L: Dictionary = LAYERS[layer_idx(depth)]
		var hard := float(L["hard"])
		var step := minf(rest / hard, minf(float(L["to"]) - depth, max_m - m))
		if step <= 0.0:
			break
		depth += step
		m += step
		val += step * KG_PER_M * float(L["price"])
		rest -= step * hard
	return {"m": m, "kg": m * KG_PER_M, "val": val}

func next_tier(k: String) -> Dictionary:
	var tiers: Array = TRACKS[k]["tiers"]
	if lv[k] + 1 < tiers.size():
		return tiers[lv[k] + 1]
	return {}

func buy(k: String) -> bool:
	var n := next_tier(k)
	if n.is_empty() or eur < float(n["cost"]):
		return false
	eur -= float(n["cost"])
	lv[k] += 1
	if k == "lamp":
		batt = lamp_max()
	toast.emit(tr("%s gekauft!") % tr(n["name"]), "big")
	Sfx.play("buy")
	save_game()
	return true

func mod_is(id: String) -> bool:
	return not mod.is_empty() and mod["id"] == id

func roll_mod() -> Dictionary:
	mod = MODS[randi() % MODS.size()]
	if mod["id"] == "lamp":
		batt = lamp_max() * 1.3
	return mod

## Je länger man unten gräbt, desto mehr ist der Eimer wert (bis ×2,5).
func depth_bonus(under_t: float) -> float:
	return 1.0 + minf(15.0, floorf(under_t / 10.0)) * 0.1

## Gänge in Folge ohne Ohnmacht (bis ×1,5).
func streak_mult() -> float:
	return 1.0 + minf(float(streak), 10.0) * 0.05

func fmt_x(v: float) -> String:
	return "×" + fmt_num(v, 1)

## Kassenbon vom Container: feste Breite, die Schrift ist dicktengleich.
const BON_W := 32
const BON_FOOT := ["Umtausch von Erde ausgeschlossen", "Es bediente Sie: niemand", "Beehren Sie uns tiefer", "Pfand auf Regenwürmer: 0 €", "Bon bitte nicht vergraben"]

func _bon_row(left: String, right: String) -> String:
	return left + " ".repeat(maxi(1, BON_W - left.length() - right.length())) + right

func _bon_mid(t: String) -> String:
	return " ".repeat(maxi(0, (BON_W - t.length()) / 2)) + t

## Verkauft den Eimer mit allen Boni. knapp = mit fast leerer Lampe oben angekommen.
func sell(knapp: bool = false, under_t: float = 0.0) -> void:
	if load_kg <= 0.0:
		return
	var bon := PackedStringArray([_bon_mid(tr("CONTAINER SÜD")), _bon_mid(tr("Wir nehmen alles. Außer Beton.")), "-".repeat(BON_W)])
	bon.append(_bon_row(tr("Gang %d, %s kg") % [trips + 1, fmt_num(load_kg, 1)], fmt_eur(roundf(load_val))))
	var m := 1.0
	var deep := depth_bonus(under_t)
	if deep > 1.0:
		m *= deep
		bon.append(_bon_row(tr("Tiefenbonus"), fmt_x(deep)))
	if streak > 0:
		m *= streak_mult()
		bon.append(_bon_row(tr("Treuepunkte, Serie %d") % streak, "×" + fmt_num(streak_mult(), 2)))
	if knapp:
		m *= 1.5
		bon.append(_bon_row(tr("Nervenkitzel"), fmt_x(1.5)))
	if flag("famous"):
		m *= 1.15
		bon.append(_bon_row(tr("Leserspenden"), "+15 %"))
	var total := roundf(load_val * m)
	eur += total
	total_eur += total
	trips += 1
	streak += 1
	sold_kg += load_kg
	best_load = maxf(best_load, load_kg)
	bon.append("-".repeat(BON_W))
	bon.append(_bon_row(tr("SUMME"), fmt_eur(total)))
	bon.append(_bon_mid(tr(BON_FOOT[trips % BON_FOOT.size()])))
	toast.emit("\n".join(bon), "bon")
	Sfx.play("coins")
	if knapp:
		toast.emit("Knapp geschafft! Der ganze Gang zählt ×1,5.", "gold")
	if total > best_trip:
		if trips > 1:
			toast.emit(tr("Neuer Rekord-Gang: %s!") % fmt_eur(total), "money")
		best_trip = total
	load_kg = 0.0
	load_val = 0.0
	save_game()

func helper_rate() -> float:
	var sum := 0.0
	for h in HELPERS:
		sum += float(h["rate"]) * int(n[h["id"]])
	return sum * (1.5 if ex.has("coffee") else 1.0) * (3.0 if mod_is("mole") else 1.0)

func helper_cost(h: Dictionary) -> float:
	return ceilf(float(h["cost"]) * pow(float(h["growth"]), int(n[h["id"]])))

func buy_helper(h: Dictionary) -> bool:
	var c := helper_cost(h)
	if eur < c:
		return false
	eur -= c
	n[h["id"]] += 1
	if n[h["id"]] == 1:
		toast.emit(tr("%s packt mit an!") % tr(h["name"]), "big")
	Sfx.play("buy")
	save_game()
	return true

func buy_extra(e: Dictionary) -> bool:
	if ex.has(e["id"]) or eur < float(e["cost"]):
		return false
	eur -= float(e["cost"])
	ex[e["id"]] = true
	toast.emit(tr("%s gekauft!") % tr(e["name"]), "big")
	Sfx.play("buy")
	save_game()
	return true

func open_quests() -> Array:
	var out: Array = []
	for i in QUESTS.size():
		if not q_done.has(QUESTS[i]["id"]):
			out.append(i)
		if out.size() == 3:
			break
	return out

## Prüft die drei offenen Aufträge und zahlt erledigte aus.
func check_quests() -> void:
	for i in open_quests():
		var q: Dictionary = QUESTS[i]
		if quest_ok(q["id"]):
			q_done[q["id"]] = true
			eur += float(q["r"])
			total_eur += float(q["r"])
			toast.emit(tr("Abgehakt: %s. Dafür gibt es %s.") % [tr(q["t"]), fmt_eur(q["r"])], "big")
			Sfx.play("stamp")
			Sfx.play("quest", 1.0, -6.0)

func quest_lines() -> Array:
	var out: Array = side_lines()
	for i in open_quests():
		out.append("%s  (+%s)" % [tr(QUESTS[i]["t"]), fmt_eur(QUESTS[i]["r"])])
	return out

func find_by_id(id: String) -> Dictionary:
	for F in FINDS:
		if F["id"] == id:
			return F
	return FINDS[0]

## Zieht ein zufälliges Fundstück passend zur Schicht. Seltenes ist selten.
func roll_find() -> Dictionary:
	var li := layer_idx(depth)
	var roll := randf() * 100.0
	var r := 0
	var cum := 0.0
	for i in range(RARITY.size() - 1, -1, -1):
		cum += float(RARITY[i]["w"])
		if roll < cum:
			r = i
			break
	while r >= 0:
		var opts: Array = FINDS.filter(func(F): return F["r"] == r and li in F["layers"])
		if not opts.is_empty():
			return opts[randi() % opts.size()]
		r -= 1
	return FINDS[0]

## Echolot: setzt ein Ziel knapp unter der Sohle, erreichbar in einem Gang.
func new_sonar() -> void:
	if not sonar.is_empty():
		return
	var k: Dictionary = SONAR_KINDS[randi() % SONAR_KINDS.size()]
	var reach := cap_kg() / KG_PER_M
	var d := depth + minf(reach * 0.85, 1.2 + randf() * maxf(1.0, reach * 0.7))
	sonar = {"d": d, "k": k["id"]}
	toast.emit(tr("Echolot: %s %s unter der Sohle!") % [tr(k["name"]), fmt_len(d - depth)], "big")
	Sfx.play("sonar")

func sonar_kind() -> Dictionary:
	for k in SONAR_KINDS:
		if k["id"] == sonar.get("k", ""):
			return k
	return SONAR_KINDS[0]

## Wählt das Fundstück für ein erreichtes Echolot-Ziel. Bevorzugt, was im Sammelbuch fehlt.
func pick_sonar_find() -> Dictionary:
	var k := sonar_kind()
	var li := layer_idx(depth)
	var pool: Array = FINDS.filter(func(F): return F["id"] in k["pool"])
	var fits: Array = pool.filter(func(F): return li in F["layers"])
	if not fits.is_empty():
		pool = fits
	var unknown: Array = pool.filter(func(F): return not book.has(F["id"]))
	var from: Array = unknown if (not unknown.is_empty() and randf() < 0.7) else pool
	return from[randi() % from.size()]

## Klopft einen Klumpen auf: trägt ihn ins Sammelbuch ein und zahlt aus.
func reveal(id: String) -> Dictionary:
	var F := find_by_id(id)
	var first := not book.has(id)
	book[id] = int(book.get(id, 0)) + 1
	var val := float(F["val"]) * (2.0 if first else 1.0)
	eur += val
	total_eur += val
	save_game()
	return {"F": F, "val": val, "first": first}

## Wie gut reicht das Licht für den Rückweg? Bewusst unscharf, ohne Sekunden.
func return_zone(player_y: float, at_base: bool) -> String:
	if at_base:
		return "bereit"
	var need := maxf(0.0, -player_y) / climb_v()
	var margin := batt - need
	if margin > need * 0.8 + 10.0:
		return "sicher"
	if margin > 2.0:
		return "knapp"
	return "riskant"


# ---------- Speichern ----------
func save_game() -> void:
	var data := {
		"depth": depth, "eur": eur, "total_eur": total_eur, "load_kg": load_kg, "load_val": load_val,
		"lv": lv, "trips": trips, "sold_kg": sold_kg, "streak": streak, "best_trip": best_trip,
		"bag": bag, "book": book, "found_total": found_total, "best_rarity": best_rarity, "sonar": sonar,
		"n": n, "ex": ex, "q_done": q_done, "best_mult": best_mult, "best_load": best_load,
		"flags": flags, "enc": enc, "ms": ms,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))

func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return false
	depth = float(data.get("depth", 0.0))
	eur = float(data.get("eur", 0.0))
	total_eur = float(data.get("total_eur", 0.0))
	load_kg = float(data.get("load_kg", 0.0))
	load_val = float(data.get("load_val", 0.0))
	trips = int(data.get("trips", 0))
	sold_kg = float(data.get("sold_kg", 0.0))
	streak = int(data.get("streak", 0))
	best_trip = float(data.get("best_trip", 0.0))
	bag = Array(data.get("bag", []))
	found_total = int(data.get("found_total", 0))
	best_rarity = int(data.get("best_rarity", -1))
	sonar = data.get("sonar", {})
	best_mult = float(data.get("best_mult", 1.0))
	best_load = float(data.get("best_load", 0.0))
	ex = data.get("ex", {})
	q_done = data.get("q_done", {})
	flags = data.get("flags", {})
	enc = data.get("enc", {})
	ms = int(data.get("ms", 0))
	# Ältere Spielstände: schon erreichte Meilensteine nicht noch einmal melden
	while ms < MILESTONES.size() and depth >= float(MILESTONES[ms]["d"]):
		ms += 1
	var saved_n: Dictionary = data.get("n", {})
	for k in n.keys():
		n[k] = int(saved_n.get(k, 0))
	book = {}
	var saved_book: Dictionary = data.get("book", {})
	for id in saved_book.keys():
		book[id] = int(saved_book[id])
	var saved_lv: Dictionary = data.get("lv", {})
	for k in lv.keys():
		lv[k] = int(saved_lv.get(k, 0))
	batt = lamp_max()
	return true

func reset_game() -> void:
	depth = 0.0; eur = 0.0; total_eur = 0.0; load_kg = 0.0; load_val = 0.0
	trips = 0; sold_kg = 0.0; streak = 0; best_trip = 0.0; mod = {}
	bag = []; book = {}; found_total = 0; best_rarity = -1; sonar = {}
	n = {"mole": 0, "kid": 0}; ex = {}; q_done = {}; best_mult = 1.0; best_load = 0.0
	flags = {}; enc = {}; ms = 0
	for k in lv.keys():
		lv[k] = 0
	batt = lamp_max()
	save_game()


# ---------- Formatierung (1.234,5 und 10 € oder 1,234.5 und €10) ----------
func fmt_num(v: float, decimals: int = 0) -> String:
	var s := ("%." + str(decimals) + "f") % v
	var parts := s.split(".")
	var en := Lang.is_en()
	var int_part: String = parts[0]
	var neg := int_part.begins_with("-")
	if neg:
		int_part = int_part.substr(1)
	var out := ""
	var count := 0
	for i in range(int_part.length() - 1, -1, -1):
		out = int_part[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = ("," if en else ".") + out
	if neg:
		out = "-" + out
	if parts.size() > 1:
		out += ("." if en else ",") + parts[1]
	return out

func fmt_eur(v: float) -> String:
	var s := fmt_num(floorf(v))
	return "€" + s if Lang.is_en() else s + "\u00a0€"   # geschütztes Leerzeichen, damit das € nicht allein umbricht

func fmt_len(m: float) -> String:
	if m < 1.0:
		return fmt_num(m * 100.0, 1) + " cm"
	if m < 1000.0:
		return fmt_num(m, 2 if m < 10.0 else 1) + " m"
	return fmt_num(m / 1000.0, 2) + " km"

func fmt_depth(m: float) -> String:
	if m < 1000.0:
		return fmt_num(m, 2) + " m"
	return fmt_num(m / 1000.0, 3) + " km"


# ---------- Steuerung ----------
func _setup_input() -> void:
	_add_key("move_forward", KEY_W)
	_add_key("move_back", KEY_S)
	_add_key("move_left", KEY_A)
	_add_key("move_right", KEY_D)
	_add_key("climb", KEY_F)
	_add_key("use", KEY_E)
	_add_key("dig_key", KEY_SPACE)
	_add_key("mute", KEY_M)
	_add_mouse("dig", MOUSE_BUTTON_LEFT)

func _add_key(action: String, key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)

func _add_mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
