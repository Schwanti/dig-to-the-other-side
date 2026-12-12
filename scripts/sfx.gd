extends Node
## Alle Töne des Spiels. Als Autoload "Sfx" überall erreichbar:
## Sfx.play("dig"), Sfx.play("coins", 1.2, -4.0).
## Die Geräusche sind echte Aufnahmen aus assets/sounds/ in mehreren Fassungen, von denen
## nie zweimal dieselbe hintereinander kommt. Signale wie Echolot, Warnung und die kleinen
## Melodien entstehen weiter im Code. Fehlt eine Aufnahme, springt der erzeugte Ton ein.

const RATE := 22050

# Name: [[Datei ohne Nummer, Anzahl Fassungen, Lautstärke in dB], ...]
# Mehrere Einträge klingen gleichzeitig.
const RECORDED := {
	"dig": [["graben", 6, 0.0]],
	"dig_hard": [["schaufel", 4, -2.0], ["geroell", 2, -8.0]],
	"jack": [["hammer", 4, 0.0]],
	"crit": [["stein", 1, 0.0], ["geroell", 2, 0.0]],
	"gold": [["muenze", 1, 0.0]],
	"full": [["eimer", 1, 0.0]],
	"rung": [["sprosse", 3, 0.0]],
	"knock": [["klopfen", 2, 0.0]],
	"card": [["papier", 1, 0.0]],
	"buy": [["kasse", 1, 0.0]],
	"coins": [["muenzen", 1, 0.0]],
	"splash": [["platsch", 1, 0.0]],
	"drip": [["tropfen", 1, 0.0]],
	"chirp": [["amsel", 4, 0.0]],
	"chirp2": [["spatz", 1, 0.0]],
	"stamp": [["stempel", 1, 0.0]],
}

var muted := false
var sounds: Dictionary = {}
var takes: Dictionary = {}   # Datei ohne Nummer: Array der Fassungen
var last_take: Dictionary = {}
var players: Array[AudioStreamPlayer] = []
var next := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 16:
		var p := AudioStreamPlayer.new()
		p.bus = Music.BUS_SFX
		add_child(p)
		players.append(p)
	_build()
	_load_takes()


func play(sound: String, pitch: float = 1.0, volume_db: float = 0.0) -> void:
	if muted:
		return
	var recorded := false
	for layer in RECORDED.get(sound, []):
		var list: Array = takes.get(layer[0], [])
		if not list.is_empty():
			_start(_pick(layer[0], list), pitch, volume_db + float(layer[2]))
			recorded = true
	if not recorded and sounds.has(sound):
		_start(sounds[sound], pitch, volume_db)


func _start(stream: AudioStream, pitch: float, volume_db: float) -> void:
	var p := players[next]
	next = (next + 1) % players.size()
	p.stream = stream
	p.pitch_scale = pitch
	p.volume_db = volume_db
	p.play()


## Zufällige Fassung, aber nie dieselbe wie beim letzten Mal.
func _pick(key: String, list: Array) -> AudioStream:
	var i := randi() % list.size()
	if list.size() > 1 and i == int(last_take.get(key, -1)):
		i = (i + 1) % list.size()
	last_take[key] = i
	return list[i]


func _load_takes() -> void:
	for layers: Array in RECORDED.values():
		for layer: Array in layers:
			if takes.has(layer[0]):
				continue
			var list: Array = []
			for n in int(layer[1]):
				var path := "res://assets/sounds/%s_%d.ogg" % [layer[0], n + 1]
				if ResourceLoader.exists(path):
					list.append(load(path))
				else:
					push_warning("Aufnahme fehlt: " + path)
			takes[layer[0]] = list


# ---------- Klangbausteine ----------
func _build() -> void:
	sounds["dig"] = _wav(_noise(0.14, 0.18, 0.8))
	sounds["dig_hard"] = sounds["dig"]
	sounds["chirp2"] = _wav(_tone(2800, 0.09, 0.15, "sine", 0.0, 1.5))
	sounds["jack"] = _wav(_mix([_noise(0.06, 0.45, 0.6), _tone(900, 0.06, 0.15, "square")]))
	sounds["crit"] = _wav(_mix([_noise(0.3, 0.08, 0.9), _tone(220, 0.25, 0.3, "square"), _tone(1760, 0.2, 0.2, "triangle", 0.05)]))
	sounds["gold"] = _wav(_tone(2400, 0.08, 0.3, "triangle"))
	sounds["full"] = _wav(_mix([_noise(0.2, 0.05, 0.7), _tone(110, 0.2, 0.3, "square")]))
	sounds["rung"] = _wav(_tone(540, 0.05, 0.3, "triangle"))
	sounds["pick"] = _wav(_tone(1200, 0.09, 0.3, "triangle"))
	sounds["knock"] = _wav(_mix([_noise(0.06, 0.3, 0.6), _tone(320, 0.06, 0.25, "square")]))
	sounds["blip"] = _wav(_tone(600, 0.04, 0.25, "triangle"))
	sounds["card"] = _wav(_mix([_tone(520, 0.12, 0.25, "triangle"), _tone(780, 0.16, 0.25, "triangle", 0.1)]))
	sounds["warn"] = _wav(_mix([_tone(880, 0.12, 0.25, "square"), _tone(660, 0.18, 0.25, "square", 0.14)]))
	sounds["buy"] = _wav(_mix([_tone(660, 0.12, 0.3), _tone(990, 0.2, 0.3, "sine", 0.09), _tone(1320, 0.3, 0.25, "sine", 0.18)]))
	sounds["quest"] = _wav(_mix([_tone(523, 0.25, 0.25, "triangle"), _tone(659, 0.25, 0.25, "triangle", 0.09), _tone(784, 0.25, 0.25, "triangle", 0.18), _tone(1047, 0.35, 0.25, "triangle", 0.27)]))
	sounds["find"] = _wav(_mix([_tone(784, 0.22, 0.3), _tone(988, 0.22, 0.3, "sine", 0.08), _tone(1175, 0.3, 0.3, "sine", 0.16)]))
	sounds["sonar"] = _wav(_mix([_tone(1250, 0.5, 0.3), _tone(1250, 0.5, 0.18, "sine", 0.6), _tone(1250, 0.5, 0.1, "sine", 1.2)]))
	sounds["splash"] = _wav(_noise(0.7, 0.35, 0.6))
	sounds["drip"] = _wav(_tone(1500, 0.16, 0.2, "sine", 0.0, 1.4))
	var coins: Array = []
	for i in 6:
		coins.append(_tone(1800 + i * 160, 0.08, 0.18, "triangle", i * 0.06))
	sounds["coins"] = _wav(_mix(coins))
	var chirp: Array = []
	for i in 3:
		chirp.append(_tone(2800, 0.09, 0.15, "sine", i * 0.13, 1.5))
	sounds["chirp"] = _wav(_mix(chirp))


## Rauschen durch einen einfachen Tiefpass. smooth klein = dumpf, groß = hell.
func _noise(dur: float, smooth: float, vol: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var y := 0.0
	var peak := 0.0001
	for i in n:
		y += smooth * ((randf() * 2.0 - 1.0) - y)
		buf[i] = y * exp(-5.0 * float(i) / float(n))
		peak = maxf(peak, absf(buf[i]))
	for i in n:
		buf[i] = buf[i] / peak * vol
	return buf


## Ein Ton mit abklingender Lautstärke. sweep > 1 lässt die Tonhöhe steigen.
func _tone(freq: float, dur: float, vol: float, wave: String = "sine", delay: float = 0.0, sweep: float = 1.0) -> PackedFloat32Array:
	var lead := int(delay * RATE)
	var n := int(dur * RATE)
	var buf := PackedFloat32Array()
	buf.resize(lead + n)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(n)
		var f := freq * lerpf(1.0, sweep, t)
		phase += f / RATE
		var x := 0.0
		match wave:
			"square":
				x = 1.0 if fmod(phase, 1.0) < 0.5 else -1.0
			"triangle":
				x = 4.0 * absf(fmod(phase, 1.0) - 0.5) - 1.0
			_:
				x = sin(phase * TAU)
		var env := minf(1.0, float(i) / 40.0) * exp(-4.0 * t)
		buf[lead + i] = x * env * vol
	return buf


func _mix(parts: Array) -> PackedFloat32Array:
	var n := 0
	for p in parts:
		n = maxi(n, (p as PackedFloat32Array).size())
	var out := PackedFloat32Array()
	out.resize(n)
	for p in parts:
		var buf: PackedFloat32Array = p
		for i in buf.size():
			out[i] += buf[i]
	return out


func _wav(buf: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
