extends RefCounted
## Kapitel 2: das Bohrlager, vom Granit bis zum Erdmantel.
## Nur Daten, keine Regeln. Game.set_chapter() übernimmt sie.

const DATA := {
	"gauge": [800.0, 35000.0],
	"capsule": true,         # man fährt mit der Kapsel, statt zu klettern
	"down": 2.0,             # so viel schneller geht es runter als hoch
	"dig_power": 0.15,       # Kraft eines Schlags bei Klickkraft ×1
	"cooldown": [0.12],      # Pause zwischen zwei Schlägen
	"auto_from": 0,          # gedrückt halten hämmert von Anfang an
	"roles": {"power": "drill", "cap": "basket", "light": "cool", "travel": "motor"},

	# Granit steht noch in Kapitel 1. Preis und Härte steigen zusammen: Tieferes Gestein
	# bremst, zahlt aber genauso gut, bis die nächste Ausrüstung kommt.
	"layers": [
		{"name": "Gneis", "to": 20000.0, "hard": 10.0, "price": 12.0, "base": Color("#8a767a"), "spot": Color("#d9c4c6")},
		{"name": "Gabbro", "to": 35000.0, "hard": 24.0, "price": 30.0, "base": Color("#43544f"), "spot": Color("#8fa79c")},
		{"name": "Erdmantel", "to": 1.0e9, "hard": 45.0, "price": 60.0, "base": Color("#a83c1e"), "spot": Color("#f0a050")},
	],

	# "crew" = so viel stärker macht das Werkzeug die ganze Kolonne
	"tracks": {
		"drill": {"label": "Werkzeug", "unit": "Du ×%s", "tiers": [
			{"name": "Bohrhammer, gebraucht", "v": 2.0},
			{"name": "Bohrhammer, neu", "ad": "Riecht noch nach Laden.", "cost": 8000, "v": 5.0, "crew": 1.1},
			{"name": "Diamanthammer", "ad": "Zum Verloben leider zu schwer.", "cost": 28000, "v": 12.0, "crew": 1.2},
			{"name": "Kernbohrer", "ad": "Der Kern ist gratis dabei.", "cost": 120000, "v": 30.0, "crew": 1.35},
			{"name": "Plasmabohrer", "ad": "Bitte nicht zum Grillen benutzen.", "cost": 380000, "v": 75.0, "crew": 1.5}]},
		"basket": {"label": "Korb", "unit": "%s kg pro Fahrt", "tiers": [
			{"name": "Hängekorb", "v": 500.0},
			{"name": "Doppelkorb", "ad": "Wie der alte, nur zweimal.", "cost": 12000, "v": 1500.0},
			{"name": "Großkorb", "ad": "Hat schon einmal einen Kleinwagen gehoben.", "cost": 40000, "v": 4000.0},
			{"name": "Containerkorb", "ad": "Umzugsfirmen fragen schon nach.", "cost": 150000, "v": 10000.0},
			{"name": "Güterwaggon", "ad": "Hatte hier unten noch nie Verspätung.", "cost": 480000, "v": 25000.0}]},
		"cool": {"label": "Kühlung", "unit": "%s s Kühlmittel", "tiers": [
			{"name": "Gartenschlauch", "v": 40.0},
			{"name": "Kühltank", "ad": "Passt genau neben die Getränke.", "cost": 6000, "v": 60.0},
			{"name": "Kühlkreislauf", "ad": "Das Wasser kommt zurück. Meistens.", "cost": 20000, "v": 80.0},
			{"name": "Kältemaschine", "ad": "Macht nebenbei Eiswürfel.", "cost": 80000, "v": 120.0}]},
		"motor": {"label": "Antrieb", "unit": "%s m/s hoch", "tiers": [
			{"name": "Rasenmähermotor", "v": 10.0},
			{"name": "Förderhaspel", "ad": "Bitte die Haare zusammenbinden.", "cost": 10000, "v": 30.0},
			{"name": "Fördermaschine", "ad": "Der Magen kommt mit der nächsten Fahrt.", "cost": 32000, "v": 80.0},
			{"name": "Raketenwinde", "ad": "Der Gurt wird nachgeliefert.", "cost": 110000, "v": 200.0}]},
	},

	"mods": [],              # keine Fahrt-Karten, hier wählt man die Stelle selbst
	# Die Werte sind so eng gewählt, dass keine Stelle eine andere in allem schlägt:
	# Erz bringt immer mehr Geld als Weiches, Weiches immer mehr Tiefe, der Hohlraum ist Glückssache.
	# Drei Stellen zur Wahl. speed und price gelten für Kolonne und Spieler, gewürfelt wird
	# aus der Liste. "risk" = Chance auf Wasser zur Halbzeit, sonst gibt es den Fund.
	"site_time": 75.0,       # s, so lange bleibt man an einer Stelle
	"site_prize": 0.25,      # Tiefenprämie: Anteil am Wert der letzten 5 km
	"sites": [
		{"id": "erz", "name": "Erzader", "speed": [0.4], "price": [3.0, 3.4, 3.8]},
		{"id": "weich", "name": "Weiche Stelle", "speed": [2.4, 3.0, 3.6], "price": [0.25]},
		{"id": "hohl", "name": "Hohlraum", "speed": [1.0], "price": [0.8], "risk": [0.2, 0.4, 0.6]},
	],
	# Die Kolonne: gräbt immer weiter, auch wenn man oben ist. "double" = ab so vielen verdoppelt
	# sich die Leistung aller dieser Helfer, "haul" = kg pro Sekunde aus dem Korb nach oben,
	# "needs" = erst zu sehen, wenn man so viele davon hat.
	"helpers": [
		{"id": "kumpel", "name": "Kumpel", "rate": 0.4, "cost": 800, "growth": 1.3, "double": [5, 15, 30], "desc": "Heißt so und ist auch einer."},
		{"id": "bagger", "name": "Minibagger", "rate": 2.4, "cost": 12000, "growth": 1.3, "double": [5, 15, 30], "needs": {"kumpel": 3}, "desc": "Passt durch jede Gartentür."},
		{"id": "bohrer", "name": "Brunnenbohrer", "rate": 18.0, "cost": 120000, "growth": 1.3, "double": [5, 15, 30], "needs": {"bagger": 5}, "desc": "Sucht Wasser. Sag ihm nichts."},
		{"id": "band", "name": "Becherwerk", "rate": 0.0, "haul": 6.0, "cost": 2500, "growth": 1.6, "needs": {"kumpel": 1}, "desc": "Leert den Korb, während du gräbst."},
	],
	# Trupps: Bei 5, 15 und 30 Helfern entscheidet man, worauf sich die Gruppe versteht.
	# Je zwei zur Wahl, die Regeln dazu stehen in game_state.gd unter "Trupps".
	"teams": {
		"kumpel": [
			[{"id": "erz", "name": "Erztrupp", "desc": "Erzader: Geld ×1,4"}, {"id": "eil", "name": "Eiltrupp", "desc": "Weiche Stelle: Tempo ×1,4"}],
			[{"id": "mit", "name": "Mitmacher", "desc": "Gräbst du mit: alle ×1,4"}, {"id": "allein", "name": "Selbstläufer", "desc": "Bist du oben: alle ×1,4"}],
			[{"id": "bunt", "name": "Abwechsler", "desc": "Neue Stelle: alle ×1,3"}, {"id": "treu", "name": "Sturköpfe", "desc": "Gleiche Stelle: alle ×1,3"}]],
		"bagger": [
			[{"id": "greifer", "name": "Großer Greifer", "desc": "Fund im Hohlraum ×1,5"}, {"id": "pumpe", "name": "Pumpe an Bord", "desc": "Wasser: 5 statt 15 s"}],
			[{"id": "ladung", "name": "Vollgeladen", "desc": "Was du hochbringst: ×1,5"}, {"id": "band", "name": "Fließband", "desc": "Becherwerke ×2 so schnell"}],
			[{"id": "xxl", "name": "Große Schilder", "desc": "Eine Stelle ist XXL: ×1,5"}, {"id": "wahl", "name": "Vorarbeiter", "desc": "Wählt nach 10 s wie zuletzt"}]],
		"bohrer": [
			[{"id": "praemie", "name": "Tiefbohrer", "desc": "Tiefenprämie ×2"}, {"id": "probe", "name": "Probebohrung", "desc": "Schild zeigt, ob es nass ist"}],
			[{"id": "kern", "name": "Kernproben", "desc": "Geld ×1,4 an jeder Stelle"}, {"id": "druck", "name": "Voller Druck", "desc": "Tempo ×1,25 an jeder Stelle"}],
			[{"id": "end", "name": "Endspurt", "desc": "Letzte 25 s: alle ×2"}, {"id": "nacht", "name": "Nachtschicht", "desc": "Spiel aus: Verdienst ×3"}]],
	},
	# Jedes Extra nimmt einem einen Handgriff ab
	"extras": [
		{"id": "boss", "name": "Lagermeisterin", "cost": 5000, "needs": {"kumpel": 1}, "desc": "Zieht mit dem Lager hinterher. Nur 10 € pro Meter.", "have": "Packt schon wieder."},
		{"id": "nose", "name": "Spürmaulwurf", "cost": 4000, "needs": {"kumpel": 1}, "desc": "Bringt dir jeden Klumpen. Will gestreichelt werden.", "have": "Hat eine Spur."},
		{"id": "shift", "name": "Drei-Schicht-Betrieb", "cost": 250000, "needs": {"bohrer": 1}, "desc": "Alle Helfer ×2. Einer kocht immer Kaffee.", "have": "Frühstück gibt es jetzt dreimal."},
	],
	"quests": [
		{"id": "c_kumpel", "t": "Stell einen Kumpel ein", "r": 400, "n": "kumpel", "v": 1},
		{"id": "c_five", "t": "Hab 5 Kumpel in der Kolonne", "r": 1500, "n": "kumpel", "v": 5},
		{"id": "c_band", "t": "Häng ein Becherwerk in den Schacht", "r": 1500, "n": "band", "v": 1},
		{"id": "c_1000", "t": "Erreiche 1.000 m Tiefe", "r": 2000, "d": 1000.0},
		{"id": "c_boss", "t": "Finde jemanden, der das Lager umzieht", "r": 2500, "ex": "boss"},
		{"id": "c_bagger", "t": "Kauf einen Minibagger", "r": 4000, "n": "bagger", "v": 1},
		{"id": "c_2000", "t": "Erreiche 2 km Tiefe", "r": 6000, "d": 2000.0},
		{"id": "c_bagger5", "t": "Hab 5 Minibagger in der Kolonne", "r": 15000, "n": "bagger", "v": 5},
		{"id": "c_5000", "t": "Erreiche 5 km Tiefe", "r": 25000, "d": 5000.0},
		{"id": "c_gneis", "t": "Erreiche den Gneis bei 10 km", "r": 40000, "d": 10000.0},
		{"id": "c_kola", "t": "Grab tiefer als das Kola-Bohrloch", "r": 60000, "d": 12262.0},
		{"id": "c_kumpel15", "t": "Hab 15 Kumpel in der Kolonne", "r": 30000, "n": "kumpel", "v": 15},
		{"id": "c_kern", "t": "Kauf den Kernbohrer", "r": 30000, "lv": "drill", "v": 3},
		{"id": "c_15000", "t": "Erreiche 15 km Tiefe", "r": 40000, "d": 15000.0},
		{"id": "c_bohrer", "t": "Kauf einen Brunnenbohrer", "r": 40000, "n": "bohrer", "v": 1},
		{"id": "c_book", "t": "Klebe 4 Bilder aus der Tiefe ins Album", "r": 60000, "book": 4},
		{"id": "c_gabbro", "t": "Erreiche den Gabbro bei 20 km", "r": 80000, "d": 20000.0},
		{"id": "c_shift", "t": "Führ den Drei-Schicht-Betrieb ein", "r": 60000, "ex": "shift"},
		{"id": "c_25000", "t": "Erreiche 25 km Tiefe", "r": 100000, "d": 25000.0},
		{"id": "c_bohrer5", "t": "Hab 5 Brunnenbohrer in der Kolonne", "r": 120000, "n": "bohrer", "v": 5},
		{"id": "c_30000", "t": "Erreiche 30 km Tiefe", "r": 150000, "d": 30000.0},
		{"id": "c_mantel", "t": "Grab bis zum Erdmantel bei 35 km", "r": 300000, "d": 35000.0},
	],

	"milestones": [
		{"d": 828.0, "name": "Burj Khalifa", "t": "Das höchste Haus der Welt passt jetzt ins Loch. Es müsste nur jemand umdrehen."},
		{"d": 1000.0, "name": "1 Kilometer", "t": "Ein Kilometer. Zum Bäcker ist es jetzt weiter als je zuvor.", "big": true},
		{"d": 4000.0, "name": "Tiefste Mine", "t": "So tief wie die tiefste Mine der Welt. Dort gibt es Gold. Hier gibt es dich."},
		{"d": 8849.0, "name": "Mount Everest", "t": "Der Mount Everest passt jetzt kopfüber ins Loch. Der Schnee fällt raus."},
		{"d": 10000.0, "name": "Gneis", "t": "Gneis. Sieht aus wie Granit, der zu lange auf der Heizung lag.", "big": true},
		{"d": 10935.0, "name": "Marianengraben", "t": "Tiefer als der Marianengraben. Und deutlich trockener."},
		{"d": 12262.0, "name": "Kola-Bohrloch", "t": "Tiefer als das tiefste Bohrloch der Welt. In Russland klingelt ein Telefon.", "big": true},
		{"d": 20000.0, "name": "Gabbro", "t": "Gabbro. Dunkel, schwer und schlecht gelaunt.", "big": true},
		{"d": 21900.0, "name": "Olympus Mons", "t": "Der höchste Vulkan des Mars passt jetzt ins Loch. Der Mars weiß noch nichts davon."},
		{"d": 30000.0, "name": "Wetterballon", "t": "So hoch fliegt sonst ein Wetterballon. Das Wetter hier unten: warm."},
		{"d": 35000.0, "name": "Erdmantel", "t": "Der Erdmantel! Die Kruste ist durch. Bitte nichts anfassen.", "big": true, "end": true},
	],

	# Texte der Spielschleife, die vom Ort abhängen. Jedes Kapitel hat dieselben Schlüssel.
	"texts": {
		"full": "Der Korb ist voll. Ab ins Lager mit F!",
		"full_now": "Korb voll! Ab ins Lager mit F.",
		"low": "Das Kühlmittel wird knapp!",
		"very_low": "Das Kühlmittel ist gleich alle! Hoch, sofort!",
		"faint": "Notaufstieg! Das Kühlmittel war leer, und die Kapsel hat den Korb abgeworfen.",
		"lost": "%d Klumpen sind beim Notaufstieg rausgefallen.",
		"streak_lost": "Deine Serie von %d Fahrten ist gerissen.",
		"bonus": "Tiefenbonus %s! Je länger du unten bleibst, desto mehr ist der Korb wert.",
		"found": "Klumpen eingesammelt. Er %s (%s). Was drin ist, siehst du im Lager.",
		"trip": "Fahrt %d%s",
		"p_full": "F  Korb voll. Hochfahren und abladen!",
		"p_risky": "F  Kühlmittel fast leer! Jetzt hoch!",
		"p_low": "F  Das Kühlmittel wird knapp. Bald hochfahren!",
		"p_dig": "Klick  graben   ·   F  hochfahren",
		"p_blast": "Klick  graben   ·   R  sprengen   ·   F  hochfahren",
		"p_up": "Fährt hoch   ·   F  umkehren",
		"p_down": "Fährt runter   ·   F  umkehren",
		"p_base": "F  Einsteigen und runter, Fahrt %d",
		"p_lift": "E  Mit dem Aufzug in den Garten",
		"p_garden": "F  Zurück ins Bohrlager",
		"light_full": "Kühlmittel voll",
		"light": "Rückfahrt: %s",
		"zones": {"sicher": "reicht", "knapp": "knapp", "riskant": "riskant"},
		"bon_head": "SCHÜTTE SÜD",
		"bon_sub": "Wir nehmen alles. Auch Beton.",
		"bon_trip": "Fahrt %d, %s kg",
		"knapp": "Knapp geschafft! Die ganze Fahrt zählt ×1,5.",
		"record": "Neue Rekord-Fahrt: %s!",
		"shop": "BERGBAU TIEF & SÖHNE",
		"shop_sub": "Alles für noch weiter unten.",
		"shop_close": "Zurück zur Kapsel  (E)",
	},
}
