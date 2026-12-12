extends Node
## Sprache des Spiels. Als Autoload "Lang" überall erreichbar.
## Die deutschen Texte im Code sind zugleich die Schlüssel, Englisch steht in lang_en.gd.
## Feste Texte in Labels und Buttons übersetzt Godot selbst. Texte mit Platzhaltern
## brauchen tr("...") % Werte, und zwar vor dem Einsetzen der Werte.

const SETTINGS_PATH := "user://einstellungen.cfg"
const LOCALES := ["de", "en"]
const EN := preload("res://scripts/lang_en.gd")


func _ready() -> void:
	var t := Translation.new()
	t.locale = "en"
	for key in EN.TEXTS:
		t.add_message(key, EN.TEXTS[key])
	TranslationServer.add_translation(t)

	# Beim ersten Start entscheidet die Sprache des Systems
	var locale := "de" if OS.get_locale_language() == "de" else "en"
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var saved := str(cfg.get_value("spiel", "sprache", locale))
		if saved in LOCALES:
			locale = saved
	_apply(locale)


func is_en() -> bool:
	return TranslationServer.get_locale().begins_with("en")


## Wechselt zur anderen Sprache und merkt sie sich, unabhängig vom Spielstand.
func toggle() -> void:
	var locale := "de" if is_en() else "en"
	_apply(locale)
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("spiel", "sprache", locale)
	cfg.save(SETTINGS_PATH)


func _apply(locale: String) -> void:
	TranslationServer.set_locale(locale)
	get_window().title = tr("Ab durch die Mitte")
