extends Node
## Musik und Lautstärken. Als Autoload "Music" überall erreichbar.
## Vier Spuren laufen gleichzeitig im selben Takt und werden je nach Ort gemischt:
## oben der Garten, unten das Loch, mit den Metern die Tiefe, bei schwachem Licht die Lampe.
## Die Dateien erzeugt tools/musik.mjs.

const SETTINGS_PATH := "user://einstellungen.cfg"
const TRACKS := ["garten", "loch", "tiefe", "lampe"]
const BUS_MUSIC := "Musik"
const BUS_SFX := "Toene"
const FADE := 0.6          # so viel Lautstärke (0..1) ändert sich höchstens pro Sekunde
const PAUSE_DB := -7.0     # im Menü leiser

var volumes := {BUS_MUSIC: 0.7, BUS_SFX: 1.0}
var target: Array[float] = [1.0, 0.0, 0.0, 0.0]
var level: Array[float] = [0.0, 0.0, 0.0, 0.0]
var stream: AudioStreamSynchronized
var player: AudioStreamPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Begrenzer: Musik und viele Geräusche gleichzeitig sollen nicht übersteuern
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(0, limiter)

	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	for bus in volumes.keys():
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
		volumes[bus] = clampf(float(cfg.get_value("ton", bus, volumes[bus])), 0.0, 1.0)
		_apply_volume(bus)

	stream = AudioStreamSynchronized.new()
	stream.stream_count = TRACKS.size()
	for i in TRACKS.size():
		var s := load("res://assets/music/%s.ogg" % TRACKS[i]) as AudioStreamOggVorbis
		if s == null:
			push_warning("Musikspur fehlt: " + TRACKS[i])
			continue
		s.loop = true
		stream.set_sync_stream(i, s)
		stream.set_sync_stream_volume(i, -80.0)
	player = AudioStreamPlayer.new()
	player.stream = stream
	player.bus = BUS_MUSIC
	add_child(player)
	player.play()


## Wird jedes Bild von main.gd aufgerufen. under = Meter unter dem Garten, light = Rest der Lampe (0..1).
func set_place(under: float, light: float) -> void:
	target[0] = 1.0 - smoothstep(1.0, 8.0, under)
	target[1] = smoothstep(1.0, 8.0, under)
	target[2] = smoothstep(15.0, 150.0, under)
	target[3] = 1.0 - smoothstep(0.08, 0.3, light) if under > 1.0 else 0.0


func _process(delta: float) -> void:
	for i in TRACKS.size():
		level[i] = move_toward(level[i], target[i], FADE * delta)
		stream.set_sync_stream_volume(i, linear_to_db(maxf(sqrt(level[i]), 0.0001)))
	var duck := PAUSE_DB if get_tree().paused else 0.0
	player.volume_db = move_toward(player.volume_db, duck, 20.0 * delta)


func set_volume(bus: String, v: float) -> void:
	volumes[bus] = v
	_apply_volume(bus)


func save_volumes() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	for bus in volumes.keys():
		cfg.set_value("ton", bus, volumes[bus])
	cfg.save(SETTINGS_PATH)


func _apply_volume(bus: String) -> void:
	var i := AudioServer.get_bus_index(bus)
	var v: float = volumes[bus]
	AudioServer.set_bus_mute(i, v <= 0.001)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v * v, 0.0001)))   # quadratisch: fühlt sich gleichmäßig an
