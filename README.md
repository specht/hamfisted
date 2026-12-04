# Hamfisted

<p align='center'>
 <img src='craft/feature.png' width='100%'/>
</p>

[![Neueste Version](https://img.shields.io/github/v/tag/specht/hamfisted?label=Version&style=flat-square)](https://github.com/specht/hamfisted/tags)
[![Lizenz: GPL v3](https://img.shields.io/badge/Lizenz-GPLv3-blue?style=flat-square)](LICENSE)

<a href='https://play.google.com/store/apps/details?id=org.nhcham.hamfisted' target='_blank'><img src='craft/google-play-badge.png' style='height: 50px;'/></a>
<a href='https://apps.apple.com/app/hamfisted/id6470218069' target='_blank'><img src='craft/app-store-badge.png' style='height: 50px;'/></a>
<a href='https://f-droid.org/packages/org.nhcham.hamfisted/' target='_blank'><img src='craft/get-it-on-en-us.png' style='height: 50px;'/></a>

Mit Hamfisted lernst du für die Amateurfunkprüfung der Klassen N, E und A. Die
App enthält alle 1750 Fragen des aktuellen Fragenkatalogs der
Bundesnetzagentur (3. Auflage, März 2024). Sie ist kostenlos, ohne Werbung und
funktioniert auch offline.

<p align='left'>
 <img src='craft/screenshots/android/phone/phone-01.png' width='24%'/>
 <img src='craft/screenshots/android/phone/phone-02.png' width='24%'/>
 <img src='craft/screenshots/android/phone/phone-03.png' width='24%'/>
 <img src='craft/screenshots/android/phone/phone-04.png' width='24%'/>
</p>
<p align='left'>
 <img src='craft/screenshots/android/phone/phone-05.png' width='24%'/>
 <img src='craft/screenshots/android/phone/phone-06.png' width='24%'/>
 <img src='craft/screenshots/android/phone/phone-07.png' width='24%'/>
 <img src='craft/screenshots/android/phone/phone-08.png' width='24%'/>
</p>

## Was die App kann

- **Üben mit System:** Die App merkt sich, welche Fragen du schon kannst, und
  fragt jede wieder ab, kurz bevor du sie vergessen würdest (Spaced Repetition
  nach FSRS). Du übst nach Themen, nach Prüfungsteil oder alles gemischt.
- **Erklärungen zu jeder Frage:** warum die richtige Antwort stimmt und warum
  die anderen nicht, mit Rechenweg und Quellen.
- **Prüfungssimulation** mit Zeitlimit und Bewertung wie in der echten Prüfung,
  dazu die Wahrscheinlichkeit, mit deinem Lernstand zu bestehen.
- **Nachschlagen:** die Hilfsmittel der Bundesnetzagentur (durchsuchbar und
  druckbar), die einschlägigen Gesetze und Verordnungen sowie Listen der
  Q-Gruppen, Betriebsabkürzungen, Buchstabieralphabet und Landeskenner.
- **Suche** über alle Fragen, gemerkte Fragen, dunkler Modus, Tablet-Ansicht.
- **Dein Fortschritt bleibt bei dir:** Kein Konto, kein Tracking. Den
  Lernstand kannst du als Datei sichern und auf einem anderen Gerät laden.

## Die Erklärungen

Die Erklärungen hat eine KI (Claude von Anthropic) entworfen, für jede Frage
einzeln und mit Quellen. Einiges wird maschinell abgesichert
(`scripts/check_explanations.py`):

- Jeder Rechenweg wird nachgerechnet und muss die richtige Antwort ergeben und
  keine der falschen.
- Verweise auf Gesetze und Hilfsmittel müssen auf eine vorhandene Stelle
  zeigen; alle Links werden abgerufen.
- Texte aus Lehrgängen und Lernseiten werden nicht übernommen.

Trotzdem kann eine Erklärung Fehler enthalten. Deshalb steht an jeder
Erklärung, ob sie schon **bestätigt** ist: Das ist sie, wenn mindestens fünf
Lernende, die die Frage richtig beantwortet haben, sie für stimmig halten und
kein Einwand offen ist. Bis dahin heißt sie **Entwurf**. In der Prüfung gilt
allein der amtliche Fragenkatalog.

Wie Einwände entschieden werden, steht im
[Prüfplan](docs/erklaerungen-pruefplan.md), das Dateiformat der Erklärungen in
[explanations/README.md](explanations/README.md).

## Mithelfen

- **In der App:** Unter jeder Erklärung kannst du einen Fehler melden. Wer sich
  auskennt, findet im Menü „Erklärungen prüfen“: Thema oder Suchbegriff
  wählen, Frage beantworten, Erklärung lesen und sagen, ob sie stimmt.
- **Auf GitHub:** Fehler in einer Erklärung kannst du auch als Issue melden
  oder direkt in `explanations/2024/<Fragennummer>.md` korrigieren, bitte mit
  Quelle. Im Zweifel zählt der Fragenkatalog.
- **Per E-Mail:** [specht@gymnasiumsteglitz.de](mailto:specht@gymnasiumsteglitz.de)

## Entwicklung

Die App ist in Flutter geschrieben und läuft auf Android und iOS.

```sh
flutter pub get
flutter run                                # App starten
flutter test                               # Tests der App
python3 -m unittest discover -s scripts    # Tests der Skripte
```

Ohne weitere Einstellung spricht die App mit dem Produktionsserver. Für ein
eigenes Backend: `--dart-define=HAMFISTED_API=http://<rechner>:8040`.

| Ordner | Inhalt |
| --- | --- |
| `lib/` | die App |
| `data/` | Fragen, Hilfsmittel-Index, Gesetze, Listen und Erklärungen als JSON (erzeugt) |
| `explanations/` | die Erklärungen, eine Markdown-Datei pro Frage |
| `bnetza-2024/` | Fragenkatalog und Hilfsmittel der Bundesnetzagentur |
| `scripts/` | Prüfskript für Erklärungen, Aufbereitung von Fragen, Gesetzen und Listen, Store-Bilder, Symbolschrift |
| `backend/` | Server für die Bewertungen (Ruby/Sinatra, Neo4j, nginx) mit Impressum und Datenschutzerklärung, siehe [backend/README.md](backend/README.md) |
| `third_party/` | angepasste Kopien von `flutter_math_fork` und `flutter_markdown_plus` |
| `test/` | Tests der App |

Die wichtigsten Werkzeuge:

```sh
python3 scripts/check_explanations.py --export   # Erklärungen prüfen, data/explanations.json schreiben
python3 scripts/icon_font.py                     # Symbolschrift aus den Tabler Icons neu bauen
node --experimental-websocket scripts/store_screenshots.mjs             # Store-Bilder erzeugen
node --experimental-websocket scripts/store_screenshots.mjs --feature   # Vorstellungsgrafik (craft/feature.png)
```

## Quellen und Lizenzen

- Prüfungsfragen und Hilfsmittel: [Bundesnetzagentur](https://www.bundesnetzagentur.de/DE/Fachthemen/Telekommunikation/Frequenzen/SpezielleAnwendungen/Amateurfunk/start.html)
- Gesetze und Verordnungen: [gesetze-im-internet.de](https://www.gesetze-im-internet.de)
- Schriften: Alegreya Sans (OFL), Roboto (Apache 2.0); Symbole: [Tabler Icons](https://tabler.io/icons) (MIT)
- Grafiken: [freepik.com](https://freepik.com)
- Der Quelltext der App steht unter der [GNU GPL v3](LICENSE).

Implementiert von Michael Specht, inhaltliche Beratung von Lars DO5VL.

[Impressum](https://hamfisted.nhcham.org/impressum.html) ·
[Datenschutzerklärung](https://hamfisted.nhcham.org/datenschutz.html)

<a href="https://www.buymeacoffee.com/specht"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" height="50"></a>
