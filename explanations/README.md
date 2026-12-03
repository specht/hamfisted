# Erklärungen zu den Prüfungsfragen

Eine Datei pro Frage: `explanations/2024/<Fragennummer>.md`, z. B. `AB205.md`.

Geprüft und für die App exportiert wird mit

    python3 scripts/check_explanations.py            # nur prüfen
    python3 scripts/check_explanations.py --export   # prüfen und nach data/explanations.json schreiben
    python3 scripts/check_explanations.py AB205      # nur einzelne Fragen

Das Skript braucht nur die Python-Standardbibliothek. Die Tests dazu liegen in
`scripts/test_check_explanations.py` (`python3 -m unittest discover -s scripts`).

## Aufbau einer Datei

```markdown
---
frage: AB205
typ: rechnung            # rechnung | verstaendnis | vorschrift
status: entwurf          # entwurf | bestaetigt | geprueft
geprueft_von: []         # optional: Namen, wer den Text geprüft hat
quellen:
  - "Hilfsmittel S. 11: Innenwiderstand"
---
**Richtige Antwort: 0,05 Ω**

Ein Satz, warum.

## Lösungsweg

1. Schritt mit Formel $R_\text{i} = \dfrac{\Delta U}{\Delta I}$ …
2. …

## Warum die anderen Antworten falsch sind

- **8,2 Ω**: typischer Fehler …

```python pruefung
U0 = 5.0
...
ergebnis = R_i
einheit = "Ohm"
falsch = {"c": ...}      # optional
```
```

### Frontmatter

| Feld           | Pflicht | Bedeutung |
|----------------|---------|-----------|
| `frage`        | ja      | Fragennummer, muss zum Dateinamen passen |
| `typ`          | ja      | `rechnung` (maschinell nachgerechnet), `verstaendnis`, `vorschrift` |
| `status`       | ja      | `entwurf`, `bestaetigt` (von Lernenden) oder `geprueft` (von uns mit einem Prüfgerät); beides setzt nur `scripts/crowd_annahme.py`, siehe docs/erklaerungen-pruefplan.md |
| `bestaetigt_stimmen`, `bestaetigt_hash` | bei `bestaetigt` | setzt `scripts/crowd_annahme.py`: Zahl der Stimmen und Hash der bestätigten Fassung. Wird der Text danach geändert, meldet das Prüfskript einen Fehler, bis das Skript erneut gelaufen ist |
| `geprueft_hash` | bei `geprueft` | setzt `scripts/crowd_annahme.py`: Hash der geprüften Fassung. Wird der Text danach geändert, meldet das Prüfskript einen Fehler, bis das Skript erneut gelaufen ist (dann zurück auf `entwurf`) |
| `geprueft_von` | ja      | Liste der Prüfer, darf leer bleiben; nur bei `geprueft` mit Namen |
| `quellen`      | ja      | mindestens eine Quelle, Format siehe unten; bei `typ: vorschrift` mit §-Angabe (AFuG/AFuV/BEMFV) |
| `unsicher`     | nein    | kurzer Hinweis für unsere Prüfung, was an der Erklärung unsicher ist (Quelle schwach, eigene Schlussfolgerung …). Die Prüfseite der Dev-App zeigt diese zuerst. Fällt bei `status: geprueft` automatisch weg |
| `toleranz`     | nein    | relative Toleranz für den Zahlenvergleich (Standard 0,02), nur mit Begründung im Text |

### Quellen

Eine Quelle pro Eintrag. In der App lassen sich Quellen antippen:

| Form | Beispiel | In der App |
|---|---|---|
| `Hilfsmittel S. <Seite>: <Abschnitt>` | `Hilfsmittel S. 13: Kapazitiver Blindwiderstand` | springt in den Hilfsmitteln an genau diese Stelle |
| `Liste: <Titel>[: <Zeile>]` | `Liste: Landeskenner: HB` | öffnet unsere Liste (Buchstabieralphabet, Q-Gruppen, Betriebsabkürzungen, Landeskenner) und hebt die Zeile hervor |
| `<Text> <https://…>` | `§ 16 AFuV <https://www.gesetze-im-internet.de/afuv_2005/__16.html>` | öffnet den Link (Gesetze aus `data/gesetze/` in der App) |
| freier Text | `IARU Region 1, Technische Empfehlung R.1` | nur Text |

Seite ist die **gedruckte** Seitenzahl der BNetzA-Hilfsmittel. Der Abschnitt muss in
`explanations/hilfsmittel_abschnitte.json` stehen, sonst meldet das Prüfskript einen
Fehler. Damit kann keine Quelle auf eine falsche Seite zeigen. Neue Abschnitte dort mit
Position (Anteil von Seitenbreite/-höhe der Überschrift) ergänzen und danach
`python3 scripts/hilfsmittel_index.py --abschnitte` ausführen: Die Abschnitte stehen
auch im Suchindex der App (`data/hilfsmittel_index.json`). Ob die Positionen zu den
Überschriften passen, prüft `python3 scripts/hilfsmittel_index.py --pruefen` per
Texterkennung (braucht tesseract mit deutschen Sprachdaten).

Die Listen erzeugt `python3 scripts/listen.py` nach `data/listen/`. Es sind eigene
Zusammenstellungen nach den ITU-Originalen (Radio Regulations Anhang 14 und 42,
Empfehlung ITU-R M.1172); das Skript prüft jede Zeile gegen den Originaltext. Wer
eine Liste zitiert, nennt am besten auch das Original als Link, denn die Liste
ist kein amtliches Hilfsmittel.

Jede Sachaussage im Text, die nicht nachgerechnet wird (Definitionen, Normen,
Bandpläne, Vorschriften), braucht eine Quelle, die genau diese Aussage enthält.

Reihenfolge der Quellen: Hilfsmittel, Gesetze, unsere Listen, IARU-/ITU-/CEPT-
Dokumente, dann neutrale Nachschlagewerke (Wikipedia). Lernplattformen anderer
Apps (50ohm.de, DARC-Lehrgang) nur, wenn keine andere Quelle die Aussage
enthält; für allgemeine Technik (Schaltzeichen, AM/FM/SSB, Bauteile,
Schaltungen) gibt es fast immer einen Wikipedia-Artikel.
Links bitte direkt auf die Seite (`…pdf#page=104`). `--links` prüft, ob alle Links
erreichbar sind.

### Text (Markdown)

- Formeln in LaTeX: inline `$…$`, abgesetzt `$$…$$` in eigener Zeile.
- Produkte aus Symbolen mit Malpunkt: `2\pi \cdot f \cdot C`, `\sqrt{L \cdot C}` statt `2\pi f C`.
  In der App stehen die Buchstaben sonst zu dicht, vor allem in Brüchen im Fließtext.
- Klammern um eine Inline-Formel mit in die Formel nehmen: `$(100 + 159)$` statt `($100 + 159$)`,
  sonst kann die Klammer in der App allein am Zeilenende stehen.
- In der App werden die Antworten gemischt, daher **nie auf Buchstaben A–D verweisen**,
  sondern auf den Wert („0,25 Ω“).
- Pflichtabschnitte: `## Warum die anderen Antworten falsch sind`, bei `typ: rechnung`
  zusätzlich `## Lösungsweg`.
- Zahlen mit Einheit, deutsches Komma, Werte aus den BNetzA-Hilfsmitteln
  (z. B. $c_0 = 3 \cdot 10^8$ m/s, $\rho_\text{Cu} = 0{,}018\ \Omega\,\text{mm}^2/\text{m}$).
- DARC-Lehrgangstexte nicht kopieren, höchstens verlinken.

### Prüfblock (nur `typ: rechnung`)

Ein Codeblock ` ```python pruefung `. Er wird in der App nicht angezeigt. Er muss setzen:

- `ergebnis`: das Ergebnis als Zahl (oder Liste, wenn die Antwort mehrere Zahlen enthält)
- `einheit`: die Einheit ohne Vorsatz, so wie sie in den Antworten steht
  (`"Ohm"`, `"W"`, `"Hz"`, `"dB"`, `"dBm"`, `"%"`, `""` für reine Zahlen, …).
  Vorsätze (`m`, `k`, `M`, `u` …) in den Antworten rechnet das Skript selbst um.
  Enthält die Antwort Zahlen mit verschiedenen Einheiten, ist `einheit` eine Liste,
  eine Einheit je Zahl in der Reihenfolge der Antwort: `"3 V; 100 Hz"` →
  `ergebnis = [3, 100]`, `einheit = ["V", "Hz"]`.
- Bereiche in Antworten (`"ca. 3,2 bis 4"`, `"10 – 12 kHz"`) zählen als ein Wert. Eine
  Zahl als Ergebnis trifft, wenn sie im Bereich liegt; `ergebnis = bereich(3.2, 4)`
  trifft nur, wenn beide Grenzen stimmen.
- Weitere Zahlenformen zählen als ein Wert: Verhältnisse `"3:1"` → 3, `"1:7"` → 1/7
  (Wörter dahinter sind keine Einheit), Potenzen `"$10^{0{,}5}$ W"`, `"$2\cdot 10^{3}\ \Omega$"`,
  Brüche `"1/50 Ohm"`, `"5/8 λ"` (Einheit `"lambda"`). S-Meter-Werte (`"S8"`,
  `"S9+4 dB"`) liest das Skript nur mit `einheit = "S"`, als S-Stufen mit 6 dB je
  Stufe: `"S9+4 dB"` → 9 + 4/6.
- Als Einheit zählt auch ein Wort hinter der Zahl (`"48 Widerstände"` → `"Widerstände"`).
  Ein `/` gehört nur zwischen Buchstaben zur Einheit (`"V/m"`); `"150 Ohm/0,1 W"` sind
  zwei Werte. Bereiche dürfen auch `" - "` (mit Leerzeichen) als Strich haben.
- Eine falsche Option mit anderer Einheit (`"6 dBm"` bei `einheit = "dB"`) trifft
  einfach nicht; nur die richtige Antwort muss in der Einheit lesbar sein.
- optional `stichwort = "geringer"` (oder Liste): Nur Antworten, die das Wort enthalten,
  kommen in Frage. Für Antworten mit gleicher Zahl, die sich nur im Wortlaut
  unterscheiden („um 3 dB geringeres“ / „um 3 dB höheres“). Das Skript prüft damit nur
  die Zahl; dass das Wort stimmt, muss der Text mit Quelle begründen.
- optional `falsch = {"b": wert, ...}`: Rechnungen mit typischen Fehlern. Das Skript
  prüft, dass jede davon genau die genannte falsche Option ergibt. Damit ist auch die
  Begründung „warum falsch“ nachgerechnet. Buchstaben beziehen sich hier auf
  `answer_b` … `answer_d` im BNetzA-Katalog.

Zahlen, die im Text als Zwischenergebnis oder in einer Probe stehen, sichert der Block
mit `assert` ab (z. B. `assert abs(X_C - 159) < 0.5`). So ist auch die Begründung
„warum falsch“ nachgerechnet, wenn sie über eine Probe läuft.

Verfügbar sind alle Funktionen aus `math` und die Konstanten der Hilfsmittel:
`c0`, `k_B`, `Z_F0`, `rho_Cu`, `rho_Al`, `rho_Ag`, `rho_Au`.

Das Skript verlangt:

1. Das Ergebnis trifft die richtige Antwort (`answer_a`) innerhalb der Toleranz
   (größere von: 2 % relativ oder halbe letzte angezeigte Stelle). Die halbe letzte
   Stelle gilt höchstens bis zur Mitte zwischen zwei Antworten: Bei „2 kHz“, „2,5 kHz“
   und „3 kHz“ trifft 2,5 kHz nur „2,5 kHz“.
2. Das Ergebnis trifft **keine** der falschen Antworten.
3. Jeder Eintrag in `falsch` trifft seine Option und nicht die richtige.

## Was „geprüft“ bedeutet

Die App zeigt den Prüfstand an:

| Anzeige in der App | Bedingung |
|---|---|
| **Geprüft** | `status: geprueft`: von uns gelesen und auf einem Prüfgerät mit „stimmt“ bewertet |
| **Von n Lernenden bestätigt** | `status: bestaetigt`: mindestens 10× „stimmt“ nach richtiger Antwort, kein offener Einwand (siehe docs/erklaerungen-pruefplan.md) |
| **Entwurf · noch nicht geprüft** | alles andere (auch nachgerechnete Rechnungen: Dass die Zahlen stimmen, setzt man bei einer Erklärung voraus) |

Das Prüfskript sichert nur die Zahlen ab. Ob der erklärende Text stimmt, kann nur
ein Mensch beurteilen. Deshalb kommen `geprueft` und `bestaetigt` nur aus
Stimmen: `geprueft` aus unserer eigenen auf einem Prüfgerät, `bestaetigt` aus
denen der Lernenden. Beide gelten als fertig.
