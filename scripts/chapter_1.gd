extends RefCounted
## Kapitel 1: der Garten, von der Grasnarbe bis zum Granit.
## Nur Daten, keine Regeln. Game.set_chapter() übernimmt sie.

const DATA := {
	"base": 0.0,           # Tiefe der Basis bei der Ankunft im Kapitel
	"gauge": [0.0, 800.0], # Ausschnitt auf der Tiefenleiste

	"capsule": false,      # Kapitel 2 fährt mit der Kapsel, hier wird geklettert
	"down": 3.0,           # so viel schneller geht es runter als hoch
	"dig_power": 0.03,     # Kraft eines Schlags bei Klickkraft ×1
	"cooldown": [0.24, 0.26, 0.32, 0.1],   # Pause zwischen zwei Schlägen je Werkzeug
	"auto_from": 3,        # ab dieser Stufe gräbt gedrückt halten von selbst
	"blunt_from": 800.0,   # ab hier (Granit) schafft Handwerkzeug nur noch ein Zehntel

	# Welche Ausrüstung welche Aufgabe hat. Die Regeln fragen nur nach der Aufgabe.
	"roles": {"power": "tool", "cap": "cap", "light": "lamp", "travel": "climb"},

	# Schichten von oben nach unten. "to" = Ende der Schicht in m. Game hängt die Schichten
	# aller Kapitel aneinander, weil der Schacht immer alle zeigt.
	"layers": [
		{"name": "Mutterboden", "to": 1.0, "hard": 1.0, "price": 1.0, "base": Color("#4b3322"), "spot": Color("#6e4c31")},
		{"name": "Lehm & Kies", "to": 30.0, "hard": 1.5, "price": 1.5, "base": Color("#8a6943"), "spot": Color("#b9a184")},
		{"name": "Sandstein", "to": 800.0, "hard": 2.5, "price": 3.0, "base": Color("#c49a62"), "spot": Color("#e3c08a")},
		{"name": "Granit", "to": 10000.0, "hard": 4.0, "price": 5.0, "base": Color("#8d8782"), "spot": Color("#e9e4dc")},
	],

	# Ausrüstung. Stufe 0 besitzt man von Anfang an.
	"tracks": {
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
	},

	# Gang-Karten: jeder Gang hat einen eigenen Dreh
	"mods": [
		{"id": "soft", "name": "Weicher Boden", "desc": "Graben ×1,5"},
		{"id": "lamp", "name": "Frische Batterien", "desc": "Lampe +30 %"},
		{"id": "combo", "name": "Rhythmus im Blut", "desc": "Der Takt baut sich doppelt so schnell auf"},
		{"id": "gold", "name": "Goldene Stunde", "desc": "Eine Goldader nach 10 Sekunden"},
		{"id": "crit", "name": "Glückspilz", "desc": "Glückstreffer doppelt so oft"},
		{"id": "finds", "name": "Fundreiche Schicht", "desc": "Doppelt so viele Klumpen"},
		{"id": "mole", "name": "Maulwurf-Party", "desc": "Alle Helfer ×3"},
	],

	# Helfer graben selbstständig und bringen ihren Aushub selbst hoch.
	"helpers": [
		{"id": "mole", "name": "Maulwurf", "rate": 0.01, "cost": 15, "growth": 1.35, "desc": "Gräbt ganztags mit. Steuerlich schwierig."},
		{"id": "kid", "name": "Nachbarskind", "rate": 0.04, "cost": 80, "growth": 1.35, "desc": "Gräbt neben dir. Wird mit Eis bezahlt."},
	],
	"extras": [
		{"id": "coffee", "name": "Kaffeemaschine", "cost": 300, "desc": "Alle Helfer graben 1,5× so schnell. Die Kinder kriegen Kakao."},
	],

	"quests": [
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
	],

	# Meilensteine, wie die Schichten über alle Kapitel aneinandergehängt.
	# name = Eintrag auf der Tiefenleiste und als Schild an der Wand
	"milestones": [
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
		{"d": 800.0, "name": "Granit", "t": "Granit. Deine Schaufel möchte nicht mehr. An der Werkbank gibt es jetzt etwas Größeres.", "big": true},
	],

	# Texte der Spielschleife, die vom Ort abhängen. Jedes Kapitel hat dieselben Schlüssel.
	"texts": {
		"full": "Der Eimer ist voll. Ab nach oben mit F!",
		"full_now": "Eimer voll! Ab nach oben mit F.",
		"low": "Die Lampe wird schwach!",
		"very_low": "Gleich ist es zappenduster! Hoch, sofort!",
		"faint": "Licht aus! Die Nachbarskinder haben dich rausgezogen. Der Eimer ist weg, dein Stolz auch.",
		"lost": "%d Klumpen sind beim Rausziehen verloren gegangen.",
		"streak_lost": "Deine Serie von %d Gängen ist gerissen.",
		"bonus": "Tiefenbonus %s! Je länger du unten bleibst, desto mehr ist der Eimer wert.",
		"found": "Klumpen eingesammelt. Er %s (%s). Was drin ist, siehst du oben.",
		"trip": "Gang %d%s",
		"p_full": "F  Eimer voll. Hochklettern und verkaufen!",
		"p_risky": "F  Riskant! Jetzt hoch, sonst wird es dunkel!",
		"p_low": "F  Die Lampe wird knapp. Bald hochklettern!",
		"p_dig": "Klick  graben   ·   F  hochklettern",
		"p_up": "Klettert hoch   ·   F  umkehren",
		"p_down": "Klettert runter   ·   F  umkehren",
		"p_base": "F  Wieder runter, Gang %d",
		"light_full": "Lampe voll",
		"light": "Rückweg: %s",
		"zones": {"sicher": "sicher", "knapp": "knapp", "riskant": "riskant"},
		"bon_head": "CONTAINER SÜD",
		"bon_sub": "Wir nehmen alles. Außer Beton.",
		"bon_trip": "Gang %d, %s kg",
		"knapp": "Knapp geschafft! Der ganze Gang zählt ×1,5.",
		"record": "Neuer Rekord-Gang: %s!",
		"shop": "BAUMARKT KUHLE",
		"shop_sub": "Alles für unten. Parkplätze oben.",
		"shop_close": "Zurück ans Loch  (E)",
	},
}
