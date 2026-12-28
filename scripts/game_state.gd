extends Node
## Spielregeln und Spielstand. Als Autoload "Game" von überall erreichbar.
## Werte stammen aus dem Browser-Prototyp (Version 9) und dem Design-Dokument.

signal toast(text: String, kind: String)

const R := 1.6              # Radius des Lochs in m
const EYE := 1.7            # Augenhöhe in m
const KG_PER_M := 10.0      # so viel Aushub wiegt ein Meter Loch
const EARTH_PATH := 12738000.0
const SAVE_PATH := "user://spielstand.json"

const SAVE_VERSION := 2        # 1 = bis Paket 9, 2 = mit Kapitel und Basis

# ---------- Kapitel ----------
# Jedes Kapitel ist eine Datei mit Daten. Schichten und Meilensteine gehören zur Erde und
# gelten durchgehend, alles andere wechselt mit dem Kapitel.
const CHAPTERS := [preload("res://scripts/chapter_1.gd"), preload("res://scripts/chapter_2.gd")]
var chapter := 0
var ch: Dictionary = {}        # Daten des aktuellen Kapitels
var base_depth := 0.0          # Tiefe der Basis: Garten 0 m, später das Bohrlager
var LAYERS: Array = []
var MILESTONES: Array = []
var TRACKS: Dictionary = {}
var MODS: Array = []
var HELPERS: Array = []
var EXTRAS: Array = []
var QUESTS: Array = []

# Nullpunkt der Spielwelt als Tiefe in m. Godot rechnet Positionen nur auf etwa sieben
# Stellen genau, bei 35 km wären das sichtbare 4 mm. Deshalb bleibt der Spieler immer nahe
# am Nullpunkt, und nur main.gd verschiebt ihn. Höhe in der Welt = world_y(Tiefe).
var origin := 0.0


func world_y(d: float) -> float:
	return origin - d


## Wie tief liegt der Punkt unter der Basis?
func below_base(d: float) -> float:
	return maxf(0.0, d - base_depth)


# ---------- Kapsel und Bohrlager (ab Kapitel 2) ----------
const HANG := 3.2              # so weit hängt die Kapsel über der Sohle, wenn man unten gräbt
const SUMP := 4.0              # so tief reicht das Loch unter einem frisch verlegten Lager
const CAPSULE_COST := 5000.0
const CAPSULE_DEPTH := 800.0
const MOVE_MIN := 20.0         # ab diesem Abstand lohnt sich ein Umzug

func in_capsule() -> bool:
	return ch["capsule"]

# Besuch im Garten: Das Kapitel bleibt dasselbe, nur der Spieler steht woanders.
# Wird nicht gespeichert, nach dem Laden ist man wieder im Lager.
var visiting := false

## Ist die Basis gerade das Bohrlager (und nicht der Garten)?
func at_camp() -> bool:
	return in_capsule() and not visiting

## Tiefe der Basis, an der man gerade ist.
func here_depth() -> float:
	return 0.0 if visiting else base_depth

## Tiefe, in der die Fahrt nach unten endet: die Sohle, mit Kapsel ein Stück darüber.
func stand_depth() -> float:
	return maxf(base_depth, depth - HANG) if in_capsule() else depth

## Text der Spielschleife, der vom Kapitel abhängt, schon übersetzt.
func text(key: String) -> String:
	return tr(ch["texts"][key])

## Was für die Kapsel noch fehlt, leer = man kann sie kaufen (wenn das Geld reicht).
func capsule_missing() -> String:
	if depth < CAPSULE_DEPTH:
		return "Erst ab 800 m Tiefe."
	if lv["climb"] < 2:
		return "Braucht die Seilwinde."
	return ""

func can_buy_capsule() -> bool:
	return chapter == 0 and capsule_missing() == "" and eur >= CAPSULE_COST

## Kauft die Kapsel: Der Garten bleibt zurück, das Bohrlager wird die neue Basis.
func buy_capsule() -> bool:
	if not can_buy_capsule():
		return false
	eur -= CAPSULE_COST
	set_chapter(1)
	_place_base()
	return true

## So viele Meter würde das Lager nach unten rücken.
func move_way() -> float:
	return depth - SUMP - base_depth

func move_cost() -> float:
	return ceilf(1000.0 + 10.0 * maxf(0.0, move_way()))

func can_move() -> bool:
	return in_capsule() and move_way() >= MOVE_MIN and eur >= move_cost()

func move_base() -> bool:
	if not can_move():
		return false
	eur -= move_cost()
	_place_base()
	return true

const FOLLOW := 40.0           # so weit über der Sohle hält die Lagermeisterin das Lager

## Die Lagermeisterin zieht um, während man unten ist oder losfährt. Mehr als die Hälfte
## der Kasse gibt sie dabei nie auf einmal aus. Gibt true zurück, wenn das Lager umzog.
func follow_camp() -> bool:
	var way := minf(depth - FOLLOW - base_depth, eur * 0.05)
	if not ex.has("boss") or not at_camp() or way < MOVE_MIN:
		return false
	eur -= way * 10.0
	base_depth += way
	return true

func _place_base() -> void:
	base_depth = depth - SUMP
	mod = {}
	sonar = {}
	batt = lamp_max()
	save_game()


func set_chapter(i: int) -> void:
	chapter = clampi(i, 0, CHAPTERS.size() - 1)
	ch = CHAPTERS[chapter].DATA
	TRACKS = ch["tracks"]
	MODS = ch["mods"]
	HELPERS = ch["helpers"]
	EXTRAS = ch["extras"]
	QUESTS = ch["quests"]


## Hängt Schichten und Meilensteine aller Kapitel aneinander und legt für jede
## Ausrüstung und jeden Helfer einen Zähler an.
func _setup_chapters() -> void:
	for c in CHAPTERS:
		LAYERS.append_array(c.DATA["layers"])
		MILESTONES.append_array(c.DATA["milestones"])
	set_chapter(0)
	_reset_counters()


func _reset_counters() -> void:
	lv = {}
	n = {}
	for c in CHAPTERS:
		for k in c.DATA["tracks"].keys():
			lv[k] = 0
		for h in c.DATA["helpers"]:
			n[h["id"]] = 0


# ---------- Spielstand ----------
var depth := 0.0
var eur := 0.0
var total_eur := 0.0
var load_kg := 0.0
var load_val := 0.0
var batt := 60.0
var lv: Dictionary = {}     # Ausrüstung aller Kapitel -> Stufe
var trips := 0
var sold_kg := 0.0
var streak := 0          # Gänge in Folge ohne Ohnmacht
var best_trip := 0.0

# Gang-Karte: jeder Gang hat einen eigenen Dreh (wird nicht gespeichert)
var mod: Dictionary = {}

# ---------- Helfer ----------
var n: Dictionary = {}      # Helfer aller Kapitel -> Anzahl
var ex: Dictionary = {}

# Seit dem Umzug ins Lager graben die Helfer nicht mehr, sie sortieren oben den Aushub.
const SORT_EUR := 25.0      # € pro Sekunde bei Grabtempo 1

func sort_rate() -> float:
	if chapter == 0:
		return 0.0
	var sum := 0.0
	for h in CHAPTERS[0].DATA["helpers"]:
		sum += float(h["rate"]) * int(n[h["id"]])
	return sum * SORT_EUR * (1.5 if ex.has("coffee") else 1.0) * (3.0 if mod_is("crew") else 1.0)

# ---------- Aufträge ----------
var best_mult := 1.0
var best_load := 0.0
var q_done: Dictionary = {}

# ---------- Meilensteine ----------
var ms := 0                # nächster noch nicht erreichter Meilenstein

func check_milestones() -> void:
	while ms < MILESTONES.size() and depth >= float(MILESTONES[ms]["d"]):
		var m: Dictionary = MILESTONES[ms]
		ms += 1
		toast.emit(m["t"], "big" if m.get("big", false) else "")
		Sfx.play(m.get("sound", "quest" if m.get("big", false) else "blip"))
		if m.has("end"):
			toast.emit(_final_bill(), "bilanz")

## Kassenbon zum Kapitelende: die Bilanz von allem, was bisher passiert ist.
func _final_bill() -> String:
	var crew := 0
	for h in HELPERS:
		crew += int(n[h["id"]])
	var bon := PackedStringArray([_bon_mid(tr("GESAMTRECHNUNG")), _bon_mid(tr("Erdkruste, einmal durch")), "-".repeat(BON_W)])
	bon.append(_bon_row(tr("Fahrten"), fmt_num(trips)))
	bon.append(_bon_row(tr("Selbst hochgebracht"), fmt_num(sold_kg / 1000.0) + " t"))
	bon.append(_bon_row(tr("Klumpen"), fmt_num(found_total)))
	bon.append(_bon_row(tr("Kolonne"), fmt_num(crew)))
	bon.append(_bon_row(tr("Verdient"), fmt_eur(total_eur)))
	bon.append("-".repeat(BON_W))
	bon.append(_bon_row(tr("Bis zum Südpazifik"), fmt_num((EARTH_PATH - depth) / 1000.0) + " km"))
	bon.append(_bon_mid(tr("Wird fortgesetzt")))
	return "\n".join(bon)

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
	# "camp" = steht im Bohrlager, nicht im Garten
	"inge": {"name": "Frau Kowalski, Bergbau-Ingenieurin", "short": "Frau Kowalski", "camp": true,
		"look": {"shirt": "#c8641f", "pants": "#39424e", "skin": "#e6bd98", "hard": "#f4f4f0", "prop": "clipboard", "hair": "#8a8580", "style": "zopf", "glasses": "#7a2f2a", "smile": 0.1, "mood": -0.1, "h": 0.97, "arms": [0.1, 0.8]}},
	"funk": {"name": "Herr Krüger, über Funk", "short": "Herrn Krüger", "face": "kruger", "camp": true},
}
# Sprüche, wenn es gerade nichts zu besprechen gibt
var SMALL_TALK: Dictionary = {
	"kruger": ["Herr Krüger: „Ich gieße nur die Rosen.“ Er hat keine Gießkanne dabei.", "Herr Krüger: „Früher gab es hier noch Boden.“", "Herr Krüger: „Wenn Sie Wasser finden: Meins ist das nicht.“",
		"Herr Krüger: „Ihr Zwerg guckt mich an.“", "Herr Krüger: „Meine Frau fragt, ob Sie auch Kompost nehmen.“", "Herr Krüger: „Mittagsruhe. Ich sag es nur.“"],
	"geo": ["Dr. Weber: „Ammonit. Rund, geriffelt, sehr alt. Wie mein Professor.“", "Dr. Weber: „Im Sandstein, ab 30 Metern. Ich warte hier und fasse nichts an.“"],
	"post": ["Die Postbotin: „Ich hab nichts mehr für Sie. Seien Sie froh.“"],
	"amt": ["Herr Schulz: „Ich bin gar nicht hier.“"],
	"press": ["Frau Aydın: „Kein Kommentar ist auch ein Kommentar.“"],
	"inge": ["Frau Kowalski: „Ich rechne. Bitte nicht wackeln.“", "Frau Kowalski: „Der Balken da knarzt. Das ist gut. Schlimm wird es, wenn er aufhört.“", "Frau Kowalski: „Vor der weichen Stelle erst das Geld zählen, dann graben.“", "Frau Kowalski: „Nasser Hohlraum? Fünfzehn Sekunden Pause. Mehr Urlaub hatte ich seit Mai nicht.“"],
	"funk": ["Aus dem Funkgerät kommt Rauschen. Dann ein Rasenmäher.", "Herr Krüger: „Hier Krüger. Ende. Nein, Moment. Wie war das mit dem Knopf?“", "Herr Krüger: „Bei uns regnet es. Bei Ihnen auch?“"],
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
	# Besuche aus dem Bohrlager
	{"id": "k7", "npc": "kruger"},
	{"id": "geo2", "npc": "geo", "choices": ["Nehmen Sie sich ein Stück mit.", "Das macht 300 €."]},
	{"id": "press2", "npc": "press", "choices": ["Dunkel. Sehr dunkel.", "Man hört schon Neuseeland."]},
	# Im Bohrlager
	{"id": "i1", "npc": "inge"},
	{"id": "i2", "npc": "inge", "choices": ["Dreimal nass, kommt sofort.", "Geht auch Leitungswasser?"]},
	{"id": "i3", "npc": "inge"},
	{"id": "i4", "npc": "inge"},
	{"id": "i5", "npc": "inge", "choices": ["Ein Fangnetz unter der Kapsel.", "Nachtisch für die Kolonne."]},
	{"id": "i6", "npc": "inge"},
	{"id": "f1", "npc": "funk"},
	{"id": "f2", "npc": "funk", "choices": ["Immer schön am Rand abstützen.", "Warum graben Sie denn?"]},
	{"id": "f3", "npc": "funk"},
	{"id": "f4", "npc": "funk"},
]

const SAMPLES := 3             # so viele Wasserproben will Frau Kowalski

func samples() -> int:
	return int(flags.get("samples", 0))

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
		"k7": return chapter >= 1
		"geo2": return chapter >= 1 and depth >= 900.0
		"press2": return chapter >= 1 and depth >= 1000.0
		"i1": return chapter >= 1 and int(n["kumpel"]) >= 1
		"i2": return chapter >= 1 and enc.has("i1") and depth >= 1500.0
		"i3": return flag("probeQuest") and samples() >= SAMPLES
		"i4": return chapter >= 1 and enc.has("i1") and depth >= 12262.0
		"i5": return chapter >= 1 and enc.has("i1") and depth >= 20000.0
		"i6": return chapter >= 1 and enc.has("i1") and depth >= 33000.0 and depth < 35000.0
		"f1": return chapter >= 1 and depth >= 1200.0
		"f2": return chapter >= 1 and enc.has("f1") and depth >= 5000.0
		"f3": return chapter >= 1 and enc.has("f2") and depth >= 12500.0
		"f4": return chapter >= 1 and enc.has("f3") and depth >= 30000.0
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
		"k7": return ["Sie leben ja noch! Hannelore hat Ihnen einen Teller Suppe hingestellt. Am Dienstag.", "Ich habe so lange auf Ihr Loch aufgepasst. Es ist noch da.", "Nachts hört man es von da unten brummen. Ich schlafe seitdem besser."]
		"geo2": return ["Ist das Granit? Der ist über 300 Millionen Jahre alt!", "Und bei Ihnen liegt er neben den Mülltonnen. Darf ich?"]
		"i1": return ["Kowalski, Bergbau-Ingenieurin. Wer hat dieses Lager genehmigt?", "Ein Gartenzwerg mit Helm. Verstehe.", "Ich bleibe. Irgendjemand muss hier ja rechnen. Ihre Leute sind fleißig, aber eingeteilt sind sie nicht.", "Ab fünf Leuten lohnt sich das. Der Aushang dafür hängt an der Werkbank."]
		"i2": return ["Ich brauche Grundwasser aus der Tiefe. Drei Proben, aus drei nassen Hohlräumen.", "Alle anderen ärgern sich über Wasser. Sie bekommen dafür einen besseren Kapselmotor."]
		"i3": return ["Drei Proben, alle nass. So gründlich arbeitet nicht einmal das Amt.", "Das Wasser ist älter als jeder Fisch. Trinken Sie es bitte nicht.", "Der Motor ist eingestellt. Die Kapsel fährt ab jetzt ein Viertel schneller."]
		"i4": return ["Bei 12.262 Metern haben die Russen aufgehört. 180 Grad, der Bohrer wurde weich wie Nudeln.", "Wir haben einen Gartenschlauch. Ich schreibe das lieber nicht ins Protokoll."]
		"i5": return ["Gabbro. Ab hier wird es zäh, und ich habe noch Geld für genau eine Anschaffung.", "Was soll es sein?"]
		"i6": return ["Noch zwei Kilometer, dann ist die Kruste zu Ende. Darunter hat noch nie jemand gestanden.", "Ich habe meiner Mutter gesagt, ich bin auf Fortbildung."]
		"f1": return ["Hallo? Hier Krüger, vom Zaun. Hannelore hat das Funkgerät auf dem Dachboden gefunden.", "Ich wollte nur fragen, ob das Loch noch lange dauert. Die Leute parken schon bei uns."]
		"f2": return ["Krüger hier. Ich habe auch angefangen. Hinter den Rosen.", "Vierzig Zentimeter! An einem Nachmittag!"]
		"f3": return ["Ein Meter zehn. Hannelore sagt, ich soll zum Essen hochkommen. Ich habe gesagt: Ich bin auf der Sohle.", "Gefunden habe ich auch etwas. Eine Wäscheklammer. Dr. Weber wollte sie nicht."]
		"f4":
			if flag("krugerWhy"):
				return ["Zwei Meter. Ich höre jetzt auf.", "Sie haben mal gefragt, warum ich grabe. Es war so still am Zaun, seit Sie weg sind.", "Mein Schwager aus Köln will helfen. Ich schicke ihn mit dem Aufzug. Er redet viel vom Dom."]
			return ["Zwei Meter! Am Rand abgestützt, wie Sie gesagt haben. Hannelore hat ein Foto gemacht.", "Mein Schwager aus Köln will jetzt auch graben. Hier ist kein Platz mehr. Ich schicke ihn zu Ihnen. Er redet viel vom Dom."]
		"press2": return ["Ein ganzer Kilometer! Das kommt auf Seite eins. Seite zwei ist das Kürbisfest.", "Wie ist es denn so da unten?"]
	return []

func enc_reply(id: String, choice: int) -> Array:
	match id:
		"kq": return ["Das wäre wunderbar. Er ist golden, innen steht „H & K 1962“.", "Der müsste so ab zehn Metern liegen. Der Boden hier wandert ja."] if choice == 0 else ["Na gut. Dann sag ich Hannelore eben weiter, er ist beim Juwelier. Seit 1987."]
		"post": return ["Ordnung muss sein. Schönen Tag noch!"] if choice == 0 else ["Das hab ich jetzt nicht gesehen. Das Bauamt sieht sowas immer."]
		"press": return ["… Nach Neuseeland. Das kommt auf die Titelseite!", "Unsere Leser werden Ihnen bestimmt etwas spenden."] if choice == 0 else ["Aha. Ich schreibe einfach „Anwohner gräbt“. Montags ist eh nie was los."]
		"geo2": return ["Danke! Eins lege ich Ihnen schön hin. Schauen Sie mal beim Liegestuhl."] if choice == 0 else ["Dreihundert? Na gut. Die Uni zahlt, ich schreibe einfach „Werkzeug“ drauf."]
		"i2": return ["Danke. Nehmen Sie den Hohlraum mit der größten Wassergefahr. Das sagt man auch nicht oft."] if choice == 0 else ["Nein. Aber ich habe kurz darüber nachgedacht."]
		"i5": return ["Vernünftig. Bei einem Notaufstieg bleiben jetzt alle Klumpen und der halbe Korb da."] if choice == 0 else ["Es gibt Rote Grütze. Seit der Ansage graben alle ein Zehntel schneller."]
		"f2": return ["Abstützen, jawohl. Ich nehme die Tomatenstangen."] if choice == 0 else ["Ach. Nur so. Ende."]
		"press2": return ["„Dunkel.“ Sie machen es mir wirklich nicht leicht."] if choice == 0 else ["Schafe? Ich schreibe Schafe."]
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
		"geo2":
			if choice == 0:
				flags["granite"] = true
			else:
				_earn(300.0, "Dr. Weber zahlt 300 € für einen Stein.")
		"press2":
			flags["sheep"] = choice == 1
		"i2":
			flags["probeQuest"] = true
		"i3":
			flags["probeDone"] = true
			toast.emit("Neuer Motor: Die Kapsel fährt 25 % schneller.", "big")
		"i5":
			flags["net" if choice == 0 else "dessert"] = true
		"f2":
			flags["krugerWhy"] = choice == 1
		"f4":
			n["kumpel"] += 1
			toast.emit("Krügers Schwager gräbt jetzt mit. Er zählt als Kumpel.", "big")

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
	if at_camp():
		# Die Leute im Garten warten oben, dafür leuchtet die Lampe am Aufzug
		if teams_waiting() > 0:
			out.append(tr("★ Kolonne einteilen, der Aushang hängt an der Werkbank"))
		if not pending_for("inge").is_empty():
			out.append(tr("★ Frau Kowalski hat etwas zu besprechen"))
		if not pending_for("funk").is_empty():
			out.append(tr("★ Im Lager rauscht das Funkgerät"))
		if flag("probeQuest") and samples() < SAMPLES:
			out.append(tr("★ Wasser aus nassen Hohlräumen: %d von %d Proben") % [samples(), SAMPLES])
		return out
	if flag("ringQuest") and not flag("ringGiven"):
		out.append(tr("★ Ring zu Herrn Krüger bringen") if flag("ringFound") else tr("★ Krügers Ehering finden (ab 10 m)"))
	if flag("geoQuest") and not flag("geoDone"):
		out.append(tr("★ Dr. Weber den Ammoniten zeigen") if book.has("ammonit") else tr("★ Einen Ammoniten für Dr. Weber finden"))
	if garden_waiting():
		out.append(tr("★ Jemand im Garten will mit dir reden"))
	return out

## Möchte oben im Garten jemand etwas besprechen?
func garden_waiting() -> bool:
	for npc in ["kruger", "post", "geo", "amt", "press"]:
		if not pending_for(npc).is_empty():
			return true
	return false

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

## Wie viele Bilder das Album hat. Die aus der Tiefe zählen erst, wenn man dort ist.
func album_size() -> int:
	return FINDS.filter(func(F): return int(F.get("ch", 0)) <= chapter).size()

## Wie viele verschiedene Fundstücke eines Kapitels kleben im Album?
func book_count(page: int) -> int:
	return FINDS.filter(func(F): return int(F.get("ch", 0)) == page and book.has(F["id"])).size()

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
	# Seite 2 im Album: alles unter dem Granit
	{"id": "pyrit", "ch": 1, "name": "Pyrit", "fact": "Katzengold. Die Katze will es zurück.", "r": 0, "val": 250, "layers": [4, 5, 6]},
	{"id": "granat", "ch": 1, "name": "Granat", "fact": "Der Edelstein. Kein Grund wegzulaufen.", "r": 1, "val": 1500, "layers": [4, 5, 6]},
	{"id": "olivin", "ch": 1, "name": "Olivin", "fact": "Grün und von ganz unten. Passt zu keinem Sofa.", "r": 1, "val": 2000, "layers": [5, 6]},
	{"id": "turmalin", "ch": 1, "name": "Turmalin", "fact": "Zieht bei Wärme Staub an. Wie jedes Regal.", "r": 2, "val": 6000, "layers": [4, 5]},
	{"id": "silber", "ch": 1, "name": "Silberader", "fact": "Läuft schwarz an, wenn man nicht hinsieht. Sonst auch.", "r": 2, "val": 8000, "layers": [4, 5, 6]},
	{"id": "meissel", "ch": 1, "name": "Sowjetischer Bohrmeißel", "fact": "1984 abgebrochen. Der Besitzer sucht bestimmt noch.", "r": 3, "val": 40000, "layers": [4, 5, 6]},
]
var SONAR_KINDS: Array = [
	{"id": "metall", "name": "Metallsignal", "pool": ["muenze", "hufeisen", "gold", "silber", "meissel"]},
	{"id": "fossil", "name": "Fossilien-Echo", "pool": ["haizahn", "ammonit", "dino"]},
	{"id": "hohl", "name": "Kristall-Hohlraum", "pool": ["achat", "kristall", "gold", "granat", "turmalin", "olivin"]},
]
var bag: Array = []            # eingesammelte, noch nicht aufgeklopfte Klumpen (IDs)
var book: Dictionary = {}      # Sammelbuch: ID -> Anzahl
var found_total := 0
var best_rarity := -1
var sonar: Dictionary = {}     # aktuelles Echolot-Ziel: {"d": Tiefe, "k": Art}


func _ready() -> void:
	_setup_input()
	_setup_chapters()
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

## Wert der Ausrüstung, die in diesem Kapitel die Aufgabe hat (power, cap, light, travel).
func role(r: String) -> float:
	return tier(ch["roles"][r])

func role_lv(r: String) -> int:
	return lv[ch["roles"][r]]

func power() -> float:
	return role("power")

func cap_kg() -> float:
	return role("cap")

func lamp_max() -> float:
	return role("light")

func climb_v() -> float:
	return role("travel") * (1.25 if in_capsule() and flag("probeDone") else 1.0)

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
		var hard := float(L["hard"]) * (10.0 if is_blunt() else 1.0) / site_x("speed")
		var step := minf(rest / hard, minf(float(L["to"]) - depth, max_m - m))
		if step <= 0.0:
			break
		depth += step
		m += step
		val += step * KG_PER_M * float(L["price"]) * site_x("price")
		rest -= step * hard
	return {"m": m, "kg": m * KG_PER_M, "val": val}

## Handwerkzeug im Granit: Es geht noch, aber man merkt, dass etwas Größeres her muss.
func is_blunt() -> bool:
	return depth >= float(ch.get("blunt_from", INF))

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
	if k == ch["roles"]["light"]:
		batt = lamp_max()
	toast.emit(tr("%s gekauft!") % tr(n["name"]), "big")
	Sfx.play("buy")
	save_game()
	return true

func mod_is(id: String) -> bool:
	return not mod.is_empty() and mod["id"] == id

## Hinweise, die in Kapitel 2 nur stören würden: Dort soll man planen, nicht Zettel lesen.
func hint(t: String, kind: String = "") -> void:
	if not in_capsule():
		toast.emit(t, kind)

# ---------- Trupps, ab Kapitel 2 ----------
var teams: Dictionary = {}        # "kumpel0" -> 0 oder 1: Helfer, Stufe und gewählter Trupp
var last_site := ""               # Art der letzten Stelle, für Abwechsler, Sturköpfe und Vorarbeiter
var pick_wait := 0.0              # so lange hängen die Schilder schon ohne Antwort
var digging := false              # der Spieler gräbt gerade selbst, setzt main.gd
var away := false                 # der Spieler ist nicht auf der Sohle, setzt main.gd

func team_pairs(h: String) -> Array:
	return ch.get("teams", {}).get(h, [])

func has_team(id: String) -> bool:
	for h in ch.get("teams", {}):
		for i in 3:
			if teams.has(h + str(i)) and ch["teams"][h][i][int(teams[h + str(i)])]["id"] == id:
				return true
	return false

## Darf diese Gruppe auf dieser Stufe schon eingeteilt werden?
func team_open(h: Dictionary, i: int) -> bool:
	return int(n[h["id"]]) >= int(h["double"][i])

## Wie viele Entscheidungen warten an der Werkbank?
func teams_waiting() -> int:
	var sum := 0
	for h in HELPERS:
		for i in team_pairs(h["id"]).size():
			if team_open(h, i) and not teams.has(h["id"] + str(i)):
				sum += 1
	return sum

## Umschulen kostet, was die Kolonne sonst in einer Minute verdient. Die erste Wahl ist frei.
func retrain_cost() -> float:
	return maxf(1000.0, ceilf(crew_eur() / 10.0) * 600.0)

func pick_team(h: Dictionary, i: int, k: int) -> bool:
	var key: String = h["id"] + str(i)
	if not team_open(h, i) or int(teams.get(key, -1)) == k:
		return false
	if teams.has(key):
		var c := retrain_cost()
		if eur < c:
			return false
		eur -= c
	teams[key] = k
	save_game()
	return true

## Was die Trupps gerade aus der ganzen Kolonne herausholen.
func team_x() -> float:
	var x := 1.0
	if digging and not away and has_team("mit"):
		x *= 1.4
	if away and has_team("allein"):
		x *= 1.4
	if flag("dessert"):
		x *= 1.1
	if not site.is_empty():
		if has_team("treu" if site.get("same", false) else "bunt"):
			x *= 1.3
		if float(site["left"]) <= 25.0 and has_team("end"):
			x *= 2.0
	return x

## Die Werte einer Stelle samt Trupps, für die laufende Stelle und für die Schilder.
func spot_x(o: Dictionary, what: String) -> float:
	var v := float(o.get(what, 1.0))
	match what:
		"speed":
			v *= (1.4 if o.get("id", "") == "weich" and has_team("eil") else 1.0) * (1.25 if has_team("druck") else 1.0)
		"price":
			v *= (1.4 if o.get("id", "") == "erz" and has_team("erz") else 1.0) * (1.4 if has_team("kern") else 1.0)
	return v

# ---------- Stellen, ab Kapitel 2 ----------
signal site_event(what: String)   # "wasser", "fund" oder "fertig"
const PRIZE_STEP := 5000.0
var site: Dictionary = {}         # hier gräbt die Kolonne gerade
var offers: Array = []            # die drei Schilder
var prizes := 0                   # so viele Tiefenprämien liegen schon hinter einem

func site_x(what: String) -> float:
	return spot_x(site, what)

func roll_sites() -> void:
	offers = []
	for s in ch.get("sites", []):
		var o := {"id": s["id"], "name": s["name"], "speed": s["speed"].pick_random(), "price": s["price"].pick_random()}
		if s.has("risk"):
			o["risk"] = s["risk"].pick_random()
			o["nass"] = randf() < float(o["risk"])
			# Der Fund ist so viel wert wie knapp zwei Minuten Arbeit
			var worth := maxf(crew_eur() * 110.0, cap_kg() * float(current_layer()["price"]) * 0.8) * (1.5 if has_team("greifer") else 1.0)
			var round_to := pow(10.0, floorf(log(worth) / log(10.0)) - 1.0)
			o["fund"] = roundf(worth / round_to) * round_to
		offers.append(o)
	if has_team("xxl"):
		var big: Dictionary = offers.pick_random()
		var best: String = {"erz": "price", "weich": "speed", "hohl": "fund"}[big["id"]]
		big[best] = float(big[best]) * 1.5
		big["xxl"] = true
	offers.shuffle()

func choose_site(i: int) -> void:
	site = offers[i]
	site.merge({"left": float(ch["site_time"]), "d0": depth, "e0": total_eur, "half": false, "wet": 0.0, "same": offers[i]["id"] == last_site})
	last_site = site["id"]
	pick_wait = 0.0
	offers = []
	save_game()

## Die Zeit läuft auch weiter, während man oben ist. Zur Halbzeit zeigt der Hohlraum, was drin ist.
func update_site(delta: float) -> void:
	if site.is_empty():
		_foreman(delta)
		return
	site["left"] = float(site["left"]) - delta
	site["wet"] = maxf(0.0, float(site["wet"]) - delta)
	if site.has("risk") and not site["half"] and float(site["left"]) < float(ch["site_time"]) / 2.0:
		site["half"] = true
		if site.get("nass", false):
			site["wet"] = 5.0 if has_team("pumpe") else 15.0
			if flag("probeQuest") and not flag("probeDone"):
				flags["samples"] = samples() + 1
			site_event.emit("wasser")
		else:
			eur += float(site["fund"])
			total_eur += float(site["fund"])
			site_event.emit("fund")
	if float(site["left"]) <= 0.0:
		site_event.emit("fertig")
		site = {}
		save_game()

## Der Vorarbeiter schickt die Kolonne wieder an die letzte Stelle, wenn sich niemand meldet.
func _foreman(delta: float) -> void:
	if not in_capsule() or last_site == "" or not has_team("wahl"):
		return
	pick_wait += delta
	if pick_wait < 10.0:
		return
	if offers.is_empty():
		roll_sites()
	for i in offers.size():
		if offers[i]["id"] == last_site:
			choose_site(i)
			return

func prize_eur() -> float:
	return roundf(PRIZE_STEP * KG_PER_M * float(current_layer()["price"]) * float(ch.get("site_prize", 0.0)) * (2.0 if has_team("praemie") else 1.0))

## Alle 5 km gibt es Geld. So lohnt sich Tiefe auch dann, wenn kein Auftrag mehr offen ist.
func check_prize() -> void:
	var now := int(depth / PRIZE_STEP)
	if now > prizes:
		prizes = now
		eur += prize_eur()
		total_eur += prize_eur()
		toast.emit(tr("Tiefenprämie: %s für den nächsten Fünfer.") % fmt_eur(prize_eur()), "money")
		Sfx.play("coins")

## Was in der Tiefe als Nächstes kommt: [Meter bis dahin, Name].
func next_below() -> Array:
	var m := next_milestone()
	var best: Array = [] if m.is_empty() else [float(m["d"]) - depth, tr(m["name"])]
	if in_capsule():
		var way := (prizes + 1) * PRIZE_STEP - depth
		if best.is_empty() or way < best[0]:
			best = [way, tr("Tiefenprämie %s") % fmt_eur(prize_eur())]
	return best

func roll_mod() -> Dictionary:
	if MODS.is_empty():
		mod = {}
		return mod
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
	var bon := PackedStringArray([_bon_mid(text("bon_head")), _bon_mid(text("bon_sub")), "-".repeat(BON_W)])
	bon.append(_bon_row(text("bon_trip") % [trips + 1, fmt_num(load_kg, 1)], fmt_eur(roundf(load_val))))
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
	if has_team("ladung"):
		m *= 1.5
		bon.append(_bon_row(tr("Vollgeladen"), fmt_x(1.5)))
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
		toast.emit(text("knapp"), "gold")
	if total > best_trip:
		if trips > 1:
			hint(text("record") % fmt_eur(total), "money")
		best_trip = total
	load_kg = 0.0
	load_val = 0.0
	save_game()

func helper_rate() -> float:
	var sum := 0.0
	for h in HELPERS:
		sum += float(h["rate"]) * int(n[h["id"]]) * pow(2.0, _doubled(h))
	if float(site.get("wet", 0.0)) > 0.0:
		return 0.0   # alle schöpfen Wasser
	return sum * tool_crew() * (1.5 if ex.has("coffee") else 1.0) * (2.0 if ex.has("shift") else 1.0) * (3.0 if mod_is("mole") or mod_is("crew") else 1.0) * team_x()

## So viel stärker macht das Werkzeug die ganze Kolonne.
func tool_crew() -> float:
	return float(TRACKS[ch["roles"]["power"]]["tiers"][role_lv("power")].get("crew", 1.0))

## Wie oft hat sich die Leistung dieser Helfer schon verdoppelt?
func _doubled(h: Dictionary) -> int:
	return h.get("double", []).filter(func(at): return int(n[h["id"]]) >= at).size()

## Ab wie vielen Helfern dieser Art es das nächste Mal doppelt so schnell geht, 0 = gar nicht mehr.
func next_double(h: Dictionary) -> int:
	for at in h.get("double", []):
		if int(n[h["id"]]) < at:
			return at
	return 0

## So schnell sinkt die Sohle durch die Helfer, in m/s.
func crew_speed() -> float:
	return helper_rate() * site_x("speed") / (float(current_layer()["hard"]) * (10.0 if is_blunt() else 1.0))

## Was die Helfer dabei verdienen, in € pro Sekunde.
func crew_eur() -> float:
	return crew_speed() * KG_PER_M * float(current_layer()["price"]) * site_x("price")

## kg pro Sekunde, die das Becherwerk aus dem Korb holt.
func haul_rate() -> float:
	var sum := 0.0
	for h in HELPERS:
		sum += float(h.get("haul", 0.0)) * int(n[h["id"]])
	return sum * (2.0 if has_team("band") else 1.0)

## Verkauft laufend aus dem Korb, ohne Boni. Wer selbst hochfährt, bekommt mehr.
func haul(delta: float) -> void:
	var kg := minf(load_kg, haul_rate() * delta)
	if kg <= 0.0:
		return
	var val := load_val * kg / load_kg
	load_kg -= kg
	load_val -= val
	sold_kg += kg
	eur += val
	total_eur += val

## Ist das Angebot schon zu sehen?
func unlocked(item: Dictionary) -> bool:
	for id in item.get("needs", {}):
		if int(n[id]) < int(item["needs"][id]):
			return false
	return true

## Das Sparziel: ["Name", Preis, reicht das Geld?]. Reicht es für etwas, dann das Teuerste davon.
func goal() -> Array:
	var best: Array = []
	var offers: Array = []
	for k in TRACKS:
		if not next_tier(k).is_empty():
			offers.append([next_tier(k)["name"], float(next_tier(k)["cost"])])
	for h in HELPERS:
		if unlocked(h):
			offers.append([h["name"], helper_cost(h)])
	for e in EXTRAS:
		if unlocked(e) and not ex.has(e["id"]):
			offers.append([e["name"], float(e["cost"])])
	for o in offers:
		var can: bool = eur >= o[1]
		if best.is_empty() or (can and (not best[2] or o[1] > best[1])) or (not can and not best[2] and o[1] < best[1]):
			best = [o[0], o[1], can]
	return best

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
	elif int(n[h["id"]]) in h.get("double", []):
		toast.emit(tr("Eingespielt! %s ×%d: Alle arbeiten ab jetzt doppelt so schnell.") % [tr(h["name"]), n[h["id"]]], "gold")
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
		if _quest_done(q):
			q_done[q["id"]] = true
			eur += float(q["r"])
			total_eur += float(q["r"])
			toast.emit(tr("Abgehakt: %s. Dafür gibt es %s.") % [tr(q["t"]), fmt_eur(q["r"])], "big")
			Sfx.play("stamp")
			Sfx.play("quest", 1.0, -6.0)

## Ab Kapitel 2 steht im Auftrag selbst, was er verlangt.
func _quest_done(q: Dictionary) -> bool:
	if q.has("lv"):
		return int(lv[q["lv"]]) >= int(q["v"])
	if q.has("book"):
		return book_count(1) >= int(q["book"])
	if q.has("n"):
		return int(n[q["n"]]) >= int(q["v"])
	if q.has("d"):
		return depth >= float(q["d"])
	if q.has("ex"):
		return ex.has(q["ex"])
	return quest_ok(q["id"])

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

## Was in einem Kristall-Hohlraum steckt.
func crystal_find() -> Dictionary:
	if layer_idx(depth) >= 4:
		var roll := randf()
		return find_by_id("silber" if roll < 0.2 or layer_idx(depth) > 5 else ("granat" if roll < 0.35 else "turmalin"))
	return find_by_id("gold" if randf() < 0.1 else "kristall")

## Echolot: setzt ein Ziel knapp unter der Sohle, erreichbar in einem Gang.
func new_sonar() -> void:
	if not sonar.is_empty() or is_blunt():
		return
	# Nur, was es in dieser Schicht auch gibt: Im Gneis liegen keine Fossilien
	var li := layer_idx(depth)
	var kinds: Array = SONAR_KINDS.filter(func(s): return FINDS.any(func(F): return F["id"] in s["pool"] and li in F["layers"]))
	var k: Dictionary = kinds[randi() % kinds.size()]
	var reach := cap_kg() / KG_PER_M
	var d := depth + minf(reach * 0.85, 1.2 + randf() * maxf(1.0, reach * 0.7))
	sonar = {"d": d, "k": k["id"]}
	hint(tr("Echolot: %s %s unter der Sohle!") % [tr(k["name"]), fmt_len(d - depth)], "big")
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
## way = Meter bis zur Basis
func return_zone(way: float, at_base: bool) -> String:
	if at_base:
		return "bereit"
	# Die Kapsel braucht einen Moment zum Anfahren und Bremsen, hat dafür insgesamt weniger Zeit
	var need := maxf(0.0, way) / climb_v() + (1.5 if in_capsule() else 0.0)
	var margin := batt - need
	if margin > need * 0.8 + (6.0 if in_capsule() else 10.0):
		return "sicher"
	if margin > 2.0:
		return "knapp"
	return "riskant"


# ---------- Speichern ----------
# Spielstand stammt aus einer neueren Version des Spiels: nicht überschreiben
var save_locked := false

func save_game() -> void:
	if save_locked:
		return
	var data := {
		"v": SAVE_VERSION, "ch": chapter, "base": base_depth,
		"depth": depth, "eur": eur, "total_eur": total_eur, "load_kg": load_kg, "load_val": load_val,
		"lv": lv, "trips": trips, "sold_kg": sold_kg, "streak": streak, "best_trip": best_trip,
		"bag": bag, "book": book, "found_total": found_total, "best_rarity": best_rarity, "sonar": sonar,
		"n": n, "ex": ex, "q_done": q_done, "best_mult": best_mult, "best_load": best_load,
		"flags": flags, "enc": enc, "site": site, "teams": teams, "last_site": last_site, "ms": ms, "t": Time.get_unix_time_from_system(),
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
	var version := int(data.get("v", 1))
	if version > SAVE_VERSION:
		save_locked = true
		push_warning("Spielstand Version %d ist neuer als das Spiel, er bleibt unangetastet." % version)
		return false
	if version < SAVE_VERSION:
		_migrate(data, version)
	visiting = false
	set_chapter(int(data.get("ch", 0)))
	base_depth = float(data.get("base", 0.0))
	depth = float(data.get("depth", 0.0))
	if in_capsule():
		base_depth = minf(base_depth, depth - SUMP)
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
	teams = data.get("teams", {})
	last_site = data.get("last_site", "")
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
	prizes = int(depth / PRIZE_STEP)
	offers = []
	site = {}   # nachts zählt die Stelle nicht mit
	_night_shift(float(data.get("t", 0.0)))
	site = data.get("site", {})
	return true

const NIGHT_MAX := 3600.0      # länger als eine Stunde arbeitet nachts niemand
const NIGHT_PACE := 0.1        # und auch nicht so schnell wie unter Aufsicht
var night_eur := 0.0           # Verdienst der Nachtschicht, main.gd meldet ihn

## Die Kolonne hat weitergearbeitet, während das Spiel aus war. Nur Geld, die Tiefe bleibt.
func _night_shift(since: float) -> void:
	var gone := Time.get_unix_time_from_system() - since
	night_eur = 0.0
	if chapter == 0 or since <= 0.0 or gone < 120.0:
		return
	night_eur = roundf(crew_eur() * minf(gone, NIGHT_MAX) * NIGHT_PACE * (3.0 if has_team("nacht") else 1.0))
	eur += night_eur
	total_eur += night_eur

## Hebt einen alten Spielstand auf die aktuelle Version. Vorher wird er einmal gesichert.
func _migrate(data: Dictionary, from: int) -> void:
	var backup := SAVE_PATH.replace(".json", "_v%d.json" % from)
	if not FileAccess.file_exists(backup):
		DirAccess.copy_absolute(ProjectSettings.globalize_path(SAVE_PATH), ProjectSettings.globalize_path(backup))
	if from < 2:
		# Vor Kapitel 2 gab es nur den Garten, egal wie tief das Loch schon war
		data["ch"] = 0
		data["base"] = 0.0


func reset_game() -> void:
	save_locked = false
	visiting = false
	set_chapter(0)
	base_depth = ch["base"]
	origin = 0.0
	depth = 0.0; eur = 0.0; total_eur = 0.0; load_kg = 0.0; load_val = 0.0
	trips = 0; sold_kg = 0.0; streak = 0; best_trip = 0.0; mod = {}
	bag = []; book = {}; found_total = 0; best_rarity = -1; sonar = {}
	_reset_counters(); ex = {}; q_done = {}; best_mult = 1.0; best_load = 0.0
	flags = {}; enc = {}; ms = 0; site = {}; offers = []; prizes = 0
	teams = {}; last_site = ""; pick_wait = 0.0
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
	_add_key("blast", KEY_R)
	_add_key("dig_key", KEY_SPACE)
	_add_key("mute", KEY_M)
	for i in 3:
		_add_key("site%d" % (i + 1), (KEY_1 + i) as Key)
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
