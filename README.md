# Ab durch die Mitte (Dig to the Other Side)

Ein Incremental-Spiel in Ich-Perspektive: Du gräbst von deinem Garten in Deutschland 12.738 km quer durch die Erde, bis du im Südpazifik herauskommst.

- Design-Dokument: https://claude.ai/artifact/UqBxefQH3NcGMzN3jFDbCt
- Browser-Prototyp (Vorlage für alle Werte): https://claude.ai/artifact/Ls8dceZmUjJEHoQPTY67QX

## Projekt öffnen

1. **Godot 4.3 oder neuer** herunterladen: https://godotengine.org/download (die normale Version, nicht ".NET").
2. Godot starten, **Importieren** wählen und die Datei `project.godot` in diesem Ordner auswählen.
3. Mit **F5** (oder dem Play-Knopf oben rechts) starten.

Beim ersten Öffnen legt Godot den Ordner `.godot/` an. Der wird nicht eingecheckt.

## Steuerung

| Taste | Aktion |
| --- | --- |
| Maus | Umschauen |
| W A S D | Laufen |
| Linksklick oder Leertaste | Graben (Presslufthammer und Bohrhammer: gedrückt halten) |
| F | Leiter oder Kapsel hoch und runter, unterwegs umkehren |
| R | Sprengladung legen (ab Kapitel 2, eine pro Fahrt) |
| E | Werkbank öffnen, mit Figuren reden, im Gespräch weiter |
| 1 / 2 | Antwort im Gespräch wählen |
| 1 / 2 / 3 | Stelle für die Kolonne wählen (ab Kapitel 2, auch per Klick aufs Schild) |
| M | Ton an oder aus |
| Esc | Pausenmenü (dort auch Lautstärke, Sprache und „Neu anfangen“) |

## Aufbau

| Datei | Inhalt |
| --- | --- |
| `scripts/game_state.gd` | Spielregeln, Werte und Spielstand. Als Autoload `Game` überall erreichbar. |
| `scripts/chapter_1.gd` | Daten von Kapitel 1: Schichten, Ausrüstung, Helfer, Gang-Karten, Aufträge, Meilensteine. |
| `scripts/chapter_2.gd` | Daten von Kapitel 2, noch mit einfacher Ausrüstung. |
| `scripts/main.gd` | Führt die Spielschleife aus: graben, Klumpen, Helfer, Lampe, Verkaufen. |
| `scripts/garden.gd` | Die Basis von Kapitel 1: Garten, Haus, Tafeln, Figuren, Zwerge, Seilwinde. |
| `scripts/station.gd` | Die Basis von Kapitel 2: das Bohrlager. |
| `scripts/drill.gd` | Was in Kapitel 2 auf der Sohle passiert: Schilder, gewählte Stelle, Sprengladung. |
| `scripts/capsule.gd` | Die Förderkapsel mit Pult und Bodenklappe. |
| `scripts/shaft.gd` | Das Loch: Schichtwände, Sohle, Leiter und die Schilder an der Fahrtstrecke. |
| `scripts/player.gd` | Spielfigur in der Ich-Perspektive mit Klettern und Kapselfahrt. |
| `scripts/hud.gd` | Anzeige: Pappschild mit Tiefe und Kasse, Auftragszettel, Haftzettel und Kassenbons. |
| `scripts/workbench_ui.gd` | Werkbank: Baumarktprospekt (Ausrüstung, Helfer) und Sammelalbum. |
| `scripts/dialog_ui.gd` | Gesprächsfenster für die Begegnungen. |
| `scripts/gauge.gd` | Tiefenleiste als Zollstock im HUD und Querschnitt-Tafel im Garten. |
| `scripts/sfx.gd` | Alle Töne: Aufnahmen in mehreren Fassungen, dazu im Code erzeugte Signale. Als Autoload `Sfx` erreichbar. |
| `scripts/music.gd` | Musik aus vier Spuren und die Lautstärken. Als Autoload `Music` erreichbar. |
| `scripts/menu.gd` | Startbildschirm und Pausenmenü als Bauantrag. |
| `scripts/paper.gd`, `scripts/paper_box.gd` | Baukasten für die Oberfläche: Schriften, Papiersorten, Knöpfe, Regler. |
| `scripts/doodle.gd` | Alle Kritzelzeichnungen (Werkzeug, Funde, Porträts) als kurze Strichlisten. |
| `scripts/craft.gd` | Schiefe, geschnitzt wirkende Formen und daraus Figuren, Gartenzwerge, Schilder, Schuppen. |
| `scripts/lang.gd` | Sprachwahl, merkt sich die Sprache. Als Autoload `Lang` erreichbar. |
| `scripts/lang_en.gd` | Alle englischen Texte, mit dem deutschen Text als Schlüssel. |
| `scripts/look.gd` | Hilfen für den Look: Modelle laden und umfärben, stilisierte Bodenmaterialien. |
| `shaders/stylized_ground.gdshader` | Macht aus Foto-Texturen gezeichnet wirkenden Boden mit echtem Relief. |
| `assets/models/` | 3D-Modelle von Kenney (Nature Kit, Survival Kit, City Kit Suburban). |
| `assets/textures/` | Boden- und Gesteinstexturen von Poly Haven (Farbe und Relief, 1K). |
| `assets/fonts/` | Drei Schriften: Handschrift, Werbeschrift, Kassenbon. |
| `assets/sounds/` | Zugeschnittene Geräuschaufnahmen, je Fassung eine Datei (`graben_1.ogg`, `graben_2.ogg` …). |
| `assets/music/` | Die vier Musikspuren: Garten, Loch, Tiefe, Lampe. |
| `tools/musik.mjs` | Erzeugt die Musikspuren neu (braucht Node und ffmpeg): `node tools/musik.mjs` |
| `scenes/main.tscn` | Startszene, lädt `main.gd`. |

### Kapitel, Basis und große Tiefen

- **Kapitel:** Ein neues Kapitel ist eine Datei wie `chapter_1.gd`, eingetragen in `Game.CHAPTERS`. `Game` liefert immer die Werte des aktuellen Kapitels. Schichten und Meilensteine gelten durchgehend über alle Kapitel.
- **Basis:** Der Ort, an den man nach jedem Gang zurückkommt. Im Code heißt der Zustand `"base"`, nicht „oben“. Entfernungen misst man mit `player.below_base()`. Was eine Basis können muss, steht oben in `garden.gd`.
- **Texte je Kapitel:** Hinweise, die vom Ort abhängen („Eimer voll“ oder „Korb voll“), stehen unter `"texts"` in der Kapiteldatei. Im Code holt man sie mit `Game.text("schlüssel")`.
- **Kapsel:** `Game.in_capsule()` fragt, ob gefahren statt geklettert wird. Der Spielerzustand `"climb"` ist dann die Fahrt. Unten steigt man aus, bei `"bottom"` steht man auch in Kapitel 2 auf der Sohle. Wo die Kapsel hängt, sagt `player.capsule_m`.
- **Zu Besuch im Garten:** In Kapitel 2 fährt ein Aufzug vom Lager in den Garten. Dann ist `Game.visiting` wahr, das Kapitel bleibt dasselbe. Ob man im Lager ist, fragt `Game.at_camp()`, die Tiefe der Basis, an der man gerade steht, liefert `Game.here_depth()`.
- **Tiefe:** Die echte Tiefe steht in `Game.depth` und `player.depth_m`. `position.y` ist nur die Höhe in der Spielwelt, und deren Nullpunkt wandert mit. Deshalb immer `Game.world_y(tiefe)` benutzen, nie `-tiefe`.

Der Spielstand liegt in `user://spielstand.json`. Unter Windows ist das `%APPDATA%\Godot\app_userdata\Ab durch die Mitte\`.

Der Spielstand hat eine Versionsnummer. Ändert sich sein Aufbau, `SAVE_VERSION` erhöhen und in `_migrate()` ergänzen. Vor dem Umwandeln legt das Spiel eine Sicherung an (`spielstand_v1.json`).

Sprache und Lautstärke liegen getrennt davon in `user://einstellungen.cfg`.

## Texte und Sprachen

Deutsche Texte stehen direkt im Code und sind zugleich der Schlüssel für die Übersetzung. Für einen neuen Text:

1. Den deutschen Text im Code schreiben. Mit Platzhaltern immer `tr("Noch %s km") % wert`, feste Texte in Labels und Buttons übersetzt Godot selbst.
2. Denselben Text in `scripts/lang_en.gd` mit der englischen Fassung eintragen.

Wer einen deutschen Text ändert, muss auch den Schlüssel in `lang_en.gd` ändern, sonst erscheint er im englischen Spiel auf Deutsch.

### Damit es nicht nach KI aussieht

- Oberfläche nur aus Dingen, die es auf dieser Baustelle gibt: Zettel, Pappe, Bon, Prospekt. Neue Fenster mit `Paper.box()`, `Paper.label()` und `Paper.button()` bauen, keine dunklen runden Kästen.
- Beschriftungen in der Welt stehen auf Schildern (`Craft.sign_board()`), sie schweben nicht.
- Formen aus `Craft.box/cyl/ball` statt glatter Grundkörper, zum Schluss `Craft.bake()` für die Bildrate.
- Texte konkret und trocken. Keine Punkte als Trenner, keine Großbuchstaben als Überschrift, ein Witz pro Text reicht.
- Englische Texte dürfen einen anderen Witz haben. Auf dem Kassenbon passen 32 Zeichen in eine Zeile.

## Stand

**Schritt 1 (fertig):** Kernschleife von Kapitel 1. Graben, Eimer, Lampe mit unscharfer Rückweg-Anzeige, Leiter, Verkaufen, Werkbank mit vier Ausrüstungsbereichen, Ohnmacht, Speichern.

**Paket 1 (fertig):** Takt, Glückstreffer, Goldader, Tiefenbonus, „Knapp geschafft!“, Gang-Serie, Gang-Karten, Rekord-Gang.

**Paket 2 (fertig):** Klumpen in vier Seltenheitsstufen, Einsammeln per Klick, Aufklopfen oben, Sammelbuch an der Werkbank, Echolot.

**Paket 3 (fertig):** Helfer (Maulwurf, Nachbarskinder im Loch), Kaffeemaschine, Gang-Karte „Maulwurf-Party“, 14 Aufträge im HUD und auf einer Tafel im Garten, Container mit wachsendem Aushubhaufen.

**Paket 4 (fertig):** Begegnungen mit Herrn Krüger, Postbotin, Bauamt, Dr. Weber, Lokalzeitung und dem alten Maulwurf. Gespräche mit Antworten (Taste 1/2), Nebenaufträge Ehering und Ammonit, Folgen wie Fördergeld, Ordnungsgeld und Leserspenden.

**Paket 5 (fertig):** Meilensteine mit Meldungen, Tiefenleiste im HUD, Tiefen- und Wahrzeichen-Schilder an der Schachtwand, Querschnitt-Tafel im Garten, im Code erzeugte Töne, Startbildschirm und Pausenmenü mit „Neu anfangen“.

**Paket 6 (fertig):** Neuer stilisierter Look mit Kenney-Modellen und Poly-Haven-Texturen, Aushubberg neben dem Garten, Erdbrocken mit Physik, sichtbarer Eimer in der Hand, Werkzeug je Stufe, Seilwinde über dem Loch, sobald Helfer da sind.

**Paket 7 (fertig):** Deutsch und Englisch, umschaltbar im Startbildschirm und Pausenmenü. Beim ersten Start entscheidet die Systemsprache. Zahlen und Beträge passen sich der Sprache an.

**Paket 8 (fertig):** Eigene Musik aus vier Spuren, die im selben Takt laufen und ineinander blenden: oben der Garten, unten das Loch, ab 15 m kommt die Tiefe dazu, bei schwachem Licht ein tickender Puls. Regler für Musik und Geräusche im Menü.

**Paket 9 (fertig):** Anti-KI-Paket. Oberfläche aus Papier und Pappe mit Kritzelzeichnungen, Kassenbon beim Verkaufen, Figuren mit Gesichtern, bewohnter Garten mit Nachbargrundstück, Straße und Hügeln, 16 Kuriositäten in der Schachtwand, überarbeitete Texte. Pro Meilenstein steht ein Gartenzwerg mehr am Loch. Sie drehen sich nur um, wenn keiner hinsieht.

**Nachtrag Geräusche (fertig):** Echte Aufnahmen für Graben, Presslufthammer, Geröll, Leiter, Eimer, Kasse, Münzen, Papier, Stempel, Vögel und Tropfen. Ab Sandstein kratzt die Schaufel am Stein.

Damit ist Kapitel 1 vollständig.

**Paket 10 (fertig):** Fundament für Kapitel 2. Kapitel als Daten, Basis statt fest eingebautem Garten, Garten in eigener Datei, ruhiges Bild bis 35 km Tiefe, Spielstand mit Versionsnummer. Beim Spielen ändert sich nichts.

**Paket 11 (fertig):** Bohrlager und Förderkapsel. Ab 800 m gibt es an der Werkbank die Kapsel, der Garten bleibt zurück. Mit F fahren, am Bohrer klicken, Korb abladen, Lager nach unten verlegen. Kühlmittel statt Lampe, Notaufstieg statt Ohnmacht.

**Paket 11b (fertig, Testfassung):** Der Garten bleibt das Zuhause. Ein Aufzug verbindet Lager und Garten, dort warten drei neue Gespräche, und die Helfer sortieren den Aushub weiter für Geld. Das Kühlmittel läuft jetzt auch auf der Rückfahrt und reicht kürzer (40 s statt 60 s).

**Paket 12a (fertig, Testfassung):** Am Bohrer gibt es etwas zu tun. Jeder Klick heizt auf, im heißen Bereich bohrt er doppelt bis dreifach, darüber steht er vier Sekunden. Dazu Kristall-Hohlräume, Gesteinsbrocken und sechs Fahrt-Karten.

**Paket 12c (fertig, Testfassung):** Unten wird wieder von Hand gegraben. Die Kapsel ist nur noch der Aufzug, man springt durch die Bodenklappe auf die Sohle. Dort gibt es Bohrhämmer, den Takt aus Kapitel 1, glühende Risse zum Zielen und eine Sprengladung pro Fahrt. Hitze und Bohren aus der Kapsel sind raus, Kristalle, Brocken und Fahrt-Karten bleiben.

**Paket 13a (fertig, Testfassung):** Die Kolonne. Auch in Kapitel 2 graben jetzt Helfer mit, sichtbar und ohne Pause: Kumpel und Minibagger. Jeder Kauf ist unten zu sehen, erst auf der Sohle, dann auf Hängebühnen an der Wand. Ab 5, 15 und 30 Stück verdoppelt sich ihre Leistung. Becherwerk, Lagermeisterin und Spürmaulwurf nehmen einem nacheinander Handgriffe ab. Dazu zehn Aufträge, ein Sparziel auf dem Pappschild und eine Nachtschicht, die ein bisschen verdient, während das Spiel aus ist.

**Paket 13b (fertig, Testfassung):** Der Weg bis 35 km. Gneis ab 10 km, Gabbro ab 20 km, darunter der Erdmantel. Dazu zwei weitere Hämmer und Körbe, je eine Stufe Kühlung und Antrieb, Brunnenbohrer, Drei-Schicht-Betrieb, eine zweite Albumseite mit sechs Funden, 13 Aufträge und bei 35 km eine Gesamtrechnung.

**Paket 13c (fertig, Testfassung):** Du zeigst, sie graben. Alle 75 Sekunden hängen unten drei Schilder: Erzader (viel Geld, langsam), Weiche Stelle (schnell, wenig Geld) oder Hohlraum (großer Fund oder Wasser). Die ganze Kolonne zieht an die gewählte Stelle. Neue Hämmer machen auch die Kolonne stärker, und alle 5 km gibt es eine Tiefenprämie. Dafür sind in Kapitel 2 Risse, Kristalle in der Wand, Brocken, Goldader, Fahrt-Karten und die meisten Meldungen raus.

**Paket 13d (Testfassung):** Trupps: Bei 5, 15 und 30 Helfern entscheidet man an der Werkbank, worauf sich die Gruppe versteht. Im Bohrlager steht Frau Kowalski mit einem eigenen Auftrag, und Herr Krüger meldet sich über Funk. Neue Trupps stehen unter `"teams"` in der Kapiteldatei, ihre Regeln in `game_state.gd`.

Als Nächstes ein Spieltest: Eine Minute die Maus loslassen, bleibt es trotzdem spannend? Wie es weitergeht, steht in `docs/arbeitspakete-kapitel-2.md`.

## Fremde Inhalte

Die Schriften stehen unter der **SIL Open Font License** (auch kommerziell nutzbar, Lizenztexte liegen daneben): Patrick Hand (Patrick Wagesreiter), Bowlby One (Vernon Adams), Courier Prime (Alan Dague-Greene).

Alle Modelle, Texturen und Geräusche stehen unter **CC0** (gemeinfrei, auch kommerziell nutzbar, ohne Namensnennung). Wir nennen die Quellen trotzdem gern:

- Modelle: [Kenney](https://kenney.nl) – Nature Kit, Survival Kit, City Kit (Suburban). Die Lizenzdateien liegen in den Unterordnern von `assets/models/`.
- Texturen: [Poly Haven](https://polyhaven.com) – sparse_grass, excavated_soil_wall, brown_mud_rocks_01, sandstone_cracks, dark_rock, dirt.
- Geräusche: [Freesound](https://freesound.org) – Schaufel ([Ali_6868](https://freesound.org/people/Ali_6868/sounds/384362/)), Graben ([RavenWolfProds](https://freesound.org/people/RavenWolfProds/sounds/503672/)), Presslufthammer ([thomaspettigrew](https://freesound.org/people/thomaspettigrew/sounds/273697/)), Stein ([CamoMano](https://freesound.org/people/CamoMano/sounds/431019/)), Kasse ([Zott820](https://freesound.org/people/Zott820/sounds/209578/)), Münzen ([clairinski](https://freesound.org/people/clairinski/sounds/184372/)), einzelne Münze ([cabled_mess](https://freesound.org/people/cabled_mess/sounds/350876/)), Papier ([LilMati](https://freesound.org/people/LilMati/sounds/397548/)), Platschen ([Fission9](https://freesound.org/people/Fission9/sounds/583348/)), Tropfen ([Selulance](https://freesound.org/people/Selulance/sounds/395258/)), Amsel ([Sesom42](https://freesound.org/people/Sesom42/sounds/431911/)), Spatz ([alegemaate](https://freesound.org/people/alegemaate/sounds/233254/)), Klopfen und Sprossen ([Flem0527](https://freesound.org/people/Flem0527/sounds/629987/)), Geröll ([Sheyvan](https://freesound.org/people/Sheyvan/sounds/569746/)), Eimer ([melle_teich](https://freesound.org/people/melle_teich/sounds/565968/)), Stempel ([kermite607](https://freesound.org/people/kermite607/sounds/362624/)).
