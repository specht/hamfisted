# Prüfplan: von KI-Entwürfen zu geprüften Erklärungen

Ziel: Jede Erklärung ist bestätigt oder geprüft. Stimmt die Crowd zu
(`status: bestaetigt`), reicht das; wir gehen nicht alle bestätigten
Erklärungen noch einmal durch. Einzelne Erklärungen bestätigen wir selbst,
ohne auf Stimmen zu warten (`status: geprueft`): mit einem „stimmt“ in der App
von einem eingetragenen Prüfgerät. Einwände zählen in beiden Fällen weiter und
landen in der Liste für Claude.

## Stufen einer Erklärung

| Stufe | Wer | Woran erkennbar |
|---|---|---|
| Entwurf | KI | Datei in `explanations/2024/`, Prüfskript grün: Quellen zeigen auf echte Stellen, Rechnungen sind nachgerechnet (`typ: rechnung`) |
| gemeldet | Crowd | mindestens ein Einwand („fehlerhaft“) zur aktuellen Fassung, weder umgesetzt noch abgelehnt |
| bestätigt | Crowd | `status: bestaetigt`: mindestens 10× „stimmt“ von verschiedenen Geräten, die die Frage vorher selbst richtig beantwortet hatten (höchstens 2 Geräte je Netz), kein offener Einwand. Die App zeigt „Von n Lernenden bestätigt“ |
| geprüft | wir | `status: geprueft` mit `geprueft_hash`: ein „stimmt“ von einem Gerät aus `explanations/pruefgeraete.json` zur aktuellen Fassung. Die App zeigt „Geprüft“. Claude setzt das nie von Hand |

Stimmen gelten immer für eine Fassung (Hash des Textes). Wird eine Erklärung
geändert, zählen alte Stimmen nicht mehr. Wer abgestimmt hatte, sieht sie in
der App unter „Deine Stimmen“ als „überarbeitet – bitte noch einmal prüfen“.

## Stimmen auswerten (getrennt vom Build)

    python3 scripts/crowd_annahme.py --stimmen https://hamfisted.nhcham.org --commit

Das läuft lokal, denn nur dort gibt es das Admin-Token für die Stimmen. Das
Skript setzt `status: geprueft` (Stimme von einem Prüfgerät) oder
`status: bestaetigt` (Crowd-Regel). Es nimmt `bestaetigt` zurück, wenn ein
Einwand kommt oder der Text sich geändert hat, und `geprueft`, wenn sich der
Text geändert hat. Dann exportiert es `data/explanations.json`
und hält beides mit `--commit` als Commit „Crowd-Stand vom …“ fest. Builds,
auch in der Cloud, nehmen nur diesen Stand aus dem Repository; sie rufen das
Skript nicht auf und brauchen keinen Zugriff auf die Stimmen. Vor einem
Release also erst auswerten und committen, dann bauen.

Die offenen Einwände schreibt das Skript nach `.lokal/einwaende.md`. Die
Datei bleibt außerhalb des Repositorys, weil die Texte von Nutzern stammen.

## Eigene Prüfung mit einem Prüfgerät

Einmalig das eigene Gerät eintragen:

1. In der App bei irgendeiner Erklärung auf „stimmt“ tippen.
2. `python3 scripts/crowd_annahme.py --stimmen https://hamfisted.nhcham.org --geraete`
   listet die Geräte mit ihren letzten Stimmen, das neueste zuerst. Das eigene
   ist das mit genau dieser Stimme.
3. Die gekürzte Geräte-ID (8 Zeichen) in `explanations/pruefgeraete.json`
   eintragen, z. B. `["c89d9991"]`, und committen.

Ab dann gilt jedes „stimmt“ von diesem Gerät als Prüfung. Es zählt nur für die
Fassung, die das Gerät gesehen hat, und auch ohne vorherige richtige Antwort.
Die Prüfung wird erst mit der nächsten Auswertung (siehe oben) zu
`status: geprueft`. Namen werden nicht gespeichert. Ein Einwand von einem
Prüfgerät ist ein normaler Einwand.

## Stand

Den Stand zeigt `scripts/fortschritt.py`:

    python3 scripts/fortschritt.py --stimmen https://hamfisted.nhcham.org --kapitel
    python3 scripts/fortschritt.py --stimmen https://hamfisted.nhcham.org --meldungen

(Token in `HAMFISTED_ADMIN_TOKEN`; für den Dev-Server reicht `--stimmen dev`.)

## Umgang mit Meldungen

Einmal pro Woche (oder wenn Meldungen eingehen) die offenen Meldungen
durchgehen. Für jede gibt es drei Ausgänge:

1. **Berechtigt:** Erklärung korrigieren, Prüfskript laufen lassen,
   exportieren, Commit „Meldung zu AC108: …“. Mit dem nächsten Release ist
   die neue Fassung draußen; die Meldung erledigt sich, weil sie zur alten
   Fassung gehört.
2. **Unberechtigt:** Oft zeigt auch eine falsche Meldung, dass der Text
   missverständlich ist; dann trotzdem umformulieren (wie 1.). Ist der Text
   klar, die Meldung in `explanations/einwaende_abgelehnt.json` eintragen
   (`frage`, `hash`, `geraet` aus `.lokal/einwaende.md`, dazu unsere
   `begruendung` und das `datum`, aber nicht den Text der Meldung), damit sie
   nicht dauerhaft als „gemeldet“ zählt.
3. **Unklar:** Hat die Person Kontakt angegeben, nachfragen; sonst fachlich
   klären (Hilfsmittel, Gesetzestext, Fachbuch), bevor etwas geändert wird.

Claude arbeitet die Liste ab: jede Meldung gegen die Quellen prüfen, bei
Berechtigung die Erklärung korrigieren (neue Fassung, Stimmen beginnen von
vorn), sonst mit Begründung ablehnen. Jede Entscheidung ist ein eigener
Commit, den ihr seht.

## Reihenfolge der Prüfung

Bestätigte Erklärungen müssen wir nicht mehr prüfen. Die Prüfseite der Dev-App
zählt sie als erledigt und lässt sie aus der Stichprobe weg.

1. **Gemeldete** Erklärungen zuerst.
2. **Crowd ok:** schnell zu prüfen. Rechnung und Quellen sind schon
   abgesichert, viele haben den Text gelesen; es bleibt Gegenlesen gegen die
   Quellen.
3. **Rest kapitelweise**, in der bisherigen Reihenfolge (A-Rechenfragen →
   E → N → Betrieb/Vorschriften). Ein Kapitel am Stück zu prüfen ist
   schneller, weil sich Quellen und Begriffe wiederholen.

Grober Aufwand: Bei 1750 Fragen und 3–5 Minuten Gegenlesen pro Erklärung sind
das 90–150 Stunden, also für zwei Personen bei 2 Stunden pro Woche etwa ein
halbes bis ein Jahr. Die Nachschlagefragen (siehe unten) gehen deutlich
schneller.

## Brauchen alle Fragen eine Erklärung?

Kaum eine braucht gar keine: Wer falsch geantwortet hat, will wenigstens
wissen, wo es steht. Aber etwa 115 Fragen sind reines Nachschlagen in einer
Tabelle:

| Kürzel | Thema | Fragen |
|---|---|---|
| BA1 | Buchstabieralphabet | 10 |
| BB1, BB2 | Betriebliche Abkürzungen, Q-Gruppen | 16 |
| BC1, BC2 | Frequenzbereiche, IARU-Bandpläne | 28 |
| BD3 | Landeskenner | 18 |
| VD7 | Frequenzbereiche und Frequenznutzungsparameter (AFuV Anlage 1) | 43 |

Für diese Fragen schlage ich eine kurze Form vor (`typ: nachschlagen`):
richtige Antwort, genaue Fundstelle mit Sprung in die Hilfsmittel bzw. zum
Gesetzestext und, wo es hilft, eine Merkhilfe. Ohne „Lösungsweg“ und ohne
„Warum die anderen falsch sind“. Zu prüfen ist dann nur, ob die Fundstelle
die Antwort enthält; das geht schnell und in großen Stücken.

Ähnlich kurz können viele Bildfragen sein (Schaltzeichen, Antennenformen,
Anzeigen): rund 265 Fragen haben ein Bild und kurze Antworten. Dort reicht
meist ein Satz, woran man das Richtige erkennt.

## Was dafür noch gebaut werden muss

1. **App:** Bei geprüften Erklärungen vielleicht nur noch „Fehler melden“
   statt der Abstimmung. Vorerst bleibt die Abstimmung, damit Einwände auch
   dort ankommen.
2. ~~**Backend:** Meldungen als abgelehnt markieren~~ erledigt über
   `explanations/einwaende_abgelehnt.json`; `fortschritt.py` und
   `crowd_annahme.py` berücksichtigen das.
3. **Prüfskript:** `typ: nachschlagen` mit der kurzen Form.
4. **Fortschritt im Blick:** `fortschritt.py` regelmäßig laufen lassen, zum
   Beispiel vor jedem Release, und die Zahlen in die Release-Notizen
   übernehmen.

## Wann ist die Crowd entbehrlich?

Kapitelweise: Ist ein Kapitel vollständig bestätigt oder geprüft, gibt es dort keine
Abstimmung mehr. Wenn alle Kapitel geprüft sind und eine Weile keine
berechtigten Meldungen mehr eingehen, kann die Abstimmung ganz aus der App
und das Backend auf „Fehler melden“ schrumpfen. Wer mitgeholfen hat und
genannt werden möchte, bekommt einen Platz auf einer Dankesseite.
