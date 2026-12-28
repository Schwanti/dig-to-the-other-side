# Arbeitspakete 10 bis 15: Kapitel 2, das Bohrlager

Entwurf vom 12.12.2026. Paket 10, 11, 11b und 12a sind fertig.

**Ziel:** Nach dem Garten geht es von 800 m bis 35 km durch die Erdkruste. Man wohnt im Bohrlager, fährt mit der Kapsel zum Bohrer und zurück und verlegt das Lager nach unten, wenn die Fahrt zu lang wird. Geplante Spielzeit laut Design-Dokument: 50 Minuten.

**Grundlage:** Design-Dokument, Browser-Prototyp (dort läuft Kapitel 2 als Test bis 2 km) und der Code nach Paket 9.

## Überblick

| Paket | Inhalt | Danach kann man |
| --- | --- | --- |
| 10 | Fundament: Kapitel im Code, große Tiefen, Spielstand | alles wie bisher, nur mit Platz für Kapitel 2 |
| 11 | Bohrlager und Kapsel | die neue Schleife einmal ganz spielen |
| 11b | Garten als Zuhause (Testfassung) | jederzeit in den Garten fahren |
| 12a | Hitze, zwei Ereignisse, Fahrt-Karten (Testfassung) | am Bohrer etwas tun statt warten |
| 12b | Wassereinbruch, Erzader, Feinschliff | alle Ereignisse erleben |
| 13 | Ausrüstung, Helfer, Funde, Aufträge | Kapitel 2 von 800 m bis 35 km durchspielen |
| 14 | Figuren, Funk und lebendiger Garten | die Geschichte von Kapitel 2 erleben |
| 15 | Tiefe sehen und hören, Kapitelende | das fertige Kapitel spielen |

Die Reihenfolge ist fest, jedes Paket baut auf dem vorigen auf. Nach 11 und nach 13 wird gespielt, bevor es weitergeht (siehe „Prüfpunkte“).

## Was beim Entwerfen aufgefallen ist

**1. Die Werte aus dem Prototyp reichen nicht für 35 km.** Sie waren für den Test bis 2 km gedacht. In einer einfachen Simulation ist das Kapitel damit nach 22 Minuten vorbei, und schon nach 7 Minuten ist die ganze Ausrüstung gekauft. Vor allem die Helfer sind viel zu stark. Neue Startwerte stehen in Paket 13.

**2. Ab einigen Kilometern fängt das Bild an zu zittern.** Godot rechnet Positionen mit einfacher Genauigkeit. Bei 35 km sind die kleinsten Schritte rund 4 mm groß, das sieht man an Werkzeug und Kapsel direkt vor der Kamera. In Kapitel 3 (2.890 km) wären es 25 cm. Deshalb kommt die Lösung gleich in Paket 10.

**3. Der Code kennt nur den Garten.** Verkaufen, Lampe, Ohnmacht, Licht, Werkbank und Hinweise fragen überall direkt nach „oben im Garten“. Wer Kapitel 2 einfach danebenbaut, bekommt diese Abfragen doppelt, und bis Kapitel 6 sechsfach.

## Paket 10: Fundament

Für Spieler ändert sich nichts. Danach passt Kapitel 2 hinein.

- **Kapitel als Daten:** Ausrüstung, Helfer, Gang-Karten, Aufträge, Schichten, Maßstab der Tiefenleiste und Tiefe der Basis hängen am Kapitel. `Game` liefert immer die Werte des aktuellen Kapitels.
- **Basis statt Garten:** Abfragen wie `player.state == "surface"` werden zu „an der Basis“. Der Rückweg rechnet bis zur Basis, nicht bis 0 m.
- **`main.gd` aufteilen:** Die Datei hat 1.528 Zeilen. Der Garten zieht nach `scripts/garden.gd`, das Bohrlager bekommt später `scripts/station.gd`.
- **Große Tiefen:** Die Welt wird um die aktuelle Basis herum aufgebaut, die echte Tiefe bleibt eine Zahl in `Game`. Der Bodenshader rechnet mit Weltkoordinaten und bekommt dafür einen Versatz, damit die Wand beim Umsetzen nicht springt.
- **Spielstand mit Versionsnummer:** Alte Stände laden weiter. Wer schon tiefer als 800 m ist, behält alles und bekommt die Kapsel sofort angeboten.

**Fertig, wenn**
- Kapitel 1 sich genauso spielt wie vorher und ein Spielstand aus Paket 9 ohne Verlust lädt,
- eine Testtiefe von 35 km ohne sichtbares Zittern läuft.

## Paket 11: Bohrlager und Kapsel

Die neue Schleife, noch mit einfacher Ausrüstung.

- **Übergang bei 800 m:** Im Granit kommt das Werkzeug nicht mehr weiter. An der Werkbank gibt es dafür die Förderkapsel. Sie verlangt 800 m und die Seilwinde. Der Prototyp gab sie schon ab 40 m frei, das würde Kapitel 1 abschneiden.
- **Das Lager:** runder Raum im Schacht (Radius 4,2 m, Höhe 3,6 m) mit Holzstempeln, Grubenlampen, Gleis mit Lore, Pfützen, Werkbank und Entladung. Gebaut mit `Craft` und den vorhandenen Modellen.
- **Die Kapsel:** Sie fährt mit F los, F unterwegs kehrt um. Es geht doppelt so schnell runter wie hoch. Innen: Pult, Bildschirm, roter Knopf, Glasboden mit Blick auf den Bohrer.
- **Umgetauschte Rollen:** Förderkorb statt Eimer, Kühlmittel statt Lampe. Kühlmittel läuft nur, solange die Kapsel am Bohrer steht (seit 11b auch auf der Rückfahrt).
- **Notaufstieg** bei leerem Kühlmittel: Korb weg, halbe Klumpen weg, Serie gerissen. Wie die Ohnmacht im Garten.
- **Lager verlegen** an der Werkbank, ab 20 m Abstand.

Damit die Fahrt nicht zum Dasitzen wird, kann man sich in der Kapsel umsehen, und an der Wand ziehen Schilder vorbei.

**So gebaut, abweichend vom Entwurf:**
- Im Granit schafft Handwerkzeug noch ein Zehntel. Ginge gar nichts mehr, säße man ohne Geld für die Kapsel fest.
- Die Kapsel kostet 5.000 € (Prototyp: 2.500 € ab 40 m).
- Ausrüstung schon bis Stufe 2 mit den Werten aus Paket 13, sonst gibt es beim Spieltest nach zwei Fahrten nichts mehr zu kaufen.
- Bis Paket 12 ersetzt der Takt aus Kapitel 1 die Hitze.
- Der Weg zurück in den Garten kam mit Paket 11b dazu.

**Fertig, wenn** man Granit erreicht, die Kapsel kauft, drei Fahrten macht, das Lager verlegt, speichert, lädt und an derselben Stelle weiterspielt.

## Paket 11b: Garten als Zuhause (Testfassung)

Antwort auf den Prüfpunkt nach Paket 11: Ohne Garten machte es weniger Spaß. Mit ihm verschwanden Gespräche, Aufträge, Helfer und der Wechsel zwischen dunkel und hell.

- **Aufzug** im Lager, mit E. Zurück geht es mit F. Verkauft und eingekauft wird nur im Lager.
- **Drei Gespräche:** Herr Krüger sofort, Dr. Weber ab 900 m, Frau Aydın ab 1.000 m. Zwei davon verändern den Garten sichtbar.
- **Kein Auftrag schickt einen hoch.** Nur eine grüne Lampe und ein Pappschild am Aufzug verraten, dass Besuch da ist.
- **Helfer** aus Kapitel 1 sortieren am Aushubberg: 1 € pro Sekunde je Nachbarskind, 0,25 € je Maulwurf, mit Kaffeemaschine das Anderthalbfache.
- **Kühlmittel** läuft am Bohrer und auf der Rückfahrt. Es reicht 40, 60 und 80 s statt 60, 90 und 120 s.

**Spieltest:** Fährt man von selbst wieder in den Garten?
- **Ja:** Der Garten wird ausgebaut (kleines Museum für seltene Funde, Krügers eigenes Loch), und die Figuren aus Paket 14 kommen vor Paket 12.
- **Nein:** Es liegt eher am Bohren selbst, dann kommt Paket 12 zuerst.

**Ergebnis vom 13.12.2026:** Besser als vorher, aber unten immer noch nicht so spaßig. Deshalb kam Paket 12a zuerst.

## Paket 12a: Hitze und Ereignisse (Testfassung)

- **Hitze statt Takt:** Ein Klick heizt um 12 % auf, pro Sekunde kühlt der Bohrer um 20 %. Zwischen 45 und 85 % zählt jeder Klick doppelt, nach 5 Sekunden in diesem Bereich dreifach. Bei 100 % steht der Bohrer 4 Sekunden, das Kühlmittel läuft weiter.
- **Kristall-Hohlraum:** bricht seitlich vom Blick auf und bleibt 7 Sekunden offen. Anklicken bringt einen seltenen Klumpen und 5 s Kühlmittel.
- **Gesteinsbrocken:** klemmt den Bohrer ein. Heiße Treffer zählen dreifach, geknackt bringt er 15 % eines vollen Korbs extra.
- **Wann:** Das erste Ereignis kommt nach 7 Sekunden am Bohrer, danach alle 9 bis 15 Sekunden eines.
- **Sechs Fahrt-Karten:** Weiches Gestein, Drusenfeld, Frisches Kühlmittel, Gutmütiges Gestein, Volle Mannschaft, Goldene Stunde.
- **Gemessen mit der Startausrüstung:** Dauerklicken schafft 1,2 bis 1,4 m pro Sekunde, gut dosiertes Klicken 1,9 bis 2,3 m.

**Spieltest:** Macht das Bohren jetzt Spaß?
- **Ja:** weiter mit 12b, danach Figuren und Garten.
- **Nein:** Dann steht die Kapsel selbst infrage, und unten wird wieder von Hand gegraben.

**Ergebnis:** Immer noch nicht so spaßig. Graben von Hand macht dagegen Spaß (28.12.2026). Die Hitze ist mit Paket 12c wieder raus.

## Paket 12c: unten von Hand graben (Testfassung)

- **Kapsel nur als Aufzug:** Sie hält 3,2 m über der Sohle, man springt durch die Bodenklappe. Mit F zieht man sich hoch und fährt los.
- **Bohrhammer** in drei Stufen (Klickkraft ×2, ×5, ×12), gedrückt halten genügt. Der Takt aus Kapitel 1 gilt wieder.
- **Risse:** Immer einer in der Sohle. Dort zählt jeder Schlag doppelt, nach 12 Treffern springt er auf und bringt sechs Schläge auf einmal. Dann glüht woanders der nächste.
- **Sprengladung:** Taste R, eine pro Fahrt, 4 Sekunden Zündschnur. Löst ein Viertel eines vollen Korbs, im Riss anderthalbmal so viel. Wer stehen bleibt, verliert 10 s Kühlmittel.
- **Brocken** stecken seitlich in der Sohle und sind freiwillig: im Takt zerlegen oder sprengen, 15 % eines vollen Korbs extra.
- **Kristalle** bleiben wie in 12a.
- **Karte „Rhythmus im Blut“** ersetzt „Gutmütiges Gestein“.

**Spieltest:** Macht das Graben unten jetzt so viel Spaß wie im Garten?

**Ergebnis vom 28.12.2026:** Ja. Handgraben mit der Kapsel als Aufzug bleibt die Grundlage für Kapitel 2.

## Paket 13a: die Kolonne (Testfassung)

Anlass (28.12.2026): Das Graben macht Spaß, aber der Fortschrittsgedanke fehlt. Alles ist Handarbeit, und das Gefühl der Helfer aus Kapitel 1 ist weg. In Kapitel 2 waren Helfer, Extras und Aufträge bis dahin leer. Nach der letzten Ausrüstung gab es nichts mehr zu kaufen.

**Was andere Incremental Games machen:**

| Muster | Vorbild | Hier |
| --- | --- | --- |
| Automatik ersetzt einen Handgriff, den man vorher selbst gespürt hat | Idle Miner Tycoon (Manager für Schacht, Aufzug, Lager) | Becherwerk, Lagermeisterin, Spürmaulwurf |
| Helfer arbeiten weiter, während man etwas anderes tut | A Dark Room | Die Kolonne gräbt auch, wenn man im Lager oder im Garten ist |
| Kosten wachsen exponentiell, bei runden Stückzahlen verdoppelt sich die Leistung | AdVenture Capitalist | ×1,3 pro Stück, doppelt ab 5, 15 und 30 |
| Neues zeigt sich nach und nach | Idle-Leitfäden | Minibagger erst ab 3 Kumpeln |
| Warnung: Automatik, die sich nicht lohnt, ärgert | Keep on Mining! (Minen-System) | Werte so gewählt, dass die Kolonne den Spieler überholt |

**Werte:** Kumpel Kraft 0,4 für 800 €, Minibagger 2,4 für 12.000 €, Becherwerk 6 kg pro Sekunde für 2.500 € (×1,6 pro Stück), Lagermeisterin 5.000 €, Spürmaulwurf 4.000 €. Aktiv graben lohnt sich weiter: Boni gibt es nur für den Korb, den man selbst hochfährt.

**Nachtschicht:** 10 % des Verdienstes, höchstens für eine Stunde, nur Geld.

**Simulation** (perfekte Käufe, nur Granit): 35 km nach etwa 30 Minuten, längste Pause zwischen zwei Käufen gut 2 Minuten. Ohne Kolonne war nach 6 Käufen Schluss.

**Spieltest (28.12.2026):** Deutlich besser. Aber unten standen immer nur vier Kumpel und zwei Bagger, egal wie viele man kauft.

**Nachgebessert:** Jeder Kauf steht einzeln unten. Sechs Kumpel und vier Bagger passen auf die Sohle, alle weiteren auf Hängebühnen an der Wand, Reihe für Reihe nach oben (sichtbar bis 42 Kumpel, 40 Bagger und 10 Becherwerke). Neue seilen sich ab, sobald man gelandet ist. Eingespielte Leute schwingen schneller. Jede Figur besteht aus nur zwei Netzen, damit viele davon flüssig laufen.

## Paket 13b: bis zum Erdmantel (Testfassung)

Anlass: Der Spieler war nach kurzer Zeit bei 16 km, alles war gekauft, und seit dem Kola-Bohrloch gab es kein Ziel mehr. Ersetzt die Werte aus dem ersten Entwurf von Paket 13 weiter unten.

| Gestein | Tiefe | Härte | Preis pro kg |
| --- | --- | --- | --- |
| Granit | bis 10 km | 4 | 5 € |
| Gneis | bis 20 km | 10 | 12 € |
| Gabbro | bis 35 km | 24 | 30 € |
| Erdmantel | darunter | 45 | 60 € |

Preis und Härte steigen etwa gleich. Neues Gestein bremst also die Meter, aber nicht das Geld. So lohnt sich die nächste Ausrüstung.

- **Ausrüstung:** Kernbohrer ×30 (120.000 €), Plasmabohrer ×75 (380.000 €), Containerkorb 10 t (150.000 €), Güterwaggon 25 t (480.000 €), Kältemaschine 120 s (80.000 €), Raketenwinde 200 m/s (110.000 €).
- **Kolonne:** Brunnenbohrer, Kraft 18 für 120.000 €, sichtbar ab 5 Minibaggern. Drei-Schicht-Betrieb verdoppelt alle Helfer, 250.000 €.
- **Album:** zweite Seite mit Pyrit, Granat, Olivin, Turmalin, Silberader und sowjetischem Bohrmeißel. Kristalle und Echolot bringen in der Tiefe diese Funde.
- **Sprengladung:** höchstens so viel wie 220 Schläge. Sonst hätte sie mit dem größten Korb fast einen Kilometer weggesprengt.
- **Lagermeisterin:** zieht auch beim Losfahren nach und gibt dabei höchstens die halbe Kasse aus. Vorher lag das Lager nach einer Pause oben mehrere Kilometer zu hoch.
- **Kapitelende:** Bei 35 km kommt eine Gesamtrechnung. Danach kann man weitergraben. Die richtige Schlussszene bleibt in Paket 15.
- **Bildschirm der Kapsel** zeigt die Temperatur draußen, rund 20 °C pro Kilometer.

**Simulation** (kauft immer das Lohnendste, ohne Sprengladung und Goldader): 39 Minuten von 900 m bis 35 km, bei gemütlicher Spielweise 46. Längste Pause zwischen zwei Käufen gut eine Minute.

**Spieltest:** Wie lange dauert es wirklich, und wird es im Gabbro zäh?

## Paket 13c: Du zeigst, sie graben (Testfassung)

Anlass: Unten fühlte es sich nach Klicksimulator an. Man tat vom ersten bis zum letzten Kilometer dasselbe, und Kaufen war keine Entscheidung.

| Stelle | Tempo | Geld | Dazu |
| --- | --- | --- | --- |
| Erzader | ×0,4 | ×3 bis ×3,8 | |
| Weiche Stelle | ×2,4 bis ×3,6 | ×0,25 | |
| Hohlraum | ×1 | ×0,8 | nach der Hälfte ein Fund, etwa 110 s Verdienst (seit 13d, vorher 70), oder zu 20 bis 60 % Wasser: 15 s Stillstand |

- **Dauer:** 75 Sekunden, auch während man oben ist. Danach hängen neue Schilder. Wer nicht wählt, gräbt normal weiter.
- **Gilt für alle:** Tempo und Geld zählen für Kolonne und eigenes Graben.
- **Werkzeug** stärkt auch die Kolonne: ×1,1 / 1,2 / 1,35 / 1,5.
- **Tiefenprämie** alle 5 km, ein Viertel des Gesteinswerts. Ohne sie wäre Tiefe nach dem letzten Auftrag nichts wert.
- **Raus:** Risse, Kristalle in der Wand, Brocken, Goldader, Fahrt-Karten und die meisten Meldungen (nur Kapitel 2).

**Simulation** (vereinfacht, nur zum Vergleichen): Wer immer dieselbe Stelle nimmt, braucht bis 35 km 16 bis 19 Minuten, wer mitdenkt 13 und nutzt alle drei. Ohne Stellen sind es 18.

**Spieltest:** Eine Minute die Maus loslassen. Überlegt man trotzdem, welche Stelle als Nächstes dran ist? Erst danach kommen Spezialisierung bei 5, 15 und 30 Helfern und Projekte aus Funden.

## Paket 13d: Trupps, Frau Kowalski und das Funkgerät (Testfassung)

Anlass: Bewertung des ganzen Spiels mit dem Skill `game-review`, 6,3 von 10. Die zwei größten Schwächen: Der 20. Helfer war nur eine größere Zahl, und unten gab es niemanden zum Reden.

**Trupps:** Bei 5, 15 und 30 Kumpeln, Minibaggern und Brunnenbohrern wählt man an der Werkbank (Seite „Trupps“), worauf sich die Gruppe versteht. Die Verdopplung bleibt. Die erste Wahl ist frei, Umschulen kostet eine Minute Kolonnenverdienst.

| Gruppe | ab 5 | ab 15 | ab 30 |
| --- | --- | --- | --- |
| Kumpel | Erzader Geld ×1,4 oder weiche Stelle Tempo ×1,4 | Kolonne ×1,4, solange man mitgräbt, oder solange man nicht unten ist | Kolonne ×1,3 bei anderer oder bei gleicher Stelle wie zuletzt |
| Minibagger | Fund ×1,5 oder Wasser nur 5 s | Selbst Hochgebrachtes ×1,5 oder Becherwerke doppelt so schnell | eine Stelle XXL (×1,5) oder ein Vorarbeiter, der nach 10 s die letzte Stelle wiederholt |
| Brunnenbohrer | Tiefenprämie ×2 oder das Schild verrät, ob der Hohlraum nass ist | Geld ×1,4 oder Tempo ×1,25 überall | letzte 25 s einer Stelle ×2 oder Nachtschicht ×3 |

- **Frau Kowalski**, Bergbau-Ingenieurin, steht ab dem ersten Kumpel im Lager. Sie will drei Wasserproben aus nassen Hohlräumen und stellt dafür die Kapsel 25 % schneller. Bei 20 km wählt man: Fangnetz (beim Notaufstieg bleiben alle Klumpen und der halbe Korb) oder Nachtisch (Kolonne ×1,1).
- **Herr Krüger am Funk** ab 1,2 km, 5 km, 12,5 km und 30 km. Er gräbt selbst und kommt auf zwei Meter. Am Ende schickt er seinen Schwager als Kumpel.
- Aus Paket 14 bleiben damit nur Herr Schulz im Lager und mehr Leben im Garten.

**Simulation** (vereinfacht, Trupps optimal genutzt): 35 km nach 15,5 statt 18 Minuten. Tauscht man eine einzelne Wahl, ändert das höchstens eine halbe Minute, keine schlägt also alle anderen. Wer nie selbst gräbt, braucht 55 bis 65 Minuten.

**Offen aus der Bewertung:** Aktiv gespielt ist das Kapitel viel kürzer als die geplanten 50 Minuten. Erst nach dem Spieltest strecken, sonst wird nur die Wiederholung länger. Für die sechs Kapitel fehlt eine Streichliste.

**Spieltest:** Kann man nach zehn Minuten sagen, warum man welchen Trupp gewählt hat? Wählt man wegen eines Trupps eine andere Stelle als sonst? Redet man freiwillig mit Frau Kowalski?

## Paket 12b: ursprünglicher Entwurf für Hitze und Ereignisse

Offen sind daraus noch der Wassereinbruch und die Erzader.

Im Design-Dokument steht die Kapsel als schwächster Teil des 3D-Tests. Dieses Paket ist die Antwort darauf.

- **Bohrimpulse und Hitze:** Jeder Klick bohrt und heizt auf. Zwischen 45 und 85 % Hitze zählt er doppelt. Bei 100 % steht der Bohrer. Im Dokument sind das 5 Sekunden, im Prototyp 4. Wir starten mit 4.
- **Drei Ereignisse**, alle 20 bis 40 Sekunden eines:

| Ereignis | Was man tut | Gelungen | Verpasst |
| --- | --- | --- | --- |
| Kristall-Hohlraum zieht vorbei | anklicken | seltener Klumpen | nichts |
| Wassereinbruch | mit F abdichten | Prämie in den Korb | 15 s halbes Tempo |
| Gesteinsbrocken | mit Impulsen zertrümmern | Prämie in den Korb | Bohrer steht, bis er weg ist |

- **Erzader** statt Goldader: 10 Sekunden zählt alles ×5.
- **Sechs Fahrt-Karten** aus dem Prototyp: Weiches Gestein, Drusenfeld, Frisches Kühlmittel, Ruhiges Gestein, Volle Mannschaft, Erzader.
- **Eine Taste, eine Bedeutung:** F dichtet ab und fährt auch hoch. Nach dem Abdichten bleibt F kurz gesperrt, sonst fährt man aus Versehen los.

**Fertig, wenn** jedes Ereignis gewonnen und verpasst werden kann und reines Dauerklicken messbar schlechter ist als Bohren im Takt.

## Paket 13: Ausrüstung, Helfer, Funde, Aufträge

Ab hier ist Kapitel 2 von vorn bis hinten spielbar.

**Gesteine:** Granit (800 m bis 10 km), Gneis (bis 20 km), Gabbro (bis 35 km). Härte 4, 6, 8. Preis pro kg 5, 7, 10 €.

**Ausrüstung** (Wert, darunter Preis):

| Bereich | Start | Stufe 1 | Stufe 2 | Stufe 3 | Stufe 4 |
| --- | --- | --- | --- | --- | --- |
| Bohrkopf, Kraft | ×2 | ×5<br>8.000 € | ×12<br>28.000 € | ×35<br>100.000 € | ×90<br>400.000 € |
| Förderkorb | 500 kg | 1.500 kg<br>12.000 € | 4.000 kg<br>40.000 € | 10.000 kg<br>140.000 € | 20.000 kg<br>550.000 € |
| Kühlmittel | 40 s | 60 s<br>6.000 € | 80 s<br>20.000 € | 120 s<br>70.000 € | – |
| Kapselantrieb | 10 m/s | 30 m/s<br>10.000 € | 80 m/s<br>32.000 € | 200 m/s<br>110.000 € | – |

**Helfer:** Minibagger (0,3 pro Sekunde, 3.000 €) und Brunnenbohrer (2 pro Sekunde, 30.000 €), je höchstens 10, jeder weitere 15 % teurer. Dazu Drei-Schicht-Betrieb (Helfer ×2, 90.000 €). Sie arbeiten nur, solange die Kapsel unten ist. **Lager verlegen:** 1.000 € plus 10 € pro Meter.

**Was die Simulation dazu sagt** (noch mit 60 bis 180 s Kühlmittel, ohne Verbrauch auf der Rückfahrt und ohne sortierende Helfer, muss neu gerechnet werden):

| | Prototyp-Werte | Neue Werte |
| --- | --- | --- |
| Dauer bis 35 km | 22 bis 23 min | 43 bis 51 min |
| Letzte Ausrüstung gekauft nach | 7 min | 38 bis 44 min |
| Fahrten | 86 | 81 bis 86 |
| Umzüge des Lagers | 34 bis 35 | 38 bis 39 |

Die Spanne kommt von der Spielweise (50 bis 80 % der möglichen Bohrimpulse). Ereignisse, Funde und Gespräche sind nicht eingerechnet, und es wird mit 0 € gestartet. Es sind Startwerte, keine fertige Balance. Zwei Schwächen sind schon sichtbar: Eine Fahrt dauert im Schnitt nur etwa eine halbe Minute statt der geplanten ganzen, und fast jede zweite Fahrt endet mit einem Umzug. Beides muss der Spieltest klären.

- **Funde:** fünf neue Bilder fürs Album, etwa Pyrit, Granat, Turmalin, Silberader und ein abgebrochener Bohrmeißel aus der Sowjetunion. Das Album bekommt Seiten pro Kapitel. Ältere Funde werden Kapitel 1 zugeordnet.
- **Aufträge:** etwa zehn neue, von „Fahr zum ersten Mal runter“ bis „Erreiche 35 km“.
- **Zwei Hinweise aus dem Prototyp nachholen:** „Nur noch eine Fahrt bis zum Doppelkorb!“ und der Balken zum nächsten Kauf. Beide fehlen in Godot bisher und helfen auch Kapitel 1.
- **Simulation ins Repo:** als `tools/balance.mjs`, damit jede Wertänderung in Sekunden geprüft ist.

**Fertig, wenn** ein Testdurchgang 40 bis 60 Minuten dauert und zwischen zwei Käufen selten mehr als 3 Minuten liegen.

## Paket 14: Figuren, Funk und Garten

- **Bergbau-Ingenieurin** im Bohrlager (Name offen). Nebenauftrag: fünf Wassereinbrüche abdichten. Belohnung: Kapsel dauerhaft 25 % schneller.
- **Herr Krüger am Funk**, ungefähr bei 1,2 km, 5 km, 12 km und 30 km. Er hat angefangen, selbst zu graben, und steht bei zwei Metern.
- **Garten weiter beleben:** Der Aufzug ist seit Paket 11b da. Hier kommen weitere Gespräche und Veränderungen dazu. „Kein Vorteil“ aus dem ersten Entwurf gilt nicht mehr, ein Besuch soll sich lohnen.
- **Dritte Figur:** Herr Schulz vom Bauamt kommt mit dem Aufzug herunter und prüft den Notausgang. Er ist als Figur schon gebaut.
- Alle Texte auf Deutsch und Englisch, nach den Regeln im README.

**Fertig, wenn** alle Gespräche in beiden Sprachen durchlaufen und keines mitten in ein Ereignis platzt.

## Paket 15: Tiefe sehen und hören, Kapitelende

- **Leuchtringe** alle 10 m und **Tiefenschilder** alle 100 m, nur in der Nähe der Kapsel. Bei 35 km wären es sonst 3.500 Ringe. Bei 200 m/s rauschen 20 Ringe pro Sekunde vorbei, deshalb werden sie dann seltener und flackern nicht.
- **Wand:** Gesteinsadern, sichtbare Kante zwischen zwei Gesteinen, ab 15 km leichtes Glühen.
- **Temperatur** auf dem Bildschirm der Kapsel. Der Prototyp rechnet mit rund 20 °C pro Kilometer, das ergibt am Kapitelende etwa 700 °C.
- **Vergleiche** als Pappschilder: Burj Khalifa (828 m), das Kola-Bohrloch als tiefstes Bohrloch der Welt (12.262 m) und einige mehr. Das Design-Dokument nennt Hologramme, Pappe passt besser zum Stil seit Paket 9.
- **Kuriositäten** in der Wand wie in Kapitel 1, etwa zehn Stück.
- **Tiefenleiste** mit neuem Maßstab von 800 m bis 35 km, dazu die Querschnitt-Tafel im Lager.
- **Musik:** zwei neue Spuren im selben Takt, Bohrlager und Kapselfahrt, aus `tools/musik.mjs`. Neue Töne für Bohrer, Wasser, Knarzen und Überhitzung.
- **Kapitelende bei 35 km:** Die Wand wird weich und warm, der Erdmantel beginnt. Kleine Szene mit Bilanz des Kapitels und Ausblick auf die Mantelstation. Weiterspielen bleibt möglich.

**Fertig, wenn** man ohne Blick auf die Zahlen merkt, ob man bei 1 km oder bei 30 km ist, und das Spiel auch auf einer Radeon RX 580 mit mindestens 60 Bildern pro Sekunde läuft.

## Prüfpunkte

- **Nach Paket 11:** Macht die Fahrt mit dem Lager als Basis Spaß, auch ohne Ereignisse? Wenn nicht, wird hier umgebaut und nicht erst nach Paket 15.
- **Nach Paket 13:** Ein ganzer Durchgang mit Uhr. Das Design-Dokument fragt: „Tragen die Stationen sechs Kapitel lang, oder wiederholt sich das Muster zu sehr?“ Die Antwort entscheidet, wie Kapitel 3 aussieht.

## Nicht in dieser Gruppe

- Echte Aufnahmen statt erzeugter Töne (offen aus Kapitel 1). Das geht unabhängig von Kapitel 2.
- Export und Steam-Demo. Laut Roadmap kommt die Demo von Kapitel 1 vor der Vollversion, im README folgt direkt Kapitel 2. Dieser Entwurf hält sich an das README.
- Dynamit, Förderband und abzweigende Upgrades aus dem Psychologie-Abschnitt. Erst soll die Grundschleife stehen.
- Kapitel 3 bis 6.
